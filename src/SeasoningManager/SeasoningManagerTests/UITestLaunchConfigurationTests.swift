#if DEBUG
    import Foundation
    import SwiftData
    import Testing

    @testable import SeasoningManager

    @MainActor
    struct UITestLaunchConfigurationTests {
        @Test(arguments: [[], ["--ui-test-store-id"], ["--ui-test-store-id", "invalid"]])
        func testOptionsRequireAnIsolatedStore(_ storeArguments: [String]) {
            let flags = ["--ui-test-fail-first-opening-save", "--ui-test-fail-first-history-deletion-save"]
            #expect(UITestLaunchConfiguration(arguments: flags + storeArguments) == nil)
        }

        @Test(arguments: [true, false], [true, false])
        func eachEnabledOperationFailsOnlyOnItsFirstSave(opening: Bool, deletion: Bool) throws {
            var options = ["--ui-test-store-id", UUID().uuidString]
            if opening {
                options.append("--ui-test-fail-first-opening-save")
            }
            if deletion {
                options.append("--ui-test-fail-first-history-deletion-save")
            }
            let launch = try #require(UITestLaunchConfiguration(arguments: options))
            let schema = Schema([Item.self, Product.self])
            let config = ModelConfiguration(schema: schema, isStoredInMemoryOnly: true, cloudKitDatabase: .none)
            let container = try ModelContainer(for: schema, configurations: [config])
            let context = container.mainContext
            let product = try ProductActions(context: context).create(from: ProductDraft(name: "しょうゆ", type: "調味料"))
                .get()
            let item = try ItemActions(context: context).create(for: product).get()
            let now = Date()
            let invalidOpening = launch.itemActions.opening(context)
                .open(item, openingDate: now.addingTimeInterval(7 * 86_400), now: now)
            guard case .failure(.validation(.futureOpeningDate)) = invalidOpening else {
                Issue.record("未来日の開封が保存前に拒否されなかった")
                return
            }
            if opening {
                let first = launch.itemActions.opening(context).open(item, openingDate: now, now: now)
                guard case .failure(.persistence) = first else {
                    Issue.record("開封の初回保存が失敗しなかった")
                    return
                }
                #expect(item.status == .unopened)
            }

            try launch.itemActions.opening(context).open(item, openingDate: now, now: now).get()
            try ItemActions(context: context).consume(item, consumedDate: now, now: now).get()
            let unconfirmed = launch.itemActions.historyDeletion(context).delete(item, confirmed: false)
            guard case .failure(.deletionNotConfirmed) = unconfirmed else {
                Issue.record("未確認の削除が保存前に拒否されなかった")
                return
            }
            if deletion {
                let first = launch.itemActions.historyDeletion(context).delete(item, confirmed: true)
                guard case .failure(.persistence) = first else {
                    Issue.record("履歴削除の初回保存が失敗しなかった")
                    return
                }
                #expect(item.status == .consumed)
            }

            try launch.itemActions.historyDeletion(context).delete(item, confirmed: true).get()
            #expect(try ModelContext(container).fetchCount(FetchDescriptor<Item>()) == 0)
        }
    }
#endif
