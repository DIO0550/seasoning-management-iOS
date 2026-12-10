import Foundation
import SwiftData
import Testing
import UIKit

@testable import SeasoningManager

@MainActor
struct ProductDetailTests {
    @Test func savedProductIsSelectedByIDAmongSameNameProducts() throws {
        let container = try makeContainer()
        let context = ModelContext(container)
        let first = try Product(name: "しょうゆ", type: "調味料")
        let second = try Product(name: "しょうゆ", type: "調味料")
        first.setValue(forKey: \.priceYen, to: 100)
        second.setValue(forKey: \.priceYen, to: 200)
        context.insert(first)
        context.insert(second)
        try context.save()

        let reader = ModelContext(container)
        let selection = ProductRecordSelection(second)
        let matches = try reader.fetch(selection.productDescriptor)
        #expect(matches.count == 1)
        let product = try #require(selection.resolve(in: matches, context: reader))
        let detail = try #require(ProductDetailContent(product: product))

        #expect(product.persistentModelID == second.persistentModelID)
        #expect(detail.name == "しょうゆ")
        #expect(detail.type == "調味料")
        #expect(detail.price == "200円")
        #expect(!reader.hasChanges)
    }

    @Test func sameUUIDShowsAndEditsOnlyTheSelectedProductInEitherCandidateOrder() throws {
        let container = try makeContainer()
        let context = ModelContext(container)
        let id = UUID()
        let other = try Product(id: id, name: "別の商品", type: "調味料")
        let selected = try Product(id: id, name: "選んだ商品", type: "調味料")
        context.insert(other)
        context.insert(selected)
        try context.save()
        let selection = ProductRecordSelection(selected)
        let otherSelection = ProductRecordSelection(other)

        let candidates = try context.fetch(selection.productDescriptor)
        #expect(candidates.count == 2)
        #expect(selection.resolve(in: [other, selected], context: context) === selected)
        #expect(selection.resolve(in: [selected, other], context: context) === selected)
        let product = try #require(selection.resolve(in: candidates, context: context))
        #expect(ProductDetailContent(product: product)?.name == "選んだ商品")

        var editor = ProductFormState(product: product)
        editor.draft.name = "編集した商品"
        _ = try editor.save(using: ProductActions(context: context)) { _ in }.get()

        let reader = ModelContext(container)
        let saved = try reader.fetch(selection.productDescriptor)
        #expect(saved.count == 2)
        #expect(selection.resolve(in: saved, context: reader)?.name == "編集した商品")
        #expect(otherSelection.resolve(in: saved, context: reader)?.name == "別の商品")
    }

    @Test func editAndDeleteDoNotRetargetAfterSelectedProductDisappears() throws {
        let container = try makeContainer()
        let context = ModelContext(container)
        let id = UUID()
        let selected = try Product(id: id, name: "選んだ商品", type: "調味料")
        let other = try Product(id: id, name: "別の商品", type: "調味料")
        context.insert(selected)
        context.insert(other)
        try context.save()
        let selection = ProductRecordSelection(selected)
        let otherID = other.persistentModelID

        let candidatesBeforeConfirmation = try context.fetch(selection.productDescriptor)
        let initialTarget = try #require(selection.resolve(in: candidatesBeforeConfirmation, context: context))
        var editor = ProductFormState(product: initialTarget)
        editor.draft.name = "保存してはいけない編集"

        let writer = ModelContext(container)
        let candidates = try writer.fetch(selection.productDescriptor)
        let removed = try #require(selection.resolve(in: candidates, context: writer))
        writer.delete(removed)
        try writer.save()

        let actions = ProductActions(context: context)
        guard case .failure(.productNotInContext) = actions.delete(selection, confirmed: true) else {
            Issue.record("削除確定時に選択した保存レコードの消失を検知できなかった")
            return
        }

        guard case .failure(.productNotInContext) = editor.save(using: actions, onSave: { _ in }) else {
            Issue.record("編集保存時に選択した保存レコードの消失を検知できなかった")
            return
        }

        #expect(editor.draft.name == "保存してはいけない編集")
        let reader = ModelContext(container)
        let saved = try reader.fetch(selection.productDescriptor)
        #expect(saved.map(\.persistentModelID) == [otherID])
        #expect(saved.map(\.name) == ["別の商品"])
        #expect(selection.resolve(in: saved, context: reader) == nil)
    }

    @Test func uninsertedProductHasNoDetail() throws {
        let container = try makeContainer()
        let context = ModelContext(container)
        let product = try Product(name: "保存前", type: "しょうゆ")

        #expect(ProductDetailContent(product: product) == nil)
        let selection = ProductRecordSelection(product)
        #expect(selection.resolve(in: [product], context: context) == nil)
        #expect(try context.fetch(selection.productDescriptor).isEmpty)
    }

    @Test func insertedProductOnlyBecomesAvailableAfterSave() throws {
        let container = try makeContainer()
        let context = ModelContext(container)
        context.autosaveEnabled = false
        let product = try Product(name: "保存前", type: "しょうゆ")
        context.insert(product)

        #expect(ProductDetailContent(product: product) == nil)
        let pendingSelection = ProductRecordSelection(product)
        #expect(pendingSelection.resolve(in: [product], context: context) == nil)
        #expect(try context.fetch(pendingSelection.productDescriptor).isEmpty)

        try context.save()

        let savedSelection = ProductRecordSelection(product)
        let matches = try context.fetch(savedSelection.productDescriptor)
        let saved = try #require(savedSelection.resolve(in: matches, context: context))
        let detail = try #require(ProductDetailContent(product: saved))
        #expect(detail.name == "保存前")
    }

    @Test func deletedProductHasNoDetailBeforeAndAfterSavingDeletion() throws {
        let container = try makeContainer()
        let context = ModelContext(container)
        context.autosaveEnabled = false
        let product = try Product(name: "削除する商品", type: "みそ")
        context.insert(product)
        try context.save()
        let selection = ProductRecordSelection(product)
        let candidates = try context.fetch(selection.productDescriptor)
        let candidate = try #require(selection.resolve(in: candidates, context: context))
        #expect(ProductDetailContent(product: candidate) != nil)

        context.delete(product)

        // Queryの再取得前に候補が残っていても、削除予定のモデルの属性を読まない。
        #expect(ProductDetailContent(product: candidate) == nil)
        #expect(selection.resolve(in: candidates, context: context) == nil)
        try context.save()

        #expect(ProductDetailContent(product: candidate) == nil)
        #expect(try ModelContext(container).fetch(selection.productDescriptor).isEmpty)
    }

    @Test func unsetOptionalValuesRemainUnset() throws {
        let container = try makeContainer()
        let context = ModelContext(container)
        let product = try Product(name: " \t\n　", type: "　\n")
        context.insert(product)
        try context.save()

        let detail = try #require(ProductDetailContent(product: product))
        #expect(detail.name == "名前未設定")
        #expect(detail.type == "種類未設定")
        #expect(detail.imageData == nil)
        #expect(detail.price == "未設定")
        #expect(detail.nutrientBasis == "未設定")
        #expect(detail.calories == "未設定")
        #expect(detail.protein == "未設定")
        #expect(detail.fat == "未設定")
        #expect(detail.sugar == "未設定")
        #expect(detail.carbohydrates == "未設定")
    }

    @Test func registeredValuesKeepTheirOwnFieldsAndUnits() throws {
        let container = try makeContainer()
        let context = ModelContext(container)
        let product = try Product(name: "  だし \n", type: " 和風 だし　")
        product.setValue(forKey: \.priceYen, to: 0)
        product.setValue(forKey: \.calories, to: 1234)
        product.setValue(forKey: \.protein, to: 1)
        product.setValue(forKey: \.fat, to: 0)
        product.setValue(forKey: \.sugar, to: 456)
        product.setValue(forKey: \.carbohydrates, to: Int64.max)
        product.setValue(forKey: \.nutrientBasisAmount, to: 1500)
        product.setValue(forKey: \.nutrientBasisUnit, to: " mL　")
        product.image = UIGraphicsImageRenderer(size: CGSize(width: 1, height: 1)).image { context in
            UIColor.systemTeal.setFill()
            context.fill(CGRect(x: 0, y: 0, width: 1, height: 1))
        }.pngData()
        context.insert(product)
        try context.save()

        let detail = try #require(ProductDetailContent(product: product))
        #expect(detail.name == "だし")
        #expect(detail.type == "和風 だし")
        #expect(detail.imageData == product.image)
        #expect(detail.price == "0円")
        #expect(detail.nutrientBasis == "15mLあたり")
        #expect(detail.calories == "12.34 kcal")
        #expect(detail.protein == "0.01 g")
        #expect(detail.fat == "0 g")
        #expect(detail.sugar == "4.56 g")
        #expect(detail.carbohydrates == "92233720368547758.07 g")
    }

    @Test(arguments: [
        (Int64(0), "0 kcal"),
        (1, "0.01 kcal"),
        (10, "0.1 kcal"),
        (100, "1 kcal"),
        (1234, "12.34 kcal"),
        (Int64.max, "92233720368547758.07 kcal"),
    ])
    func hundredthsAreDisplayedWithoutRounding(_ value: Int64, _ expected: String) throws {
        let container = try makeContainer()
        let context = ModelContext(container)
        let product = try Product(name: "しょうゆ", type: "調味料")
        product.setValue(forKey: \.calories, to: value)
        product.setValue(forKey: \.nutrientBasisAmount, to: 10000)
        product.setValue(forKey: \.nutrientBasisUnit, to: "g")
        context.insert(product)
        try context.save()

        let detail = try #require(ProductDetailContent(product: product))
        #expect(detail.calories == expected)
        #expect(detail.nutrientBasis == "100gあたり")
    }

    @Test(arguments: [nil, 0, -1] as [Int64?])
    func missingOrInvalidBasisAmountIsNotReplacedWithDefault(_ amount: Int64?) throws {
        let container = try makeContainer()
        let context = ModelContext(container)
        let product = try Product(name: "しょうゆ", type: "調味料")
        product.setValue(forKey: \.calories, to: 0)
        product.setValue(forKey: \.nutrientBasisAmount, to: amount)
        product.setValue(forKey: \.nutrientBasisUnit, to: "g")
        context.insert(product)
        try context.save()

        let detail = try #require(ProductDetailContent(product: product))
        #expect(detail.nutrientBasis == "未設定")
        #expect(detail.calories == "0 kcal")
    }

    @Test(arguments: [nil, "", " \n　"] as [String?])
    func missingBasisUnitIsNotInferred(_ unit: String?) throws {
        let container = try makeContainer()
        let context = ModelContext(container)
        let product = try Product(name: "しょうゆ", type: "調味料")
        product.setValue(forKey: \.nutrientBasisAmount, to: 10000)
        product.setValue(forKey: \.nutrientBasisUnit, to: unit)
        context.insert(product)
        try context.save()

        let detail = try #require(ProductDetailContent(product: product))
        #expect(detail.nutrientBasis == "未設定")
    }

    @Test func corruptImageDoesNotHideOtherDetailValues() throws {
        let container = try makeContainer()
        let context = ModelContext(container)
        let product = try Product(name: "画像が壊れた商品", type: "みそ")
        product.image = Data([0, 1, 2, 3])
        product.setValue(forKey: \.priceYen, to: 398)
        context.insert(product)
        try context.save()

        let detail = try #require(ProductDetailContent(product: product))
        #expect(detail.imageData == Data([0, 1, 2, 3]))
        #expect(detail.name == "画像が壊れた商品")
        #expect(detail.price == "398円")
    }

    @Test func productWithoutItemsCanBeDeleted() throws {
        let container = try makeContainer()
        let context = ModelContext(container)
        let product = try Product(name: "しょうゆ", type: "調味料")
        context.insert(product)
        try context.save()

        let reader = ModelContext(container)
        let selection = ProductRecordSelection(product)
        let candidates = try reader.fetch(selection.itemDescriptor)
        let items = selection.associatedItems(in: candidates, context: reader)
        let counts = ProductDeletionCounts(items: items)

        #expect(counts.unopened == 0)
        #expect(counts.inUse == 0)
        #expect(counts.history == 0)
        #expect(counts.unknown == 0)
        #expect(counts.canDelete)
    }

    @Test func deletionLeavesOtherProductWithSameUUIDAndItsItem() throws {
        let container = try makeContainer()
        let context = ModelContext(container)
        let id = UUID()
        let product = try Product(id: id, name: "選んだ商品", type: "調味料")
        let other = try Product(id: id, name: "別の商品", type: "調味料")
        context.insert(product)
        context.insert(other)
        let item = Item(product: other)
        context.insert(item)
        try context.save()
        let selection = ProductRecordSelection(product)
        let otherID = other.persistentModelID
        let itemID = item.persistentModelID
        let selectedItems = try context.fetch(selection.itemDescriptor)
        #expect(selectedItems.isEmpty)
        #expect(ProductDeletionCounts(items: selectedItems).canDelete)

        try ProductActions(context: context).delete(selection, confirmed: true).get()

        let reader = ModelContext(container)
        let saved = try reader.fetch(selection.productDescriptor)
        #expect(saved.map(\.persistentModelID) == [otherID])
        let items = try reader.fetch(FetchDescriptor<Item>())
        #expect(items.map(\.persistentModelID) == [itemID])
        #expect(items.map { $0.product?.persistentModelID } == [otherID])
    }

    @Test func deletionRechecksItemsAddedToSelectedProductWhileConfirming() throws {
        let container = try makeContainer()
        let context = ModelContext(container)
        let id = UUID()
        let product = try Product(id: id, name: "選んだ商品", type: "調味料")
        let other = try Product(id: id, name: "別の商品", type: "調味料")
        let otherItem = Item(product: other)
        context.insert(product)
        context.insert(other)
        context.insert(otherItem)
        try context.save()
        let selection = ProductRecordSelection(product)
        let productID = product.persistentModelID
        let otherID = other.persistentModelID
        let otherItemID = otherItem.persistentModelID
        let itemsBeforeConfirmation = try context.fetch(selection.itemDescriptor)
        #expect(itemsBeforeConfirmation.isEmpty)

        let writer = ModelContext(container)
        let candidates = try writer.fetch(selection.productDescriptor)
        let selected = try #require(selection.resolve(in: candidates, context: writer))
        let addedItem = Item(product: selected)
        writer.insert(addedItem)
        try writer.save()
        let addedItemID = addedItem.persistentModelID

        guard
            case .failure(.productHasItems(count: 1)) = ProductActions(context: context)
                .delete(selection, confirmed: true)
        else {
            Issue.record("確定時に選んだ商品に追加された個体だけを数えて削除を拒否しなかった")
            return
        }

        let reader = ModelContext(container)
        let products = try reader.fetch(selection.productDescriptor)
        #expect(Set(products.map(\.persistentModelID)) == [productID, otherID])
        let items = try reader.fetch(FetchDescriptor<Item>())
        #expect(items.count == 2)
        let savedSelectedItem = try #require(items.first { $0.persistentModelID == addedItemID })
        let savedOtherItem = try #require(items.first { $0.persistentModelID == otherItemID })
        #expect(savedSelectedItem.product?.persistentModelID == productID)
        #expect(savedOtherItem.product?.persistentModelID == otherID)
    }

    @Test func deletionCountsIncludeEveryStateAndExcludeOtherProducts() throws {
        let container = try makeContainer()
        let context = ModelContext(container)
        let product = try Product(name: "しょうゆ", type: "調味料")
        let other = try Product(name: "しょうゆ", type: "調味料")
        context.insert(product)
        context.insert(other)
        let states = ["unopened", "unopened", "inUse", "consumed", "consumed", "consumed", "future"]
        for state in states {
            let item = Item(product: product)
            item.setValue(forKey: \.statusRawValue, to: state)
            context.insert(item)
        }
        context.insert(Item(product: other))
        try context.save()

        let reader = ModelContext(container)
        let selection = ProductRecordSelection(product)
        let candidates = try reader.fetch(selection.itemDescriptor)
        let items = selection.associatedItems(in: candidates, context: reader)
        let counts = ProductDeletionCounts(items: items)

        #expect(items.count == states.count)
        #expect(items.allSatisfy { $0.product?.id == product.id })
        #expect(counts.unopened == 2)
        #expect(counts.inUse == 1)
        #expect(counts.history == 3)
        #expect(counts.unknown == 1)
        #expect(!counts.canDelete)
        #expect(!reader.hasChanges)
    }

    @Test(arguments: [("consumed", 1, 0), ("future", 0, 1)])
    func historyOrUnknownStateAlonePreventsDeletion(_ state: String, _ history: Int, _ unknown: Int) throws {
        let container = try makeContainer()
        let context = ModelContext(container)
        let product = try Product(name: "しょうゆ", type: "調味料")
        context.insert(product)
        let item = Item(product: product)
        item.setValue(forKey: \.statusRawValue, to: state)
        context.insert(item)
        try context.save()

        let reader = ModelContext(container)
        let selection = ProductRecordSelection(product)
        let candidates = try reader.fetch(selection.itemDescriptor)
        let items = selection.associatedItems(in: candidates, context: reader)
        let counts = ProductDeletionCounts(items: items)

        #expect(counts.unopened == 0)
        #expect(counts.inUse == 0)
        #expect(counts.history == history)
        #expect(counts.unknown == unknown)
        #expect(!counts.canDelete)
        #expect(items.first?.statusRawValue == state)
    }

    private func makeContainer() throws -> ModelContainer {
        let schema = Schema([Product.self, Item.self])
        let configuration = ModelConfiguration(
            schema: schema,
            isStoredInMemoryOnly: true,
            cloudKitDatabase: .none
        )
        return try ModelContainer(for: schema, configurations: [configuration])
    }
}
