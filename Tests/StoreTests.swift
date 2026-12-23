#if canImport(SwiftUI)
import XCTest
@testable import BudgetTracker

/// What happens to a whole budget when something on it is changed: nothing logged may be lost, counted twice or
/// left pointing at something that is gone. Each test has a folder of its own.
@MainActor
final class StoreTests: XCTestCase {
    private var folder: URL!

    override func setUp() async throws {
        folder = FileManager.default.temporaryDirectory.appendingPathComponent("store-\(UUID().uuidString)")
    }

    override func tearDown() async throws {
        try? FileManager.default.removeItem(at: folder)
    }

    private var today: Int { Day.today() }
    private var iso: String { Day.iso(today) }

    /// A budget that started a year ago, with one bill on a day, one subscription and one spending category.
    private func filled() -> Store {
        let store = Store(folder: folder)
        var config = Config()
        config.start = Day.iso(today - 365)
        config.asof = Day.iso(today - 40)
        config.accounts = ["Checking", "Credit Card"]
        config.groups = [MoneyGroup.bills.rawValue: [Item(name: "Internet", amount: 70, day: 5)]]
        config.expenses = [ExpenseCategory(name: "Groceries", budget: 400)]
        config.repeating = [Repeating(category: "Internet", amount: 10, freq: "Monthly", start: Day.iso(today - 200), name: "Router")]
        config.rules = [ImportRule(key: "ISP", category: "Internet")]
        store.config = config
        store.entries = [Entry(date: iso, category: "Internet", amount: 5, note: "Extra data", covers: Entry.extra),
                         Entry(date: iso, category: "Groceries", amount: 20)]
        return store
    }

    func testWhatIsTypedIsThereNextTime() {
        let store = filled()
        let again = Store(folder: folder)
        XCTAssertEqual(again.backupData(), store.backupData())   // as saved: times are kept to the second
        XCTAssertNil(again.trouble)
    }

    func testAFileThatCannotBeReadIsPutAsideAndSaidOutLoud() throws {
        _ = filled()
        let file = folder.appendingPathComponent("budget.json")
        try Data("{ not a budget".utf8).write(to: file)
        let store = Store(folder: folder)
        XCTAssertNotNil(store.trouble)
        XCTAssertTrue(FileManager.default.fileExists(atPath: folder.appendingPathComponent("budget.damaged.json").path))
    }

    func testRenamingALineTakesEverythingAlong() {
        let store = filled()
        store.config.groups[MoneyGroup.bills.rawValue]?[0].name = "Fibre"
        XCTAssertEqual(store.entries.filter { $0.category == "Fibre" }.count, 1)
        XCTAssertEqual(store.config.repeating?.first?.category, "Fibre")
        XCTAssertEqual(store.config.rules?.first?.category, "Fibre")
        XCTAssertEqual(store.entries.filter { $0.category == "Groceries" }.count, 1)
        // Typing passes through an empty box and through the name of another line; neither may merge the two.
        store.config.groups[MoneyGroup.bills.rawValue]?[0].name = ""
        store.config.groups[MoneyGroup.bills.rawValue]?[0].name = "Groceries"
        XCTAssertEqual(store.entries.filter { $0.category == "Groceries" }.count, 1)
        store.config.groups[MoneyGroup.bills.rawValue]?[0].name = "Internet"
        XCTAssertEqual(store.entries.filter { $0.category == "Internet" }.count, 1)
    }

    func testPayingSkippingAndUndoingKeepOneEntryForADate() throws {
        let store = filled()
        let t = Day.ymd(today)
        let next = Engine.month(t.y, t.m, plus: 1)
        func due(_ sub: Bool) throws -> Due {
            try XCTUnwrap(Engine.due(store.snapshot.model, y: next.y, m: next.m, today: today).first { ($0.sub != nil) == sub })
        }
        for sub in [false, true] {
            let before = store.entries.count
            store.settle(try due(sub), today: today)
            XCTAssertEqual(try due(sub).paidOn, today)
            store.skip(try due(sub))
            XCTAssertTrue(try due(sub).skipped)
            XCTAssertEqual(store.entries.count, before + 1, "a skip takes the place of the payment")
            store.undo(try due(sub))
            XCTAssertNil(try due(sub).paidOn)
            XCTAssertEqual(store.entries.count, before)
        }
    }

    func testCorrectingADueDayMovesWhatWasPaid() throws {
        let store = filled()
        let t = Day.ymd(today)
        let next = Engine.month(t.y, t.m, plus: 1)
        let bill = try XCTUnwrap(Engine.due(store.snapshot.model, y: next.y, m: next.m, today: today).first { $0.sub == nil })
        store.settle(bill, today: today)
        store.config.groups[MoneyGroup.bills.rawValue]?[0].day = 9   // it was the 9th all along
        let after = try XCTUnwrap(Engine.due(store.snapshot.model, y: next.y, m: next.m, today: today).first { $0.sub == nil })
        XCTAssertEqual(Day.ymd(after.day).d, 9)
        XCTAssertEqual(after.paidOn, today)
    }

    func testMovingASubscriptionTakesItsChargesAlong() throws {
        let store = filled()
        var sub = try XCTUnwrap(store.config.repeating?.first)
        let charge = try XCTUnwrap(Engine.comingUp(store.snapshot.model, today: today, count: 9).first { $0.sub != nil })
        store.settle(charge, today: today)
        sub.category = "Groceries"
        store.save(sub)
        XCTAssertEqual(store.entries.first { $0.sub == sub.id.uuidString }?.category, "Groceries")
        XCTAssertEqual(store.config.repeating?.count, 1)
    }

    func testClearingCanBeTakenBack() {
        let store = filled()
        let config = store.config, entries = store.entries
        store.clearEverything()
        XCTAssertTrue(store.entries.isEmpty)
        XCTAssertFalse(store.isSetUp)
        store.putBack()
        XCTAssertEqual(store.config, config)
        XCTAssertEqual(store.entries, entries)
        XCTAssertNil(store.before)
        XCTAssertEqual(Store(folder: folder).backupData(), store.backupData())
    }

    func testABackupWaitsForAYesAndAStrangeFileIsRefused() throws {
        let store = filled()
        let backup = folder.appendingPathComponent("copy.json")
        try store.backupData().write(to: backup)
        let whole = store.backupData()
        store.entries = []
        store.importSetup(from: backup)
        XCTAssertTrue(store.entries.isEmpty)
        store.restore(try XCTUnwrap(store.pendingBackup))
        XCTAssertEqual(store.backupData(), whole)
        let strange = folder.appendingPathComponent("strange.json")
        try Data("[1, 2, 3]".utf8).write(to: strange)
        store.importSetup(from: strange)
        XCTAssertNil(store.pendingBackup)
        XCTAssertEqual(store.backupData(), whole)
        XCTAssertNotNil(store.notice)
    }

    func testAccountsAndTheBalanceCheck() throws {
        let store = filled()
        store.config.bankStart = 1000
        let before = try XCTUnwrap(store.bankExpected(today: today))
        store.upsert(Entry(date: iso, category: "Groceries", amount: 30, account: "Credit Card"))
        XCTAssertEqual(try XCTUnwrap(store.bankExpected(today: today)), before, accuracy: 0.001)
        store.renameAccount("Credit Card", to: "Visa")
        XCTAssertEqual(store.entries.last?.account, "Visa")
        XCTAssertEqual(try XCTUnwrap(store.bankExpected(today: today)), before, accuracy: 0.001)
        store.setAccount("Visa", inMain: true)
        XCTAssertEqual(try XCTUnwrap(store.bankExpected(today: today)), before - 30, accuracy: 0.001)
    }

    func testStoppingALineKeepsWhatItCounted() throws {
        let store = filled()
        let item = store.config.items(.bills)[0]
        let pi = Engine.prepItem(item, store.config, year: store.year)
        let counted = Engine.autoAmount(pi, -10_000_000, today, today: today)
        XCTAssertGreaterThan(counted, 0)
        store.stop(.bills, id: item.id)
        let after = Engine.prepItem(store.config.items(.bills)[0], store.config, year: store.year)
        XCTAssertEqual(Engine.autoAmount(after, -10_000_000, today, today: today), counted, accuracy: 0.001)
        XCTAssertEqual(Engine.autoAmount(after, -10_000_000, today + 400, today: today + 400), counted, accuracy: 0.001)
    }
}
#endif
