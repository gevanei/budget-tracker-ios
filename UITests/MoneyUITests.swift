import XCTest

/// Paying, logging and what is behind each row.
final class MoneyUITests: AppUITestCase {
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
        tap(app.buttons["Pets"].firstMatch, "Pets")
        shot("add-purchase")
        app.navigationBars.buttons["Save"].tap()
        app.tabBars.buttons["Activity"].tap()
        see(text("Today"), "today's entries")
        see(button("Pets", "$12"), "the purchase on Activity")

        tap(app.buttons["Log a transaction"], "the plus button")
        type("9.10")
        tap(app.buttons["Household"].firstMatch, "Household")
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
}
