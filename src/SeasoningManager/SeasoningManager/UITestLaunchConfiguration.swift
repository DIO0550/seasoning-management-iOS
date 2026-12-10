#if DEBUG
    import Foundation
    import SwiftData

    @MainActor
    struct UITestLaunchConfiguration {
        let storeID: UUID
        let seedsDuplicateProductIDs: Bool
        let showsStoredConsumptionDate: Bool
        let itemActions: ItemActionFactory

        init?(arguments: [String]) {
            guard let index = arguments.firstIndex(of: "--ui-test-store-id"),
                arguments.indices.contains(index + 1),
                let id = UUID(uuidString: arguments[index + 1])
            else {
                return nil
            }

            storeID = id
            seedsDuplicateProductIDs = arguments.contains("--ui-test-duplicate-product-ids")
            showsStoredConsumptionDate = arguments.contains("--ui-test-show-stored-consumption-date")
            var actions = ItemActionFactory()
            if arguments.contains("--ui-test-fail-first-opening-save") {
                actions.opening = Self.failingFirstSave()
            }
            if arguments.contains("--ui-test-fail-first-history-deletion-save") {
                actions.historyDeletion = Self.failingFirstSave()
            }
            itemActions = actions
        }

        private enum InjectedError: Error {
            case saveFailed
        }

        private static func failingFirstSave() -> ItemActionFactory.MakeActions {
            // 画面を作り直しても、起動から最初の実際の保存だけを失敗させる。
            var shouldFail = true
            return { context in
                ItemActions(context: context) { context in
                    if shouldFail {
                        shouldFail = false
                        return .failure(InjectedError.saveFailed)
                    }
                    return Result { try context.save() }
                }
            }
        }
    }
#endif
