import XCTest

/// Every screen's own actions, on the same made-up ledger as `FinanceUITests`
/// (`-seedFinance`): balance 5.000 from the year's start, salary 40.000 on
/// the 1st, three expenses (Köşe Kafe 120,50 and 95,00, Semt Pazarı 845,20),
/// 300 paid for Bora, the Kira template due today. Today's balance is 43.639,30.
final class ScreenUITests: XCTestCase {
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

    private func tab(_ name: String) {
        app.tabBars.buttons[name].tap()
    }

    /// Replaces what a text field holds.
    private func replace(_ field: XCUIElement, with text: String) {
        field.tap()
        let old = (field.value as? String) ?? ""
        field.typeText(String(repeating: XCUIKeyboardKey.delete.rawValue, count: old.count + 2) + text)
    }

    /// The dialog's own button, not the form's button of the same name.
    private func confirm(_ title: String) {
        let sheet = app.sheets.firstMatch
        if sheet.waitForExistence(timeout: 1) {
            sheet.buttons[title].tap()
        } else {
            let matches = app.buttons.matching(identifier: title)
            matches.element(boundBy: matches.count - 1).tap()
        }
    }

    private func balance() -> String {
        tab("Özet")
        let balance = app.staticTexts["balance"]
        XCTAssertTrue(balance.waitForExistence(timeout: 2))
        return balance.label
    }

    // MARK: Hareketler and the form

    func testEditingAnEntryChangesItsAmount() {
        let entry = row("Semt Pazarı")
        XCTAssertTrue(entry.waitForExistence(timeout: 2))
        entry.tap()
        XCTAssertTrue(app.navigationBars["Düzenle"].waitForExistence(timeout: 2))
        replace(app.textFields["amount-field"], with: "900")
        app.buttons["save-entry"].tap()
        XCTAssertTrue(entry.waitForExistence(timeout: 2))
        XCTAssertTrue(entry.label.contains("900,00"), entry.label)
    }

    func testDeletingFromTheForm() {
        let entry = row("Acme")
        XCTAssertTrue(entry.waitForExistence(timeout: 2))
        entry.tap()
        let delete = app.buttons["Sil"]
        for _ in 0..<4 where !delete.isHittable { app.swipeUp() }
        delete.tap()
        confirm("Sil")
        XCTAssertFalse(entry.waitForExistence(timeout: 2))
    }

    func testAddingAnIncomeRaisesTheBalance() {
        app.buttons["add-entry"].tap()
        app.buttons["Gelir"].tap()
        let amount = app.textFields["amount-field"]
        amount.tap()
        amount.typeText("1500")
        app.buttons["category-chip-Maaş"].tap()
        let note = app.textFields["note-field"]
        note.tap()
        note.typeText("Prim")
        app.buttons["save-entry"].tap()
        XCTAssertTrue(row("Prim").waitForExistence(timeout: 2))
        XCTAssertEqual(balance(), "45.139,30 TL")
    }

    func testPaidForSomeoneThenRepaid() {
        app.buttons["add-entry"].tap()
        app.textFields["amount-field"].typeText("50")
        app.switches["Başkası için ödedim"].switches.firstMatch.tap()
        let person = app.textFields["Kim?"]
        XCTAssertTrue(person.waitForExistence(timeout: 2))
        person.tap()
        person.typeText("Can")
        let note = app.textFields["note-field"]
        note.tap()
        note.typeText("Kahve")
        app.buttons["save-entry"].tap()
        XCTAssertTrue(row("Kahve").waitForExistence(timeout: 2))

        tab("Ayarlar")
        app.buttons["Alacaklar"].tap()
        let bora = app.buttons.containing(.staticText, identifier: "Bora").firstMatch
        XCTAssertTrue(bora.waitForExistence(timeout: 2))
        XCTAssertTrue(app.staticTexts["Can"].exists)
        bora.swipeLeft()
        app.buttons["Geri ödendi"].tap()
        XCTAssertTrue(app.navigationBars["Bora geri ödedi"].waitForExistence(timeout: 2))
        app.buttons["Kaydet"].tap()
        XCTAssertFalse(bora.waitForExistence(timeout: 2))
        XCTAssertTrue(app.staticTexts["Can"].exists, "Can still owes")
    }

    func testSearchFindsADescriptionAnyWay() {
        XCTAssertTrue(row("Köşe Kafe").waitForExistence(timeout: 2))
        let search = app.searchFields.firstMatch
        search.tap()
        search.typeText("pazari")
        XCTAssertTrue(row("Semt Pazarı").waitForExistence(timeout: 2))
        XCTAssertFalse(row("Köşe Kafe").exists)
    }

    func testOpeningAPendingTemplateSkipsTheMonth() {
        let open = app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Kira'")).firstMatch
        XCTAssertTrue(open.waitForExistence(timeout: 2))
        open.tap()
        app.buttons["Bu ay atla"].tap()
        XCTAssertFalse(app.staticTexts["pending-header"].waitForExistence(timeout: 2))
        XCTAssertFalse(row("Kira").exists, "a skipped month adds nothing")
    }

    func testEditingTheWholePlanAddsAnInstallment() {
        app.buttons["add-entry"].tap()
        app.textFields["amount-field"].typeText("300")
        app.buttons["category-chip-Market"].tap()
        let note = app.textFields["note-field"]
        note.tap()
        note.typeText("Sandalye")
        app.switches["installment-toggle"].switches.firstMatch.tap()
        app.buttons["save-entry"].tap()
        let first = row("Sandalye 1/3")
        XCTAssertTrue(first.waitForExistence(timeout: 2))
        first.tap()
        app.buttons["Planın tamamı"].tap()
        let stepper = app.steppers.firstMatch
        for _ in 0..<4 where !stepper.isHittable { app.swipeUp() }
        stepper.buttons.element(boundBy: 1).tap()
        app.buttons["save-entry"].tap()
        XCTAssertTrue(row("Sandalye 1/4").waitForExistence(timeout: 2))
        app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Planlanan'")).firstMatch.tap()
        XCTAssertTrue(row("Sandalye 4/4").waitForExistence(timeout: 2))
    }

    /// The widget's + and the Control Center control open the form here.
    func testTheNewEntryLinkOpensTheForm() {
        app.open(URL(string: "moneytracker://new")!)
        let open = app.buttons["Open"]
        if open.waitForExistence(timeout: 2) { open.tap() }
        XCTAssertTrue(app.textFields["amount-field"].waitForExistence(timeout: 3))
        XCTAssertTrue(app.navigationBars["Yeni hareket"].exists)
    }

    // MARK: Aylık tablo and Özet

    func testACategoryOpensItsYear() {
        tab("Aylık tablo")
        let group = app.buttons["group-Günlük"]
        XCTAssertTrue(group.waitForExistence(timeout: 2))
        app.swipeUp()
        group.tap()
        let market = app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Market'")).firstMatch
        XCTAssertTrue(market.waitForExistence(timeout: 2))
        market.tap()
        XCTAssertTrue(app.navigationBars["Market"].waitForExistence(timeout: 2))
        let year = Calendar.current.component(.year, from: .now)
        XCTAssertTrue(app.staticTexts["\(year) toplamı"].exists)
        XCTAssertTrue(row("Semt Pazarı").exists)
    }

    func testReconcilingAddsTheInterest() {
        XCTAssertEqual(balance(), "43.639,30 TL")
        let reconcile = app.buttons["reconcile"]
        for _ in 0..<6 where !reconcile.isHittable { app.swipeUp() }
        reconcile.tap()
        let bank = app.textFields["Bankadaki toplam"]
        XCTAssertTrue(bank.waitForExistence(timeout: 2))
        bank.typeText("43700")
        let add = app.buttons["add-interest"]
        XCTAssertTrue(add.waitForExistence(timeout: 2))
        XCTAssertTrue(add.label.hasPrefix("60,70 TL"), add.label)
        add.tap()
        XCTAssertEqual(balance(), "43.700,00 TL")
    }

    // MARK: Ayarlar

    func testTheStartingBalanceMovesTheBalance() {
        tab("Ayarlar")
        app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Başlangıç bakiyesi'")).firstMatch.tap()
        let field = app.textFields.firstMatch
        XCTAssertTrue(field.waitForExistence(timeout: 2))
        replace(field, with: "6000")
        app.buttons["Kaydet"].tap()
        XCTAssertEqual(balance(), "44.639,30 TL")
    }

    func testANewCategoryIsOfferedInTheForm() {
        tab("Ayarlar")
        app.buttons["Kategoriler"].tap()
        app.buttons["Kategori ekle"].tap()
        let name = app.textFields["Ad"]
        XCTAssertTrue(name.waitForExistence(timeout: 2))
        name.tap()
        name.typeText("Kırtasiye")
        app.buttons["Ekle"].tap()
        XCTAssertTrue(app.staticTexts["Kırtasiye"].waitForExistence(timeout: 2))
        app.buttons["add-entry"].tap()
        XCTAssertTrue(app.buttons["category-chip-Kırtasiye"].waitForExistence(timeout: 2))
    }

    func testANewTemplateWaitsOnItsDay() {
        tab("Ayarlar")
        app.buttons["Tekrarlayan hareketler"].tap()
        app.buttons["Ekle"].tap()
        let title = app.textFields["Ad, örneğin Kira"]
        XCTAssertTrue(title.waitForExistence(timeout: 2))
        title.tap()
        title.typeText("İnternet")
        app.buttons["template-category"].tap()
        app.buttons["Market"].firstMatch.tap()
        let amount = app.textFields["Tutar (boşsa her ay sorulur)"]
        amount.tap()
        amount.typeText("400")
        app.buttons["Kaydet"].tap()
        XCTAssertTrue(app.buttons.containing(.staticText, identifier: "İnternet").firstMatch.waitForExistence(timeout: 2))
    }

    func testTheDataScreenOffersImportAndExport() {
        tab("Ayarlar")
        app.buttons["İçe ve dışa aktar"].tap()
        XCTAssertTrue(app.buttons["Dosyadan içe aktar"].waitForExistence(timeout: 2))
        XCTAssertTrue(app.buttons["Yedek dosyası oluştur"].exists)
        XCTAssertTrue(app.buttons["CSV olarak dışa aktar"].exists)
    }
}

/// A fresh install: no category yet, so no tabs, only the way to the first one.
final class FirstLaunchUITests: XCTestCase {
    func testTheFirstCategoryOpensTheApp() {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["-uiTesting"]
        app.launch()
        XCTAssertTrue(app.staticTexts["Henüz kategori yok"].waitForExistence(timeout: 5))
        XCTAssertFalse(app.buttons["add-entry"].exists)
        app.buttons["Kategori ekle"].tap()
        app.buttons["Kategori ekle"].firstMatch.tap()
        let name = app.textFields["Ad"]
        XCTAssertTrue(name.waitForExistence(timeout: 2))
        name.tap()
        name.typeText("Market")
        let group = app.textFields["Grup adı"]
        group.tap()
        group.typeText("Günlük")
        app.buttons["Ekle"].tap()
        XCTAssertTrue(app.buttons["add-entry"].waitForExistence(timeout: 3))
    }
}
