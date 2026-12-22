import XCTest

/// Taps through the app the way a person would, on the made-up sample budget with the day pinned to
/// 12 December 2026. The arithmetic is covered in `Tests`; these check that the buttons, dialogs and sheets
/// lead where they say.
final class AppUITests: XCTestCase {
    private var app: XCUIApplication!

    private static let fixtures = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
        .appendingPathComponent("Tests/Fixtures")
    private static let shots = URL(fileURLWithPath: "/tmp/bt-ui")

    override func setUp() {
        continueAfterFailure = false
        try? FileManager.default.createDirectory(at: Self.shots, withIntermediateDirectories: true)
    }

    override func tearDown() {
        if (testRun?.failureCount ?? 0) > 0 { shot("failed-" + name.filter { $0.isLetter }) }
    }

    // MARK: Helpers

    private func launch(tab: String = "home", tool: String = "none", demo: String? = nil, extra: [String: String] = [:]) {
        app = XCUIApplication()
        app.launchEnvironment = ["BT_DEMO": demo ?? Self.fixtures.appendingPathComponent("sample.json").path,
                                 "BT_TODAY": "2026-12-12", "BT_TAB": tab, "BT_TOOL": tool].merging(extra) { $1 }
        app.launch()
    }

    private func shot(_ name: String) {
        let picture = XCUIScreen.main.screenshot()
        try? picture.pngRepresentation.write(to: Self.shots.appendingPathComponent("\(name).png"))
    }

    /// A button whose label holds every one of these texts.
    private func button(_ parts: String..., in root: XCUIElement? = nil) -> XCUIElement {
        let all = NSCompoundPredicate(andPredicateWithSubpredicates: parts.map { NSPredicate(format: "label CONTAINS %@", $0) })
        return (root ?? app).buttons.matching(all).firstMatch
    }

    private func text(_ part: String) -> XCUIElement {
        app.staticTexts.matching(NSPredicate(format: "label CONTAINS %@", part)).firstMatch
    }

    @discardableResult
    private func see(_ e: XCUIElement, _ what: String, file: StaticString = #filePath, line: UInt = #line) -> XCUIElement {
        XCTAssertTrue(e.waitForExistence(timeout: 10), "not on screen: \(what)", file: file, line: line)
        return e
    }

    /// Scrolls to it. Long lists only make the rows that are near the screen, so it may not exist at first.
    private func bring(_ e: XCUIElement) {
        _ = e.waitForExistence(timeout: 4)
        for _ in 0..<24 {
            guard e.exists else {
                app.swipeUp()
                continue
            }
            let clearOfTabBar = e.frame.maxY < app.frame.maxY - 90
            if e.isHittable && clearOfTabBar { return }
            if e.frame.midY < app.frame.midY { app.swipeDown(velocity: .slow) } else { app.swipeUp(velocity: .slow) }
        }
    }

    private func tap(_ e: XCUIElement, _ what: String, file: StaticString = #filePath, line: UInt = #line) {
        bring(e)
        see(e, what, file: file, line: line).tap()
    }

    /// A switch in a row answers at its end, not in its middle.
    private func flip(_ name: String, file: StaticString = #filePath, line: UInt = #line) {
        let e = app.switches[name].firstMatch
        bring(e)
        see(e, name, file: file, line: line).coordinate(withNormalizedOffset: CGVector(dx: 0.93, dy: 0.5)).tap()
    }

    private func type(_ value: String) {
        let amount = see(app.textFields.firstMatch, "the amount")
        amount.tap()
        amount.typeText(value)
    }

    /// The number box on the sheet or screen in front.
    private var amountBox: XCUIElement {
        app.textFields.matching(NSPredicate(format: "placeholderValue == '0'")).firstMatch
    }

    /// Taps something that must not be scrolled for, such as a choice in a dialog.
    private func choose(_ label: String, file: StaticString = #filePath, line: UInt = #line) {
        see(button(label), label, file: file, line: line).tap()
    }

    private func replace(_ field: XCUIElement, with value: String) {
        field.tap()
        field.coordinate(withNormalizedOffset: CGVector(dx: 0.98, dy: 0.5)).tap()
        let old = (field.value as? String) ?? ""
        field.typeText(String(repeating: XCUIKeyboardKey.delete.rawValue, count: old.count + 1) + value)
    }

    // MARK: Bills

    func testPayingEarlyAndUndoingIt() {
        launch(tab: "tools", tool: "bills")
        tap(button("Car Insurance: Paid early"), "the circle at the end of Car Insurance")
        see(button("Car Insurance", "paid today"), "Car Insurance as paid today")
        shot("bills-paid-early")
        tap(button("Car Insurance", "paid today"), "the Car Insurance row")
        see(button("Change the amount or the date"), "the choices for a paid bill")
        shot("bills-choices")
        choose("Undo, and let it count on its day")
        see(button("Car Insurance", "counts itself"), "Car Insurance counting itself again")
    }

    func testADifferentAmountAndASkip() {
        launch(tab: "tools", tool: "bills")
        tap(button("Internet", "paid"), "the Internet row")
        choose("It was a different amount")
        let amount = see(app.textFields.firstMatch, "the amount")
        replace(amount, with: "74.50")
        see(text("so it is counted once"), "the note about counting once")
        shot("add-different-amount")
        app.navigationBars.buttons["Save"].tap()
        see(button("Internet", "$74"), "Internet at the new amount")
        tap(button("Phone", "paid"), "the Phone row")
        choose("Skip this one")
        see(button("Phone", "skipped"), "Phone as skipped")
        tap(button("Phone", "skipped"), "the skipped row")
        choose("Undo the skip")
        see(button("Phone", "paid today"), "Phone counted again")
    }

    func testASubscriptionChargeCanBeSkippedFromTheBillsList() {
        launch(tab: "tools", tool: "bills")
        tap(button("Cloud storage", "counts itself"), "the Cloud storage charge")
        choose("Skip this one")
        see(button("Cloud storage", "skipped"), "the charge as skipped")
    }

    // MARK: Logging

    func testLoggingAPurchaseAndARefund() {
        launch()
        tap(app.buttons["Log a transaction"], "the plus button")
        type("12.34")
        tap(button("Pets"), "Pets")
        shot("add-purchase")
        app.navigationBars.buttons["Save"].tap()
        app.tabBars.buttons["Activity"].tap()
        see(text("Today"), "today's entries")
        see(button("Pets", "$12"), "the purchase on Activity")

        tap(app.buttons["Log a transaction"], "the plus button")
        type("9.10")
        tap(button("Household"), "Household")
        flip("This is a refund")
        shot("add-refund")
        app.navigationBars.buttons["Save"].tap()
        see(button("Household", "+$9"), "the refund on Activity")
        shot("activity-refund")
        tap(button("Household", "+$9"), "the refund")
        tap(app.buttons["Delete this entry"], "the delete button")
        choose("Delete it")
        XCTAssertTrue(button("Household", "+$9").waitForNonExistence(timeout: 10))
    }

    func testAnEarlyPaymentLoggedWithThePlusButtonIsTheBill() {
        launch(extra: ["BT_SHEET": "add", "BT_PICK": "Car Insurance"])
        see(text("so it is counted once"), "the note about counting once")
        app.navigationBars.buttons["Save"].tap()
        app.tabBars.buttons["Activity"].tap()
        see(button("Car Insurance", "for Tuesday"), "the entry with the date it is for")
    }

    // MARK: Home and Plan

    func testRowsOpenWhatIsBehindThem() {
        launch()
        tap(button("Car Insurance", "due"), "Car Insurance in Coming up")
        see(button("Paid early, today"), "the choices")
        shot("home-choices")
        choose("Paid early, today")
        XCTAssertTrue(button("Car Insurance", "due Tuesday").waitForNonExistence(timeout: 10))
        tap(button("Groceries"), "the Groceries tile")
        see(app.navigationBars["Groceries"], "the Groceries sheet")
        shot("line-sheet")
        app.navigationBars["Groceries"].buttons["Done"].tap()
        app.tabBars.buttons["Plan"].tap()
        tap(button("Rent / Mortgage"), "Rent on Plan")
        see(app.navigationBars["Rent / Mortgage"], "the Rent sheet")
        shot("line-sheet-rent")
        app.navigationBars["Rent / Mortgage"].buttons["Done"].tap()
        app.tabBars.buttons["Home"].tap()
        tap(button("All bills"), "the link to the Bills list")
        see(app.navigationBars["Bills"], "the Bills list")
    }

    func testANewPhoneStartsAtSetup() {
        launch(demo: "new")
        see(text("See what is left to spend"), "the welcome")
        shot("new-home")
        app.buttons["Open Setup"].tap()
        see(app.navigationBars["Setup"], "Setup")
        tap(button("Paycheck 1"), "Paycheck 1")
        let amount = see(amountBox, "the amount")
        amount.tap()
        amount.typeText("2400")
        shot("new-paycheck")
        see(app.buttons["Done"].firstMatch, "the Done key")
        XCTAssertEqual(app.buttons.matching(identifier: "Done").count, 1, "one Done key over the number pad")
        app.buttons["Done"].firstMatch.tap()
        app.tabBars.buttons["Home"].tap()
        see(text("LEFT TO SPEND"), "the big number")
        shot("new-home-after")
    }

    // MARK: Setup

    func testMovingABillToAnotherDay() {
        launch(tab: "setup")
        tap(button("Phone"), "Phone on Setup")
        choose("Move it to other days")
        tap(button("Day of the month"), "the day")
        see(app.buttons["15"].firstMatch, "the 15th").tap()
        see(text("The last one on the old days is Dec 12. Then Jan 15"), "what will happen")
        shot("setup-move")
        app.navigationBars["Move it to other days"].buttons["Save"].tap()
        see(text("Monthly on the 12th, counted itself"), "the earlier days")
        shot("setup-moved")
    }

    func testChangingAnAmountAndWhoCountsIt() {
        launch(tab: "setup")
        tap(button("Internet"), "Internet on Setup")
        choose("Change the amount")
        let amount = see(amountBox, "the new amount")
        replace(amount, with: "80")
        shot("setup-amount")
        app.navigationBars["Change the amount"].buttons["Save"].tap()
        see(text("From Dec 12, 2026"), "the change over time")
        flip("Counts itself")
        see(button("From now on I log it myself"), "the question")
        shot("setup-counts-itself")
        choose("From now on I log it myself")
        see(text("You log it yourself"), "the line as one you log")
    }

    func testAccountsCanBeRenamed() {
        launch(tab: "setup")
        tap(button("Accounts"), "Accounts")
        see(app.navigationBars["Accounts"], "the accounts")
        shot("accounts")
        tap(button("Checking"), "Checking")
        choose("Rename it")
        let field = see(app.alerts.textFields.firstMatch, "the name")
        replace(field, with: "Main bank")
        app.alerts.buttons["Save"].tap()
        see(button("Main bank"), "the new name")
    }

    // MARK: Subscriptions and the bank import

    func testANewSubscriptionPrice() {
        launch(tab: "tools", tool: "subs")
        tap(button("Video streaming"), "Video streaming")
        let amount = see(amountBox, "the price")
        replace(amount, with: "17.99")
        app.navigationBars["Subscription"].buttons["Save"].tap()
        see(button("It is $17.99 from"), "the question about the price")
        shot("subscription-price")
        choose("It is $17.99 from")
        see(button("Video streaming", "at $17.99"), "the new price said ahead of time")
        shot("subscriptions-new-price")
    }

    func testImportingABankFile() {
        launch(tab: "tools", tool: "import", extra: ["BT_IMPORT": Self.fixtures.appendingPathComponent("bank_sample.csv").path])
        see(text("Acme Streaming 8842"), "the first streaming row")
        let menu = app.buttons.matching(NSPredicate(format: "label CONTAINS 'Choose a category'")).firstMatch
        tap(menu, "the category menu")
        shot("import-menu")
        see(app.buttons["Subscriptions"].firstMatch, "Subscriptions in the menu").tap()
        see(text("Video streaming, in place of Dec 4"), "the charge it stands for")
        see(text("Music, in place of Dec 9"), "the second charge, filed with the first")
        shot("import-filed")
        choose("Add ")
        see(text("They are on the Activity tab"), "the message after adding")
        tap(button("Remembered merchants"), "the remembered merchants")
        see(app.navigationBars["Remembered merchants"], "the list of merchants")
        shot("merchants")
    }
}
