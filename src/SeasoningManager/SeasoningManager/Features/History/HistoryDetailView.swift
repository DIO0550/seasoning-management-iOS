import Foundation
import SwiftData
import SwiftUI

struct HistoryDetailView: View {
    @Environment(\.calendar) private var calendar
    @Environment(\.dismiss) private var dismiss
    @Environment(\.locale) private var locale
    @Environment(\.modelContext) private var modelContext
    @Query private var items: [Item]
    @State private var showsDeletionConfirmation = false
    @State private var deletionError: String?
    #if DEBUG
        @State private var failsNextDeletionSave: Bool
    #endif

    private let modelID: PersistentIdentifier

    init(itemID: UUID, modelID: PersistentIdentifier) {
        var descriptor = FetchDescriptor<Item>(predicate: #Predicate { $0.id == itemID })
        descriptor.includePendingChanges = false
        _items = Query(descriptor)
        self.modelID = modelID
        #if DEBUG
            _failsNextDeletionSave = State(initialValue: Self.requestsDeletionSaveFailure)
        #endif
    }

    private var selectedItem: Item? {
        items.first { item in
            guard !item.isDeleted, item.modelContext != nil else {
                return false
            }

            // 同じ個体IDを持つ別のモデルがあっても、一覧で選んだ1本だけを表示する。
            guard item.persistentModelID == modelID else {
                return false
            }

            return ItemDeletionScope.history.contains(item.status)
        }
    }

    var body: some View {
        let item = selectedItem
        let fetchErrorMessage = _items.fetchError.map {
            "\($0.localizedDescription) 履歴一覧に戻って、もう一度選んでください。"
        }

        Group {
            if let item {
                details(for: item, fetchErrorMessage: fetchErrorMessage)
            } else if let fetchErrorMessage {
                ContentUnavailableView(
                    "履歴を読み込めませんでした",
                    systemImage: "exclamationmark.triangle",
                    description: Text(fetchErrorMessage)
                )
            } else {
                ContentUnavailableView(
                    "履歴が見つかりません",
                    systemImage: "clock",
                    description: Text("履歴一覧に戻って、表示されている個体を選んでください。")
                )
            }
        }
        .navigationTitle("使い切り詳細")
        .navigationBarTitleDisplayMode(.inline)
        .alert(
            "履歴を削除しますか？", isPresented: $showsDeletionConfirmation, presenting: item.map(deletionMessage)
        ) { _ in
            Button("削除する", role: .destructive) {
                deleteHistory()
            }

            Button("キャンセル", role: .cancel) {}
        } message: { message in
            Text(message)
        }
    }

    private func details(for item: Item, fetchErrorMessage: String?) -> some View {
        Form {
            if let fetchErrorMessage {
                Section {
                    Label("履歴を読み込めませんでした", systemImage: "exclamationmark.triangle")
                    Text(fetchErrorMessage)
                }
            }

            Section("個体情報") {
                detailRow("状態", value: ItemStatus.consumed.displayName)
                    .accessibilityIdentifier("history-detail-status")
                detailRow("開封日", value: dateText(item.openingDate))
                    .accessibilityIdentifier("history-detail-opening-date")
                detailRow("使い切り日", value: dateText(item.consumedDate))
                    .accessibilityIdentifier("history-detail-consumed-date")
                detailRow("元の賞味期限", value: dateText(item.expirationDate))
                    .accessibilityIdentifier("history-detail-expiration-date")
            }

            // 選択時のコピーではなく、描画時に個体が参照する商品の現在値を読む。
            if let product = item.product, let detail = ProductDetailContent(product: product) {
                productSections(detail)
            } else {
                Section("商品情報") {
                    Text("商品情報なし")
                        .foregroundStyle(.secondary)
                }
            }

            Section {
                if let deletionError {
                    Text(deletionError)
                        .foregroundStyle(.red)
                        .accessibilityIdentifier("history-detail-delete-error")
                }

                Button("履歴を削除", role: .destructive) {
                    deletionError = nil
                    showsDeletionConfirmation = true
                }
                .accessibilityIdentifier("history-detail-delete")
                .disabled(fetchErrorMessage != nil)
            }
        }
    }

    private func deletionMessage(for item: Item) -> String {
        let name = InventoryProductLabels(product: item.product).name
        let consumed = dateText(item.consumedDate)
        let expiration = dateText(item.expirationDate)
        return "「\(name)」の履歴（使い切り日: \(consumed)、元の賞味期限: \(expiration)）を削除します。この操作は取り消せません。"
    }

    private func deleteHistory() {
        // 確認を表示した時点のモデルではなく、確定時に同じ履歴を選び直す。
        guard _items.fetchError == nil, let item = selectedItem, item.modelContext === modelContext else {
            deletionError = "削除できる履歴が見つかりません。履歴一覧から選び直してください。"
            return
        }

        switch deletionActions.delete(item, from: .history, confirmed: true) {
        case .success:
            dismiss()
        case .failure(.pendingChanges):
            deletionError = "ほかの変更の保存が終わってから、もう一度削除してください。"
        case .failure(.persistence):
            deletionError = "履歴の削除を保存できませんでした。もう一度削除してください。"
        case .failure:
            deletionError = "履歴を削除できませんでした。履歴一覧から選び直してください。"
        }
    }

    private var deletionActions: ItemActions {
        #if DEBUG
            if failsNextDeletionSave {
                return ItemActions(context: modelContext) { _ in
                    // 削除を保留状態にした後、保存前に一度だけ失敗させてロールバックを通す。
                    failsNextDeletionSave = false
                    return .failure(DeletionUITestError.saveFailed)
                }
            }
        #endif

        return ItemActions(context: modelContext)
    }

    #if DEBUG
        private nonisolated enum DeletionUITestError: Error {
            case saveFailed
        }

        private static var requestsDeletionSaveFailure: Bool {
            let arguments = ProcessInfo.processInfo.arguments
            guard arguments.contains("--ui-test-fail-first-history-deletion-save"),
                let storeIndex = arguments.firstIndex(of: "--ui-test-store-id"),
                arguments.indices.contains(storeIndex + 1)
            else {
                return false
            }

            return UUID(uuidString: arguments[storeIndex + 1]) != nil
        }
    #endif

    @ViewBuilder
    private func productSections(_ detail: ProductDetailContent) -> some View {
        Section("商品情報") {
            detailRow("商品名", value: detail.name)
                .accessibilityIdentifier("history-detail-product-name")
            detailRow("種類", value: detail.type)
                .accessibilityIdentifier("history-detail-product-type")
            detailRow("価格", value: detail.price)
        }

        Section("画像") {
            if let image = detail.image {
                Image(uiImage: image)
                    .resizable()
                    .scaledToFit()
                    .frame(maxWidth: .infinity, maxHeight: 240)
                    .accessibilityLabel("商品画像")
            } else {
                Label("画像なし", systemImage: "photo")
                    .foregroundStyle(.secondary)
            }
        }

        Section("栄養素") {
            detailRow("基準", value: detail.nutrientBasis)
            detailRow("カロリー", value: detail.calories)
            detailRow("タンパク質", value: detail.protein)
            detailRow("脂質", value: detail.fat)
            detailRow("糖質", value: detail.sugar)
            detailRow("炭水化物", value: detail.carbohydrates)
        }
    }

    private func detailRow(_ label: String, value: String) -> some View {
        LabeledContent(label) {
            Text(value)
                .fixedSize(horizontal: false, vertical: true)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(label)、\(value)")
    }

    private func dateText(_ date: Date?) -> String {
        let style = Date.FormatStyle(
            date: .abbreviated, time: .omitted, locale: locale, calendar: calendar, timeZone: calendar.timeZone
        )
        return date?.formatted(style) ?? "未設定"
    }
}
