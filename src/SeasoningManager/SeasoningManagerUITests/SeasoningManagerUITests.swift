//
//  SeasoningManagerUITests.swift
//  SeasoningManagerUITests
//
//  Created by DIO on 2026/09/28.
//

import XCTest

final class SeasoningManagerInventoryUITests: XCTestCase {
    override func setUpWithError() throws {
        // Put setup code here. This method is called before the invocation of each test method in the class.

        // In UI tests it is usually best to stop immediately when a failure occurs.
        continueAfterFailure = false

        // In UI tests it’s important to set the initial state - such as interface orientation - required for your tests before they run. The setUp method is a good place to do this.
    }

    override func tearDownWithError() throws {
        // Put teardown code here. This method is called after the invocation of each test method in the class.
    }

    @MainActor
    func testEmptyInventoryCancelsProductRegistrationWithoutAddingStock() throws {
        let app = makeApplication()
        app.launch()
        XCTAssertTrue(app.navigationBars["商品一覧"].appears(within: 5))
        app.tabBars.buttons["在庫"].tap()
        XCTAssertTrue(app.staticTexts["在庫はまだありません"].appears(within: 5))
        app.buttons["inventory-empty-add"].tap()

        XCTAssertTrue(app.navigationBars["個体を追加"].appears(within: 5))
        XCTAssertTrue(app.staticTexts["商品はまだありません"].exists)
        XCTAssertFalse(app.buttons["item-form-save"].isEnabled)
        app.buttons["item-form-register-product"].tap()
        XCTAssertTrue(app.navigationBars["商品登録"].appears(within: 5))
        try enterProduct(name: "キャンセルする商品", type: "調味料", in: app)
        app.buttons["product-form-cancel"].tap()

        XCTAssertTrue(app.navigationBars["個体を追加"].appears(within: 5))
        XCTAssertTrue(app.staticTexts["商品はまだありません"].exists)
        app.buttons["item-form-cancel"].tap()
        XCTAssertTrue(app.staticTexts["在庫はまだありません"].appears(within: 5))
        app.navigationBars["在庫一覧"].buttons["inventory-list-add"].tap()
        XCTAssertTrue(app.navigationBars["個体を追加"].appears(within: 5))
        app.navigationBars["個体を追加"].buttons["在庫一覧"].tap()

        app.tabBars.buttons["商品"].tap()
        XCTAssertTrue(app.staticTexts["商品はまだありません"].appears(within: 5))
    }

    @MainActor
    func testNewProductIsSelectedButItemWaitsForSaveAndPersistsWithoutExpiration() throws {
        let app = makeApplication()
        app.launch()
        XCTAssertTrue(app.navigationBars["商品一覧"].appears(within: 5))
        app.tabBars.buttons["在庫"].tap()
        XCTAssertTrue(app.buttons["inventory-empty-add"].appears(within: 5))
        app.buttons["inventory-empty-add"].tap()
        app.buttons["item-form-register-product"].tap()
        XCTAssertTrue(app.navigationBars["商品登録"].appears(within: 5))
        try enterProduct(name: "丸大豆しょうゆ", type: "しょうゆ", in: app)
        app.buttons["product-form-save"].tap()

        XCTAssertTrue(app.navigationBars["個体を追加"].appears(within: 5))
        assertSelectedItemProduct(name: "丸大豆しょうゆ", type: "しょうゆ", in: app)
        XCTAssertTrue(app.buttons["item-form-save"].isEnabled)
        app.buttons["item-form-cancel"].tap()
        XCTAssertTrue(app.staticTexts["在庫はまだありません"].appears(within: 5))

        app.buttons["inventory-empty-add"].tap()
        XCTAssertTrue(app.navigationBars["個体を追加"].appears(within: 5))
        XCTAssertFalse(app.buttons["item-form-save"].isEnabled)
        try selectItemProduct(name: "丸大豆しょうゆ", type: "しょうゆ", in: app)
        assertItemExpiration(isEnabled: false, in: app)
        tapItemExpirationToggle(in: app)
        assertItemExpiration(isEnabled: true, in: app)
        tapItemExpirationToggle(in: app)
        assertItemExpiration(isEnabled: false, in: app)
        app.buttons["item-form-save"].tap()
        XCTAssertTrue(app.navigationBars["在庫一覧"].appears(within: 5))
        let row = app.descendants(matching: .any).matching(
            NSPredicate(format: "label CONTAINS %@ AND label CONTAINS %@", "丸大豆しょうゆ", "期限未設定")
        ).firstMatch
        XCTAssertTrue(row.appears(within: 5))

        app.terminate()
        app.launch()
        XCTAssertTrue(app.navigationBars["商品一覧"].appears(within: 5))
        app.tabBars.buttons["在庫"].tap()
        XCTAssertTrue(row.appears(within: 5))
        XCTAssertFalse(app.staticTexts["在庫はまだありません"].exists)
    }

    @MainActor
    func testRegisteringSameProductTwiceAddsOneUnopenedItemPerSave() throws {
        let app = makeApplication()
        let name = "丸大豆しょうゆ"
        let type = "しょうゆ"
        let productList = app.navigationBars["商品一覧"]
        let inventoryList = app.navigationBars["在庫一覧"]
        let productTab = app.tabBars.buttons["商品"]
        let inventoryTab = app.tabBars.buttons["在庫"]
        let saveItem = app.buttons["item-form-save"]

        app.launch()
        openRegistration(in: app)
        try enterProduct(name: name, type: type, in: app)
        app.buttons["product-form-save"].tap()
        XCTAssertTrue(productList.appears(within: 5))

        inventoryTab.tap()
        let emptyAdd = app.buttons["inventory-empty-add"]
        XCTAssertTrue(emptyAdd.appears(within: 5))
        emptyAdd.tap()
        try selectItemProduct(name: name, type: type, in: app)
        saveItem.tap()
        XCTAssertTrue(inventoryList.appears(within: 5))

        productTab.tap()
        XCTAssertTrue(productList.appears(within: 5))
        let firstSavedRow = productRow(name: name, type: type, unopened: 1, in: app)
        XCTAssertTrue(firstSavedRow.appears(within: 5), app.debugDescription)

        inventoryTab.tap()
        XCTAssertTrue(inventoryList.appears(within: 5))
        inventoryList.buttons["inventory-list-add"].tap()
        try selectItemProduct(name: name, type: type, in: app)
        tapItemExpirationToggle(in: app)
        assertItemExpiration(isEnabled: true, in: app)
        saveItem.tap()
        XCTAssertTrue(inventoryList.appears(within: 5))

        assertInventoryItemDetail(name: name, hasExpiration: false, in: app)
        assertInventoryItemDetail(name: name, hasExpiration: true, in: app)

        productTab.tap()
        XCTAssertTrue(productList.appears(within: 5))
        let secondSavedRow = productRow(name: name, type: type, unopened: 2, in: app)
        XCTAssertTrue(secondSavedRow.appears(within: 5), app.debugDescription)

        app.terminate()
        app.launch()
        XCTAssertTrue(productList.appears(within: 5))
        XCTAssertTrue(secondSavedRow.appears(within: 5), app.debugDescription)
    }

    @MainActor
    func testDeletingOneItemRequiresConfirmationAndKeepsSibling() throws {
        let app = makeApplication()
        let name = "Soy Sauce"
        let type = "Sauce"
        app.launch()
        XCTAssertTrue(app.navigationBars["商品一覧"].appears(within: 5))
        app.tabBars.buttons["在庫"].tap()
        app.buttons["inventory-empty-add"].tap()
        app.buttons["item-form-register-product"].tap()
        try enterProduct(name: name, type: type, in: app)
        app.buttons["product-form-save"].tap()
        app.buttons["item-form-save"].tap()

        let inventory = app.navigationBars["在庫一覧"]
        XCTAssertTrue(inventory.appears(within: 5))
        inventory.buttons["inventory-list-add"].tap()
        try selectItemProduct(name: name, type: type, in: app)
        tapItemExpirationToggle(in: app)
        app.buttons["item-form-save"].tap()
        XCTAssertTrue(inventory.appears(within: 5))

        let target = app.buttons.matching(
            NSPredicate(format: "label CONTAINS %@ AND label CONTAINS %@", name, "期限未設定")
        ).firstMatch
        XCTAssertTrue(target.appears(within: 5))
        target.tap()
        let delete = app.buttons["この1本を削除"]
        delete.tap()
        let confirmation = app.alerts["この1本を削除しますか？"]
        XCTAssertTrue(confirmation.appears(within: 5))
        XCTAssertTrue(confirmation.staticTexts["「\(name)」の未開封の1本（期限未設定）を削除します。この操作は取り消せません。"].exists)
        confirmation.buttons["キャンセル"].firstMatch.tap()
        XCTAssertTrue(confirmation.disappears(within: 5))
        XCTAssertTrue(app.navigationBars["個体詳細"].exists)

        delete.tap()
        confirmation.buttons["削除する"].firstMatch.tap()
        XCTAssertTrue(inventory.appears(within: 5))
        XCTAssertTrue(target.disappears(within: 5))
        assertInventoryItemDetail(name: name, hasExpiration: true, in: app)

        app.terminate()
        app.launch()
        XCTAssertTrue(productRow(name: name, type: type, unopened: 1, in: app).appears(within: 5))
    }

    @MainActor
    func testOpeningOneItemRequiresConfirmationAndSavesSelectedPastDate() throws {
        let app = makeApplication()
        app.launchArguments += [
            "-AppleLanguages", "(en)", "-AppleLocale", "en_US", "--ui-test-fail-first-opening-save",
        ]
        let name = "Olive Oil"
        let type = "Oil"
        app.launch()
        XCTAssertTrue(app.navigationBars["商品一覧"].appears(within: 5))
        app.tabBars.buttons["在庫"].tap()
        app.buttons["inventory-empty-add"].tap()
        app.buttons["item-form-register-product"].tap()
        try enterProduct(name: name, type: type, in: app)
        app.buttons["product-form-save"].tap()
        app.buttons["item-form-save"].tap()

        let inventory = app.navigationBars["在庫一覧"]
        XCTAssertTrue(inventory.appears(within: 5))
        inventory.buttons["inventory-list-add"].tap()
        try selectItemProduct(name: name, type: type, in: app)
        tapItemExpirationToggle(in: app)
        app.buttons["item-form-save"].tap()
        XCTAssertTrue(inventory.appears(within: 5))

        let row = app.buttons.matching(
            NSPredicate(format: "label CONTAINS %@ AND label CONTAINS %@", name, "期限未設定")
        ).firstMatch
        XCTAssertTrue(row.appears(within: 5))
        row.tap()

        let status = app.descendants(matching: .any).matching(identifier: "item-detail-status").firstMatch
        let openingDate = app.descendants(matching: .any).matching(identifier: "item-detail-opening-date").firstMatch
        let open = app.buttons["item-detail-open"]
        let confirm = app.buttons["item-open-confirm"]
        XCTAssertTrue(open.appears(within: 5))
        XCTAssertEqual(status.label, "状態、未開封")
        XCTAssertEqual(openingDate.label, "開封日、未設定")

        _ = try selectPastOpeningDate(openingWith: open, in: app)
        app.buttons["item-open-cancel"].tap()
        XCTAssertTrue(confirm.disappears(within: 5))
        XCTAssertTrue(open.exists)
        XCTAssertEqual(status.label, "状態、未開封")
        XCTAssertEqual(openingDate.label, "開封日、未設定")

        let selectedDate = try selectPastOpeningDate(openingWith: open, in: app)
        let preview = app.staticTexts["item-open-preview"]
        let previewBeforeFailure = preview.label
        confirm.tap()
        let error = app.staticTexts["item-open-error"]
        XCTAssertTrue(error.appears(within: 5))
        XCTAssertTrue(error.label.hasPrefix("開封を保存できませんでした。"))
        XCTAssertTrue(confirm.isEnabled)
        XCTAssertEqual(preview.label, previewBeforeFailure)

        confirm.tap()
        XCTAssertTrue(confirm.disappears(within: 5))
        let detail = app.navigationBars["個体詳細"]
        XCTAssertTrue(detail.appears(within: 5))
        XCTAssertTrue(status.satisfies(NSPredicate(format: "label == %@", "状態、使用中"), within: 5))
        XCTAssertEqual(openingDate.label, "開封日、\(selectedDate)")
        XCTAssertFalse(open.exists)

        detail.buttons["在庫一覧"].tap()
        XCTAssertTrue(inventory.appears(within: 5))
        let sibling = app.buttons.matching(
            NSPredicate(format: "label CONTAINS %@ AND label CONTAINS %@", name, "賞味期限:")
        ).firstMatch
        XCTAssertTrue(sibling.appears(within: 5))
        sibling.tap()
        XCTAssertTrue(detail.appears(within: 5))
        XCTAssertTrue(open.appears(within: 5))
        XCTAssertEqual(status.label, "状態、未開封")
        XCTAssertEqual(openingDate.label, "開封日、未設定")

        // 別の個体詳細を開いても、この起動中に消費した保存失敗は再設定されない。
        open.tap()
        XCTAssertTrue(confirm.appears(within: 5))
        confirm.tap()
        XCTAssertTrue(confirm.disappears(within: 5))
        XCTAssertTrue(status.satisfies(NSPredicate(format: "label == %@", "状態、使用中"), within: 5))
    }

    @MainActor
    func testConsumingOneItemRejectsDatesBeforeOpeningAndMovesOnlyTargetToHistory() throws {
        let app = makeApplication()
        app.launchArguments += [
            "-AppleLanguages", "(en)", "-AppleLocale", "en_US", "--ui-test-fail-first-history-deletion-save",
        ]
        let name = "Sesame Oil"
        let type = "Oil"
        let productList = app.navigationBars["商品一覧"]
        app.launch()
        XCTAssertTrue(productList.appears(within: 5))
        app.tabBars.buttons["在庫"].tap()
        app.buttons["inventory-empty-add"].tap()
        app.buttons["item-form-register-product"].tap()
        try enterProduct(name: name, type: type, in: app)
        app.buttons["product-form-save"].tap()
        app.buttons["item-form-save"].tap()

        let inventory = app.navigationBars["在庫一覧"]
        XCTAssertTrue(inventory.appears(within: 5))
        inventory.buttons["inventory-list-add"].tap()
        try selectItemProduct(name: name, type: type, in: app)
        tapItemExpirationToggle(in: app)
        app.buttons["item-form-save"].tap()
        XCTAssertTrue(inventory.appears(within: 5))

        let target = app.buttons.matching(
            NSPredicate(format: "label CONTAINS %@ AND label CONTAINS %@", name, "期限未設定")
        ).firstMatch
        XCTAssertTrue(target.appears(within: 5))
        target.tap()

        let open = app.buttons["item-detail-open"]
        let consume = app.buttons["item-detail-consume"]
        XCTAssertTrue(open.appears(within: 5))
        XCTAssertFalse(consume.exists)

        let openingPreview = app.staticTexts["item-open-preview"]
        let initialOpeningYear = try presentDateSheet(with: open, preview: openingPreview, in: app)
        let openingYear = initialOpeningYear - 2
        selectYear(openingYear, from: initialOpeningYear, preview: openingPreview, in: app)
        let openingDate = try recordedDate(from: openingPreview)
        let openConfirm = app.buttons["item-open-confirm"]
        openConfirm.tap()
        XCTAssertTrue(openConfirm.disappears(within: 5))
        XCTAssertTrue(consume.appears(within: 5))

        let preview = app.staticTexts["item-consume-preview"]
        let confirm = app.buttons["item-consume-confirm"]
        let validYear = openingYear + 1
        let initialYear = try presentDateSheet(with: consume, preview: preview, in: app)
        selectYear(validYear, from: initialYear, preview: preview, in: app)
        app.buttons["item-consume-cancel"].tap()
        XCTAssertTrue(confirm.disappears(within: 5))
        XCTAssertTrue(app.navigationBars["個体詳細"].appears(within: 5))
        let status = app.descendants(matching: .any).matching(identifier: "item-detail-status").firstMatch
        XCTAssertEqual(status.label, "状態、使用中")

        let reopenedYear = try presentDateSheet(with: consume, preview: preview, in: app)
        let rejectedYear = openingYear - 1
        selectYear(rejectedYear, from: reopenedYear, preview: preview, in: app)
        let rejectedPreview = preview.label
        confirm.tap()
        let error = app.staticTexts["item-consume-error"]
        XCTAssertTrue(error.appears(within: 5))
        XCTAssertEqual(error.label, "使い切り日は開封日以降の日付を選んでください。")
        XCTAssertEqual(preview.label, rejectedPreview)
        XCTAssertTrue(confirm.isEnabled)

        selectYear(validYear, from: rejectedYear, preview: preview, in: app)
        let selectedDate = try recordedDate(from: preview)
        confirm.tap()
        XCTAssertTrue(confirm.disappears(within: 5))
        XCTAssertTrue(inventory.appears(within: 5))
        XCTAssertTrue(target.disappears(within: 5))
        let sibling = app.buttons.matching(
            NSPredicate(format: "label CONTAINS %@ AND label CONTAINS %@", name, "賞味期限:")
        ).firstMatch
        XCTAssertTrue(sibling.appears(within: 5))

        let storedDateFlag = "--ui-test-show-stored-consumption-date"
        app.terminate()
        app.launchArguments.append(storedDateFlag)
        app.launch()
        XCTAssertTrue(productList.appears(within: 5))
        let stockedProduct = productRow(name: name, type: type, unopened: 1, in: app)
        XCTAssertTrue(stockedProduct.appears(within: 5))
        stockedProduct.tap()
        let productDetail = app.navigationBars["商品詳細"]
        XCTAssertTrue(productDetail.appears(within: 5))
        let storedDateID = "ui-test-stored-consumption-date"
        XCTAssertEqual(try detailElement(storedDateID, in: app).label, selectedDate)
        productDetail.buttons["商品一覧"].tap()
        XCTAssertTrue(productList.appears(within: 5))

        // 再起動後に実際の履歴一覧を開き、保存した日付と件数を確かめる。
        let historyTab = app.tabBars.buttons["履歴"]
        let historyList = app.navigationBars["使い切り履歴"]
        historyTab.tap()
        XCTAssertTrue(historyList.appears(within: 5))
        let historyRows = app.buttons.matching(identifier: "history-item-link")
        let withoutExpiration = historyRow(in: historyRows, name: name, consumedOn: selectedDate, expiration: "未設定")
        XCTAssertTrue(withoutExpiration.appears(within: 5), app.debugDescription)
        XCTAssertEqual(historyRows.count, 1)

        app.tabBars.buttons["在庫"].tap()
        XCTAssertTrue(inventory.appears(within: 5))
        XCTAssertTrue(sibling.appears(within: 5))
        sibling.tap()
        let olderDate = try consumeDatedSibling(in: app, consumedYear: validYear - 1)
        XCTAssertTrue(inventory.appears(within: 5))
        XCTAssertTrue(sibling.disappears(within: 5))

        historyTab.tap()
        XCTAssertTrue(historyList.appears(within: 5))
        let withExpiration = historyRow(
            in: historyRows, name: name, consumedOn: olderDate.consumedDate, expiration: olderDate.expiration
        )
        XCTAssertTrue(withoutExpiration.appears(within: 5), app.debugDescription)
        XCTAssertTrue(withExpiration.appears(within: 5), app.debugDescription)
        XCTAssertEqual(historyRows.count, 2)
        let newerFrame = withoutExpiration.frame
        let olderFrame = withExpiration.frame
        XCTAssertFalse(newerFrame.isEmpty)
        XCTAssertFalse(olderFrame.isEmpty)
        // 後から保存した個体の方が、使い切り日が古いので下に来る。
        XCTAssertLessThan(newerFrame.minY, olderFrame.minY)

        let historyDetail = app.navigationBars["使い切り詳細"]
        withExpiration.tap()
        XCTAssertTrue(historyDetail.appears(within: 5))
        assertHistoryDetail(name: name, type: type, dates: olderDate, in: app)
        XCTAssertEqual(app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH %@", "item-detail-")).count, 0)
        let restore = app.buttons.matching(
            NSPredicate(format: "(label CONTAINS %@ OR label CONTAINS %@) AND label CONTAINS %@", "在庫", "使用中", "戻")
        )
        XCTAssertEqual(restore.count, 0)

        let editedName = "Roasted Oil"
        let editedType = "Cooking Oil"
        app.tabBars.buttons["商品"].tap()
        XCTAssertTrue(productList.appears(within: 5))
        let product = productRow(name: name, type: type, in: app)
        XCTAssertTrue(product.appears(within: 5))
        XCTAssertTrue(product.satisfies(NSPredicate(format: "isHittable == true"), within: 5))
        product.tap()
        openEditing(in: app)
        try enterProduct(name: editedName, type: editedType, in: app)
        app.buttons["product-form-save"].tap()
        XCTAssertTrue(app.navigationBars["商品編集"].disappears(within: 5))
        XCTAssertTrue(app.navigationBars["商品詳細"].appears(within: 5))

        // 再起動も行の選び直しもせず、表示中だった詳細が最新版へ変わることを確認する。
        historyTab.tap()
        XCTAssertTrue(historyDetail.appears(within: 5))
        assertHistoryDetail(name: editedName, type: editedType, dates: olderDate, in: app)
        historyDetail.buttons["使い切り履歴"].tap()
        XCTAssertTrue(historyList.appears(within: 5))
        let renamedWithExpiration = historyRow(
            in: historyRows, name: editedName, consumedOn: olderDate.consumedDate, expiration: olderDate.expiration
        )
        XCTAssertTrue(renamedWithExpiration.appears(within: 5), app.debugDescription)
        let renamedWithoutExpiration = historyRow(
            in: historyRows, name: editedName, consumedOn: selectedDate, expiration: "未設定"
        )
        XCTAssertTrue(renamedWithoutExpiration.appears(within: 5), app.debugDescription)
        XCTAssertTrue(withExpiration.disappears(within: 5))
        renamedWithoutExpiration.tap()
        XCTAssertTrue(historyDetail.appears(within: 5))
        assertHistoryDetail(name: editedName, type: editedType, dates: (openingDate, selectedDate, "未設定"), in: app)

        try confirmHistoryDeletion(name: editedName, consumedOn: selectedDate, expiration: "未設定", in: app)
        XCTAssertTrue(historyList.appears(within: 5))
        XCTAssertTrue(renamedWithoutExpiration.disappears(within: 5))
        XCTAssertTrue(renamedWithExpiration.appears(within: 5))
        XCTAssertEqual(historyRows.count, 1)

        app.terminate()
        app.launchArguments.removeAll { $0 == storedDateFlag }
        app.launch()
        XCTAssertTrue(productList.appears(within: 5))
        let renamedProduct = productRow(name: editedName, type: editedType, in: app)
        XCTAssertTrue(renamedProduct.appears(within: 5))
        renamedProduct.tap()
        XCTAssertTrue(productDetail.appears(within: 5))
        XCTAssertEqual(try detailElement("product-detail-history", in: app).label, "使い切り履歴、1件")
        // 使い切りが1件あることを確認し、末尾の表示領域まで移動してから非表示を確かめる。
        app.windows.firstMatch.collectionViews.firstMatch.swipeUp()
        XCTAssertFalse(app.descendants(matching: .any)[storedDateID].exists)
        app.tabBars.buttons["在庫"].tap()
        XCTAssertTrue(app.staticTexts["在庫はまだありません"].appears(within: 5))
        historyTab.tap()
        XCTAssertTrue(historyList.appears(within: 5))
        XCTAssertTrue(renamedWithExpiration.appears(within: 5))
        XCTAssertFalse(renamedWithoutExpiration.exists)
        XCTAssertEqual(historyRows.count, 1)
    }

    @MainActor
    func testBackDiscardsItemInputAndNextFormCanSaveExpiration() throws {
        let app = makeApplication()
        app.launch()
        openRegistration(in: app)
        try enterProduct(name: "赤みそ", type: "みそ", in: app)
        app.buttons["product-form-save"].tap()
        XCTAssertTrue(app.navigationBars["商品一覧"].appears(within: 5))
        app.tabBars.buttons["在庫"].tap()
        XCTAssertTrue(app.buttons["inventory-empty-add"].appears(within: 5))
        app.buttons["inventory-empty-add"].tap()
        try selectItemProduct(name: "赤みそ", type: "みそ", in: app)
        assertItemExpiration(isEnabled: false, in: app)
        tapItemExpirationToggle(in: app)
        assertItemExpiration(isEnabled: true, in: app)
        app.navigationBars["個体を追加"].buttons["在庫一覧"].tap()
        XCTAssertTrue(app.staticTexts["在庫はまだありません"].appears(within: 5))

        app.navigationBars["在庫一覧"].buttons["inventory-list-add"].tap()
        XCTAssertTrue(app.navigationBars["個体を追加"].appears(within: 5))
        XCTAssertFalse(app.buttons["item-form-save"].isEnabled)
        assertItemExpiration(isEnabled: false, in: app)
        try selectItemProduct(name: "赤みそ", type: "みそ", in: app)
        tapItemExpirationToggle(in: app)
        assertItemExpiration(isEnabled: true, in: app)
        app.buttons["item-form-save"].tap()
        XCTAssertTrue(app.navigationBars["在庫一覧"].appears(within: 5))
        let row = app.descendants(matching: .any).matching(
            NSPredicate(format: "label CONTAINS %@ AND label CONTAINS %@", "赤みそ", "賞味期限:")
        ).firstMatch
        XCTAssertTrue(row.appears(within: 5))
        XCTAssertFalse(row.label.contains("期限未設定"))
    }

    @MainActor
    func testProductPickerBackKeepsUnselectedItemUnsavable() throws {
        let app = makeApplication()
        app.launch()
        openRegistration(in: app)
        try enterProduct(name: "丸大豆しょうゆ", type: "しょうゆ", in: app)
        app.buttons["product-form-save"].tap()
        XCTAssertTrue(app.navigationBars["商品一覧"].appears(within: 5))
        app.tabBars.buttons["在庫"].tap()
        XCTAssertTrue(app.buttons["inventory-empty-add"].appears(within: 5))
        app.buttons["inventory-empty-add"].tap()
        XCTAssertTrue(app.navigationBars["個体を追加"].appears(within: 5))
        XCTAssertFalse(app.buttons["item-form-save"].isEnabled)

        app.buttons["item-form-product"].tap()
        XCTAssertTrue(app.navigationBars["商品を選択"].appears(within: 5))
        _ = app.buttons["丸大豆しょうゆ（しょうゆ）"].satisfies(NSPredicate(format: "isSelected == false"), within: 5)
        XCTAssertFalse(app.buttons["丸大豆しょうゆ（しょうゆ）"].isSelected)
        app.navigationBars["商品を選択"].buttons["個体を追加"].tap()

        XCTAssertTrue(app.navigationBars["個体を追加"].appears(within: 5))
        XCTAssertFalse(app.buttons["item-form-save"].isEnabled)
        XCTAssertFalse(app.descendants(matching: .any).matching(identifier: "item-form-product-name").firstMatch.exists)
        app.buttons["item-form-cancel"].tap()
        XCTAssertTrue(app.staticTexts["在庫はまだありません"].appears(within: 5))
    }

    @MainActor
    func testProductPickerReselectionAndBackPreserveExpiration() throws {
        let app = makeApplication()
        app.launch()
        openRegistration(in: app)
        try enterProduct(name: "丸大豆しょうゆ", type: "しょうゆ", in: app)
        app.buttons["product-form-save"].tap()
        openRegistration(in: app)
        try enterProduct(name: "赤みそ", type: "みそ", in: app)
        app.buttons["product-form-save"].tap()
        XCTAssertTrue(app.navigationBars["商品一覧"].appears(within: 5))
        app.tabBars.buttons["在庫"].tap()
        XCTAssertTrue(app.buttons["inventory-empty-add"].appears(within: 5))
        app.buttons["inventory-empty-add"].tap()
        try selectItemProduct(name: "丸大豆しょうゆ", type: "しょうゆ", in: app)
        tapItemExpirationToggle(in: app)
        assertItemExpiration(isEnabled: true, in: app)
        let expiration = try itemExpirationValue(in: app)

        app.buttons["item-form-product"].tap()
        XCTAssertTrue(app.navigationBars["商品を選択"].appears(within: 5))
        _ = app.buttons["丸大豆しょうゆ（しょうゆ）"].satisfies(NSPredicate(format: "isSelected == true"), within: 5)
        XCTAssertTrue(app.buttons["丸大豆しょうゆ（しょうゆ）"].isSelected)
        _ = app.buttons["赤みそ（みそ）"].satisfies(NSPredicate(format: "isSelected == false"), within: 5)
        XCTAssertFalse(app.buttons["赤みそ（みそ）"].isSelected)
        app.buttons["赤みそ（みそ）"].tap()
        XCTAssertTrue(app.navigationBars["個体を追加"].appears(within: 5))
        assertSelectedItemProduct(name: "赤みそ", type: "みそ", in: app)
        assertItemExpiration(isEnabled: true, in: app)
        XCTAssertEqual(try itemExpirationValue(in: app), expiration)

        app.buttons["item-form-product"].tap()
        XCTAssertTrue(app.navigationBars["商品を選択"].appears(within: 5))
        _ = app.buttons["赤みそ（みそ）"].satisfies(NSPredicate(format: "isSelected == true"), within: 5)
        XCTAssertTrue(app.buttons["赤みそ（みそ）"].isSelected)
        _ = app.buttons["丸大豆しょうゆ（しょうゆ）"].satisfies(NSPredicate(format: "isSelected == false"), within: 5)
        XCTAssertFalse(app.buttons["丸大豆しょうゆ（しょうゆ）"].isSelected)
        app.navigationBars["商品を選択"].buttons["個体を追加"].tap()
        XCTAssertTrue(app.navigationBars["個体を追加"].appears(within: 5))
        assertSelectedItemProduct(name: "赤みそ", type: "みそ", in: app)
        assertItemExpiration(isEnabled: true, in: app)
        XCTAssertEqual(try itemExpirationValue(in: app), expiration)
        XCTAssertTrue(app.buttons["item-form-save"].isEnabled)
        app.buttons["item-form-cancel"].tap()
        XCTAssertTrue(app.staticTexts["在庫はまだありません"].appears(within: 5))
    }

    @MainActor
    private func consumeDatedSibling(
        in app: XCUIApplication, consumedYear: Int
    ) throws -> (openingDate: String, consumedDate: String, expiration: String) {
        let expirationRow = app.descendants(matching: .any).matching(identifier: "item-detail-expiration").firstMatch
        XCTAssertTrue(expirationRow.appears(within: 5), app.debugDescription)
        let expirationPrefix = "賞味期限、"
        let expirationLabel = expirationRow.label
        XCTAssertTrue(expirationLabel.hasPrefix(expirationPrefix))
        let expiration = try XCTUnwrap(expirationLabel.dropFirst(expirationPrefix.count).split(separator: "（").first)
        XCTAssertNotEqual(expiration, "期限未設定")

        let openingPreview = app.staticTexts["item-open-preview"]
        let openingButton = app.buttons["item-detail-open"]
        let initialOpeningYear = try presentDateSheet(with: openingButton, preview: openingPreview, in: app)
        selectYear(consumedYear - 2, from: initialOpeningYear, preview: openingPreview, in: app)
        let openingDate = try recordedDate(from: openingPreview)
        let openConfirm = app.buttons["item-open-confirm"]
        openConfirm.tap()
        XCTAssertTrue(openConfirm.disappears(within: 5))

        let consumeButton = app.buttons["item-detail-consume"]
        XCTAssertTrue(consumeButton.appears(within: 5))
        let preview = app.staticTexts["item-consume-preview"]
        let initialYear = try presentDateSheet(with: consumeButton, preview: preview, in: app)
        selectYear(consumedYear, from: initialYear, preview: preview, in: app)
        let consumedDate = try recordedDate(from: preview)
        let confirm = app.buttons["item-consume-confirm"]
        confirm.tap()
        XCTAssertTrue(confirm.disappears(within: 5))
        return (openingDate, consumedDate, String(expiration))
    }

    @MainActor
    private func historyRow(
        in rows: XCUIElementQuery, name: String, consumedOn: String, expiration: String
    ) -> XCUIElement {
        rows.matching(
            NSPredicate(
                format: "label CONTAINS %@ AND label CONTAINS %@ AND label CONTAINS %@",
                name, "使い切り日: \(consumedOn)", "元の賞味期限: \(expiration)"
            )
        ).firstMatch
    }

    @MainActor
    private func assertHistoryDetail(
        name: String, type: String, dates: (openingDate: String, consumedDate: String, expiration: String),
        in app: XCUIApplication
    ) {
        let rows = [
            ("history-detail-status", "状態、使い切り"),
            ("history-detail-opening-date", "開封日、\(dates.openingDate)"),
            ("history-detail-consumed-date", "使い切り日、\(dates.consumedDate)"),
            ("history-detail-expiration-date", "元の賞味期限、\(dates.expiration)"),
            ("history-detail-product-name", "商品名、\(name)"),
            ("history-detail-product-type", "種類、\(type)"),
        ]
        for (identifier, expectedLabel) in rows {
            let row = app.descendants(matching: .any).matching(identifier: identifier).firstMatch
            XCTAssertTrue(row.appears(within: 5), identifier)
            _ = row.satisfies(NSPredicate(format: "label == %@", expectedLabel), within: 5)
            XCTAssertEqual(row.label, expectedLabel)
        }
    }

    @MainActor
    private func confirmHistoryDeletion(
        name: String, consumedOn: String, expiration: String, in app: XCUIApplication
    ) throws {
        let detail = app.navigationBars["使い切り詳細"]
        let confirmation = app.alerts["履歴を削除しますか？"]
        let cancel = confirmation.buttons["キャンセル"].firstMatch
        let confirm = confirmation.buttons["削除する"].firstMatch
        let message =
            "「\(name)」の履歴（使い切り日: \(consumedOn)、元の賞味期限: \(expiration)）を削除します。"
            + "この操作は取り消せません。"

        try detailElement("history-detail-delete", in: app).tap()
        XCTAssertTrue(confirmation.appears(within: 5))
        XCTAssertTrue(confirmation.staticTexts[message].exists)
        XCTAssertTrue(cancel.appears(within: 5))
        cancel.tap()
        XCTAssertTrue(confirmation.disappears(within: 5))
        XCTAssertTrue(detail.exists)

        // 取り消したあとも同じ履歴を選び直せ、削除はまだ行われていない。
        detail.buttons["使い切り履歴"].tap()
        let historyList = app.navigationBars["使い切り履歴"]
        XCTAssertTrue(historyList.appears(within: 5))
        let historyRows = app.buttons.matching(identifier: "history-item-link")
        let row = historyRow(in: historyRows, name: name, consumedOn: consumedOn, expiration: expiration)
        XCTAssertTrue(row.appears(within: 5))
        XCTAssertEqual(historyRows.count, 2)
        row.tap()
        XCTAssertTrue(detail.appears(within: 5))
        try detailElement("history-detail-delete", in: app).tap()
        XCTAssertTrue(confirmation.appears(within: 5))
        XCTAssertTrue(confirmation.staticTexts[message].exists)
        XCTAssertTrue(confirm.appears(within: 5))
        confirm.tap()

        // 保存失敗後も詳細に留まり、一覧で選び直さずに同じ履歴を削除できる。
        XCTAssertTrue(confirmation.disappears(within: 5))
        XCTAssertTrue(detail.appears(within: 5))
        let error = app.staticTexts["history-detail-delete-error"]
        XCTAssertTrue(error.appears(within: 5))
        XCTAssertEqual(error.label, "履歴の削除を保存できませんでした。もう一度削除してください。")

        try detailElement("history-detail-delete", in: app).tap()
        XCTAssertTrue(confirmation.appears(within: 5))
        XCTAssertTrue(confirmation.staticTexts[message].exists)
        XCTAssertTrue(confirm.appears(within: 5))
        confirm.tap()
    }

    @MainActor
    private func recordedDate(from preview: XCUIElement) throws -> String {
        let datePrefix = try XCTUnwrap(preview.label.split(separator: "」", maxSplits: 1).first)
        XCTAssertTrue(datePrefix.hasPrefix("「"))
        return String(datePrefix.dropFirst())
    }

    @MainActor
    private func selectPastOpeningDate(openingWith button: XCUIElement, in app: XCUIApplication) throws -> String {
        let preview = app.staticTexts["item-open-preview"]
        let year = try presentDateSheet(with: button, preview: preview, in: app)
        selectYear(year - 1, from: year, preview: preview, in: app)
        let date = try XCTUnwrap(preview.label.split(separator: "」", maxSplits: 1).first)
        return String(date.dropFirst())
    }

    @MainActor
    private func presentDateSheet(
        with button: XCUIElement, preview: XCUIElement, in app: XCUIApplication
    ) throws -> Int {
        let beforePresentation = Date.now
        button.tap()
        XCTAssertTrue(preview.appears(within: 5), app.debugDescription)
        let afterPresentation = Date.now
        let format = Date.FormatStyle(date: .abbreviated, time: .omitted, locale: Locale(identifier: "en_US"))
        let initialPreview = preview.label
        let initialDate = try XCTUnwrap(
            [beforePresentation, afterPresentation].first { initialPreview.hasPrefix("「\($0.formatted(format))」") },
            initialPreview
        )
        return Calendar(identifier: .gregorian).component(.year, from: initialDate)
    }

    @MainActor
    private func selectYear(_ year: Int, from currentYear: Int, preview: XCUIElement, in app: XCUIApplication) {
        let yearWheel = app.pickerWheels.matching(NSPredicate(format: "value == %@", String(currentYear))).firstMatch
        XCTAssertTrue(yearWheel.appears(within: 5), app.debugDescription)
        yearWheel.adjust(toPickerWheelValue: String(year))
        XCTAssertTrue(preview.satisfies(NSPredicate(format: "label CONTAINS %@", "\(year)」"), within: 5))
    }

    @MainActor
    private func selectItemProduct(name: String, type: String, in app: XCUIApplication) throws {
        let picker = app.buttons["item-form-product"]
        XCTAssertTrue(picker.appears(within: 5))
        picker.tap()
        XCTAssertTrue(app.navigationBars["商品を選択"].appears(within: 5))
        let choice = app.buttons["\(name)（\(type)）"]
        XCTAssertTrue(choice.appears(within: 5))
        choice.tap()
        XCTAssertTrue(app.navigationBars["個体を追加"].appears(within: 5))
        assertSelectedItemProduct(name: name, type: type, in: app)
    }

    @MainActor
    private func assertSelectedItemProduct(name: String, type: String, in app: XCUIApplication) {
        // 予測変換バーを拾わないよう、formInteractionFrame と同じくアプリのウィンドウに限定する。
        let form = app.windows.firstMatch.collectionViews.firstMatch
        XCTAssertTrue(form.appears(within: 5))
        let nameRow = form.descendants(matching: .any).matching(identifier: "item-form-product-name").element
        let typeRow = form.descendants(matching: .any).matching(identifier: "item-form-product-type").element
        XCTAssertTrue(nameRow.appears(within: 5))
        XCTAssertTrue(typeRow.appears(within: 5))
        // 選び直しでは前の商品の行が既にあるため、表示が新しい商品に変わるまで待つ。
        _ = nameRow.satisfies(NSPredicate(format: "label == %@", "名前、\(name)"), within: 5)
        _ = typeRow.satisfies(NSPredicate(format: "label == %@", "種類、\(type)"), within: 5)
        XCTAssertEqual(nameRow.label, "名前、\(name)")
        XCTAssertEqual(typeRow.label, "種類、\(type)")
    }

    @MainActor
    private func assertInventoryItemDetail(name: String, hasExpiration: Bool, in app: XCUIApplication) {
        let marker = hasExpiration ? "賞味期限:" : "期限未設定"
        let row = app.descendants(matching: .any).matching(
            NSPredicate(format: "label CONTAINS %@ AND label CONTAINS %@", name, marker)
        ).firstMatch
        XCTAssertTrue(row.appears(within: 5), app.debugDescription)
        row.tap()

        let detail = app.navigationBars["個体詳細"]
        XCTAssertTrue(detail.appears(within: 5), app.debugDescription)
        let expiration = app.descendants(matching: .any).matching(identifier: "item-detail-expiration").firstMatch
        XCTAssertTrue(expiration.appears(within: 5), app.debugDescription)
        let label = expiration.label
        let prefix = "賞味期限、"
        XCTAssertTrue(label.hasPrefix(prefix))
        XCTAssertGreaterThan(label.count, prefix.count)
        XCTAssertEqual(label == "\(prefix)期限未設定", !hasExpiration)

        detail.buttons["在庫一覧"].tap()
        XCTAssertTrue(app.navigationBars["在庫一覧"].appears(within: 5), app.debugDescription)
    }

    @MainActor
    private func tapItemExpirationToggle(in app: XCUIApplication) {
        let control = app.switches["item-form-has-expiration"].switches.firstMatch
        XCTAssertTrue(control.appears(within: 5), app.debugDescription)
        XCTAssertTrue(control.isHittable, app.debugDescription)
        control.tap()
    }

    @MainActor
    private func itemExpirationValue(in app: XCUIApplication) throws -> String {
        let datePicker = app.datePickers["item-form-expiration"]
        XCTAssertTrue(datePicker.appears(within: 5), datePicker.debugDescription)
        let dateButton = datePicker.buttons.firstMatch
        XCTAssertTrue(dateButton.appears(within: 5), datePicker.debugDescription)
        // 値が既に表示されていれば、述語の初回評価を待たずに読む。
        let currentValue = (dateButton.value as? String) ?? ""
        if currentValue.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            let valueExpectation = XCTNSPredicateExpectation(
                predicate: NSPredicate(format: "value MATCHES %@", "(?s).*\\S.*"), object: dateButton
            )
            XCTAssertEqual(
                XCTWaiter.wait(for: [valueExpectation], timeout: 5), .completed, datePicker.debugDescription
            )
        }

        let value = try XCTUnwrap(dateButton.value as? String, datePicker.debugDescription)
            .trimmingCharacters(in: .whitespacesAndNewlines)
        XCTAssertFalse(value.isEmpty, datePicker.debugDescription)
        return value
    }

    @MainActor
    private func assertItemExpiration(isEnabled: Bool, in app: XCUIApplication) {
        let dateField = app.datePickers["item-form-expiration"]
        if isEnabled {
            XCTAssertTrue(dateField.appears(within: 5), app.debugDescription)
        } else {
            let unsetLabel = app.staticTexts["期限未設定"]
            XCTAssertTrue(unsetLabel.appears(within: 5), app.debugDescription)
            XCTAssertTrue(dateField.disappears(within: 5), app.debugDescription)
        }

        let toggle = app.switches["item-form-has-expiration"]
        let expectedValue = isEnabled ? "1" : "0"
        XCTAssertEqual(toggle.value as? String, expectedValue, app.debugDescription)
    }
}

final class SeasoningManagerProductUITests: XCTestCase {
    override func setUpWithError() throws {
        // Put setup code here. This method is called before the invocation of each test method in the class.

        // In UI tests it is usually best to stop immediately when a failure occurs.
        continueAfterFailure = false

        // In UI tests it’s important to set the initial state - such as interface orientation - required for your tests before they run. The setUp method is a good place to do this.
    }

    override func tearDownWithError() throws {
        // Put teardown code here. This method is called after the invocation of each test method in the class.
    }

    @MainActor
    func testProductRegistrationCancelAndBackDiscardInput() throws {
        let app = makeApplication()
        app.launch()
        XCTAssertTrue(app.staticTexts["商品はまだありません"].appears(within: 5))
        let cancelledName = "Cancel-\(UUID().uuidString)"
        let backName = "Back-\(UUID().uuidString)"
        let type = "!UI-\(UUID().uuidString)"

        openRegistration(in: app)
        try enterProduct(name: cancelledName, type: type, in: app)
        app.buttons["product-form-cancel"].tap()

        XCTAssertTrue(app.navigationBars["商品一覧"].appears(within: 5))
        XCTAssertTrue(app.staticTexts["商品はまだありません"].appears(within: 5))
        XCTAssertFalse(productRow(name: cancelledName, type: type, in: app).exists)
        openRegistration(in: app)
        try assertBlankForm(in: app)
        try enterProduct(name: backName, type: type, in: app)

        // キャンセルとは別に、標準の戻る操作でも入力だけを捨てる。
        let backButton = app.navigationBars["商品登録"].buttons["商品一覧"]
        XCTAssertTrue(backButton.isHittable)
        backButton.tap()

        XCTAssertTrue(app.navigationBars["商品一覧"].appears(within: 5))
        XCTAssertTrue(app.staticTexts["商品はまだありません"].appears(within: 5))
        XCTAssertFalse(productRow(name: backName, type: type, in: app).exists)
        openRegistration(in: app)
        try assertBlankForm(in: app)
        app.buttons["product-form-cancel"].tap()

        app.terminate()
        app.launch()
        XCTAssertTrue(app.navigationBars["商品一覧"].appears(within: 5))
        XCTAssertTrue(app.staticTexts["商品はまだありません"].appears(within: 5))
        XCTAssertFalse(productRow(name: cancelledName, type: type, in: app).exists)
        XCTAssertFalse(productRow(name: backName, type: type, in: app).exists)
    }

    @MainActor
    func testProductRegistrationSavesAndSurvivesRelaunch() throws {
        let app = makeApplication()
        app.launch()
        XCTAssertTrue(app.staticTexts["商品はまだありません"].appears(within: 5))
        let name = "Product-\(UUID().uuidString)"
        let type = "!UI-\(UUID().uuidString)"

        openRegistration(in: app)
        try enterProduct(name: "  \(name)  ", type: "  \(type)  ", in: app)
        app.buttons["product-form-save"].tap()

        XCTAssertTrue(app.navigationBars["商品一覧"].appears(within: 5))
        XCTAssertTrue(productRow(name: name, type: type, in: app).appears(within: 5))

        app.terminate()
        app.launch()

        XCTAssertTrue(app.navigationBars["商品一覧"].appears(within: 5))
        XCTAssertTrue(productRow(name: name, type: type, in: app).appears(within: 5))
    }

    @MainActor
    func testProductPhotoReselectionPersistsAfterRelaunch() throws {
        let app = makeApplication()
        app.launch()
        openRegistration(in: app)
        let preview = app.images["product-form-photo-preview"]
        let placeholder = app.descendants(matching: .any)["product-form-photo-placeholder"]
        XCTAssertTrue(placeholder.appears(within: 5))

        let photoLabel = try selectLibraryPhoto(in: app)
        XCTAssertTrue(preview.appears(within: 10))
        try detailElement("product-form-photo-remove", in: app).tap()
        XCTAssertTrue(placeholder.appears(within: 5))
        XCTAssertTrue(preview.disappears(within: 5))

        XCTAssertEqual(try selectLibraryPhoto(labeled: photoLabel, in: app), photoLabel)
        XCTAssertTrue(preview.appears(within: 10))
        let name = "Photo-\(UUID().uuidString)"
        let type = "Type"
        try enterProduct(name: name, type: type, in: app)
        app.buttons["product-form-save"].tap()
        XCTAssertTrue(productRow(name: name, type: type, in: app).appears(within: 5))

        app.terminate()
        app.launch()

        let row = productRow(name: name, type: type, in: app)
        XCTAssertTrue(row.appears(within: 5))
        row.tap()
        XCTAssertTrue(app.images["商品画像"].appears(within: 10))
        openEditing(in: app)
        assertForm(name: name, type: type, in: app)
        XCTAssertTrue(preview.appears(within: 10))
        XCTAssertFalse(placeholder.exists)
    }

    @MainActor
    private func selectLibraryPhoto(labeled label: String? = nil, in app: XCUIApplication) throws -> String {
        try detailElement("product-form-photo-select", in: app).tap()
        let gridIDs = ["PhotoGridView", "PhotosGridView"]
        let grid = app.descendants(matching: .any).matching(NSPredicate(format: "identifier IN %@", gridIDs as NSArray))
            .firstMatch
        let tiles: [XCUIElementQuery]
        if grid.appears(within: 5) {
            tiles = [grid.images, grid.cells]
        } else {
            // グリッドの識別子が公開されない OS では、写真のアクセシビリティラベルを持つタイルに絞る。
            let photoLabel = NSPredicate(
                format: "label BEGINSWITH[c] 'Photo,' OR label BEGINSWITH '写真、' OR label BEGINSWITH '写真,'")
            tiles = [app.scrollViews.images.matching(photoLabel), app.collectionViews.cells.matching(photoLabel)]
        }

        let match = label.map { NSPredicate(format: "label == %@", $0) } ?? NSPredicate(format: "label != ''")
        for query in tiles {
            let tile = query.matching(match).firstMatch
            if tile.appears(within: 4), tile.isHittable {
                let selectedLabel = tile.label
                tile.tap()
                return selectedLabel
            }
        }

        XCTFail("ピッカーに選択可能な写真がありません。対象: \(label ?? "最初の写真")\n\(app.debugDescription.prefix(10000))")
        throw FormInputFailure.unavailable
    }

    @MainActor
    func testProductListOpensDetailsAndReturnsToList() throws {
        let app = makeApplication()
        app.launch()
        XCTAssertTrue(app.staticTexts["商品はまだありません"].appears(within: 5))
        let name = "Detail-\(UUID().uuidString)"
        let type = "!UI-\(UUID().uuidString)"

        openRegistration(in: app)
        try enterProduct(name: name, type: type, in: app)
        app.buttons["product-form-save"].tap()
        let row = productRow(name: name, type: type, in: app)
        XCTAssertTrue(row.appears(within: 5))
        row.tap()

        let navigationBar = app.navigationBars["商品詳細"]
        XCTAssertTrue(navigationBar.appears(within: 5))
        let nameRow = app.descendants(matching: .any)["product-detail-name"]
        let typeRow = app.descendants(matching: .any)["product-detail-type"]
        let priceRow = app.descendants(matching: .any)["product-detail-price"]
        XCTAssertTrue(nameRow.appears(within: 5))
        XCTAssertEqual(nameRow.label, "名前、\(name)")
        XCTAssertEqual(typeRow.label, "種類、\(type)")
        XCTAssertEqual(priceRow.label, "価格、未設定")
        XCTAssertTrue(app.staticTexts["画像なし"].exists)

        // 標準の戻る操作で一覧へ戻り、選択した商品が残ることを確かめる。
        navigationBar.buttons["商品一覧"].tap()
        XCTAssertTrue(app.navigationBars["商品一覧"].appears(within: 5))
        XCTAssertTrue(productRow(name: name, type: type, in: app).exists)
    }

    @MainActor
    func testProductListOpensAndEditsOnlyTheSelectedRowWhenUUIDsMatch() throws {
        let app = makeApplication()
        app.launchArguments.append("--ui-test-duplicate-product-ids")
        app.launch()

        let type = "Fixture"
        let first = productRow(name: "A-Sauce", type: type, in: app)
        let second = productRow(name: "B-Sauce", type: type, in: app)
        let back = app.navigationBars["商品詳細"].buttons["商品一覧"]

        XCTAssertTrue(first.appears(within: 5))
        first.tap()
        assertDetail(name: "A-Sauce", type: type, in: app)
        back.tap()

        XCTAssertTrue(second.appears(within: 5))
        second.tap()
        assertDetail(name: "B-Sauce", type: type, in: app)
        openEditing(in: app)
        assertForm(name: "B-Sauce", type: type, in: app)
        try replaceFormValue("B-Edited", field: "product-form-name", in: app)
        app.buttons["product-form-save"].tap()

        assertDetail(name: "B-Edited", type: type, in: app)
        back.tap()
        XCTAssertTrue(productRow(name: "B-Edited", type: type, in: app).appears(within: 5))
        XCTAssertFalse(second.exists)
        XCTAssertTrue(first.appears(within: 5))
        first.tap()
        assertDetail(name: "A-Sauce", type: type, in: app)
    }

    @MainActor
    func testProductDeletionRequiresConfirmationAndSurvivesRelaunch() throws {
        let app = makeApplication()
        app.launch()
        try registerAndOpenDetail(name: "Delete", type: "Type", in: app)

        let unopened = try detailElement("product-detail-unopened", in: app)
        XCTAssertEqual(unopened.label, "未開封、0件")
        let inUse = try detailElement("product-detail-in-use", in: app)
        XCTAssertEqual(inUse.label, "使用中、0件")
        let history = try detailElement("product-detail-history", in: app)
        XCTAssertEqual(history.label, "使い切り履歴、0件")
        let delete = try detailElement("product-detail-delete", in: app)
        XCTAssertTrue(delete.isEnabled)
        delete.tap()

        let confirmation = app.alerts["商品を削除しますか？"]
        XCTAssertTrue(confirmation.appears(within: 5))
        // 同じ操作ボタンが親子のアクセシビリティ要素として重複するため、先頭の一致を使う。
        let confirm = confirmation.buttons.matching(identifier: "product-detail-confirm-delete").firstMatch
        let cancel = confirmation.buttons.matching(identifier: "product-detail-cancel-delete").firstMatch
        XCTAssertTrue(confirm.appears(within: 5))
        XCTAssertTrue(cancel.appears(within: 5))
        XCTAssertEqual(confirm.label, "削除する")
        XCTAssertEqual(cancel.label, "キャンセル")
        XCTAssertTrue(confirmation.staticTexts["「Delete」の商品情報と画像を削除します。この操作は取り消せません。"].exists)
        cancel.tap()
        XCTAssertTrue(confirmation.disappears(within: 5))
        XCTAssertTrue(app.navigationBars["商品詳細"].exists)
        app.navigationBars["商品詳細"].buttons["商品一覧"].tap()
        let row = productRow(name: "Delete", type: "Type", in: app)
        XCTAssertTrue(row.appears(within: 5))
        row.tap()

        try detailElement("product-detail-delete", in: app).tap()
        XCTAssertTrue(confirmation.appears(within: 5))
        XCTAssertTrue(confirm.appears(within: 5))
        XCTAssertTrue(cancel.appears(within: 5))
        XCTAssertEqual(confirm.label, "削除する")
        XCTAssertEqual(cancel.label, "キャンセル")
        confirm.tap()

        XCTAssertTrue(app.navigationBars["商品一覧"].appears(within: 5))
        XCTAssertTrue(app.staticTexts["商品はまだありません"].appears(within: 5))
        XCTAssertFalse(row.exists)
        app.terminate()
        app.launch()

        XCTAssertTrue(app.navigationBars["商品一覧"].appears(within: 5))
        XCTAssertTrue(app.staticTexts["商品はまだありません"].appears(within: 5))
        XCTAssertFalse(productRow(name: "Delete", type: "Type", in: app).exists)
    }

    @MainActor
    func testProductRegistrationShowsRequiredErrorAndPreservesInput() throws {
        let app = makeApplication()
        app.launch()
        XCTAssertTrue(app.staticTexts["商品はまだありません"].appears(within: 5))
        let type = "!UI-\(UUID().uuidString)"

        openRegistration(in: app)
        try enterProduct(name: "   ", type: type, in: app)
        app.buttons["product-form-save"].tap()

        XCTAssertTrue(app.staticTexts["product-form-name-error"].appears(within: 5))
        XCTAssertTrue(app.navigationBars["商品登録"].exists)
        XCTAssertEqual(app.textFields["product-form-name"].value as? String, "   ")
        XCTAssertEqual(app.textFields["product-form-type"].value as? String, type)

        app.buttons["product-form-cancel"].tap()
        XCTAssertTrue(app.navigationBars["商品一覧"].appears(within: 5))
        XCTAssertTrue(app.staticTexts["商品はまだありません"].appears(within: 5))
    }

    @MainActor
    func testProductEditingSavesToDetailsAndSurvivesRelaunch() throws {
        let app = makeApplication()
        app.launch()
        try registerAndOpenDetail(name: "Before", type: "Type", in: app)
        openEditing(in: app)
        assertForm(name: "Before", type: "Type", in: app)

        try replaceFormValue("After", field: "product-form-name", in: app)
        try replaceFormValue("Edited", field: "product-form-type", in: app)
        app.buttons["product-form-save"].tap()

        assertDetail(name: "After", type: "Edited", in: app)
        app.navigationBars["商品詳細"].buttons["商品一覧"].tap()
        XCTAssertTrue(productRow(name: "After", type: "Edited", in: app).appears(within: 5))
        XCTAssertFalse(productRow(name: "Before", type: "Type", in: app).exists)

        app.terminate()
        app.launch()

        let row = productRow(name: "After", type: "Edited", in: app)
        XCTAssertTrue(row.appears(within: 5))
        XCTAssertFalse(productRow(name: "Before", type: "Type", in: app).exists)
        row.tap()
        assertDetail(name: "After", type: "Edited", in: app)
        openEditing(in: app)
        assertForm(name: "After", type: "Edited", in: app)
    }

    @MainActor
    func testProductEditingCancelAndBackKeepSavedValues() throws {
        let app = makeApplication()
        app.launch()
        try registerAndOpenDetail(name: "Before", type: "Type", in: app)
        openEditing(in: app)
        try replaceFormValue("Cancelled", field: "product-form-name", in: app)
        try replaceFormValue("Changed", field: "product-form-type", in: app)

        app.buttons["product-form-cancel"].tap()

        assertDetail(name: "Before", type: "Type", in: app)
        openEditing(in: app)
        assertForm(name: "Before", type: "Type", in: app)
        try replaceFormValue("Discarded", field: "product-form-name", in: app)
        try replaceFormValue("Changed", field: "product-form-type", in: app)

        // 標準の戻る操作でも、編集途中の内容を保存しない。
        app.navigationBars["商品編集"].buttons["商品詳細"].tap()

        assertDetail(name: "Before", type: "Type", in: app)
        openEditing(in: app)
        assertForm(name: "Before", type: "Type", in: app)
        app.buttons["product-form-cancel"].tap()
        app.terminate()
        app.launch()

        XCTAssertTrue(productRow(name: "Before", type: "Type", in: app).appears(within: 5))
        XCTAssertFalse(productRow(name: "Cancelled", type: "Changed", in: app).exists)
        XCTAssertFalse(productRow(name: "Discarded", type: "Changed", in: app).exists)
    }

    @MainActor
    func testProductEditingRequiredErrorKeepsInputAndAllowsCorrection() throws {
        let app = makeApplication()
        app.launch()
        try registerAndOpenDetail(name: "Before", type: "Type", in: app)
        openEditing(in: app)
        try replaceFormValue("   ", field: "product-form-name", in: app)
        try replaceFormValue("Edited", field: "product-form-type", in: app)

        app.buttons["product-form-save"].tap()

        XCTAssertTrue(app.staticTexts["product-form-name-error"].appears(within: 5))
        XCTAssertTrue(app.navigationBars["商品編集"].exists)
        assertForm(name: "   ", type: "Edited", in: app)
        try replaceFormValue("Corrected", field: "product-form-name", in: app)
        app.buttons["product-form-save"].tap()

        assertDetail(name: "Corrected", type: "Edited", in: app)
    }

    @MainActor
    func testOptionalInputsSaveAndReopenAfterRelaunch() throws {
        let app = makeApplication()
        app.launch()
        openRegistration(in: app)
        try enterProduct(name: "Extras", type: "Type", in: app)
        try replaceFormValue("0", field: "product-form-price", in: app)
        try replaceFormValue("12.34", field: "product-form-calories", in: app)
        try replaceFormValue("0", field: "product-form-fat", in: app)
        try replaceFormValue("4.56", field: "product-form-sugar", in: app)
        try replaceFormValue("15", field: "product-form-basis-amount", in: app)
        try replaceFormValue("mL", field: "product-form-basis-unit", in: app)
        app.buttons["product-form-save"].tap()
        XCTAssertTrue(productRow(name: "Extras", type: "Type", in: app).appears(within: 5))
        app.terminate()
        app.launch()
        let row = productRow(name: "Extras", type: "Type", in: app)
        XCTAssertTrue(row.appears(within: 5))
        row.tap()
        openEditing(in: app)

        let price = try formField("product-form-price", in: app)
        XCTAssertEqual(price.value as? String, "0")
        XCTAssertEqual(price.label, "価格、円、任意")
        XCTAssertEqual(try formField("product-form-calories", in: app).value as? String, "12.34")
        try assertBlankOptionalField("product-form-protein", in: app)
        XCTAssertEqual(try formField("product-form-fat", in: app).value as? String, "0")
        XCTAssertEqual(try formField("product-form-sugar", in: app).value as? String, "4.56")
        try assertBlankOptionalField("product-form-carbohydrates", in: app)
        let basisAmount = try formField("product-form-basis-amount", in: app)
        XCTAssertEqual(basisAmount.value as? String, "15")
        XCTAssertEqual(basisAmount.label, "基準量、栄養素を入力した場合は必須")
        XCTAssertEqual(try formField("product-form-basis-unit", in: app).value as? String, "mL")
    }

    @MainActor
    func testOptionalInputErrorsKeepValuesAndAllowCorrection() throws {
        let app = makeApplication()
        app.launch()
        openRegistration(in: app)
        try enterProduct(name: "Corrected", type: "Type", in: app)
        try replaceFormValue("-1", field: "product-form-price", in: app)
        app.buttons["product-form-save"].tap()

        XCTAssertTrue(app.staticTexts["product-form-price-error"].appears(within: 5))
        XCTAssertEqual(try formField("product-form-price", in: app).value as? String, "-1")
        try replaceFormValue("0", field: "product-form-price", in: app)
        try replaceFormValue("1.234", field: "product-form-calories", in: app)
        app.buttons["product-form-save"].tap()
        XCTAssertTrue(app.staticTexts["product-form-calories-error"].appears(within: 5))
        XCTAssertEqual(try formField("product-form-calories", in: app).value as? String, "1.234")
        try replaceFormValue("0", field: "product-form-calories", in: app)
        app.buttons["product-form-save"].tap()
        let amount = try formField("product-form-basis-amount", in: app)
        XCTAssertTrue(amount.isHittable)
        XCTAssertTrue(app.staticTexts["product-form-basis-amount-error"].exists)
        try replaceFormValue("0", field: "product-form-basis-amount", in: app)
        app.buttons["product-form-save"].tap()
        XCTAssertTrue(app.staticTexts["product-form-basis-amount-error"].label.contains("0より大きい"))
        try replaceFormValue("100", field: "product-form-basis-amount", in: app)
        app.buttons["product-form-save"].tap()
        XCTAssertTrue(try formField("product-form-basis-unit", in: app).isHittable)
        XCTAssertTrue(app.staticTexts["product-form-basis-unit-error"].appears(within: 5))
        try replaceFormValue("g", field: "product-form-basis-unit", in: app)
        app.buttons["product-form-save"].tap()

        let row = productRow(name: "Corrected", type: "Type", in: app)
        XCTAssertTrue(row.appears(within: 5))
        row.tap()
        openEditing(in: app)
        XCTAssertEqual(try formField("product-form-price", in: app).value as? String, "0")
        XCTAssertEqual(try formField("product-form-calories", in: app).value as? String, "0")
    }

    @MainActor
    func testOptionalEditingCancelAndClearLastNutrient() throws {
        let app = makeApplication()
        app.launch()
        try registerAndOpenDetail(name: "Clear", type: "Type", in: app)
        openEditing(in: app)
        try replaceFormValue("0", field: "product-form-price", in: app)
        try replaceFormValue("0", field: "product-form-calories", in: app)
        try replaceFormValue("100", field: "product-form-basis-amount", in: app)
        try replaceFormValue("g", field: "product-form-basis-unit", in: app)
        app.buttons["product-form-save"].tap()
        openEditing(in: app)
        try replaceFormValue("398", field: "product-form-price", in: app)
        try replaceFormValue("1.23", field: "product-form-calories", in: app)
        app.buttons["product-form-cancel"].tap()
        openEditing(in: app)
        XCTAssertEqual(try formField("product-form-price", in: app).value as? String, "0")
        XCTAssertEqual(try formField("product-form-calories", in: app).value as? String, "0")

        // 最後の栄養素だけ消し、欄に残った基準が保存されないことを再編集で確かめる。
        try replaceFormValue("", field: "product-form-price", in: app)
        try replaceFormValue("", field: "product-form-calories", in: app)
        app.buttons["product-form-save"].tap()
        openEditing(in: app)
        try assertBlankOptionalField("product-form-price", in: app)
        try assertBlankOptionalField("product-form-calories", in: app)
        try assertBlankOptionalField("product-form-basis-amount", in: app, searchFromTopIfMissing: false)
        try assertBlankOptionalField("product-form-basis-unit", in: app)
    }
}

private enum FormInputFailure: Error {
    case unavailable
}

@MainActor
extension XCTestCase {
    @MainActor
    fileprivate func detailElement(_ identifier: String, in app: XCUIApplication) throws -> XCUIElement {
        let element = app.descendants(matching: .any)[identifier]
        for _ in 0..<24 {
            let safeFrame = try formInteractionFrame(in: app)
            if element.exists, safeFrame.contains(element.frame), element.isHittable {
                return element
            }

            scrollForm(towardTop: false, within: safeFrame, in: app)
        }

        XCTFail("商品詳細の項目を操作できない: \(identifier)")
        throw FormInputFailure.unavailable
    }

    @MainActor
    fileprivate func formField(
        _ identifier: String, in app: XCUIApplication, searchFromTopIfMissing: Bool = true
    ) throws -> XCUIElement {
        let field = app.textFields[identifier]
        // 欄の方向が不明なときだけ上端へ戻してから探す。
        if searchFromTopIfMissing, !field.exists {
            for _ in 0..<12 {
                if field.exists {
                    break
                }

                let safeFrame = try formInteractionFrame(in: app)
                scrollForm(towardTop: true, within: safeFrame, in: app)
            }
        }

        for _ in 0..<24 {
            let safeFrame = try formInteractionFrame(in: app)
            if field.exists {
                let frame = field.frame
                if !frame.isEmpty, safeFrame.contains(frame), field.isHittable {
                    return field
                }

                scrollForm(towardTop: frame.minY < safeFrame.minY, within: safeFrame, in: app)
            } else {
                scrollForm(towardTop: false, within: safeFrame, in: app)
            }
        }

        let safeFrame = try formInteractionFrame(in: app)
        XCTFail("入力欄を操作できない: \(identifier)、欄: \(field.frame)、操作領域: \(safeFrame)")
        throw FormInputFailure.unavailable
    }

    @MainActor
    fileprivate func formInteractionFrame(in app: XCUIApplication) throws -> CGRect {
        // キーボードの予測変換バーも CollectionView として別ウィンドウに現れるため、アプリのウィンドウに限定する。
        let form = app.windows.firstMatch.collectionViews.firstMatch
        // 画面遷移の途中では一覧のスナップショットがまだ無いことがある。
        if !form.exists {
            _ = form.waitForExistence(timeout: 10)
        }
        let frame = form.frame.intersection(app.frame)
        let navigationBar = app.navigationBars.firstMatch
        let top = max(frame.minY, navigationBar.frame.maxY) + 12
        var bottom = frame.maxY - 12
        let keyboard = app.keyboards.firstMatch
        if keyboard.exists, keyboard.frame.intersects(frame) {
            bottom = min(bottom, keyboard.frame.minY - 12)
        }

        let safeFrame = CGRect(x: frame.minX + 12, y: top, width: frame.width - 24, height: bottom - top)
        guard !frame.isNull, safeFrame.width > 24, safeFrame.height > 80 else {
            XCTFail("フォームの操作領域を確保できない: フォーム \(frame)、操作領域 \(safeFrame)")
            throw FormInputFailure.unavailable
        }

        return safeFrame
    }

    @MainActor
    fileprivate func scrollForm(towardTop: Bool, within safeFrame: CGRect, in app: XCUIApplication) {
        // 呼び出し側が同じ反復で取得した操作領域を使い、要素ツリーの再取得を省く。
        let distance = min(safeFrame.height * 0.35, 140)
        let offset = towardTop ? distance : -distance
        let origin = app.coordinate(withNormalizedOffset: .zero)
        // 文字列の選択を始めないよう、入力欄の右側の余白から短くドラッグする。
        let x = safeFrame.maxX - 4 - app.frame.minX
        let start = origin.withOffset(CGVector(dx: x, dy: safeFrame.midY - offset / 2 - app.frame.minY))
        let end = origin.withOffset(CGVector(dx: x, dy: safeFrame.midY + offset / 2 - app.frame.minY))
        start.press(forDuration: 0.01, thenDragTo: end)
    }

    @MainActor
    fileprivate func assertBlankOptionalField(
        _ identifier: String, in app: XCUIApplication, searchFromTopIfMissing: Bool = true
    ) throws {
        let field = try formField(identifier, in: app, searchFromTopIfMissing: searchFromTopIfMissing)
        let value = try XCTUnwrap(field.value as? String)
        XCTAssertTrue(["", field.placeholderValue ?? ""].contains(value))
    }

    @MainActor
    fileprivate func registerAndOpenDetail(name: String, type: String, in app: XCUIApplication) throws {
        openRegistration(in: app)
        try enterProduct(name: name, type: type, in: app)
        app.buttons["product-form-save"].tap()
        let row = productRow(name: name, type: type, in: app)
        XCTAssertTrue(row.appears(within: 5))
        row.tap()
        assertDetail(name: name, type: type, in: app)
    }

    @MainActor
    fileprivate func openEditing(in app: XCUIApplication) {
        let detail = app.navigationBars["商品詳細"]
        XCTAssertTrue(detail.appears(within: 5))
        let edit = detail.buttons["product-detail-edit"]
        _ = edit.satisfies(NSPredicate(format: "isHittable == true"), within: 5)
        XCTAssertTrue(edit.isHittable)
        edit.tap()
        XCTAssertTrue(app.navigationBars["商品編集"].appears(within: 5))
        XCTAssertTrue(app.textFields["product-form-name"].appears(within: 5))
    }

    @MainActor
    fileprivate func assertForm(name: String, type: String, in app: XCUIApplication) {
        XCTAssertEqual(app.textFields["product-form-name"].value as? String, name)
        XCTAssertEqual(app.textFields["product-form-type"].value as? String, type)
    }

    @MainActor
    fileprivate func assertDetail(name: String, type: String, in app: XCUIApplication) {
        XCTAssertTrue(app.navigationBars["商品詳細"].appears(within: 5))
        let nameRow = app.descendants(matching: .any)["product-detail-name"]
        let typeRow = app.descendants(matching: .any)["product-detail-type"]
        XCTAssertTrue(nameRow.appears(within: 5))
        // 保存・取消の直後は前の値の行が残ることがあるため、期待する表示まで待つ。
        _ = nameRow.satisfies(NSPredicate(format: "label == %@", "名前、\(name)"), within: 5)
        _ = typeRow.satisfies(NSPredicate(format: "label == %@", "種類、\(type)"), within: 5)
        XCTAssertEqual(nameRow.label, "名前、\(name)")
        XCTAssertEqual(typeRow.label, "種類、\(type)")
    }

    @MainActor
    fileprivate func replaceFormValue(_ value: String, field: String, in app: XCUIApplication) throws {
        var focusedField: XCUIElement?
        var inputReady = false
        let keyboard = app.keyboards.firstMatch
        let hasFocus = NSPredicate(format: "hasKeyboardFocus == true")
        // タップ後に現れるキーボードで領域が変わるため、改めて欄全体を確認する。
        for _ in 0..<3 {
            let candidate = try formField(field, in: app)
            candidate.coordinate(withNormalizedOffset: CGVector(dx: 0.98, dy: 0.5)).tap()
            // 前の欄のキーボードが残るため、この欄へフォーカスが移るまで待つ。拾わなければ再タップする。
            guard candidate.satisfies(hasFocus, within: 5), keyboard.appears(within: 5) else {
                continue
            }
            inputReady = true

            let safeFrame = try formInteractionFrame(in: app)
            if safeFrame.contains(candidate.frame), candidate.isHittable {
                focusedField = candidate
                break
            }
        }

        if !inputReady {
            XCTFail("入力欄にフォーカスが移らない、またはキーボードが表示されない: \(field)")
            throw FormInputFailure.unavailable
        }
        let textField = try XCTUnwrap(focusedField, "フォーカス後に入力欄全体を操作できない: \(field)")
        let current = try XCTUnwrap(textField.value as? String)
        let content = current == textField.placeholderValue ? "" : current
        if !content.isEmpty {
            textField.typeText(String(repeating: XCUIKeyboardKey.delete.rawValue, count: content.count))
        }
        try waitForFormValue("", field: textField)

        if value.isEmpty {
            return
        }

        textField.typeText(value)
        try waitForFormValue(value, field: textField)
    }

    @MainActor
    fileprivate func waitForFormValue(_ value: String, field: XCUIElement) throws {
        let expected = value.isEmpty ? ["", field.placeholderValue ?? ""] : [value]
        if field.satisfies(NSPredicate(format: "value IN %@", expected as NSArray), within: 5) {
            return
        }

        // タイムアウト直前の反映を、診断にも使う同じスナップショットで最後に確認する。
        let actual = field.value as? String
        if let actual, expected.contains(actual) {
            return
        }

        XCTFail("入力値が反映されない: \(field.identifier)、期待: \(value)、実際: \(String(describing: actual))")
        throw FormInputFailure.unavailable
    }

    @MainActor
    fileprivate func makeApplication() -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments = ["--ui-test-store-id", UUID().uuidString]
        return app
    }

    @MainActor
    fileprivate func openRegistration(in app: XCUIApplication) {
        let productList = app.navigationBars["商品一覧"]
        XCTAssertTrue(productList.appears(within: 5))
        let registerButton = productList.buttons["product-list-register"]
        _ = registerButton.satisfies(NSPredicate(format: "isHittable == true"), within: 5)
        XCTAssertTrue(registerButton.isHittable)
        registerButton.tap()
        XCTAssertTrue(app.navigationBars["商品登録"].appears(within: 5))
        XCTAssertTrue(app.textFields["product-form-name"].appears(within: 5))
    }

    @MainActor
    fileprivate func enterProduct(name: String, type: String, in app: XCUIApplication) throws {
        try replaceFormValue(name, field: "product-form-name", in: app)
        try replaceFormValue(type, field: "product-form-type", in: app)
    }

    @MainActor
    fileprivate func assertBlankForm(in app: XCUIApplication) throws {
        let name = try XCTUnwrap(app.textFields["product-form-name"].value as? String)
        let type = try XCTUnwrap(app.textFields["product-form-type"].value as? String)

        // 未入力欄のvalueはOSにより空文字かプレースホルダーになる。
        XCTAssertTrue(["", "名前"].contains(name))
        XCTAssertTrue(["", "種類"].contains(type))
        XCTAssertFalse(app.staticTexts["product-form-name-error"].exists)
    }

    @MainActor
    fileprivate func productRow(name: String, type: String, unopened: Int = 0, in app: XCUIApplication) -> XCUIElement {
        let label = "商品名、\(name)、種類、\(type)、未開封、\(unopened)本、使用中、0本"
        return app.descendants(matching: .any).matching(NSPredicate(format: "label == %@", label)).firstMatch
    }
}

@MainActor
extension XCUIElement {
    // 待機 API は条件が既に満たされていても初回評価まで約1秒かかるため、先に現在の状態を確かめる。
    fileprivate func appears(within timeout: TimeInterval) -> Bool {
        exists || waitForExistence(timeout: timeout)
    }

    fileprivate func disappears(within timeout: TimeInterval) -> Bool {
        !exists || waitForNonExistence(timeout: timeout)
    }

    fileprivate func satisfies(_ predicate: NSPredicate, within timeout: TimeInterval) -> Bool {
        if predicate.evaluate(with: self) {
            return true
        }

        let expectation = XCTNSPredicateExpectation(predicate: predicate, object: self)
        return XCTWaiter.wait(for: [expectation], timeout: timeout) == .completed
    }
}
