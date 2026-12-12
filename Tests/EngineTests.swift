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

    func testSetupFileRoundTrips() throws {
        let f = try load("sample")
        let data = try JSONEncoder().encode(f.config)
        let back = try JSONDecoder().decode(Config.self, from: data)
        XCTAssertEqual(back.expenses.map { $0.name }, f.config.expenses.map { $0.name })
        XCTAssertEqual(back.items(.bills).map { $0.amount }, f.config.items(.bills).map { $0.amount })
        XCTAssertEqual(back.start, f.config.start)
    }
}
