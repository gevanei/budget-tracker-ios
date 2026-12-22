import Foundation

/// Calendar arithmetic on whole days (days since 1970-01-01), so nothing depends on time zones.
enum Day {
    static func of(_ y: Int, _ m: Int, _ d: Int) -> Int {
        let yy = m <= 2 ? y - 1 : y
        let era = (yy >= 0 ? yy : yy - 399) / 400
        let yoe = yy - era * 400
        let mp = (m + 9) % 12
        let doy = (153 * mp + 2) / 5 + d - 1
        let doe = yoe * 365 + yoe / 4 - yoe / 100 + doy
        return era * 146097 + doe - 719468
    }

    static func ymd(_ n: Int) -> (y: Int, m: Int, d: Int) {
        let z = n + 719468
        let era = (z >= 0 ? z : z - 146096) / 146097
        let doe = z - era * 146097
        let yoe = (doe - doe / 1460 + doe / 36524 - doe / 146096) / 365
        let doy = doe - (365 * yoe + yoe / 4 - yoe / 100)
        let mp = (5 * doy + 2) / 153
        let d = doy - (153 * mp + 2) / 5 + 1
        let m = mp < 10 ? mp + 3 : mp - 9
        let y = yoe + era * 400 + (m <= 2 ? 1 : 0)
        return (y, m, d)
    }

    static func eom(_ y: Int, _ m: Int) -> Int {
        let leap = y % 4 == 0 && (y % 100 != 0 || y % 400 == 0)
        return [31, leap ? 29 : 28, 31, 30, 31, 30, 31, 31, 30, 31, 30, 31][m - 1]
    }

    static func monthEnd(_ y: Int, _ m: Int) -> Int { of(y, m, eom(y, m)) }

    static func parse(_ s: String?) -> Int? {
        guard let s = s else { return nil }
        let parts = s.prefix(10).split(separator: "-").compactMap { Int($0) }
        guard parts.count == 3 else { return nil }
        return of(parts[0], parts[1], parts[2])
    }

    static func iso(_ n: Int) -> String {
        let t = ymd(n)
        return String(format: "%04d-%02d-%02d", t.y, t.m, t.d)
    }

    static func from(_ date: Date) -> Int {
        let c = Calendar.current.dateComponents([.year, .month, .day], from: date)
        return of(c.year ?? 1970, c.month ?? 1, c.day ?? 1)
    }

    static func date(_ n: Int) -> Date {
        let t = ymd(n)
        return Calendar.current.date(from: DateComponents(year: t.y, month: t.m, day: t.d, hour: 12)) ?? Date()
    }

    static func today() -> Int {
        #if DEBUG
        // CI pins the day, so the sample budget looks the same whenever the screenshots are taken.
        if let pinned { return pinned }
        #endif
        return from(Date())
    }

    #if DEBUG
    private static let pinned = parse(ProcessInfo.processInfo.environment["BT_TODAY"])
    #endif
}

struct Row {
    let d: Int
    let c: String
    let a: Double
    var covers: Int? = nil   // the date of the one occurrence that this entry is the real payment for
    var sub: String? = nil   // the subscription that occurrence belongs to; nil = the line itself
    var extra = false        // marked as something on top of the planned ones
    var id: UUID? = nil
}

/// One occurrence of a line or subscription that a logged entry has taken the place of.
struct Settled {
    let due: Int        // the date it was down for
    let paid: Int       // the date of the entry
    let amount: Double  // what the entry came to (0 when it was skipped)
    var entry: UUID? = nil
    var guessed = false // worked out from what was logged that month, not said by the entry itself
}

/// "From this day the amount is this."
struct AmountStep {
    let from: Int
    let amt: Double
}

/// One repeating line (from Setup, or a subscription) reduced to the numbers the arithmetic needs.
struct Prepared {
    var name: String
    var amt: Double
    var auto: Bool
    var n: Int          // every n months (0 when it repeats by days)
    var p: Int          // every p days (0 when it repeats by months)
    var H: Int          // anchor date
    var dayA: Int       // day of the month
    var mA: Int         // anchor month number (year * 12 + month)
    var lo: Int?        // nothing counts on or before this day
    var hi: Int?        // nothing counts after this day
    var label: String? = nil   // a subscription's own name, when it has one
    var sub: String? = nil     // a subscription's id
    var steps: [AmountStep] = []   // later amounts, oldest first; `amt` is the amount before the first of them
    var after: Int? = nil      // these days are in force after this date, when others were before them
    var until: Int? = nil      // and through this date, when others follow
    var past: [Prepared] = []  // the days it fell on before, oldest first

    /// Every schedule the line has had, oldest first, ending with the present one.
    var phases: [Prepared] { past.isEmpty ? [self] : past + [self] }

    /// The amount in force on a day.
    func amount(on day: Int) -> Double {
        var v = amt
        for s in steps where s.from <= day { v = s.amt }
        return v
    }

    /// Whether the line has an amount at any time.
    var everUsed: Bool { amt > 0 || steps.contains { $0.amt > 0 } }

    /// Whether it counted itself on a day; `auto` is whether it does now.
    func auto(on day: Int) -> Bool {
        for phase in past { if let until = phase.until, day <= until { return phase.auto } }
        return auto
    }

    /// Around how many days either side of one date still belong to that date and not to the next one.
    var gap: Int { p > 0 ? (p - 1) / 2 : 14 }
}

/// One dated amount on the bills list or calendar.
struct Due: Identifiable {
    let name: String
    let category: String
    let group: MoneyGroup
    let amount: Double
    let day: Int
    let auto: Bool
    let paid: Bool
    var paidOn: Int? = nil        // the date of the entry logged in its place, when there is one
    var paidAmount: Double? = nil // what that entry came to (0 when it was skipped)
    var sub: String? = nil        // the subscription it is a charge of; nil for a line on Setup
    var entry: UUID? = nil        // the entry logged in its place
    var guessed = false           // that entry never said so; it was worked out from the month it was logged in
    var id: String { "\(name)|\(category)|\(sub ?? "")|\(day)|\(auto)" }

    /// Something to pay: a bill, a debt payment, or a subscription under everyday spending.
    var isBill: Bool { group == .bills || group == .debt || (group == .expenses && sub != nil) }
    var skipped: Bool { paidOn != nil && (paidAmount ?? 0) == 0 }
}

/// One date an entry could be the real payment for: of a line on Setup, or of a subscription under it.
struct Slot: Hashable {
    let day: Int
    let sub: String?
    let title: String   // the subscription's name, or the line's
    let amount: Double
    let auto: Bool
}

struct BudgetCategory {
    let group: MoneyGroup
    let name: String
    let item: Item?
    let spending: ExpenseCategory?
    let pi: Prepared?

    /// The monthly budget of an everyday spending category in the month a day is in.
    func plan(on day: Int) -> Double { spending?.budget(on: day) ?? 0 }
}

struct BudgetModel {
    let cfg: Config
    let cats: [BudgetCategory]
    let rep: [Prepared]
    let rows: [Row]
    var byCategory: [String: [Row]] = [:]
    var settled: [String: [Settled]] = [:]       // by line: the occurrences an entry was logged in place of
    var settledSubs: [String: [Settled]] = [:]   // the same by subscription id

    func cat(_ name: String) -> BudgetCategory? { cats.first { $0.name == name } }
    func settled(_ name: String) -> [Settled] { settled[name] ?? [] }
    func settled(sub: String?) -> [Settled] { sub.flatMap { settledSubs[$0] } ?? [] }
    func subs(_ name: String) -> [Prepared] { rep.filter { $0.name == name } }
}

struct BudgetLine: Identifiable {
    let group: MoneyGroup
    let name: String
    let actual: Double
    let plan: Double
    var id: String { name }
}

struct MonthView {
    let y: Int
    let m: Int
    let actual: [MoneyGroup: Double]
    let plan: [MoneyGroup: Double]
    let lines: [BudgetLine]
    let out: Double
    let left: Double
    let carried: Double
    let current: Bool
    let safe: Double?
    let onTrack: Bool
}

struct Goal: Identifiable {
    let name: String
    let total: Double
    let target: Double
    let pct: Double?
    var id: String { name }
}

struct DebtLine: Identifiable {
    let name: String
    let now: Double
    let orig: Double
    let apr: Double
    let payment: Double
    var id: String { name }
}

struct Balances {
    let goals: [Goal]
    let debts: [DebtLine]
    let owed: Double
    let paidOff: Double?
}

/// The same arithmetic as the spreadsheet's hidden Calc tab, so the phone and the workbook agree.
enum Engine {
    static let monthsStep: [String: Int] = ["Every 3 months": 3, "Every 6 months": 6, "Yearly": 12]
    static let frequencies = ["Monthly", "Every 2 weeks", "Weekly", "Every 3 months", "Every 6 months", "Yearly"]

    static func floorDiv(_ a: Int, _ b: Int) -> Int {
        let q = a / b
        return (a % b != 0 && ((a < 0) != (b < 0))) ? q - 1 : q
    }

    /// The numbers behind "Monthly on the 15th" or "Every 2 weeks from this date".
    private static func schedule(freq: String, day: Int?, date: String?, start: Int?, year: Int)
        -> (n: Int, p: Int, H: Int, dayA: Int, mA: Int) {
        let p = freq == "Weekly" ? 7 : (freq == "Every 2 weeks" ? 14 : 0)
        let n = p > 0 ? 0 : (monthsStep[freq] ?? 1)
        let H: Int
        let dayA: Int
        if let anchor = Day.parse(date) {
            H = anchor
            dayA = Day.ymd(anchor).d
        } else {
            let b = Day.ymd(start ?? Day.of(year, 1, 1))
            let dd = max(1, day ?? 1)
            H = Day.of(b.y, b.m, min(dd, Day.eom(b.y, b.m)))
            dayA = max(1, min(31, day ?? 1))
        }
        let h = Day.ymd(H)
        return (n, p, H, dayA, h.y * 12 + h.m)
    }

    private static func steps(_ changes: [AmountChange]?) -> [AmountStep] {
        var out: [AmountStep] = []
        for c in changes ?? [] {
            guard let from = Day.parse(c.from) else { continue }
            out.removeAll { $0.from == from }
            out.append(AmountStep(from: from, amt: max(0, c.amount)))
        }
        return out.sorted { $0.from < $1.from }
    }

    static func prepItem(_ it: Item, _ cfg: Config, year: Int) -> Prepared {
        let start = Day.parse(cfg.start)
        func make(_ freq: String, _ day: Int?, _ date: String?, _ auto: Bool) -> Prepared {
            let s = schedule(freq: freq, day: day, date: date, start: start, year: year)
            return Prepared(name: it.name, amt: it.amount, auto: auto && it.everUsed && start != nil, n: s.n, p: s.p, H: s.H,
                            dayA: s.dayA, mA: s.mA, lo: start.map { $0 - 1 }, hi: nil, steps: steps(it.changes))
        }
        var now = make(it.freq, it.day, it.date, it.auto)
        var after: Int? = nil
        for w in (it.was ?? []).sorted(by: { $0.until < $1.until }) {
            guard let until = Day.parse(w.until) else { continue }
            if let after, until <= after { continue }
            var phase = make(w.freq, w.day, w.date, w.auto ?? it.auto)
            phase.after = after
            phase.until = until
            now.past.append(phase)
            after = until
        }
        now.after = after
        return now
    }

    static func prepRepeating(_ it: Repeating) -> Prepared? {
        guard let H = Day.parse(it.start) else { return nil }
        let s = schedule(freq: it.freq, day: nil, date: it.start, start: H, year: Day.ymd(H).y)
        var pi = Prepared(name: it.category, amt: it.amount, auto: true, n: s.n, p: s.p, H: H, dayA: s.dayA, mA: s.mA,
                          lo: H - 1, hi: Day.parse(it.end), label: it.title, sub: it.id.uuidString, steps: steps(it.changes))
        pi.auto = pi.everUsed
        return pi
    }

    /// Index of the latest occurrence on or before day x, on the line's present days.
    static func k(_ pi: Prepared, _ x: Int) -> Int {
        if pi.n > 0 {
            let t = Day.ymd(x)
            let passed = t.d < min(pi.dayA, Day.eom(t.y, t.m)) ? 1 : 0
            return floorDiv(t.y * 12 + t.m - passed - pi.mA, pi.n)
        }
        return floorDiv(x - pi.H, pi.p)
    }

    /// Occurrences in (a, b], on the line's present days.
    static func occ(_ pi: Prepared, _ a: Int, _ b: Int) -> Int { b <= a ? 0 : max(0, k(pi, b) - k(pi, a)) }

    /// What a line's occurrences in (low, high] come to, each at the amount and on the days in force at the
    /// time, leaving out the dates in `skipping`.
    static func total(_ pi: Prepared, _ low: Int, _ high: Int, skipping: [Int] = []) -> Double {
        if high <= low { return 0 }
        var sum = 0.0
        for phase in pi.phases {
            sum += stepped(phase, max(low, phase.after ?? low), min(high, phase.until ?? high))
        }
        for d in skipping where d > low && d <= high { sum -= pi.amount(on: d) }
        return sum
    }

    private static func stepped(_ pi: Prepared, _ low: Int, _ high: Int) -> Double {
        if high <= low { return 0 }
        var sum = 0.0
        var from = low
        var amt = pi.amt
        for s in pi.steps {
            let edge = min(s.from - 1, high)   // occurrences on or after s.from use the new amount
            if edge > from {
                sum += amt * Double(occ(pi, from, edge))
                from = edge
            }
            amt = s.amt
        }
        if high > from { sum += amt * Double(occ(pi, from, high)) }
        return sum
    }

    /// What a self-counting line adds in (a, b], never past today. Dates in `skipping` were settled by a
    /// logged entry instead, so they are not counted here as well.
    static func autoAmount(_ pi: Prepared, _ a: Int, _ b: Int, today: Int, skipping: [Int] = []) -> Double {
        guard let lo = pi.lo else { return 0 }
        let low = max(a, lo)
        var high = min(b, today)
        if let hi = pi.hi { high = min(high, hi) }
        var sum = 0.0
        for phase in pi.phases where phase.auto {
            sum += stepped(phase, max(low, phase.after ?? low), min(high, phase.until ?? high))
        }
        for d in skipping where d > low && d <= high && pi.auto(on: d) { sum -= pi.amount(on: d) }
        return sum
    }

    /// Whether a line falls on exactly this day, with an amount.
    static func isDue(_ pi: Prepared, _ day: Int) -> Bool {
        if let lo = pi.lo, day <= lo { return false }
        if let hi = pi.hi, day > hi { return false }
        return nextDate(pi, from: day) == day && pi.amount(on: day) > 0
    }

    /// The occurrences of one line or subscription that an entry was logged in place of. An entry pointing at a
    /// day it does not fall on is an ordinary entry, and so is a second entry pointing at the same day.
    static func settled(_ pi: Prepared, rows: [Row]) -> [Settled] {
        var out: [Settled] = []
        for r in rows where r.sub == pi.sub {
            guard let due = r.covers, isDue(pi, due) else { continue }
            if out.contains(where: { $0.due == due }) { continue }
            out.append(Settled(due: due, paid: r.d, amount: r.a, entry: r.id))
        }
        return out
    }

    /// The first date on or after a day that a line falls on, whatever its amount is then.
    static func nextDate(_ pi: Prepared, from day: Int) -> Int {
        for phase in pi.past {
            let d = following(phase, max(day, (phase.after ?? day - 1) + 1))
            if let until = phase.until, d <= until { return d }
        }
        return following(pi, max(day, (pi.after ?? day - 1) + 1))
    }

    private static func following(_ pi: Prepared, _ day: Int) -> Int {
        if pi.n > 0 {
            let mi = pi.mA + (k(pi, day - 1) + 1) * pi.n
            let y = floorDiv(mi - 1, 12)
            let m = (mi - 1) - y * 12 + 1
            return Day.of(y, m, min(pi.dayA, Day.eom(y, m)))
        }
        return pi.H + (floorDiv(day - 1 - pi.H, pi.p) + 1) * pi.p
    }

    /// The month a number of months after another, as (year, month).
    static func month(_ y: Int, _ m: Int, plus: Int) -> (y: Int, m: Int) {
        let i = y * 12 + (m - 1) + plus
        let yy = floorDiv(i, 12)
        return (yy, i - yy * 12 + 1)
    }

    static func buildModel(_ cfg: Config, rows: [Row], year: Int) -> BudgetModel {
        var cats: [BudgetCategory] = []
        var seen = Set<String>()
        func add(_ c: BudgetCategory) {
            guard !c.name.isEmpty, !seen.contains(c.name) else { return }
            seen.insert(c.name)
            cats.append(c)
        }
        for g in [MoneyGroup.income, .bills] {
            for it in cfg.items(g) { add(BudgetCategory(group: g, name: it.name, item: it, spending: nil, pi: prepItem(it, cfg, year: year))) }
        }
        for e in cfg.expenses { add(BudgetCategory(group: .expenses, name: e.name, item: nil, spending: e, pi: nil)) }
        for g in [MoneyGroup.savings, .debt] {
            for it in cfg.items(g) { add(BudgetCategory(group: g, name: it.name, item: it, spending: nil, pi: prepItem(it, cfg, year: year))) }
        }
        var model = BudgetModel(cfg: cfg, cats: cats, rep: (cfg.repeating ?? []).compactMap(prepRepeating), rows: rows,
                                byCategory: Dictionary(grouping: rows, by: { $0.c }))
        let linked = rows.filter { $0.covers != nil && $0.sub != nil }
        if !linked.isEmpty {
            for r in model.rep {
                guard let id = r.sub else { continue }
                let list = settled(r, rows: linked)
                if !list.isEmpty { model.settledSubs[id] = list }
            }
        }
        for c in cats {
            guard let pi = c.pi, pi.everUsed, let mine = model.byCategory[c.name] else { continue }
            var list = settled(pi, rows: mine)
            if pi.phases.contains(where: { !$0.auto }) { list += guessed(model, c, pi, said: list, rows: mine) }
            if !list.isEmpty { model.settled[c.name] = list }
        }
        return model
    }

    /// For a line you log yourself: the dates that what was logged in the same month has paid, when the entries do
    /// not say. A bill that falls once in the month counts as paid when the entry is at least half of what was
    /// planned, because bills like electricity are rarely the round number on Setup.
    private static func guessed(_ model: BudgetModel, _ cat: BudgetCategory, _ pi: Prepared, said: [Settled], rows: [Row]) -> [Settled] {
        var months: [Int: [Row]] = [:]
        for r in rows where !r.extra {
            if let covered = r.covers, r.sub == nil, said.contains(where: { $0.due == covered }) { continue }
            if let covered = r.covers, r.sub != nil, model.settled(sub: r.sub).contains(where: { $0.due == covered }) { continue }
            let t = Day.ymd(r.d)
            months[t.y * 12 + t.m - 1, default: []].append(r)
        }
        var out: [Settled] = []
        for (index, loose) in months {
            let (y, m) = month(0, 1, plus: index)
            let logged = loose.reduce(0.0) { $0 + $1.a }
            guard logged > 0, let last = loose.max(by: { $0.d < $1.d }) else { continue }
            let open = asked(model, cat.name, pi, y: y, m: m).filter { d in !pi.auto(on: d.day) && !said.contains(where: { $0.due == d.day }) }
            let lenient = open.count == 1 && (cat.group == .bills || cat.group == .debt)
            var needed = 0.0
            for d in open {
                needed += d.amount
                if logged + 0.005 >= needed || (lenient && logged >= d.amount / 2) {
                    out.append(Settled(due: d.day, paid: last.d, amount: open.count == 1 ? logged : d.amount, entry: last.id, guessed: true))
                }
            }
        }
        return out
    }

    /// The dates of a line in one month and what each asks for. Under a line you log yourself, subscriptions are
    /// part of its amount and not on top of it: what they come to is taken off, and a line they fill (nearly)
    /// completely asks for nothing.
    static func asked(_ model: BudgetModel, _ name: String, _ pi: Prepared, y: Int, m: Int) -> [(day: Int, amount: Double)] {
        let a = Day.of(y, m, 1), b = Day.monthEnd(y, m)
        var credit = 0.0
        if !pi.auto(on: b) {
            for r in model.rep where r.name == name {
                for d in dates(r, from: a, through: b) { credit += r.amount(on: d) }
            }
        }
        var out: [(day: Int, amount: Double)] = []
        for d in dates(pi, from: a, through: b) {
            let amount = pi.amount(on: d)
            if amount <= 0 { continue }
            let used = pi.auto(on: d) ? 0 : min(credit, amount)
            credit -= used
            let rest = ((amount - used) * 100).rounded() / 100
            if used > 0 && rest < max(1, amount * 0.1) { continue }
            out.append((d, rest))
        }
        return out
    }

    static func catActual(_ model: BudgetModel, _ cat: BudgetCategory, _ a: Int, _ b: Int, today: Int) -> Double {
        var v = 0.0
        if let pi = cat.pi {
            v = autoAmount(pi, a, b, today: today, skipping: model.settled(cat.name).map { $0.due })
        }
        for r in model.rep where r.name == cat.name {
            v += autoAmount(r, a, b, today: today, skipping: model.settled(sub: r.sub).map { $0.due })
        }
        for r in model.byCategory[cat.name] ?? [] where r.d > a && r.d <= b { v += r.a }
        return v
    }

    /// The plan for (a, b]. Something paid on another day than its own is planned for the day it was paid, so
    /// the month it was paid in is not shown as over and the month it was due in is not shown as still owing.
    /// A line with no amount of its own is planned at what the subscriptions under it come to.
    static func catPlan(_ model: BudgetModel, _ cat: BudgetCategory, _ a: Int, _ b: Int) -> Double {
        if cat.group == .expenses { return cat.plan(on: b) }
        if let pi = cat.pi, pi.everUsed, let own = planned(pi, model.settled(cat.name), a, b) { return own }
        var plan = 0.0
        for r in model.rep where r.name == cat.name { plan += planned(r, model.settled(sub: r.sub), a, b) ?? 0 }
        return plan
    }

    /// Nil when nothing of it falls in (a, b], neither by its own date nor by the day it was paid.
    private static func planned(_ pi: Prepared, _ settled: [Settled], _ a: Int, _ b: Int) -> Double? {
        let isSub = pi.sub != nil
        let low = isSub ? max(a, pi.lo ?? a) : a
        let high = isSub ? min(b, pi.hi ?? b) : b
        var plan = total(pi, low, high)
        var any = plan > 0
        for e in settled {
            let amount = pi.amount(on: e.due)
            if e.due > a && e.due <= b { plan -= amount }
            if e.paid > a && e.paid <= b {
                plan += amount
                any = true
            }
        }
        return any ? max(0, plan) : nil
    }

    static func windowLeft(_ model: BudgetModel, _ a: Int, _ b: Int, today: Int) -> Double {
        var left = 0.0
        for c in model.cats {
            let v = catActual(model, c, a, b, today: today)
            left += c.group == .income ? v : -v
        }
        return left
    }

    static func monthView(_ model: BudgetModel, y: Int, m: Int, today: Int) -> MonthView {
        let a = Day.of(y, m, 1) - 1
        let b = Day.monthEnd(y, m)
        var actual: [MoneyGroup: Double] = [:]
        var plan: [MoneyGroup: Double] = [:]
        for g in MoneyGroup.allCases { actual[g] = 0; plan[g] = 0 }
        var lines: [BudgetLine] = []
        for c in model.cats {
            let act = catActual(model, c, a, b, today: today)
            let pl = catPlan(model, c, a, b)
            actual[c.group, default: 0] += act
            plan[c.group, default: 0] += pl
            lines.append(BudgetLine(group: c.group, name: c.name, actual: act, plan: pl))
        }
        let out = actual[.bills]! + actual[.expenses]! + actual[.savings]! + actual[.debt]!
        var left = actual[.income]! - out
        var carried = 0.0
        if model.cfg.rollover {
            carried = windowLeft(model, -10_000_000, a, today: today)
            left += carried
        }
        let t = Day.ymd(today)
        let current = t.y == y && t.m == m
        let safe: Double? = current ? max(0, plan[.expenses]! - actual[.expenses]!) / Double(b - today + 1) : nil
        let onTrack = actual[.bills]! + actual[.expenses]! <= plan[.bills]! + plan[.expenses]! + 0.005
        return MonthView(y: y, m: m, actual: actual, plan: plan, lines: lines, out: out, left: left, carried: carried,
                         current: current, safe: safe, onTrack: onTrack)
    }

    /// What an amount at some frequency comes to per month on average.
    static func monthly(_ amount: Double, freq: String) -> Double {
        switch freq {
        case "Weekly": return amount * 52 / 12
        case "Every 2 weeks": return amount * 26 / 12
        case "Every 3 months": return amount / 3
        case "Every 6 months": return amount / 6
        case "Yearly": return amount / 12
        default: return amount
        }
    }

    /// Every date a line falls on from one day through another, whether or not it counts itself.
    static func dates(_ pi: Prepared, from: Int, through: Int) -> [Int] {
        var lower = from
        if let lo = pi.lo { lower = max(lower, lo + 1) }
        var upper = through
        if let hi = pi.hi { upper = min(upper, hi) }
        var out: [Int] = []
        var x = nextDate(pi, from: lower)
        while x <= upper && out.count < 400 {
            out.append(x)
            x = nextDate(pi, from: x + 1)
        }
        return out
    }

    /// Everything due in one month for the given groups, in date order. A date that an entry was logged in
    /// place of is settled, whenever that entry is dated. Otherwise a line that counts itself is paid once its
    /// day has come, and a line you log yourself is not paid yet.
    static func due(_ model: BudgetModel, y: Int, m: Int, today: Int, groups: [MoneyGroup] = MoneyGroup.allCases) -> [Due] {
        var out: [Due] = []
        for c in model.cats where groups.contains(c.group) { out += due(model, c, y: y, m: m, today: today) }
        return out.sorted { $0.day != $1.day ? $0.day < $1.day : $0.name < $1.name }
    }

    /// The same for one line and the subscriptions under it.
    static func due(_ model: BudgetModel, _ c: BudgetCategory, y: Int, m: Int, today: Int) -> [Due] {
        let a = Day.of(y, m, 1)
        let b = Day.monthEnd(y, m)
        var out: [Due] = []
        func add(_ pi: Prepared, _ day: Int, _ amount: Double, _ done: [Settled]) {
            let auto = pi.auto(on: day)
            var d = Due(name: pi.label ?? c.name, category: c.name, group: c.group, amount: amount, day: day, auto: auto,
                        paid: auto && day <= today, sub: pi.sub)
            if let e = done.first(where: { $0.due == day }) {
                d = Due(name: d.name, category: c.name, group: c.group, amount: amount, day: day, auto: auto, paid: true,
                        paidOn: e.paid, paidAmount: e.amount, sub: pi.sub, entry: e.entry, guessed: e.guessed)
            }
            out.append(d)
        }
        if let pi = c.pi, pi.everUsed {
            let done = model.settled(c.name)
            let asks = asked(model, c.name, pi, y: y, m: m)
            for d in dates(pi, from: a, through: b) {
                if let ask = asks.first(where: { $0.day == d }) {
                    add(pi, d, ask.amount, done)
                } else if done.contains(where: { $0.due == d }) {
                    add(pi, d, pi.amount(on: d), done)
                }
            }
        }
        for r in model.rep where r.name == c.name && r.everUsed {
            let done = model.settled(sub: r.sub)
            for d in dates(r, from: a, through: b) where r.amount(on: d) > 0 { add(r, d, r.amount(on: d), done) }
        }
        return out
    }

    /// The unsettled dates closest to a day, for a line and each subscription under it: the latest one on or
    /// before it, if that is recent (within about three weeks, or one period for weekly ones), and the next one
    /// after it. These are what an entry logged on that day could be the payment for.
    static func openSlots(_ model: BudgetModel, _ name: String, near day: Int) -> [Slot] {
        guard let cat = model.cat(name), cat.pi?.everUsed == true || model.rep.contains(where: { $0.name == name }) else { return [] }
        var periods: [String: Int] = [:]   // days, for weekly ones; keyed by subscription id, "" for the line
        if let pi = cat.pi, pi.p > 0 { periods[""] = pi.p }
        for r in model.subs(name) where r.p > 0 { periods[r.sub ?? ""] = r.p }
        var before: [String: Slot] = [:]
        var next: [String: Slot] = [:]
        let from = Day.ymd(day - 31)
        for i in 0..<15 {
            let (y, m) = month(from.y, from.m, plus: i)
            if Day.monthEnd(y, m) < day - 31 { continue }
            for d in due(model, cat, y: y, m: m, today: day) where d.paidOn == nil {
                let key = d.sub ?? ""
                let slot = Slot(day: d.day, sub: d.sub, title: d.name, amount: d.amount, auto: d.auto)
                if d.day <= day {
                    let reach = periods[key].map { $0 - 1 } ?? 20
                    if d.day >= day - reach, d.day > (before[key]?.day ?? Int.min) { before[key] = slot }
                } else if d.day < (next[key]?.day ?? Int.max) {
                    // A subscription renewing months from now is not what an everyday entry is about.
                    if d.sub == nil || d.day - day <= 31 { next[key] = slot }
                }
            }
            // The line's own next date can be a year away; everything else is close by.
            if i >= 2 && (cat.pi?.everUsed != true || next[""] != nil) { break }
        }
        return (Array(before.values) + Array(next.values)).sorted { ($0.day, $0.title) < ($1.day, $1.title) }
    }

    /// Which of those dates an entry most likely pays, if one is close enough to guess.
    ///
    /// A subscription's charge needs a sign that it is meant: its name in the text, or about its price. For the
    /// line itself the day is enough, except across a month end for a line you log yourself: such lines are often
    /// logged several times a month, and the guess would move next month's plan into this one, so there the amount
    /// has to be about right as well.
    static func likelySlot(_ model: BudgetModel, _ name: String, near day: Int, amount: Double? = nil, text: String? = nil,
                           taken: Set<Slot> = []) -> Slot? {
        guard let cat = model.cat(name) else { return nil }
        let open = openSlots(model, name, near: day).filter { !taken.contains($0) }
        let words = (text ?? "").lowercased()

        var best: (slot: Slot, named: Bool, off: Double, days: Int)? = nil
        for s in open where s.sub != nil {
            guard let pi = model.rep.first(where: { $0.sub == s.sub }) else { continue }
            let days = abs(s.day - day)
            if days > (pi.p > 0 ? pi.gap : 10) { continue }
            let named = names(s.title, in: words)
            let off = amount.map { abs($0 - s.amount) } ?? Double.infinity
            // Under everyday spending an ordinary purchase can come close by chance, so the price has to match.
            let near = off <= (cat.group == .expenses ? 0.5 : max(1, s.amount * 0.15))
            if !(named && (amount == nil || off <= max(5, s.amount * 0.5))) && !near { continue }
            if let b = best {
                let better = named != b.named ? named : (abs(off - b.off) > 0.004 ? off < b.off : days < b.days)
                if !better { continue }
            }
            best = (s, named, off, days)
        }
        if let best { return best.slot }

        guard let pi = cat.pi else { return nil }
        let reach = pi.p > 0 ? pi.gap : (pi.n == 1 ? 15 : 31)   // never as far as halfway to the next one
        let t = Day.ymd(day)
        let dated = cat.item?.day != nil || cat.item?.date != nil
        let near = open.filter { s in
            if s.sub != nil || abs(s.day - day) > reach { return false }
            if s.auto { return true }
            let o = Day.ymd(s.day)
            if o.y == t.y && o.m == t.m { return true }
            guard dated, let amount, abs(s.day - day) <= 10 else { return false }
            return abs(amount - s.amount) <= s.amount * 0.25
        }
        return near.min { abs($0.day - day) < abs($1.day - day) }
    }

    /// Whether a subscription's name, or its first real word, is in some bank text.
    static func names(_ title: String, in text: String) -> Bool {
        let name = title.lowercased().trimmingCharacters(in: .whitespaces)
        if name.count < 3 || text.isEmpty { return false }
        if text.contains(name) { return true }
        guard let first = name.split(whereSeparator: { !$0.isLetter && !$0.isNumber }).first, first.count >= 5 else { return false }
        return text.contains(first)
    }

    /// What each group actually came to in one month, without the rollover arithmetic.
    static func groupActuals(_ model: BudgetModel, y: Int, m: Int, today: Int) -> [MoneyGroup: Double] {
        let a = Day.of(y, m, 1) - 1
        let b = Day.monthEnd(y, m)
        var out: [MoneyGroup: Double] = [:]
        for c in model.cats { out[c.group, default: 0] += catActual(model, c, a, b, today: today) }
        return out
    }

    /// What to pay next, one row for each bill, debt and subscription: first what is overdue, then what is coming.
    static func comingUp(_ model: BudgetModel, today: Int, count: Int) -> [Due] {
        let t = Day.ymd(today)
        var seen = Set<String>()
        var out: [Due] = []
        for i in -1...12 {
            let (y, m) = month(t.y, t.m, plus: i)
            for d in due(model, y: y, m: m, today: today) where d.isBill && !d.paid {
                // Something missed at the end of last month still shows for a week.
                if i < 0 && d.day < today - 7 { continue }
                if seen.insert(d.sub ?? d.category).inserted { out.append(d) }
            }
            if i >= 1 && out.count >= count { break }
        }
        return Array(out.sorted { $0.day != $1.day ? $0.day < $1.day : $0.name < $1.name }.prefix(count))
    }

    static func balances(_ model: BudgetModel, today: Int) -> Balances {
        let asof = Day.parse(model.cfg.asof) ?? 0
        var goals: [Goal] = []
        var debts: [DebtLine] = []
        for c in model.cats {
            guard let it = c.item, let pi = c.pi else { continue }
            if c.group == .savings, (it.target ?? 0) > 0 || (it.saved ?? 0) > 0 || pi.everUsed {
                let total = (it.saved ?? 0) + catActual(model, c, asof, today, today: today)
                let target = it.target ?? 0
                goals.append(Goal(name: c.name, total: total, target: target, pct: target > 0 ? min(1, total / target) : nil))
            }
            if c.group == .debt, let balance = it.balance, balance > 0 {
                let paid = catActual(model, c, asof, today, today: today)
                let interest = (balance * (it.apr ?? 0) * Double(max(0, today - asof)) / 365 * 100).rounded() / 100
                let now = max(0, balance - paid + interest)
                let orig = (it.orig ?? 0) > 0 ? it.orig! : balance
                debts.append(DebtLine(name: c.name, now: now, orig: orig, apr: it.apr ?? 0, payment: pi.amount(on: today)))
            }
        }
        let owed = debts.reduce(0) { $0 + $1.now }
        let orig = debts.reduce(0) { $0 + $1.orig }
        return Balances(goals: goals, debts: debts, owed: owed, paidOff: orig > 0 ? max(0, min(1, 1 - owed / orig)) : nil)
    }

    /// What counted itself inside one month, newest first. A date settled by a logged entry shows as that entry,
    /// not here.
    static func counted(_ model: BudgetModel, y: Int, m: Int, today: Int) -> [Due] {
        due(model, y: y, m: m, today: today).filter { $0.auto && $0.paid && $0.paidOn == nil }
            .sorted { $0.day != $1.day ? $0.day > $1.day : $0.name < $1.name }
    }

    // MARK: Moving a line to other days

    /// Where a date of a line belongs after its days were corrected: the same month for something monthly, else
    /// the closest new date. Nil when nothing is close, or the new date is taken.
    static func moved(_ day: Int, to pi: Prepared, taken: Set<Int>) -> Int? {
        if isDue(pi, day) { return day }
        let t = Day.ymd(day)
        let near: [Int]
        if pi.n == 1 {
            near = dates(pi, from: Day.of(t.y, t.m, 1), through: Day.monthEnd(t.y, t.m))
        } else {
            near = dates(pi, from: day - pi.gap, through: day + pi.gap)
        }
        return near.filter { isDue(pi, $0) && !taken.contains($0) }.min { abs($0 - day) < abs($1 - day) }
    }

    /// The first date on new days that would not come too soon after the last one on the old days.
    static func firstAfterMove(from old: Prepared, to new: Prepared, today: Int) -> Int {
        let last = dates(old, from: today - 400, through: today).last
        let clear = min(old.gap, new.gap)
        return nextDate(new, from: max(today, last.map { $0 + clear + 1 } ?? today))
    }

    /// The line on other days from `first` on. Earlier months keep the days they had. The last old date before
    /// `first` stays only if it is not so close that it must be the same payment, unless it was settled already.
    static func reschedule(_ it: Item, freq: String, day: Int?, date: String?, first: Int, settled: [Int], cfg: Config) -> Item {
        var out = it
        out.freq = freq
        out.day = day
        out.date = date
        let year = Day.ymd(first).y
        let old = prepItem(it, cfg, year: year)
        var probe = out
        probe.was = nil
        let new = prepItem(probe, cfg, year: year)
        // The days it is on already: nothing moves, so there is nothing to remember.
        if dates(old, from: first, through: first + 800) == dates(new, from: first, through: first + 800) && isDue(old, first) { return it }
        let clear = min(old.gap, new.gap)
        var until = first - 1 - clear
        if let last = settled.filter({ $0 < first }).max() { until = max(until, last) }
        var kept: [PastSchedule] = []
        var cut = false
        for w in (it.was ?? []).sorted(by: { $0.until < $1.until }) {
            var w = w
            if let end = Day.parse(w.until), end >= until {
                w.until = Day.iso(until)
                cut = true
            }
            kept.append(w)
            if cut { break }
        }
        if !cut { kept.append(PastSchedule(until: Day.iso(until), freq: it.freq, day: it.day, date: it.date, auto: it.auto)) }
        out.was = kept
        return out
    }
}
