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
            partial + (o.group == .income ? o.amount : -o.amount)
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
        XCTAssertEqual(Engine.comingUp(early, today: dec28, count: 5).first?.day, Day.of(2027, 2, 1))
        XCTAssertTrue(Engine.counted(early, y: 2027, m: 1, today: jan5).isEmpty)

        // The same entry without the link is what used to happen: January counted a second time.
        let twice = Engine.buildModel(config, rows: [Row(d: dec28, c: "Rent", a: 1500)], year: 2026)
        XCTAssertEqual(Engine.monthView(twice, y: 2027, m: 1, today: jan5).actual[.bills] ?? -1, 1500, accuracy: 0.001)
        XCTAssertEqual(Engine.comingUp(twice, today: dec28, count: 5).first?.day, jan1)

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
        // The same entry without saying so: 55 of 60 in the month the bill falls in is that bill.
        let loose = Engine.buildModel(config, rows: [Row(d: dec18, c: "Water & Trash", a: 55)], year: 2026)
        XCTAssertEqual(Engine.due(loose, y: 2026, m: 12, today: dec18, groups: [.bills]).first?.paid, true)
        XCTAssertEqual(Engine.due(loose, y: 2026, m: 12, today: dec18, groups: [.bills]).first?.guessed, true)
        // A small amount is not, and neither is one marked as an extra.
        let small = Engine.buildModel(config, rows: [Row(d: dec18, c: "Water & Trash", a: 12)], year: 2026)
        XCTAssertEqual(Engine.due(small, y: 2026, m: 12, today: dec18, groups: [.bills]).first?.paid, false)
        let onTop = Engine.buildModel(config, rows: [Row(d: dec18, c: "Water & Trash", a: 60, extra: true)], year: 2026)
        XCTAssertEqual(Engine.due(onTop, y: 2026, m: 12, today: dec18, groups: [.bills]).first?.paid, false)
        // Paid in November for December: December is done, and nothing is owed twice.
        let ahead = Engine.buildModel(config, rows: [Row(d: Day.of(2026, 11, 29), c: "Water & Trash", a: 60, covers: dec20)], year: 2026)
        XCTAssertEqual(Engine.due(ahead, y: 2026, m: 12, today: dec18, groups: [.bills]).first?.paid, true)
        XCTAssertEqual(Engine.due(ahead, y: 2026, m: 11, today: dec18, groups: [.bills]).first?.paid, false)
    }

    func testWhichDateAnEntryMostLikelyPays() {
        func open(_ m: BudgetModel, _ name: String, _ day: Int) -> [Int] { Engine.openSlots(m, name, near: day).map { $0.day } }
        func likely(_ m: BudgetModel, _ name: String, _ day: Int, _ amount: Double? = nil) -> Int? {
            Engine.likelySlot(m, name, near: day, amount: amount)?.day
        }
        let config = oneLine(.bills, Item(name: "Rent", amount: 1500, day: 1))
        let model = Engine.buildModel(config, rows: [], year: 2026)
        let dec1 = Day.of(2026, 12, 1), jan1 = Day.of(2027, 1, 1)
        XCTAssertEqual(open(model, "Rent", Day.of(2026, 12, 28)), [jan1])   // 1 December is too long ago to offer
        XCTAssertEqual(open(model, "Rent", Day.of(2026, 12, 9)), [dec1, jan1])
        XCTAssertEqual(likely(model, "Rent", Day.of(2026, 12, 28)), jan1)
        XCTAssertEqual(likely(model, "Rent", Day.of(2026, 12, 3)), dec1)
        XCTAssertEqual(likely(model, "Rent", dec1), dec1)
        let paid = Engine.buildModel(config, rows: [Row(d: Day.of(2026, 12, 28), c: "Rent", a: 1500, covers: jan1)], year: 2026)
        XCTAssertEqual(open(paid, "Rent", Day.of(2026, 12, 29)), [Day.of(2027, 2, 1)])
        XCTAssertNil(likely(paid, "Rent", Day.of(2026, 12, 29)))   // neither is close: it is an extra payment
        var weekly = oneLine(.income, Item(name: "Paycheck 1", amount: 900, freq: "Every 2 weeks", date: "2026-12-04"))
        weekly.start = "2026-12-01"
        let pay = Engine.buildModel(weekly, rows: [], year: 2026)
        XCTAssertEqual(likely(pay, "Paycheck 1", Day.of(2026, 12, 17)), Day.of(2026, 12, 18))   // a day early
        XCTAssertNil(likely(pay, "Paycheck 1", Day.of(2026, 12, 11)))   // midway: could be either, so it does not guess
        // A line you log yourself: the guess reaches into another month only when the amount fits too.
        let own = Engine.buildModel(oneLine(.income, Item(name: "Side Hustle", amount: 300, day: 1, auto: false)), rows: [], year: 2026)
        XCTAssertEqual(likely(own, "Side Hustle", Day.of(2026, 12, 9)), dec1)
        XCTAssertNil(likely(own, "Side Hustle", Day.of(2026, 12, 27)))
        XCTAssertNil(likely(own, "Side Hustle", Day.of(2026, 12, 27), 80))
        XCTAssertEqual(likely(own, "Side Hustle", Day.of(2026, 12, 27), 300), jan1)
        // A yearly bill offers its next date however far off, and guesses it when it is near.
        let yearly = Engine.buildModel(oneLine(.bills, Item(name: "Registration", amount: 90, freq: "Yearly", date: "2026-10-05")), rows: [], year: 2026)
        XCTAssertEqual(open(yearly, "Registration", Day.of(2026, 11, 20)), [Day.of(2027, 10, 5)])
        XCTAssertEqual(likely(yearly, "Registration", Day.of(2027, 9, 28)), Day.of(2027, 10, 5))
    }

    // MARK: Subscriptions

    private func streaming(_ category: String = "Subscriptions", amount: Double = 15.99, start: String = "2026-07-04") -> Repeating {
        Repeating(category: category, amount: amount, freq: "Monthly", start: start, name: "Netflix")
    }

    func testASubscriptionChargeLoggedOrImportedIsCountedOnce() {
        var config = oneLine(.bills, Item(name: "Subscriptions"), start: "2026-07-01")
        let netflix = streaming()
        config.repeating = [netflix]
        let dec3 = Day.of(2026, 12, 3), dec4 = Day.of(2026, 12, 4), dec20 = Day.of(2026, 12, 20)
        let row = Row(d: dec3, c: "Subscriptions", a: 17.49, covers: dec4, sub: netflix.id.uuidString)
        let model = Engine.buildModel(config, rows: [row], year: 2026)
        XCTAssertEqual(Engine.monthView(model, y: 2026, m: 12, today: dec20).actual[.bills] ?? -1, 17.49, accuracy: 0.001)
        XCTAssertEqual(Engine.monthView(model, y: 2026, m: 11, today: dec20).actual[.bills] ?? -1, 15.99, accuracy: 0.001)
        let due = Engine.due(model, y: 2026, m: 12, today: dec20)
        XCTAssertEqual(due.count, 1)
        XCTAssertEqual(due.first?.name, "Netflix")
        XCTAssertEqual(due.first?.paidOn, dec3)
        XCTAssertTrue(Engine.counted(model, y: 2026, m: 12, today: dec20).isEmpty)
        // Without a link it is counted on top, which is what used to happen.
        let twice = Engine.buildModel(config, rows: [Row(d: dec3, c: "Subscriptions", a: 15.99)], year: 2026)
        XCTAssertEqual(Engine.monthView(twice, y: 2026, m: 12, today: dec20).actual[.bills] ?? -1, 31.98, accuracy: 0.001)
        // The guess: the price or the name says which subscription, and anything else is left alone.
        let open = Engine.buildModel(config, rows: [], year: 2026)
        XCTAssertEqual(Engine.likelySlot(open, "Subscriptions", near: dec3, amount: 15.99)?.sub, netflix.id.uuidString)
        XCTAssertEqual(Engine.likelySlot(open, "Subscriptions", near: dec3, amount: 22.99, text: "NETFLIX.COM")?.day, dec4)
        XCTAssertNil(Engine.likelySlot(open, "Subscriptions", near: dec3, amount: 60))
        XCTAssertNil(Engine.likelySlot(open, "Subscriptions", near: dec20, amount: 15.99))
        // Once the subscription is gone its entry is an ordinary one.
        config.repeating = []
        let gone = Engine.buildModel(config, rows: [row], year: 2026)
        XCTAssertEqual(Engine.monthView(gone, y: 2026, m: 12, today: dec20).actual[.bills] ?? -1, 17.49, accuracy: 0.001)
    }

    func testASubscriptionUnderSpendingNeverClaimsAnOrdinaryPurchase() {
        var config = Config()
        config.start = "2026-01-01"
        config.expenses = [ExpenseCategory(name: "Shopping", budget: 200)]
        config.repeating = [Repeating(category: "Shopping", amount: 139, freq: "Yearly", start: "2026-09-15", name: "Membership")]
        let model = Engine.buildModel(config, rows: [], year: 2026)
        let sep14 = Day.of(2026, 9, 14)
        XCTAssertNil(Engine.likelySlot(model, "Shopping", near: sep14, amount: 131.2))
        XCTAssertEqual(Engine.likelySlot(model, "Shopping", near: sep14, amount: 139)?.day, Day.of(2026, 9, 15))
        XCTAssertTrue(Engine.openSlots(model, "Shopping", near: Day.of(2026, 12, 1)).isEmpty)   // next September is not on offer
        XCTAssertEqual(Engine.comingUp(model, today: sep14, count: 5).first?.name, "Membership")
    }

    func testSubscriptionsArePartOfALineYouLogYourself() {
        var config = oneLine(.bills, Item(name: "Subscriptions", amount: 45, day: 4, auto: false), start: "2026-07-01")
        config.repeating = [streaming(), Repeating(category: "Subscriptions", amount: 27.99, freq: "Monthly", start: "2026-07-20", name: "Phone plan")]
        let dec10 = Day.of(2026, 12, 10)
        let model = Engine.buildModel(config, rows: [], year: 2026)
        // 43.98 of the 45 is there already, so the line itself is not listed a second time.
        XCTAssertEqual(Engine.due(model, y: 2026, m: 12, today: dec10).map { $0.name }, ["Netflix", "Phone plan"])
        XCTAssertEqual(Engine.monthView(model, y: 2026, m: 12, today: dec10).plan[.bills] ?? -1, 45, accuracy: 0.001)
        // Only part of it: what is left is what the line still asks for.
        config.repeating = [streaming()]
        let part = Engine.buildModel(config, rows: [], year: 2026)
        XCTAssertEqual(Engine.due(part, y: 2026, m: 12, today: dec10).first { $0.sub == nil }?.amount ?? -1, 29.01, accuracy: 0.001)
        // A line with no amount of its own is planned at what is under it, so it does not read as over budget.
        config.groups["Bills"] = [Item(name: "Subscriptions")]
        let bare = Engine.buildModel(config, rows: [], year: 2026)
        let mv = Engine.monthView(bare, y: 2026, m: 12, today: dec10)
        XCTAssertEqual(mv.plan[.bills] ?? -1, 15.99, accuracy: 0.001)
        XCTAssertTrue(mv.onTrack)
    }

    func testANewPriceKeepsTheOldMonthsAndTheDay() {
        var config = oneLine(.bills, Item(name: "Subscriptions"), start: "2026-07-01")
        var gym = Repeating(category: "Subscriptions", amount: 20, freq: "Monthly", start: "2026-07-31", name: "Gym")
        gym.changes = [AmountChange(from: "2027-02-28", amount: 25)]
        config.repeating = [gym]
        let model = Engine.buildModel(config, rows: [], year: 2027)
        let april = Day.of(2027, 4, 30)
        XCTAssertEqual(Engine.monthView(model, y: 2027, m: 1, today: april).actual[.bills] ?? -1, 20, accuracy: 0.001)
        XCTAssertEqual(Engine.monthView(model, y: 2027, m: 2, today: april).actual[.bills] ?? -1, 25, accuracy: 0.001)
        XCTAssertEqual(Engine.due(model, y: 2027, m: 3, today: april).first?.day, Day.of(2027, 3, 31))   // still the last day
    }

    func testTwoSubscriptionsOnOneDayAreTwoRows() {
        var config = oneLine(.bills, Item(name: "Subscriptions"), start: "2026-07-01")
        config.repeating = [streaming(), Repeating(category: "Subscriptions", amount: 15.99, freq: "Monthly", start: "2026-07-04", name: "Netflix")]
        let model = Engine.buildModel(config, rows: [], year: 2026)
        let counted = Engine.counted(model, y: 2026, m: 12, today: Day.of(2026, 12, 20))
        XCTAssertEqual(counted.count, 2)
        XCTAssertEqual(Set(counted.map { $0.id }).count, 2)
    }

    // MARK: Coming up

    func testWhatIsOverdueComesFirst() {
        var config = oneLine(.bills, Item(name: "Water", amount: 60, day: 10, auto: false), start: "2026-07-01")
        config.groups["Bills"]?.append(Item(name: "Rent", amount: 1500, day: 1))
        config.groups["Bills"]?.append(Item(name: "Electricity", amount: 110, day: 8, auto: false))
        let dec12 = Day.of(2026, 12, 12)
        // Electricity was logged without saying which bill it was; Water was not logged at all.
        let model = Engine.buildModel(config, rows: [Row(d: Day.of(2026, 12, 8), c: "Electricity", a: 97.4)], year: 2026)
        let next = Engine.comingUp(model, today: dec12, count: 5)
        XCTAssertEqual(next.map { $0.name }, ["Water", "Rent", "Electricity"])
        XCTAssertEqual(next.map { Day.iso($0.day) }, ["2026-12-10", "2027-01-01", "2027-01-08"])
        // Missed at the end of a month, it still shows in the first days of the next one.
        let late = Engine.buildModel(oneLine(.bills, Item(name: "Card", amount: 40, day: 28, auto: false)), rows: [], year: 2026)
        XCTAssertEqual(Engine.comingUp(late, today: Day.of(2026, 12, 2), count: 5).first?.day, Day.of(2026, 11, 28))
        XCTAssertEqual(Engine.comingUp(late, today: Day.of(2026, 12, 12), count: 5).first?.day, Day.of(2026, 12, 28))
    }

    // MARK: Days that move

    func testMovingAPaydayKeepsEarlierMonths() {
        let config = oneLine(.income, Item(name: "Pay", amount: 2400, day: 15))
        let monthly = config.items(.income)[0]
        let dec17 = Day.of(2026, 12, 17)
        // From the 15th to every two weeks, first one on 1 January.
        let first = Day.of(2027, 1, 1)
        let moved = Engine.reschedule(monthly, freq: "Every 2 weeks", day: nil, date: "2027-01-01", first: first, settled: [], cfg: config)
        let model = Engine.buildModel(oneLine(.income, moved), rows: [], year: 2027)
        let feb = Day.of(2027, 2, 28)
        XCTAssertEqual(Engine.monthView(model, y: 2026, m: 11, today: feb).actual[.income] ?? -1, 2400, accuracy: 0.001)
        XCTAssertEqual(Engine.monthView(model, y: 2026, m: 12, today: feb).actual[.income] ?? -1, 2400, accuracy: 0.001)
        XCTAssertEqual(Engine.monthView(model, y: 2027, m: 1, today: feb).actual[.income] ?? -1, 7200, accuracy: 0.001)   // the 1st, 15th, 29th
        XCTAssertEqual(Engine.monthView(model, y: 2027, m: 2, today: feb).actual[.income] ?? -1, 4800, accuracy: 0.001)
        XCTAssertEqual(Engine.windowLeft(model, -10_000_000, feb, today: feb), 12 * 2400 + 5 * 2400, accuracy: 0.001)

        // From the 15th to the 20th on 17 December: the 15th was this month's, so the next one is in January.
        let new = Engine.prepItem(Item(name: "Pay", amount: 2400, day: 20), config, year: 2026)
        let next = Engine.firstAfterMove(from: Engine.prepItem(monthly, config, year: 2026), to: new, today: dec17)
        XCTAssertEqual(Day.iso(next), "2027-01-20")
        let later = Engine.reschedule(monthly, freq: "Monthly", day: 20, date: nil, first: next, settled: [], cfg: config)
        let after = Engine.buildModel(oneLine(.income, later), rows: [], year: 2027)
        XCTAssertEqual(Engine.due(after, y: 2026, m: 12, today: dec17).map { Day.iso($0.day) }, ["2026-12-15"])
        XCTAssertEqual(Engine.due(after, y: 2027, m: 1, today: dec17).map { Day.iso($0.day) }, ["2027-01-20"])

        // From the 28th to the 5th on 10 December: the 5th of January takes the place of 28 December.
        let early = Engine.reschedule(Item(name: "Pay", amount: 2400, day: 28), freq: "Monthly", day: 5, date: nil,
                                      first: Day.of(2027, 1, 5), settled: [], cfg: config)
        let shifted = Engine.buildModel(oneLine(.income, early), rows: [], year: 2027)
        XCTAssertTrue(Engine.due(shifted, y: 2026, m: 12, today: dec17).isEmpty)
        XCTAssertEqual(Engine.due(shifted, y: 2026, m: 11, today: dec17).count, 1)
        // Unless 28 December was paid already.
        let settled = Engine.reschedule(Item(name: "Pay", amount: 2400, day: 28), freq: "Monthly", day: 5, date: nil,
                                        first: Day.of(2027, 1, 5), settled: [Day.of(2026, 12, 28)], cfg: config)
        XCTAssertEqual(Engine.due(Engine.buildModel(oneLine(.income, settled), rows: [], year: 2027), y: 2026, m: 12, today: dec17).count, 1)
        // Changing it again before the first change has begun: the days in between never happen.
        let again = Engine.reschedule(later, freq: "Weekly", day: nil, date: "2027-01-25", first: Day.of(2027, 1, 25), settled: [], cfg: config)
        let twice = Engine.prepItem(again, config, year: 2027)
        XCTAssertEqual(Engine.dates(twice, from: Day.of(2026, 12, 1), through: Day.of(2027, 2, 2)).map { Day.iso($0) },
                       ["2026-12-15", "2027-01-20", "2027-01-25", "2027-02-01"])
        // The same thing said as a correction of what was there: the 20th of January goes too.
        let sooner = Engine.reschedule(later, freq: "Weekly", day: nil, date: "2027-01-22", first: Day.of(2027, 1, 22), settled: [], cfg: config)
        XCTAssertEqual(Engine.dates(Engine.prepItem(sooner, config, year: 2027), from: Day.of(2026, 12, 1), through: Day.of(2027, 1, 30)).map { Day.iso($0) },
                       ["2026-12-15", "2027-01-22", "2027-01-29"])
    }

    func testADaySettledBeforeTheDayWasCorrectedStaysSettled() {
        let config = oneLine(.bills, Item(name: "Phone", amount: 85, day: 20))
        let pi = Engine.prepItem(config.items(.bills)[0], config, year: 2026)
        XCTAssertEqual(Engine.moved(Day.of(2026, 12, 15), to: pi, taken: []), Day.of(2026, 12, 20))
        XCTAssertEqual(Engine.moved(Day.of(2026, 12, 20), to: pi, taken: []), Day.of(2026, 12, 20))
        XCTAssertNil(Engine.moved(Day.of(2026, 12, 15), to: pi, taken: [Day.of(2026, 12, 20)]))
        let weekly = Engine.prepItem(Item(name: "Pay", amount: 1, freq: "Every 2 weeks", date: "2026-12-11"), config, year: 2026)
        XCTAssertEqual(Engine.moved(Day.of(2026, 12, 9), to: weekly, taken: []), Day.of(2026, 12, 11))
    }

    func testSwitchingWhetherALineCountsItselfKeepsThePast() {
        let config = oneLine(.bills, Item(name: "Electricity", amount: 100, day: 8))
        let line = config.items(.bills)[0]
        let dec10 = Day.of(2026, 12, 10), feb = Day.of(2027, 2, 20)
        // Off from 10 December: what it counted stays, and January waits to be logged.
        let off = line.counting(itself: false, after: dec10)
        let model = Engine.buildModel(oneLine(.bills, off), rows: [Row(d: Day.of(2027, 1, 9), c: "Electricity", a: 93)], year: 2027)
        XCTAssertEqual(Engine.monthView(model, y: 2026, m: 12, today: feb).actual[.bills] ?? -1, 100, accuracy: 0.001)
        XCTAssertEqual(Engine.monthView(model, y: 2027, m: 1, today: feb).actual[.bills] ?? -1, 93, accuracy: 0.001)
        XCTAssertEqual(Engine.due(model, y: 2027, m: 1, today: feb).first?.paid, true)
        XCTAssertEqual(Engine.due(model, y: 2027, m: 2, today: feb).first?.paid, false)
        XCTAssertEqual(Engine.due(model, y: 2026, m: 12, today: feb).first?.auto, true)
        XCTAssertFalse(oneLine(.bills, off).countsItself("Electricity", on: feb))
        XCTAssertTrue(oneLine(.bills, off).countsItself("Electricity", on: dec10))
        // On from 10 December: months logged by hand are not counted a second time.
        var hand = line
        hand.auto = false
        let on = hand.counting(itself: true, after: dec10)
        let rows = (7...12).map { Row(d: Day.of(2026, $0, 8), c: "Electricity", a: 100) }
        let later = Engine.buildModel(oneLine(.bills, on), rows: rows, year: 2027)
        XCTAssertEqual(Engine.monthView(later, y: 2026, m: 11, today: feb).actual[.bills] ?? -1, 100, accuracy: 0.001)
        XCTAssertEqual(Engine.monthView(later, y: 2026, m: 12, today: feb).actual[.bills] ?? -1, 100, accuracy: 0.001)
        XCTAssertEqual(Engine.monthView(later, y: 2027, m: 1, today: feb).actual[.bills] ?? -1, 100, accuracy: 0.001)
        // There and back on one day leaves no trace.
        XCTAssertEqual(line.counting(itself: false, after: dec10).counting(itself: true, after: dec10), line)
    }

    func testMovingALineToTheDaysItHasChangesNothing() {
        let rent = Item(name: "Rent", amount: 1500, day: 12)
        let same = Engine.reschedule(rent, freq: "Monthly", day: 12, date: nil, first: Day.of(2027, 1, 12), settled: [], cfg: oneLine(.bills, rent))
        XCTAssertEqual(same, rent)
        let moved = Engine.reschedule(rent, freq: "Monthly", day: 15, date: nil, first: Day.of(2027, 1, 15), settled: [], cfg: oneLine(.bills, rent))
        XCTAssertEqual(moved.was?.count, 1)
        let pay = Item(name: "Pay", amount: 900, freq: "Every 2 weeks", date: "2026-12-04")
        let shifted = Engine.reschedule(pay, freq: "Every 2 weeks", day: nil, date: "2026-12-18", first: Day.of(2026, 12, 18), settled: [], cfg: oneLine(.income, pay))
        XCTAssertNil(shifted.was)   // another date of the same rhythm
    }

    func testANewSpendingBudgetLeavesEarlierMonthsAlone() {
        var config = Config()
        config.start = "2026-07-01"
        let food = ExpenseCategory(name: "Groceries", budget: 400)
        let raised = food.budgeting(500, today: Day.of(2026, 12, 12), start: Day.parse(config.start))
        config.expenses = [raised]
        let model = Engine.buildModel(config, rows: [], year: 2026)
        let today = Day.of(2026, 12, 12)
        XCTAssertEqual(Engine.monthView(model, y: 2026, m: 11, today: today).plan[.expenses] ?? -1, 400, accuracy: 0.001)
        XCTAssertEqual(Engine.monthView(model, y: 2026, m: 12, today: today).plan[.expenses] ?? -1, 500, accuracy: 0.001)
        XCTAssertEqual(raised.budgeting(520, today: today, start: Day.parse(config.start)).changes?.count, 1)   // typing does not pile up
        // In the first month there is nothing earlier to keep.
        XCTAssertNil(food.budgeting(450, today: today, start: Day.of(2026, 12, 1)).changes)
    }

    // MARK: Names and typed amounts

    func testNamesThatAreTaken() {
        var config = oneLine(.bills, Item(name: "Phone", amount: 85))
        config.expenses = [ExpenseCategory(name: "Phone"), ExpenseCategory(name: "Food")]
        XCTAssertEqual(config.repeatedNames, ["Phone"])
        XCTAssertEqual(config.freeName("Phone"), "Phone 2")
        XCTAssertEqual(config.freeName("New bill"), "New bill")
    }

    func testReadingATypedAmount() {
        XCTAssertEqual(Typed.number("1,234.50", decimalComma: false), 1234.5)
        XCTAssertEqual(Typed.number("$ 12", decimalComma: false), 12)
        XCTAssertEqual(Typed.number("-40", decimalComma: false), -40)
        XCTAssertEqual(Typed.number(".5", decimalComma: false), 0.5)
        XCTAssertEqual(Typed.number("12,50", decimalComma: true), 12.5)
        XCTAssertEqual(Typed.number("3,000", decimalComma: true), 3000)
        XCTAssertEqual(Typed.number("3,00", decimalComma: false), 300)
        XCTAssertNil(Typed.number("", decimalComma: false))
        XCTAssertNil(Typed.number("nan", decimalComma: false))
        XCTAssertNil(Typed.number("1e400", decimalComma: false))
        XCTAssertNil(Typed.number(".", decimalComma: false))
        XCTAssertEqual(Typed.number(String(repeating: "9", count: 400), decimalComma: false) ?? 0, 0, accuracy: Typed.most)
        XCTAssertEqual(Typed.number("99999999999999999999", decimalComma: false), Typed.most)
    }

    // MARK: The saved file

    func testAFileThatCannotBeReadIsNeverAnEmptyBudget() throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: dir) }
        let file = SavedFile(url: dir.appendingPathComponent("budget.json"))
        guard case .nothing = file.load() else { return XCTFail("a new phone has no file") }
        let good = SavedState(config: oneLine(.bills, Item(name: "Rent", amount: 1500, day: 1)),
                              entries: [Entry(date: "2026-12-01", category: "Rent", amount: 1500)])
        try file.write(good)
        guard case .state(let back) = file.load() else { return XCTFail("it was just written") }
        XCTAssertEqual(back.entries.first?.id, good.entries.first?.id)
        file.keepCopy()
        try Data("{\"config\": nonsense".utf8).write(to: file.url)
        guard case .damaged = file.load() else { return XCTFail("it is damaged") }
        XCTAssertEqual(file.recover()?.entries.count, 1)
        XCTAssertTrue(FileManager.default.fileExists(atPath: file.broken.path))
        // A damaged file never takes the place of the good copy.
        file.keepCopy()
        XCTAssertEqual(file.recover()?.entries.count, 1)
    }

    func testOneOddEntryDoesNotCostTheWholeFile() throws {
        let json = "{\"config\":{\"groups\":{}},\"entries\":[{\"date\":\"2026-12-01\",\"category\":\"Rent\",\"amount\":900}," +
            "{\"id\":\"nope\",\"amount\":5,\"createdAt\":12}]}"
        let state = try XCTUnwrap(SavedFile.read(Data(json.utf8)))
        XCTAssertEqual(state.entries.count, 2)
        XCTAssertEqual(state.entries.first?.category, "Rent")
    }

    func testASubscriptionKeepsItsIdentity() throws {
        let sub = streaming()
        let back = try JSONDecoder().decode(Repeating.self, from: JSONEncoder().encode(sub))
        XCTAssertEqual(back.id, sub.id)
        let old = "{\"category\":\"Subscriptions\",\"amount\":9.99,\"freq\":\"Monthly\",\"start\":\"2026-07-04\",\"end\":null}"
        XCTAssertEqual(try JSONDecoder().decode(Repeating.self, from: Data(old.utf8)).amount, 9.99)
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
        XCTAssertEqual(Engine.counted(model, y: 2027, m: 1, today: today).first?.amount ?? -1, 1600, accuracy: 0.001)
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

    /// Bills with a bit of everything, and one bank file against it.
    private func review(_ csv: String, _ entries: [Entry] = [], picks: [String: String] = [:], leftOut: Set<Int> = [],
                        forced: Set<Int> = [], rules: [ImportRule] = []) -> [ImportLine] {
        var c = oneLine(.bills, Item(name: "Electricity", amount: 110, day: 8, auto: false), start: "2026-07-01")
        c.groups["Bills"]?.append(Item(name: "Car Insurance", amount: 140, day: 15))
        c.groups["Bills"]?.append(Item(name: "Subscriptions"))
        c.groups["Income"] = [Item(name: "Paycheck", amount: 2400, day: 1)]
        c.expenses = [ExpenseCategory(name: "Groceries", budget: 400), ExpenseCategory(name: "Dining Out", budget: 100)]
        c.repeating = [streaming()]
        c.rules = rules
        let rows = BankImport.read("Date,Description,Amount\n" + csv, spending: .negative).rows
        let list = entries.compactMap { e in
            Day.parse(e.date).map { Row(d: $0, c: e.category, a: e.amount, covers: Day.parse(e.covers), sub: e.sub, id: e.id) }
        }
        var byRow: [Int: String] = [:]
        for r in rows { for (word, category) in picks where r.description.contains(word) { byRow[r.id] = category } }
        return BankImport.review(rows, picks: byRow, leftOut: leftOut, forced: forced, entries: entries,
                                 model: Engine.buildModel(c, rows: list, year: 2026))
    }

    func testImportingTheSameFileTwiceAddsNothing() throws {
        let csv = "12/08/2026,CITY POWER,-107.42\n12/09/2026,CORNER COFFEE,-4.50\n12/09/2026,CORNER COFFEE,-4.50\n"
        let picks = ["POWER": "Electricity", "COFFEE": "Dining Out"]
        let first = review(csv, picks: picks)
        XCTAssertEqual(first.map { $0.status }, [.add, .add, .add])
        XCTAssertEqual(first[0].slot?.day, Day.of(2026, 12, 8))
        var entries = first.compactMap { BankImport.entry(for: $0, account: "Checking", existing: nil) }
        XCTAssertEqual(entries.count, 3)
        // Someone tidies them up afterwards; the bank's rows are still known, categories picked or not.
        entries[0].note = "December power"
        entries[0].date = "2026-12-10"
        entries[1].amount = 5
        XCTAssertEqual(review(csv, entries).map { $0.status }, [.alreadyThere, .alreadyThere, .alreadyThere])
        // A longer file with a third coffee: only that one is new.
        let more = review(csv + "12/09/2026,CORNER COFFEE,-4.50\n", entries, picks: picks)
        XCTAssertEqual(more.map { $0.status }, [.alreadyThere, .alreadyThere, .alreadyThere, .add])
        // Entries from before the bank's row was kept are matched on what they hold.
        let old = Entry(date: "2026-12-08", category: "Electricity", amount: 107.42, note: "CITY POWER")
        XCTAssertEqual(review(csv, [old], picks: picks)[0].status, .alreadyThere)
    }

    func testTheBankRowForABillThatWasTickedGoesIntoThatEntry() throws {
        let ticked = Entry(date: "2026-12-08", category: "Electricity", amount: 110, note: "Marked paid", covers: "2026-12-08",
                           source: Entry.ticked)
        let line = try XCTUnwrap(review("12/10/2026,CITY POWER,-107.42\n", [ticked], picks: ["POWER": "Electricity"]).first)
        XCTAssertEqual(line.status, .updates)
        XCTAssertEqual(line.replaces, ticked.id)
        XCTAssertEqual(line.was, 110)
        let after = try XCTUnwrap(BankImport.entry(for: line, account: "Checking", existing: ticked))
        XCTAssertEqual(after.id, ticked.id)
        XCTAssertEqual(after.amount, 107.42)
        XCTAssertEqual(after.date, "2026-12-10")
        XCTAssertEqual(after.covers, "2026-12-08")
        // One typed in by hand is not touched: same amount means it is there already, another amount is a new row.
        let typed = Entry(date: "2026-12-08", category: "Electricity", amount: 107.42, note: "power")
        XCTAssertEqual(review("12/10/2026,CITY POWER,-107.42\n", [typed], picks: ["POWER": "Electricity"]).first?.status, .maybeThere)
        // Even before it has a category.
        XCTAssertEqual(review("12/10/2026,CITY POWER,-107.42\n", [typed]).first?.status, .maybeThere)
        // Marked as skipped, and then the bank shows it after all.
        let skipped = Entry(date: "2026-12-15", category: "Car Insurance", amount: 0, note: "Skipped", covers: "2026-12-15")
        XCTAssertEqual(review("12/16/2026,ACME INSURANCE,-140.00\n", [skipped], picks: ["ACME": "Car Insurance"]).first?.status, .updates)
    }

    func testImportedRowsTakeThePlaceOfWhatCountsItself() throws {
        let csv = "12/01/2026,PAYROLL,2412.10\n12/04/2026,NETFLIX.COM 866,-17.49\n12/15/2026,ACME INSURANCE,-146.00\n12/16/2026,ACME INSURANCE,-20.00\n"
        let lines = review(csv, picks: ["PAYROLL": "Paycheck", "ACME": "Car Insurance"])
        XCTAssertEqual(lines.map { $0.status }, [.add, .add, .add, .onSetup])
        XCTAssertEqual(lines[0].slot?.day, Day.of(2026, 12, 1))
        XCTAssertEqual(lines[1].category, "Subscriptions")   // filed by the subscription's own name
        XCTAssertNotNil(lines[1].slot?.sub)
        XCTAssertEqual(lines[2].slot?.day, Day.of(2026, 12, 15))
        // The last one can still be added on top by hand.
        let insisted = review(csv, picks: ["PAYROLL": "Paycheck", "ACME": "Car Insurance"], forced: [lines[3].id])
        XCTAssertEqual(insisted[3].status, .add)
        XCTAssertNil(insisted[3].slot)
        // Leaving one row out says nothing about the merchant's other rows.
        let one = review(csv, picks: ["PAYROLL": "Paycheck", "ACME": "Car Insurance"], leftOut: [lines[2].id])
        XCTAssertEqual(one[2].status, .skipped)
        XCTAssertEqual(one[3].category, "Car Insurance")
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
