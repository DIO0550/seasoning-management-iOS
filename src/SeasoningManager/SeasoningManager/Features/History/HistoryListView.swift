import Foundation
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
