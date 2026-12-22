import XCTest

/// A new phone, Setup, subscriptions and the bank import.
final class SetupUITests: AppUITestCase {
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
