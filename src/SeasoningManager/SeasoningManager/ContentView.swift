//
//  ContentView.swift
//  SeasoningManager
//
//  Created by DIO on 2026/09/28.
//

import Foundation
import SwiftUI

struct ContentView: View {
    private nonisolated enum Tab: Hashable {
        case products
        case inventory
        case history
    }

    @State private var selection = Tab.products
    @State private var inventoryStackID = UUID()

    var body: some View {
        TabView(selection: $selection) {
            NavigationStack {
                ProductListView()
            }
            .tabItem {
                Label("商品", systemImage: "cabinet")
            }
            .tag(Tab.products)

            NavigationStack {
                InventoryListView()
            }
            .id(inventoryStackID)
            .tabItem {
                Label("在庫", systemImage: "shippingbox")
            }
            .tag(Tab.inventory)

            NavigationStack {
                HistoryListView(onOpenInventory: openInventoryList)
            }
            .tabItem {
                Label("履歴", systemImage: "clock")
            }
            .tag(Tab.history)
        }
    }

    private func openInventoryList() {
        inventoryStackID = UUID()
        selection = .inventory
    }
}
