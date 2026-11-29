import Foundation
import SwiftData
import SwiftUI

struct HistoryListView: View {
    let onOpenInventory: () -> Void

    @State private var queryID = UUID()
    @State private var retainedItems: [Item] = []

    var body: some View {
        HistoryQueryView(retainedItems: $retainedItems, onOpenInventory: onOpenInventory) { visibleItems in
            // クエリを作り直している間も、直前の結果を表示できるようにする。
            retainedItems = visibleItems
            queryID = UUID()
        }
        .id(queryID)
        .navigationTitle("使い切り履歴")
    }
}

private struct HistoryQueryView: View {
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
                        HistoryItemRow(item: item)
                    }
                }
            }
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

private struct HistoryItemRow: View {
    let item: Item

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(InventoryProductLabels(product: item.product).name)
                .font(.headline)

            Group {
                if let date = item.consumedDate {
                    Text("使い切り日: \(date, format: .dateTime.year().month().day())")
                } else {
                    Text("使い切り日: 未設定")
                }

                if let date = item.expirationDate {
                    Text("元の賞味期限: \(date, format: .dateTime.year().month().day())")
                } else {
                    Text("元の賞味期限: 未設定")
                }
            }
            .font(.subheadline)
            .foregroundStyle(.secondary)
        }
        .fixedSize(horizontal: false, vertical: true)
        .accessibilityElement(children: .combine)
    }
}
