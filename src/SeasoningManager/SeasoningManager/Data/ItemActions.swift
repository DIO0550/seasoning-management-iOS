import Foundation
import SwiftData

/// 未保存の変更がないcontextで、個体の登録・日付編集・開封・使い切り・削除を一回の保存として行う。
@MainActor
struct ItemActions {
    nonisolated enum ActionError: Error, Sendable {
        case pendingChanges
        case productNotInContext
        case itemNotInContext
        case itemOutsideDeletionScope
        case deletionNotConfirmed
        case validation(ItemRules.ValidationError)
        case persistence(any Error)
    }

    private let context: ModelContext
    private let save: @MainActor (ModelContext) -> Result<Void, any Error>

    /// saveはcontextを同期的に保存し、保存成功時だけ.successを返す。保存後に.failureを返す実装は契約外。
    init(
        context: ModelContext,
        save: @escaping @MainActor (ModelContext) -> Result<Void, any Error> = { context in
            Result { try context.save() }
        }
    ) {
        self.context = context
        self.save = save
    }

    func create(
        for product: Product, expirationDate: Date? = nil, now: Date = Date()
    ) -> Result<Item, ActionError> {
        // rollbackはcontext全体に作用するため、今回以外の未保存変更があれば触らない。
        guard !context.hasChanges else {
            return .failure(.pendingChanges)
        }

        guard product.modelContext === context else {
            return .failure(.productNotInContext)
        }

        let item = Item(product: product, expirationDate: expirationDate, updatedAt: now)
        context.insert(item)

        switch save(context) {
        case .success:
            return .success(item)
        case .failure(let error):
            context.rollback()
            return .failure(.persistence(error))
        }
    }

    func updateDates(
        _ item: Item, expirationDate: Date?, openingDate: Date?,
        now: Date = Date(), calendar: Calendar = .current
    ) -> Result<Void, ActionError> {
        update(item) {
            item.updateDates(expirationDate: expirationDate, openingDate: openingDate, now: now, calendar: calendar)
        }
    }

    func open(
        _ item: Item, openingDate: Date, now: Date = Date(), calendar: Calendar = .current
    ) -> Result<Void, ActionError> {
        update(item) { item.open(on: openingDate, now: now, calendar: calendar) }
    }

    func consume(
        _ item: Item, consumedDate: Date, now: Date = Date(), calendar: Calendar = .current
    ) -> Result<Void, ActionError> {
        update(item) { item.consume(on: consumedDate, now: now, calendar: calendar) }
    }

    /// scopeを指定した画面からは、確定時にもその範囲に属する個体だけを削除する。
    /// scopeを省いた従来の削除操作は未知の保存状態も扱う。
    func delete(_ item: Item, from scope: ItemDeletionScope? = nil, confirmed: Bool) -> Result<Void, ActionError> {
        guard !context.hasChanges else {
            return .failure(.pendingChanges)
        }

        guard item.modelContext === context else {
            return .failure(.itemNotInContext)
        }

        guard confirmed else {
            return .failure(.deletionNotConfirmed)
        }

        if let scope {
            // 表示に使ったcontextのキャッシュではなく、同じ永続IDの保存状態を確認する。
            let recordID = item.persistentModelID
            let descriptor = FetchDescriptor<Item>(predicate: #Predicate { $0.persistentModelID == recordID })
            do {
                let reader = ModelContext(context.container)
                guard let saved = try reader.fetch(descriptor).first else {
                    return .failure(.itemNotInContext)
                }
                guard scope.contains(saved.status) else {
                    return .failure(.itemOutsideDeletionScope)
                }
            } catch {
                return .failure(.persistence(error))
            }
        }

        context.delete(item)

        switch save(context) {
        case .success:
            return .success(())
        case .failure(let error):
            context.rollback()
            return .failure(.persistence(error))
        }
    }

    private func update(
        _ item: Item, change: () -> Result<Void, ItemRules.ValidationError>
    ) -> Result<Void, ActionError> {
        guard !context.hasChanges else {
            return .failure(.pendingChanges)
        }

        guard item.modelContext === context else {
            return .failure(.itemNotInContext)
        }

        switch change() {
        case .success:
            break
        case .failure(let error):
            return .failure(.validation(error))
        }

        switch save(context) {
        case .success:
            return .success(())
        case .failure(let error):
            context.rollback()
            return .failure(.persistence(error))
        }
    }
}
