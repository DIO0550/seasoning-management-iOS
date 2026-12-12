//
//  SeasoningManagerApp.swift
//  SeasoningManager
//
//  Created by DIO on 2026/09/28.
//

import Foundation
import SwiftData
import SwiftUI

@main
struct SeasoningManagerApp: App {
    private let sharedModelContainer: ModelContainer
    #if DEBUG
        private let testLaunch = UITestLaunchConfiguration(arguments: ProcessInfo.processInfo.arguments)
    #endif

    init() {
        let schema = Schema([Item.self, Product.self])
        do {
            #if DEBUG
                if let testLaunch {
                    sharedModelContainer = try Self.makeTestContainer(for: schema, launch: testLaunch)
                    return
                }
            #endif

            let configuration = ModelConfiguration(schema: schema, isStoredInMemoryOnly: false, cloudKitDatabase: .none)
            sharedModelContainer = try ModelContainer(for: schema, configurations: [configuration])
        } catch {
            fatalError("Could not create ModelContainer: \(error)")
        }
    }

    #if DEBUG
        private static func makeTestContainer(for schema: Schema, launch: UITestLaunchConfiguration) throws
            -> ModelContainer
        {
            // テストごとに分離し、同じテスト内の再起動では同じストアを読む。
            let url = FileManager.default.temporaryDirectory
                .appendingPathComponent("SeasoningManagerUITests-\(launch.storeID.uuidString).store")
            let configuration = ModelConfiguration(schema: schema, url: url, cloudKitDatabase: .none)
            let container = try ModelContainer(for: schema, configurations: [configuration])
            if launch.seedsDuplicateProductIDs {
                try seedProductsWithDuplicateIDs(in: container.mainContext)
            }
            return container
        }

        private static func seedProductsWithDuplicateIDs(in context: ModelContext) throws {
            // 同じ隔離ストアを再度開いても、保存済みの商品を増やしたり上書きしたりしない。
            guard try context.fetchCount(FetchDescriptor<Product>()) == 0 else {
                return
            }

            let id = UUID()
            let type = "Fixture"
            for name in ["A-Sauce", "B-Sauce"] {
                let values = try ProductDraft(name: name, type: type).validated().get()
                context.insert(Product(id: id, values: values))
            }
            try context.save()
        }
    #endif

    var body: some Scene {
        WindowGroup {
            #if DEBUG
                ContentView()
                    .environment(\.itemActionFactory, testLaunch?.itemActions ?? ItemActionFactory())
                    .environment(\.showsStoredConsumptionDate, testLaunch?.showsStoredConsumptionDate ?? false)
            #else
                ContentView()
            #endif
        }
        .modelContainer(sharedModelContainer)
    }
}
