import Foundation
import SwiftData

/// UUIDは候補の検索にだけ使い、一覧で選んだ保存レコードを永続IDで識別する。
nonisolated struct ProductRecordSelection: Hashable {
    private let productID: UUID
    private let modelID: PersistentIdentifier

    @MainActor init(_ product: Product) {
        productID = product.id
        modelID = product.persistentModelID
    }

    @MainActor var productDescriptor: FetchDescriptor<Product> {
        let id = productID
        var descriptor = FetchDescriptor<Product>(predicate: #Predicate { $0.id == id })
        descriptor.includePendingChanges = false
        return descriptor
    }

    @MainActor var itemDescriptor: FetchDescriptor<Item> {
        let id = productID
        return FetchDescriptor<Item>(predicate: #Predicate { $0.product?.id == id })
    }

    @MainActor func resolve(in candidates: [Product], context: ModelContext) -> Product? {
        candidates.first { product in
            guard product.persistentModelID == modelID else {
                return false
            }

            guard !product.isDeleted, product.modelContext === context else {
                return false
            }

            return !context.insertedModelsArray.contains { $0 === product }
        }
    }

    @MainActor func associatedItems(in candidates: [Item], context: ModelContext) -> [Item] {
        candidates.filter { item in
            guard !item.isDeleted, item.modelContext === context else {
                return false
            }

            return item.product?.persistentModelID == modelID
        }
    }
}

/// 入力はdraftで保持し、未保存の変更がないcontextで商品を登録・編集・削除する。
@MainActor
struct ProductActions {
    nonisolated enum ActionError: Error, Sendable {
        case validation(ProductDraft.ValidationError)
        case pendingChanges
        case productNotInContext
        case productHasItems(count: Int)
        case deletionNotConfirmed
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

    func create(from draft: ProductDraft, image: Data? = nil, now: Date = Date()) -> Result<Product, ActionError> {
        let values: ProductValues
        switch draft.validated() {
        case .success(let validated):
            values = validated
        case .failure(let error):
            return .failure(.validation(error))
        }

        if case .failure(let error) = requireCleanContext() {
            return .failure(error)
        }

        let product = Product(values: values, image: image, updatedAt: now)
        context.insert(product)

        return saveOrRollback().map { product }
    }

    /// 同じcontextの保存済み商品を編集する。imageのnilは画像の削除を表す。
    func update(
        _ product: Product, from draft: ProductDraft, image: Data?, now: Date = Date()
    ) -> Result<Void, ActionError> {
        let values: ProductValues
        switch draft.validated() {
        case .success(let validated):
            values = validated
        case .failure(let error):
            return .failure(.validation(error))
        }

        if case .failure(let error) = requireCleanContext() {
            return .failure(error)
        }

        guard !product.isDeleted, product.modelContext === context else {
            return .failure(.productNotInContext)
        }

        return resolve(ProductRecordSelection(product)).flatMap { current in
            current.update(values: values, image: image, updatedAt: now)
            return saveOrRollback()
        }
    }

    /// 同じcontextの保存済み商品を、紐づく個体が0件で確認済みの場合だけ削除する。
    func delete(_ product: Product, confirmed: Bool) -> Result<Void, ActionError> {
        if case .failure(let error) = requireCleanContext() {
            return .failure(error)
        }

        guard !product.isDeleted, product.modelContext === context else {
            return .failure(.productNotInContext)
        }

        return deleteSelected(ProductRecordSelection(product), confirmed: confirmed)
    }

    /// 確認開始時の選択を使い、確定時に保存済みの対象をもう一度解決する。
    func delete(_ selection: ProductRecordSelection, confirmed: Bool) -> Result<Void, ActionError> {
        if case .failure(let error) = requireCleanContext() {
            return .failure(error)
        }

        return deleteSelected(selection, confirmed: confirmed)
    }

    private func resolve(_ selection: ProductRecordSelection) -> Result<Product, ActionError> {
        switch Result(catching: { try context.fetch(selection.productDescriptor) }) {
        case .success(let candidates):
            guard let product = selection.resolve(in: candidates, context: context) else {
                return .failure(.productNotInContext)
            }

            return .success(product)
        case .failure(let error):
            return .failure(.persistence(error))
        }
    }

    private func deleteSelected(_ selection: ProductRecordSelection, confirmed: Bool) -> Result<Void, ActionError> {
        let product: Product
        switch resolve(selection) {
        case .success(let selected):
            product = selected
        case .failure(let error):
            return .failure(error)
        }

        // 確認後に別のcontextで保存された個体も含めて、最新の候補を取り直す。
        let count: Int
        switch Result(catching: { try context.fetch(selection.itemDescriptor) }) {
        case .success(let candidates):
            count = selection.associatedItems(in: candidates, context: context).count
        case .failure(let error):
            return .failure(.persistence(error))
        }

        guard count == 0 else {
            return .failure(.productHasItems(count: count))
        }

        guard confirmed else {
            return .failure(.deletionNotConfirmed)
        }

        context.delete(product)
        return saveOrRollback()
    }

    private func requireCleanContext() -> Result<Void, ActionError> {
        // rollbackはcontext全体に作用するため、今回以外の未保存変更があれば触らない。
        guard !context.hasChanges else {
            return .failure(.pendingChanges)
        }

        return .success(())
    }

    private func saveOrRollback() -> Result<Void, ActionError> {
        switch save(context) {
        case .success:
            return .success(())
        case .failure(let error):
            context.rollback()
            return .failure(.persistence(error))
        }
    }
}
