import XCTest

/// Runs against an empty in-memory store (`-uiTesting`) with a small made-up
/// ledger (`-seedFinance`, see `UITestSeed`): Kira, Market, Yemek and Maaş,
/// three expenses, a salary and a ticket paid for Bora this month, a rent
/// template due today, and an Aidat template paused three months ago.
final class FinanceUITests: XCTestCase {
    private var app: XCUIApplication!

    override func setUp() {
        continueAfterFailure = false
        app = XCUIApplication()
        app.launchArguments = ["-uiTesting", "-seedFinance"]
        app.launch()
        XCTAssertTrue(app.buttons["add-entry"].waitForExistence(timeout: 5))
    }

    private func row(_ note: String) -> XCUIElement {
        app.descendants(matching: .any).matching(identifier: "entry-row-\(note)").firstMatch
    }

    private func fill(amount: String, note: String, category: String) {
        let field = app.textFields["amount-field"]
        XCTAssertTrue(field.waitForExistence(timeout: 2))
        field.typeText(amount)
        let noteField = app.textFields["note-field"]
        noteField.tap()
        noteField.typeText(note)
        app.buttons["category-picker"].tap()
        app.buttons[category].firstMatch.tap()
    }

    func testAddExpenseShowsInListAndTable() {
        app.buttons["add-entry"].tap()
        fill(amount: "64,5", note: "Fırın", category: "Market")
        app.buttons["save-entry"].tap()
        XCTAssertTrue(row("Fırın").waitForExistence(timeout: 2))
        app.buttons["Aylık tablo"].tap()
        let group = app.buttons["group-Günlük"]
        XCTAssertTrue(group.waitForExistence(timeout: 2))
        // The row can sit behind the tab bar and its accessory, where a tap is lost.
        app.swipeUp()
        group.tap()
        XCTAssertTrue(app.staticTexts["909,70 TL"].waitForExistence(timeout: 2), "Market: 845,20 + 64,50")
    }

    /// A chip under the amount picks its category: amount, one tap, Kaydet.
    func testCategoryChipPicksTheCategory() {
        app.buttons["add-entry"].tap()
        let field = app.textFields["amount-field"]
        XCTAssertTrue(field.waitForExistence(timeout: 2))
        field.typeText("42")
        XCTAssertFalse(app.buttons["save-entry"].isEnabled, "no category yet")
        app.buttons["category-chip-Market"].tap()
        XCTAssertTrue(app.buttons["save-entry"].isEnabled)
        app.buttons["save-entry"].tap()
        XCTAssertTrue(row("").waitForExistence(timeout: 2), "saved without a description")
    }

    /// Groups start closed; a tap shows their categories and a second hides them.
    func testTableGroupsOpenOnTap() {
        app.buttons["Aylık tablo"].tap()
        XCTAssertTrue(app.descendants(matching: .any)["month-net"].waitForExistence(timeout: 2))
        let group = app.buttons["group-Günlük"]
        XCTAssertTrue(group.waitForExistence(timeout: 2))
        // The row can sit behind the tab bar and its accessory, where a tap is lost.
        app.swipeUp()
        let market = app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Market'")).firstMatch
        XCTAssertFalse(market.exists, "closed at first")
        group.tap()
        XCTAssertTrue(market.waitForExistence(timeout: 2))
        group.tap()
        XCTAssertFalse(market.waitForExistence(timeout: 1))
    }

    /// The year table's month opens that month's table.
    func testYearTableOpensTheMonth() {
        app.buttons["Özet"].tap()
        let row = app.buttons[Self.yearRowID(0)]
        for _ in 0..<4 where !row.isHittable { app.swipeUp() }
        row.tap()
        XCTAssertTrue(app.staticTexts[Self.monthTitle(0)].waitForExistence(timeout: 2))
        XCTAssertTrue(app.descendants(matching: .any)["month-net"].exists)
    }

    func testSaveAndNewKeepsTheFormOpen() {
        app.buttons["add-entry"].tap()
        fill(amount: "10", note: "Simit", category: "Yemek")
        app.buttons["save-and-new"].tap()
        fill(amount: "20", note: "Çay", category: "Yemek")
        app.buttons["save-and-new"].tap()
        XCTAssertEqual(app.textFields["amount-field"].value as? String, "0")
        app.swipeUp()
        XCTAssertTrue(app.staticTexts["Az önce eklenenler"].waitForExistence(timeout: 2))
        XCTAssertTrue(app.staticTexts["Simit"].exists)
        XCTAssertTrue(app.staticTexts["Çay"].exists)
        app.buttons["Vazgeç"].tap()
        XCTAssertTrue(row("Çay").waitForExistence(timeout: 2))
    }

    func testThreeInstallmentsSpreadOverThreeMonths() {
        app.buttons["add-entry"].tap()
        fill(amount: "300", note: "Sandalye", category: "Market")
        // The row's own switch, not the row: a tap on the row's middle misses it.
        app.switches["installment-toggle"].switches.firstMatch.tap()
        app.swipeUp()
        XCTAssertTrue(app.staticTexts.containing(NSPredicate(format: "label BEGINSWITH '3 × 100,00 TL'")).firstMatch.exists)
        app.buttons["save-entry"].tap()
        XCTAssertTrue(row("Sandalye 1/3").waitForExistence(timeout: 2))
        app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Planlanan'")).firstMatch.tap()
        XCTAssertTrue(row("Sandalye 3/3").waitForExistence(timeout: 2))
    }

    func testApprovingATemplateClearsIt() {
        XCTAssertTrue(app.staticTexts["pending-header"].waitForExistence(timeout: 2))
        app.buttons["approve-Kira"].tap()
        XCTAssertFalse(app.staticTexts["pending-header"].waitForExistence(timeout: 1))
        XCTAssertTrue(row("Kira").waitForExistence(timeout: 2))
    }

    func testSwipeToDelete() {
        let entry = row("Semt Pazarı")
        XCTAssertTrue(entry.waitForExistence(timeout: 2))
        entry.swipeLeft()
        app.buttons["Sil"].firstMatch.tap()
        let confirm = app.buttons.matching(identifier: "Sil").element(boundBy: 0)
        XCTAssertTrue(confirm.waitForExistence(timeout: 2))
        confirm.tap()
        XCTAssertFalse(entry.waitForExistence(timeout: 1))
    }

    /// Back goes back and forward goes forward, on both month screens — a
    /// tap on a List row used to fire both chevrons at once.
    func testMonthSwitcherMovesOneMonthEachWay() {
        for screen in ["Özet", "Aylık tablo"] {
            app.buttons[screen].tap()
            XCTAssertTrue(app.staticTexts[Self.monthTitle(0)].waitForExistence(timeout: 2), screen)
            app.buttons["Önceki ay"].tap()
            XCTAssertTrue(app.staticTexts[Self.monthTitle(-1)].waitForExistence(timeout: 2), screen)
            app.buttons["Önceki ay"].tap()
            XCTAssertTrue(app.staticTexts[Self.monthTitle(-2)].waitForExistence(timeout: 2), screen)
            app.buttons["Sonraki ay"].tap()
            XCTAssertTrue(app.staticTexts[Self.monthTitle(-1)].waitForExistence(timeout: 2), screen)
            app.buttons["Sonraki ay"].tap()
            XCTAssertTrue(app.staticTexts[Self.monthTitle(0)].waitForExistence(timeout: 2), screen)
            XCTAssertFalse(app.buttons["Sonraki ay"].isEnabled, "\(screen): nothing planned after this month")
        }
    }

    /// A scope picked in the search goes away with the search: nothing stays
    /// filtered with nothing on screen saying so.
    func testClosingTheSearchDropsItsScope() {
        XCTAssertTrue(row("Köşe Kafe").waitForExistence(timeout: 2))
        app.searchFields.firstMatch.tap()
        app.buttons["Gelirler"].tap()
        XCTAssertTrue(row("Acme").waitForExistence(timeout: 2))
        XCTAssertFalse(row("Köşe Kafe").exists)
        app.buttons["Kapat"].tap()
        XCTAssertTrue(row("Köşe Kafe").waitForExistence(timeout: 2))
        XCTAssertTrue(app.staticTexts["pending-header"].exists)
    }

    /// The table's receivables link lists the receivables, not the whole month.
    func testTableReceivablesLinkShowsOnlyReceivables() {
        app.buttons["Aylık tablo"].tap()
        let link = app.buttons["1 alacak hareketi gelir ve gidere girmedi"]
        for _ in 0..<4 where !link.isHittable { app.swipeUp() }
        link.tap()
        XCTAssertTrue(row("Konser Bileti").waitForExistence(timeout: 2))
        XCTAssertFalse(row("Köşe Kafe").exists)
    }

    /// Switching a template from Gider to Gelir drops the expense category
    /// instead of keeping it hidden behind a save that fails.
    func testTemplateKindSwitchClearsTheCategory() {
        app.buttons["Ayarlar"].tap()
        app.buttons["Tekrarlayan hareketler"].tap()
        app.buttons["Ekle"].tap()
        let title = app.textFields["Ad, örneğin Kira"]
        XCTAssertTrue(title.waitForExistence(timeout: 2))
        title.tap()
        title.typeText("Aidat")
        let picker = app.buttons["template-category"]
        picker.tap()
        app.buttons["Market"].firstMatch.tap()
        XCTAssertTrue(app.buttons["Kaydet"].isEnabled)
        app.buttons["Gelir"].tap()
        XCTAssertTrue(picker.label.contains("Seç"), picker.label)
        XCTAssertFalse(app.buttons["Kaydet"].isEnabled)
        picker.tap()
        app.buttons["Maaş"].firstMatch.tap()
        XCTAssertTrue(app.buttons["Kaydet"].isEnabled)
    }

    /// "year-row-2026-09" for this month plus `offset`.
    private static func yearRowID(_ offset: Int) -> String {
        let date = Calendar.current.date(byAdding: .month, value: offset, to: .now)!
        let parts = Calendar.current.dateComponents([.year, .month], from: date)
        return String(format: "year-row-%04d-%02d", parts.year!, parts.month!)
    }

    /// "Eylül 2026" for this month plus `offset`.
    private static func monthTitle(_ offset: Int) -> String {
        let months = ["Ocak", "Şubat", "Mart", "Nisan", "Mayıs", "Haziran", "Temmuz", "Ağustos", "Eylül", "Ekim", "Kasım", "Aralık"]
        let date = Calendar.current.date(byAdding: .month, value: offset, to: .now)!
        let parts = Calendar.current.dateComponents([.year, .month], from: date)
        return "\(months[parts.month! - 1]) \(parts.year!)"
    }

    // MARK: Found in review

    /// Kira has no entries, only the template due today: it cannot be deleted.
    func testACategoryATemplateUsesIsNotDeleted() {
        app.buttons["Ayarlar"].tap()
        app.buttons["Kategoriler"].tap()
        let rent = app.cells.containing(.staticText, identifier: "Kira").firstMatch
        XCTAssertTrue(rent.waitForExistence(timeout: 2))
        rent.swipeLeft()
        app.buttons["Sil"].tap()
        XCTAssertTrue(app.alerts["Yapılamadı"].waitForExistence(timeout: 2))
        XCTAssertTrue(app.alerts["Yapılamadı"].staticTexts.containing(NSPredicate(format: "label CONTAINS 'kullanılıyor'")).firstMatch.exists)
        app.alerts["Yapılamadı"].buttons["Tamam"].tap()
        XCTAssertTrue(rent.exists)
    }

    /// Aidat sat paused for three months: back on, it asks for this month only.
    func testATemplateBackFromAPauseAsksForThisMonthOnly() {
        XCTAssertEqual(app.buttons.matching(identifier: "approve-Aidat").count, 0)
        app.buttons["Ayarlar"].tap()
        app.buttons["Tekrarlayan hareketler"].tap()
        let dues = app.buttons.containing(.staticText, identifier: "Aidat").firstMatch
        XCTAssertTrue(dues.waitForExistence(timeout: 2))
        dues.tap()
        let active = app.switches["Etkin"]
        XCTAssertTrue(active.waitForExistence(timeout: 2))
        active.switches.firstMatch.tap()
        app.buttons["Kaydet"].tap()
        app.tabBars.buttons["Hareketler"].tap()
        XCTAssertTrue(app.buttons["approve-Aidat"].waitForExistence(timeout: 2))
        XCTAssertEqual(app.buttons.matching(identifier: "approve-Aidat").count, 1)
    }
}
