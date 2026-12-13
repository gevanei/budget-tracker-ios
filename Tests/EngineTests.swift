import XCTest
@testable import BudgetTracker

/// The app's arithmetic is checked against totals worked out by the spreadsheet for made-up sample budgets.
final class EngineTests: XCTestCase {
    struct FixtureRow: Decodable { let d: String; let c: String; let a: Double }
    struct Check: Decodable { let today: String; let year: Int; let month: Int; let actual: [Double]; let plan: [Double]; let left: Double }
    struct Extra: Decodable { let owed: Double?; let saved: Double?; let next: [String: String]? }
    struct Fixture: Decodable { let config: Config; let rows: [FixtureRow]; let check: Check; let extra: Extra }

    private func load(_ name: String) throws -> Fixture {
        let url = try XCTUnwrap(Bundle(for: EngineTests.self).url(forResource: name, withExtension: "json"), "missing \(name).json")
        return try JSONDecoder().decode(Fixture.self, from: Data(contentsOf: url))
    }

    private func verify(_ name: String) throws {
        let f = try load(name)
        let today = try XCTUnwrap(Day.parse(f.check.today))
        let rows = f.rows.compactMap { r in Day.parse(r.d).map { Row(d: $0, c: r.c, a: r.a) } }
        XCTAssertEqual(rows.count, f.rows.count)
        let model = Engine.buildModel(f.config, rows: rows, year: f.check.year)
        let mv = Engine.monthView(model, y: f.check.year, m: f.check.month, today: today)
        for (i, g) in MoneyGroup.allCases.enumerated() {
            XCTAssertEqual(mv.actual[g] ?? -1, f.check.actual[i], accuracy: 0.006, "\(name): \(g.rawValue) actual")
            XCTAssertEqual(mv.plan[g] ?? -1, f.check.plan[i], accuracy: 0.006, "\(name): \(g.rawValue) plan")
        }
        XCTAssertEqual(mv.left, f.check.left, accuracy: 0.006, "\(name): left")
        let bal = Engine.balances(model, today: today)
        if let owed = f.extra.owed { XCTAssertEqual(bal.owed, owed, accuracy: 0.011, "\(name): owed") }
        if let saved = f.extra.saved {
            XCTAssertEqual(bal.goals.reduce(0) { $0 + $1.total }, saved, accuracy: 0.011, "\(name): saved")
        }
        for (item, iso) in f.extra.next ?? [:] {
            let pi = try XCTUnwrap(model.cat(item)?.pi, "\(name): no line called \(item)")
            XCTAssertEqual(Day.iso(Engine.nextDate(pi, from: today)), iso, "\(name): next date for \(item)")
        }
    }

    func testSampleBudget() throws { try verify("sample") }
    func testMixedFrequenciesDecember() throws { try verify("mixed_dec") }
    func testMixedFrequenciesJanuary() throws { try verify("mixed_jan") }
    func testMixedFrequenciesMarch() throws { try verify("mixed_mar") }

    func testDayNumbers() {
        XCTAssertEqual(Day.of(1970, 1, 1), 0)
        XCTAssertEqual(Day.of(2026, 12, 12), 20799)
        XCTAssertEqual(Day.iso(Day.of(2028, 2, 29)), "2028-02-29")
        XCTAssertEqual(Day.eom(2027, 2), 28)
        XCTAssertEqual(Day.eom(2028, 2), 29)
        for n in stride(from: -800, through: 40000, by: 37) {
            let t = Day.ymd(n)
            XCTAssertEqual(Day.of(t.y, t.m, t.d), n)
        }
    }

    func testFloorDivision() {
        XCTAssertEqual(Engine.floorDiv(-1, 14), -1)
        XCTAssertEqual(Engine.floorDiv(-14, 14), -1)
        XCTAssertEqual(Engine.floorDiv(-15, 14), -2)
        XCTAssertEqual(Engine.floorDiv(13, 14), 0)
        XCTAssertEqual(Engine.floorDiv(28, 14), 2)
    }

    func testCountedDatesAddUpToTheMonth() throws {
        let f = try load("mixed_jan")
        let today = try XCTUnwrap(Day.parse(f.check.today))
        let model = Engine.buildModel(f.config, rows: [], year: f.check.year)
        let mv = Engine.monthView(model, y: f.check.year, m: f.check.month, today: today)
        let counted = Engine.counted(model, y: f.check.year, m: f.check.month, today: today)
        let sumCounted = counted.reduce(0.0) { partial, o in
            partial + (model.cat(o.name)?.group == .income ? o.a : -o.a)
        }
        let net = (mv.actual[.income] ?? 0) - mv.out
        XCTAssertEqual(sumCounted, net, accuracy: 0.006)
    }

    func testGroupActualsMatchTheMonthView() throws {
        for name in ["sample", "mixed_dec", "mixed_jan", "mixed_mar"] {
            let f = try load(name)
            let today = try XCTUnwrap(Day.parse(f.check.today))
            let rows = f.rows.compactMap { r in Day.parse(r.d).map { Row(d: $0, c: r.c, a: r.a) } }
            let model = Engine.buildModel(f.config, rows: rows, year: f.check.year)
            let mv = Engine.monthView(model, y: f.check.year, m: f.check.month, today: today)
            let quick = Engine.groupActuals(model, y: f.check.year, m: f.check.month, today: today)
            for g in MoneyGroup.allCases {
                XCTAssertEqual(quick[g] ?? 0, mv.actual[g] ?? 0, accuracy: 0.0001, "\(name): \(g.rawValue)")
            }
        }
    }

    func testMoneyFormatting() {
        XCTAssertEqual(Fmt.money(1116.95), "$1,117")
        XCTAssertEqual(Fmt.money(1116.95, cents: true), "$1,116.95")
        XCTAssertEqual(Fmt.dollars(69.18), "$69")
        XCTAssertEqual(Fmt.cents(69.18), ".18")
        XCTAssertEqual(Fmt.cents(30), ".00")
        XCTAssertEqual(Fmt.money(-250), "-$250")
        XCTAssertEqual(Fmt.money(-12.5, cents: true), "-$12.50")
        XCTAssertEqual(Fmt.money(0.999, cents: true), "$1.00")
    }

    // MARK: Bills due

    func testBillsDueAgreesWithThePlan() throws {
        for name in ["sample", "mixed_dec", "mixed_jan", "mixed_mar"] {
            let f = try load(name)
            let today = try XCTUnwrap(Day.parse(f.check.today))
            var config = f.config
            config.repeating = nil
            let model = Engine.buildModel(config, rows: [], year: f.check.year)
            let mv = Engine.monthView(model, y: f.check.year, m: f.check.month, today: today)
            let due = Engine.due(model, y: f.check.year, m: f.check.month, today: today, groups: [.bills, .debt])
            let total = due.reduce(0.0) { $0 + $1.amount }
            XCTAssertEqual(total, (mv.plan[.bills] ?? 0) + (mv.plan[.debt] ?? 0), accuracy: 0.006, "\(name): planned total")
            let paidAuto = due.filter { $0.auto && $0.paid }.reduce(0.0) { $0 + $1.amount }
            XCTAssertEqual(paidAuto, (mv.actual[.bills] ?? 0) + (mv.actual[.debt] ?? 0), accuracy: 0.006, "\(name): paid so far")
            XCTAssertEqual(due.map { $0.day }, due.map { $0.day }.sorted(), "\(name): date order")
        }
    }

    // MARK: Paid early, late, a different amount, or skipped

    private func oneLine(_ group: MoneyGroup, _ item: Item, start: String = "2026-01-01") -> Config {
        var c = Config()
        c.start = start
        c.asof = start
        c.groups = [group.rawValue: [item]]
        return c
    }

    func testPayingEarlyIsCountedOnce() {
        let config = oneLine(.bills, Item(name: "Rent", amount: 1500, day: 1))
        let dec28 = Day.of(2026, 12, 28), jan1 = Day.of(2027, 1, 1), jan5 = Day.of(2027, 1, 5)
        let early = Engine.buildModel(config, rows: [Row(d: dec28, c: "Rent", a: 1500, covers: jan1)], year: 2026)
        let december = Engine.monthView(early, y: 2026, m: 12, today: dec28)
        XCTAssertEqual(december.actual[.bills] ?? -1, 3000, accuracy: 0.001)   // 1 December itself, and January's paid early
        XCTAssertEqual(december.plan[.bills] ?? -1, 3000, accuracy: 0.001)     // the plan moves with it
        XCTAssertTrue(december.onTrack)
        let january = Engine.monthView(early, y: 2027, m: 1, today: jan5)
        XCTAssertEqual(january.actual[.bills] ?? -1, 0, accuracy: 0.001)       // not counted again on its day
        XCTAssertEqual(january.plan[.bills] ?? -1, 0, accuracy: 0.001)
        let due = Engine.due(early, y: 2027, m: 1, today: dec28, groups: [.bills])
        XCTAssertEqual(due.count, 1)
        XCTAssertEqual(due.first?.paid, true)
        XCTAssertEqual(due.first?.paidOn, dec28)
        XCTAssertEqual(Engine.comingUp(early, today: dec28, count: 5).first?.when, Day.of(2027, 2, 1))
        XCTAssertTrue(Engine.counted(early, y: 2027, m: 1, today: jan5).isEmpty)

        // The same entry without the link is what used to happen: January counted a second time.
        let twice = Engine.buildModel(config, rows: [Row(d: dec28, c: "Rent", a: 1500)], year: 2026)
        XCTAssertEqual(Engine.monthView(twice, y: 2027, m: 1, today: jan5).actual[.bills] ?? -1, 1500, accuracy: 0.001)
        XCTAssertEqual(Engine.comingUp(twice, today: dec28, count: 5).first?.when, jan1)

        // A link to a day the line does not fall on is ignored, and so is a second link to the same day.
        let wrong = Engine.buildModel(config, rows: [Row(d: dec28, c: "Rent", a: 1500, covers: Day.of(2027, 1, 2))], year: 2026)
        XCTAssertEqual(Engine.monthView(wrong, y: 2027, m: 1, today: jan5).actual[.bills] ?? -1, 1500, accuracy: 0.001)
        let both = Engine.buildModel(config, rows: [Row(d: dec28, c: "Rent", a: 1500, covers: jan1),
                                                   Row(d: dec28 + 1, c: "Rent", a: 1500, covers: jan1)], year: 2026)
        XCTAssertEqual(Engine.monthView(both, y: 2026, m: 12, today: jan5).actual[.bills] ?? -1, 4500, accuracy: 0.001)
        XCTAssertEqual(Engine.monthView(both, y: 2027, m: 1, today: jan5).actual[.bills] ?? -1, 0, accuracy: 0.001)
    }

    func testADifferentAmountOrALateDateReplacesThePlannedOne() {
        let config = oneLine(.bills, Item(name: "Electricity", amount: 120, day: 12))
        let dec12 = Day.of(2026, 12, 12), dec20 = Day.of(2026, 12, 20)
        let model = Engine.buildModel(config, rows: [Row(d: dec12 + 2, c: "Electricity", a: 131.4, covers: dec12)], year: 2026)
        let mv = Engine.monthView(model, y: 2026, m: 12, today: dec20)
        XCTAssertEqual(mv.actual[.bills] ?? -1, 131.4, accuracy: 0.001)
        XCTAssertEqual(mv.plan[.bills] ?? -1, 120, accuracy: 0.001)
        XCTAssertFalse(mv.onTrack)
        let due = Engine.due(model, y: 2026, m: 12, today: dec20, groups: [.bills])
        XCTAssertEqual(due.first?.paidAmount ?? -1, 131.4, accuracy: 0.001)
        XCTAssertEqual(due.first?.amount ?? -1, 120, accuracy: 0.001)
        // Paid in the next month: both the payment and the plan land there.
        let late = Engine.buildModel(config, rows: [Row(d: Day.of(2027, 1, 3), c: "Electricity", a: 120, covers: dec12)], year: 2026)
        let today = Day.of(2027, 1, 20)
        XCTAssertEqual(Engine.monthView(late, y: 2026, m: 12, today: today).actual[.bills] ?? -1, 0, accuracy: 0.001)
        XCTAssertEqual(Engine.monthView(late, y: 2026, m: 12, today: today).plan[.bills] ?? -1, 0, accuracy: 0.001)
        XCTAssertEqual(Engine.monthView(late, y: 2027, m: 1, today: today).actual[.bills] ?? -1, 240, accuracy: 0.001)
        XCTAssertEqual(Engine.monthView(late, y: 2027, m: 1, today: today).plan[.bills] ?? -1, 240, accuracy: 0.001)
    }

    func testSkippingOneLeavesThePlanAndCountsNothing() {
        let config = oneLine(.savings, Item(name: "Vacation Fund", amount: 200, day: 15))
        let dec15 = Day.of(2026, 12, 15)
        let model = Engine.buildModel(config, rows: [Row(d: dec15, c: "Vacation Fund", a: 0, covers: dec15)], year: 2026)
        let mv = Engine.monthView(model, y: 2026, m: 12, today: dec15 + 5)
        XCTAssertEqual(mv.actual[.savings] ?? -1, 0, accuracy: 0.001)
        XCTAssertEqual(mv.plan[.savings] ?? -1, 200, accuracy: 0.001)
        XCTAssertEqual(mv.left, 0, accuracy: 0.001)
        let due = Engine.due(model, y: 2026, m: 12, today: dec15 + 5, groups: [.savings])
        XCTAssertEqual(due.first?.paid, true)
        XCTAssertEqual(due.first?.paidAmount ?? -1, 0, accuracy: 0.001)
        // Eleven months counted themselves, December was skipped.
        XCTAssertEqual(Engine.balances(model, today: dec15 + 5).goals.first?.total ?? -1, 2200, accuracy: 0.001)
    }

    func testALineYouLogYourselfIsTickedByItsOwnEntry() {
        let config = oneLine(.bills, Item(name: "Water & Trash", amount: 60, day: 20, auto: false))
        let dec18 = Day.of(2026, 12, 18), dec20 = Day.of(2026, 12, 20)
        // Less than planned, but it is the payment for the 20th, so the 20th is done.
        let linked = Engine.buildModel(config, rows: [Row(d: dec18, c: "Water & Trash", a: 55, covers: dec20)], year: 2026)
        XCTAssertEqual(Engine.due(linked, y: 2026, m: 12, today: dec18, groups: [.bills]).first?.paid, true)
        XCTAssertEqual(Engine.monthView(linked, y: 2026, m: 12, today: dec18).actual[.bills] ?? -1, 55, accuracy: 0.001)
        let loose = Engine.buildModel(config, rows: [Row(d: dec18, c: "Water & Trash", a: 55)], year: 2026)
        XCTAssertEqual(Engine.due(loose, y: 2026, m: 12, today: dec18, groups: [.bills]).first?.paid, false)
        // Paid in November for December: December is done, and nothing is owed twice.
        let ahead = Engine.buildModel(config, rows: [Row(d: Day.of(2026, 11, 29), c: "Water & Trash", a: 60, covers: dec20)], year: 2026)
        XCTAssertEqual(Engine.due(ahead, y: 2026, m: 12, today: dec18, groups: [.bills]).first?.paid, true)
        XCTAssertEqual(Engine.due(ahead, y: 2026, m: 11, today: dec18, groups: [.bills]).first?.paid, false)
    }

    func testWhichDateAnEntryMostLikelyPays() throws {
        let config = oneLine(.bills, Item(name: "Rent", amount: 1500, day: 1))
        let model = Engine.buildModel(config, rows: [], year: 2026)
        let rent = try XCTUnwrap(model.cat("Rent"))
        let dec1 = Day.of(2026, 12, 1), jan1 = Day.of(2027, 1, 1)
        XCTAssertEqual(Engine.openDates(model, rent, near: Day.of(2026, 12, 28)), [jan1])   // 1 December is too long ago to offer
        XCTAssertEqual(Engine.openDates(model, rent, near: Day.of(2026, 12, 9)), [dec1, jan1])
        XCTAssertEqual(Engine.likelyDate(model, rent, near: Day.of(2026, 12, 28)), jan1)
        XCTAssertEqual(Engine.likelyDate(model, rent, near: Day.of(2026, 12, 3)), dec1)
        XCTAssertEqual(Engine.likelyDate(model, rent, near: dec1), dec1)
        let paid = Engine.buildModel(config, rows: [Row(d: Day.of(2026, 12, 28), c: "Rent", a: 1500, covers: jan1)], year: 2026)
        let again = try XCTUnwrap(paid.cat("Rent"))
        XCTAssertEqual(Engine.openDates(paid, again, near: Day.of(2026, 12, 29)), [Day.of(2027, 2, 1)])
        XCTAssertNil(Engine.likelyDate(paid, again, near: Day.of(2026, 12, 29)))   // neither is close: it is an extra payment
        var weekly = oneLine(.income, Item(name: "Paycheck 1", amount: 900, freq: "Every 2 weeks", date: "2026-12-04"))
        weekly.start = "2026-12-01"
        let pay = Engine.buildModel(weekly, rows: [], year: 2026)
        let check = try XCTUnwrap(pay.cat("Paycheck 1"))
        XCTAssertEqual(Engine.likelyDate(pay, check, near: Day.of(2026, 12, 17)), Day.of(2026, 12, 18))   // a day early
        XCTAssertNil(Engine.likelyDate(pay, check, near: Day.of(2026, 12, 11)))   // midway: could be either, so it does not guess
        // A line you log yourself: the guess never reaches into another month.
        let own = Engine.buildModel(oneLine(.income, Item(name: "Side Hustle", amount: 300, day: 1, auto: false)), rows: [], year: 2026)
        let gig = try XCTUnwrap(own.cat("Side Hustle"))
        XCTAssertEqual(Engine.likelyDate(own, gig, near: Day.of(2026, 12, 9)), dec1)
        XCTAssertNil(Engine.likelyDate(own, gig, near: Day.of(2026, 12, 27)))
    }

    // MARK: Amounts that change, and lines that stop

    func testAnAmountChangeLeavesEarlierMonthsAlone() {
        var rent = Item(name: "Rent", amount: 1500, day: 1)
        rent.changes = [AmountChange(from: "2027-01-01", amount: 1600), AmountChange(from: "2027-04-01", amount: 0)]
        let model = Engine.buildModel(oneLine(.bills, rent), rows: [], year: 2027)
        let today = Day.of(2027, 2, 10)
        XCTAssertEqual(Engine.monthView(model, y: 2026, m: 12, today: today).actual[.bills] ?? -1, 1500, accuracy: 0.001)
        XCTAssertEqual(Engine.monthView(model, y: 2027, m: 1, today: today).actual[.bills] ?? -1, 1600, accuracy: 0.001)
        XCTAssertEqual(Engine.monthView(model, y: 2027, m: 1, today: today).plan[.bills] ?? -1, 1600, accuracy: 0.001)
        XCTAssertEqual(Engine.monthView(model, y: 2027, m: 3, today: today).plan[.bills] ?? -1, 1600, accuracy: 0.001)
        // Twelve months at 1500 and two at 1600 since counting started.
        XCTAssertEqual(Engine.windowLeft(model, Day.of(2025, 12, 31), today, today: today), -(12 * 1500 + 2 * 1600), accuracy: 0.001)
        XCTAssertEqual(Engine.comingUp(model, today: today, count: 5).first?.amount ?? -1, 1600, accuracy: 0.001)
        XCTAssertEqual(Engine.counted(model, y: 2027, m: 1, today: today).first?.a ?? -1, 1600, accuracy: 0.001)
        // From April it has stopped: nothing planned, nothing counted, nothing coming up, and the past is kept.
        let later = Day.of(2027, 6, 15)
        XCTAssertEqual(Engine.monthView(model, y: 2027, m: 4, today: later).plan[.bills] ?? -1, 0, accuracy: 0.001)
        XCTAssertEqual(Engine.monthView(model, y: 2027, m: 4, today: later).actual[.bills] ?? -1, 0, accuracy: 0.001)
        XCTAssertEqual(Engine.monthView(model, y: 2027, m: 3, today: later).actual[.bills] ?? -1, 1600, accuracy: 0.001)
        XCTAssertTrue(Engine.due(model, y: 2027, m: 4, today: later, groups: [.bills]).isEmpty)
        XCTAssertTrue(Engine.comingUp(model, today: later, count: 5).isEmpty)
        XCTAssertEqual(rent.amount(on: Day.of(2026, 6, 1)), 1500)
        XCTAssertEqual(rent.amount(on: Day.of(2027, 1, 1)), 1600)
        XCTAssertEqual(rent.amount(on: later), 0)
        XCTAssertTrue(rent.everUsed)
    }

    func testAChangeTakesEffectOnTheNextPayday() {
        var pay = Item(name: "Paycheck 1", amount: 1000, freq: "Every 2 weeks", date: "2026-12-04")
        pay.changes = [AmountChange(from: "2026-12-10", amount: 1100)]
        var config = oneLine(.income, pay)
        config.start = "2026-12-01"
        let model = Engine.buildModel(config, rows: [], year: 2026)
        let mv = Engine.monthView(model, y: 2026, m: 12, today: Day.of(2026, 12, 31))
        XCTAssertEqual(mv.actual[.income] ?? -1, 2100, accuracy: 0.001)   // the 4th at 1000, the 18th at 1100
        XCTAssertEqual(mv.plan[.income] ?? -1, 2100, accuracy: 0.001)
        XCTAssertEqual(Engine.monthView(model, y: 2026, m: 12, today: Day.of(2026, 12, 10)).actual[.income] ?? -1, 1000, accuracy: 0.001)
        let jan = Engine.monthView(model, y: 2027, m: 1, today: Day.of(2027, 1, 31))
        XCTAssertEqual(jan.actual[.income] ?? -1, 3300, accuracy: 0.001)   // the 1st, 15th and 29th
    }

    func testChangesSurviveSavingAndOlderFilesHaveNone() throws {
        var rent = Item(name: "Rent", amount: 1500, day: 1)
        rent.changes = [AmountChange(from: "2027-01-01", amount: 1600)]
        let back = try JSONDecoder().decode(Config.self, from: JSONEncoder().encode(oneLine(.bills, rent)))
        XCTAssertEqual(back.items(.bills).first?.changes?.first?.amount, 1600)
        XCTAssertEqual(back.items(.bills).first?.changes?.first?.from, "2027-01-01")
        let old = try JSONDecoder().decode(Item.self, from: Data("{\"name\":\"Rent\",\"amount\":900}".utf8))
        XCTAssertNil(old.changes)
        let entry = "{\"id\":\"6F9619FF-8B86-D011-B42D-00C04FC964FF\",\"date\":\"2026-12-01\",\"category\":\"Rent\"," +
            "\"amount\":900,\"note\":\"\",\"account\":\"\",\"createdAt\":\"2026-12-01T10:00:00Z\"}"
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        XCTAssertNil(try decoder.decode(Entry.self, from: Data(entry.utf8)).covers)
    }

    // MARK: Debt payoff

    func testPayoffMatchesTheSpreadsheetSample() {
        let debts = [PayoffDebt(name: "Credit Card 1", balance: 3477.49, apr: 0.2499, payment: 200),
                     PayoffDebt(name: "Student Loan", balance: 15045.19, apr: 0.055, payment: 180),
                     PayoffDebt(name: "Car Loan", balance: 9099.55, apr: 0.069, payment: 320)]
        let r = Payoff.simulate(debts, extra: 100, smallestFirst: false)
        XCTAssertEqual(r.order, ["Credit Card 1", "Car Loan", "Student Loan"])
        XCTAssertEqual(r.monthsPlan, 39)
        XCTAssertEqual(r.monthsPace, 106)
        XCTAssertEqual(r.interestPlan, 3180.24, accuracy: 0.01)
        XCTAssertEqual(r.interestPace, 5718.42, accuracy: 0.01)
        XCTAssertEqual(r.interestSaved ?? -1, 2538.18, accuracy: 0.01)
        XCTAssertEqual(r.planBalances.count, 40)
        XCTAssertEqual(r.planBalances[1], 27015.93, accuracy: 0.01)
        XCTAssertEqual(r.planBalances.last ?? -1, 0, accuracy: 0.01)
        XCTAssertEqual(r.clearedMonth["Student Loan"], 39)

        let none = Payoff.simulate(debts, extra: 0, smallestFirst: false)
        XCTAssertEqual(none.monthsPlan, 46)

        let stuck = Payoff.simulate([PayoffDebt(name: "A", balance: 1000, apr: 0.24, payment: 10)], extra: 0, smallestFirst: false)
        XCTAssertNil(stuck.monthsPlan)
        XCTAssertNil(stuck.monthsPace)
        XCTAssertEqual(stuck.tooLow, ["A"])

        let empty = Payoff.simulate([], extra: 50, smallestFirst: true)
        XCTAssertEqual(empty.monthsPlan, 0)
        XCTAssertEqual(empty.owed, 0)
    }

    // MARK: Bank import

    private func rule(_ key: String, _ category: String) -> ImportRule { ImportRule(key: key, category: category) }

    func testImportSplitDebitAndCreditColumns() {
        let csv = "Transaction Date,Posted Date,Card No.,Description,Category,Debit,Credit\n" +
            "12/03/2026,12/04/2026,1234,SHELL OIL 5521,Gas,41.07,\n" +
            "12/05/2026,12/06/2026,1234,CAPITAL ONE AUTOPAY PYMT,Payment,,250.00\n" +
            "12/07/2026,12/08/2026,1234,\"CITY GROCERY #114, MAIN ST\",Groceries,88.20,\n"
        let r = BankImport.read(csv, spending: .auto)
        XCTAssertEqual(r.rows.count, 3)
        XCTAssertEqual(r.rows.map { $0.amount ?? 0 }, [-41.07, 250.0, -88.2])
        XCTAssertEqual(r.rows[0].day, Day.of(2026, 12, 3))
        XCTAssertEqual(r.rows[2].description, "CITY GROCERY #114, MAIN ST")
        XCTAssertEqual(r.rows[2].key, "CITY GROCERY")
    }

    func testImportAmountWithDebitCreditMarker() {
        let csv = "Posting Date,Transaction Date,Amount,Credit Debit Indicator,type,Instructed Amount,Description,Card Ending\r\n" +
            "12/01/2026,12/01/2026,2400.00,Credit,ACH,2400.00,DFAS PAYROLL DEPOSIT,\r\n" +
            "12/02/2026,12/01/2026,62.18,Debit,POS,62.18,CITY GROCERY #114,4417\r\n"
        let r = BankImport.read(csv, spending: .auto)
        XCTAssertEqual(r.rows.map { $0.amount ?? 0 }, [2400.0, -62.18])
        XCTAssertEqual(r.rows[0].description, "DFAS PAYROLL DEPOSIT")
    }

    func testImportTextAmountsRepeatedHeaderAndPendingRow() {
        let csv = "Details,Posting Date,Description,Amount,Type,Balance,Check or Slip #\n" +
            "DEBIT,12/03/2026,CORNER COFFEE CO,-6.75,DEBIT_CARD,\"1,204.11\",\n" +
            "CREDIT,12/04/2026,PAYROLL ACME INC,\"$2,400.00\",ACH_CREDIT,\"3,604.11\",\n" +
            "Details,Posting Date,Description,Amount,Type,Balance,Check or Slip #\n" +
            "DEBIT,2026-12-10,MAIN ST PHARMACY,-18.4,DEBIT_CARD,\"3,585.71\",\n" +
            "DEBIT,pending,SOMETHING PENDING,,DEBIT_CARD,,\n"
        let r = BankImport.read(csv, spending: .auto)
        XCTAssertEqual(r.rows.map { $0.amount ?? 0 }, [-6.75, 2400.0, -18.4])
        XCTAssertEqual(r.rows[2].day, Day.of(2026, 12, 10))
        XCTAssertEqual(r.ignored, 2)
    }

    func testImportWithoutAHeader() {
        let csv = "12/03/2026,-41.07,*,,SHELL OIL 5521\n12/04/2026,2400.00,*,,PAYROLL ACME INC\n"
        let r = BankImport.read(csv, spending: .auto)
        XCTAssertFalse(r.map.hasHeader)
        XCTAssertEqual(r.rows.map { $0.amount ?? 0 }, [-41.07, 2400.0])
        XCTAssertEqual(r.rows.map { $0.description }, ["SHELL OIL 5521", "PAYROLL ACME INC"])
    }

    func testImportCardThatShowsSpendingAsPositive() {
        let csv = "Date,Description,Amount\n12/03/2026,CITY GROCERY #114,54.20\n12/04/2026,SHELL OIL 5521,30.00\n" +
            "12/06/2026,AUTOPAY PAYMENT THANK YOU,-500.00\n"
        XCTAssertEqual(BankImport.read(csv, spending: .auto).rows.map { $0.amount ?? 0 }, [-54.2, -30.0, 500.0])
        XCTAssertEqual(BankImport.read(csv, spending: .negative).rows.map { $0.amount ?? 0 }, [54.2, 30.0, -500.0])
    }

    func testImportCleansBankPrefixes() {
        XCTAssertEqual(BankImport.clean("Debit Card 4417 12-01-26 HEB #123"), "HEB #123")
        XCTAssertEqual(BankImport.clean("POS Withdrawal  CITY   GROCERY"), "CITY GROCERY")
        XCTAssertEqual(BankImport.clean("Paid To - Just Energy"), "Just Energy")
        XCTAssertEqual(BankImport.clean("Deposit - ACH Paid From DFAS-CLEVELAND"), "DFAS-CLEVELAND")
        XCTAssertEqual(BankImport.clean("Transaction 12-01-26 SHELL OIL"), "SHELL OIL")
        XCTAssertEqual(BankImport.clean("12-01-26 SHELL OIL"), "SHELL OIL")
        XCTAssertEqual(BankImport.clean("CORNER COFFEE CO"), "CORNER COFFEE CO")
        XCTAssertEqual(BankImport.key("Corner Coffee Co"), "CORNER COFFEE")
    }

    func testImportTidiesCapitalsForShowing() {
        XCTAssertEqual(BankImport.tidy("CITY GROCERY #114"), "City Grocery #114")
        XCTAssertEqual(BankImport.tidy("DFAS PAYROLL DEPOSIT"), "DFAS Payroll Deposit")
        XCTAssertEqual(BankImport.tidy("DFAS-CLEVELAND"), "DFAS-Cleveland")
        XCTAssertEqual(BankImport.tidy("SHELL OIL 5521"), "Shell Oil 5521")
        XCTAssertEqual(BankImport.tidy("Transfer To Savings"), "Transfer To Savings")
        XCTAssertEqual(BankImport.tidy("12345"), "12345")
    }

    func testImportCategoriesAndAmounts() {
        let csv = "Date,Description,Amount\n12/02/2026,ACME STREAMING 8842,-19.99\n12/09/2026,ACME STREAMING 9911,-19.99\n" +
            "12/10/2026,CITY GROCERY #114,-62.18\n12/11/2026,TRANSFER TO SHARES,-100.00\n12/12/2026,MYSTERY SHOP,-5.00\n"
        let rows = BankImport.read(csv, spending: .auto).rows
        let rules = [rule("GROCERY", "Groceries"), rule("Transfer To", BankImport.skip)]
        XCTAssertEqual(BankImport.category(for: rows[2], picks: [:], rows: rows, rules: rules), "Groceries")
        XCTAssertEqual(BankImport.category(for: rows[3], picks: [:], rows: rows, rules: rules), BankImport.skip)
        XCTAssertNil(BankImport.category(for: rows[4], picks: [:], rows: rows, rules: rules))
        XCTAssertNil(BankImport.category(for: rows[0], picks: [:], rows: rows, rules: rules))
        // Picking a category for one row carries to the same merchant.
        let picks = [rows[1].id: "Entertainment"]
        XCTAssertEqual(BankImport.category(for: rows[0], picks: picks, rows: rows, rules: rules), "Entertainment")
        XCTAssertEqual(BankImport.loggedAmount(-62.18, group: .expenses), 62.18)
        XCTAssertEqual(BankImport.loggedAmount(2400, group: .income), 2400)
        XCTAssertEqual(BankImport.loggedAmount(15, group: .expenses), -15)
    }

    func testDatesAndAmountsParse() {
        XCTAssertEqual(BankImport.parseDate("2026-12-10"), Day.of(2026, 12, 10))
        XCTAssertEqual(BankImport.parseDate("12/3/26"), Day.of(2026, 12, 3))
        XCTAssertEqual(BankImport.parseDate("12/03/2026 10:22 AM"), Day.of(2026, 12, 3))
        XCTAssertEqual(BankImport.parseDate("Dec 3, 2026"), Day.of(2026, 12, 3))
        XCTAssertNil(BankImport.parseDate("-6.75"))
        XCTAssertNil(BankImport.parseDate("pending"))
        XCTAssertNil(BankImport.parseDate("13/45/2026"))
        XCTAssertEqual(BankImport.parseAmount("$2,400.00"), 2400)
        XCTAssertEqual(BankImport.parseAmount("(41.07)"), -41.07)
        XCTAssertEqual(BankImport.parseAmount("-18.4"), -18.4)
        XCTAssertNil(BankImport.parseAmount("DEBIT"))
        XCTAssertNil(BankImport.parseAmount(""))
    }

    func testOlderSetupFilesStillLoad() throws {
        let json = "{\"start\":\"2026-12-01\",\"groups\":{\"Bills\":[{\"name\":\"Rent\",\"amount\":900}]}," +
            "\"repeating\":[{\"category\":\"Subscriptions\",\"amount\":9.99,\"freq\":\"Monthly\",\"start\":\"2026-07-04\",\"end\":null}]}"
        let config = try JSONDecoder().decode(Config.self, from: Data(json.utf8))
        XCTAssertEqual(config.repeating?.first?.title, "Subscriptions")
        XCTAssertNil(config.rules)
        XCTAssertNil(config.bankStart)
        XCTAssertEqual(config.items(.bills).first?.amount, 900)
    }

    func testSetupFileRoundTrips() throws {
        let f = try load("sample")
        let data = try JSONEncoder().encode(f.config)
        let back = try JSONDecoder().decode(Config.self, from: data)
        XCTAssertEqual(back.expenses.map { $0.name }, f.config.expenses.map { $0.name })
        XCTAssertEqual(back.items(.bills).map { $0.amount }, f.config.items(.bills).map { $0.amount })
        XCTAssertEqual(back.start, f.config.start)
    }
}
