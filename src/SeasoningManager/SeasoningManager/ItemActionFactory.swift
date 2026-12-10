import SwiftData
import SwiftUI

nonisolated struct ItemActionFactory: Sendable {
    typealias MakeActions = @MainActor @Sendable (ModelContext) -> ItemActions

    var opening: MakeActions = { ItemActions(context: $0) }
    var historyDeletion: MakeActions = { ItemActions(context: $0) }
}

extension EnvironmentValues {
    @Entry var itemActionFactory = ItemActionFactory()
    #if DEBUG
        @Entry var showsStoredConsumptionDate = false
    #endif
}
