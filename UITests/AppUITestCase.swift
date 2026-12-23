import XCTest

/// What every UI test shares: the app on the made-up sample budget with the day pinned to 12 December 2026, and
/// ways to find, scroll to and tap things. The arithmetic is covered in `Tests`; the UI tests check that the
/// buttons, dialogs and sheets lead where they say. They are in two classes so CI can run both at the same time.
class AppUITestCase: XCTestCase {
    var app: XCUIApplication!

    static let fixtures = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
        .appendingPathComponent("Tests/Fixtures")
    static let shots = URL(fileURLWithPath: "/tmp/bt-ui")

    override func setUp() {
        continueAfterFailure = false
        try? FileManager.default.createDirectory(at: Self.shots, withIntermediateDirectories: true)
    }

    override func tearDown() {
        guard (testRun?.failureCount ?? 0) > 0 else { return }
        let file = "failed-" + name.filter { $0.isLetter }
        shot(file)
        // What was on the screen and which box was being typed in, for when the picture does not say why.
        try? app?.debugDescription.write(to: Self.shots.appendingPathComponent("\(file).txt"), atomically: true, encoding: .utf8)
    }

    // MARK: Helpers

    func launch(tab: String = "home", tool: String = "none", demo: String? = nil, extra: [String: String] = [:]) {
        app = XCUIApplication()
        app.launchEnvironment = ["BT_DEMO": demo ?? Self.fixtures.appendingPathComponent("sample.json").path,
                                 "BT_TODAY": "2026-12-12", "BT_TAB": tab, "BT_TOOL": tool].merging(extra) { $1 }
        app.launch()
    }

    func shot(_ name: String) {
        let picture = XCUIScreen.main.screenshot()
        try? picture.pngRepresentation.write(to: Self.shots.appendingPathComponent("\(name).png"))
    }

    /// A button whose label holds every one of these texts.
    func button(_ parts: String..., in root: XCUIElement? = nil) -> XCUIElement {
        let all = NSCompoundPredicate(andPredicateWithSubpredicates: parts.map { NSPredicate(format: "label CONTAINS %@", $0) })
        return (root ?? app).buttons.matching(all).firstMatch
    }

    func text(_ part: String) -> XCUIElement {
        app.staticTexts.matching(NSPredicate(format: "label CONTAINS %@", part)).firstMatch
    }

    @discardableResult
    func see(_ e: XCUIElement, _ what: String, file: StaticString = #filePath, line: UInt = #line) -> XCUIElement {
        XCTAssertTrue(e.waitForExistence(timeout: 10), "not on screen: \(what)", file: file, line: line)
        return e
    }

    /// Scrolls to it. Long lists only make the rows that are near the screen, so it may not exist at first.
    func bring(_ e: XCUIElement) {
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

    func tap(_ e: XCUIElement, _ what: String, file: StaticString = #filePath, line: UInt = #line) {
        bring(e)
        see(e, what, file: file, line: line).tap()
    }

    /// A switch in a row answers at its end, not in its middle.
    func flip(_ name: String, file: StaticString = #filePath, line: UInt = #line) {
        let e = app.switches[name].firstMatch
        bring(e)
        see(e, name, file: file, line: line).coordinate(withNormalizedOffset: CGVector(dx: 0.93, dy: 0.5)).tap()
    }

    func type(_ value: String) {
        let amount = see(app.textFields.firstMatch, "the amount")
        amount.tap()
        amount.typeText(value)
    }

    /// The number box on the sheet or screen in front.
    var amountBox: XCUIElement {
        app.textFields.matching(NSPredicate(format: "placeholderValue == '0'")).firstMatch
    }

    /// Taps something that must not be scrolled for, such as a choice in a dialog.
    func choose(_ label: String, file: StaticString = #filePath, line: UInt = #line) {
        see(button(label), label, file: file, line: line).tap()
    }

    func replace(_ field: XCUIElement, with value: String) {
        field.tap()
        field.coordinate(withNormalizedOffset: CGVector(dx: 0.98, dy: 0.5)).tap()
        let old = (field.value as? String) ?? ""
        field.typeText(String(repeating: XCUIKeyboardKey.delete.rawValue, count: old.count + 1) + value)
    }
}
