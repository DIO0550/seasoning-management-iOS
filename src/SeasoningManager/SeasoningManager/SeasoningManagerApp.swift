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
    var sharedModelContainer: ModelContainer = {
        let schema = Schema([
            Item.self,
            Product.self,
        ])
        do {
            return try SeasoningManagerApp.makeContainer(for: schema)
        } catch {
            fatalError("Could not create ModelContainer: \(error)")
        }
    }()

    private static func makeContainer(for schema: Schema) throws -> ModelContainer {
        #if DEBUG
            let arguments = ProcessInfo.processInfo.arguments
            if let optionIndex = arguments.firstIndex(of: "--ui-test-store-id"),
                arguments.indices.contains(optionIndex + 1),
                let storeID = UUID(uuidString: arguments[optionIndex + 1])
            {
                // テストごとに分離し、同じテスト内の再起動では同じストアを読む。
                let url = FileManager.default.temporaryDirectory
                    .appendingPathComponent("SeasoningManagerUITests-\(storeID.uuidString).store")
                let configuration = ModelConfiguration(schema: schema, url: url, cloudKitDatabase: .none)
                let container = try ModelContainer(for: schema, configurations: [configuration])
                if arguments.contains("--ui-test-duplicate-product-ids") {
                    try seedProductsWithDuplicateIDs(in: container.mainContext)
                }

                return container
            }
        #endif

        let configuration = ModelConfiguration(
            schema: schema,
            isStoredInMemoryOnly: false,
            cloudKitDatabase: .none
        )
        return try ModelContainer(for: schema, configurations: [configuration])
    }

    #if DEBUG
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
            ContentView()
        }
        .modelContainer(sharedModelContainer)
    }
}
