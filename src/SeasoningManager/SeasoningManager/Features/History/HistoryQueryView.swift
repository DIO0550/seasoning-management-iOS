import Foundation
import SwiftData
import SwiftUI

struct HistoryQueryView: View {
    @Query private var items: [Item]
    @Binding private var retainedItems: [Item]

    let onOpenInventory: () -> Void
    let onRetry: ([Item]) -> Void

    init(retainedItems: Binding<[Item]>, onOpenInventory: @escaping () -> Void, onRetry: @escaping ([Item]) -> Void) {
        let consumedStatus = ItemStatus.consumed.rawValue
        _items = Query(
            FetchDescriptor<Item>(
                predicate: #Predicate { $0.statusRawValue == consumedStatus },
                sortBy: [
                    SortDescriptor(\Item.consumedDate, order: .reverse),
                    SortDescriptor(\Item.updatedAt, order: .reverse),
                ]
            )
        )
        _retainedItems = retainedItems
        self.onOpenInventory = onOpenInventory
        self.onRetry = onRetry
    }

    var body: some View {
        let fetchFailed = _items.fetchError != nil
        let results = fetchFailed && items.isEmpty ? retainedItems : items
        let visibleItems = results.filter { !$0.isDeleted && $0.modelContext != nil && $0.status == .consumed }

        Group {
            if visibleItems.isEmpty && !fetchFailed {
                emptyState
            } else {
                List {
                    if fetchFailed {
                        Section {
                            Label("履歴を読み込めませんでした", systemImage: "exclamationmark.triangle")
                            Button("再試行") {
                                onRetry(visibleItems)
                            }
                        }
                    }

                    ForEach(visibleItems, id: \.persistentModelID) { item in
                        NavigationLink(value: HistoryDetailRoute(itemID: item.id, modelID: item.persistentModelID)) {
                            HistoryItemRow(
                                productName: InventoryProductLabels(product: item.product).name,
                                consumedDate: item.consumedDate,
                                expirationDate: item.expirationDate
                            )
                        }
                        .accessibilityIdentifier("history-item-link")
                    }
                }
            }
        }
        .navigationDestination(for: HistoryDetailRoute.self) { route in
            HistoryDetailView(itemID: route.itemID, modelID: route.modelID)
        }
        .onChange(of: fetchFailed, initial: true) { _, failed in
            if !failed {
                retainedItems = []
            }
        }
    }

    private var emptyState: some View {
        ContentUnavailableView {
            Label("使い切り履歴はまだありません", systemImage: "clock")
        } description: {
            Text("使い切った個体をここで確認できます。")
        } actions: {
            Button("在庫一覧へ", action: onOpenInventory)
                .buttonStyle(.borderedProminent)
                .accessibilityIdentifier("history-empty-open-inventory")
        }
    }
}

private nonisolated struct HistoryDetailRoute: Hashable {
    let itemID: UUID
    let modelID: PersistentIdentifier
}
