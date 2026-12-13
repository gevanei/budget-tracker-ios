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

    static func today() -> Int { from(Date()) }
}

struct Row {
    let d: Int
    let c: String
    let a: Double
    var covers: Int? = nil   // the date of the one occurrence of its line that this entry is the real payment for
}

/// One occurrence of a Setup line that a logged entry has taken the place of.
struct Settled {
    let due: Int        // the date it was down for
    let paid: Int       // the date of the entry
    let amount: Double  // what the entry came to (0 when it was skipped)
}

/// "From this day the amount is this."
struct AmountStep {
    let from: Int
    let amt: Double
}

/// One repeating line (from Setup, or a subscription-style item) reduced to the numbers the arithmetic needs.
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
    var steps: [AmountStep] = []   // later amounts, oldest first; `amt` is the amount before the first of them

    /// The amount in force on a day.
    func amount(on day: Int) -> Double {
        var v = amt
        for s in steps where s.from <= day { v = s.amt }
        return v
    }

    /// Whether the line has an amount at any time.
    var everUsed: Bool { amt > 0 || steps.contains { $0.amt > 0 } }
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
    var fromSetup = true          // a line on Setup, as opposed to a subscription
    var id: String { "\(name)|\(category)|\(day)|\(auto)" }
}

struct BudgetCategory {
    let group: MoneyGroup
    let name: String
    let item: Item?
    let budget: Double
    let pi: Prepared?
}

struct BudgetModel {
    let cfg: Config
    let cats: [BudgetCategory]
    let rep: [Prepared]
    let rows: [Row]
    var settled: [String: [Settled]] = [:]   // by category: the occurrences an entry was logged in place of

    func cat(_ name: String) -> BudgetCategory? { cats.first { $0.name == name } }
    func settled(_ name: String) -> [Settled] { settled[name] ?? [] }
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

struct Upcoming: Identifiable {
    let name: String
    let group: MoneyGroup
    let amount: Double
    let when: Int
    var id: String { name }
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

struct Occurrence: Identifiable {
    let name: String
    let d: Int
    let a: Double
    var id: String { "\(name)-\(d)" }
}

/// The same arithmetic as the spreadsheet's hidden Calc tab, so the phone and the workbook agree.
enum Engine {
    static let monthsStep: [String: Int] = ["Every 3 months": 3, "Every 6 months": 6, "Yearly": 12]
    static let frequencies = ["Monthly", "Every 2 weeks", "Weekly", "Every 3 months", "Every 6 months", "Yearly"]

    static func floorDiv(_ a: Int, _ b: Int) -> Int {
        let q = a / b
        return (a % b != 0 && ((a < 0) != (b < 0))) ? q - 1 : q
    }

    static func prepItem(_ it: Item, _ cfg: Config, year: Int) -> Prepared {
        let start = Day.parse(cfg.start)
        let p = it.freq == "Weekly" ? 7 : (it.freq == "Every 2 weeks" ? 14 : 0)
        let n = p > 0 ? 0 : (monthsStep[it.freq] ?? 1)
        var H: Int
        var dayA: Int
        if let anchor = Day.parse(it.date) {
            H = anchor
            dayA = Day.ymd(anchor).d
        } else {
            let b = Day.ymd(start ?? Day.of(year, 1, 1))
            let dd = max(1, it.day ?? 1)
            H = Day.of(b.y, b.m, min(dd, Day.eom(b.y, b.m)))
            dayA = max(1, min(31, it.day ?? 1))
        }
        let h = Day.ymd(H)
        var steps: [AmountStep] = []
        for c in it.changes ?? [] {
            guard let from = Day.parse(c.from) else { continue }
            steps.removeAll { $0.from == from }
            steps.append(AmountStep(from: from, amt: max(0, c.amount)))
        }
        steps.sort { $0.from < $1.from }
        return Prepared(name: it.name, amt: it.amount, auto: it.auto && it.everUsed && start != nil, n: n, p: p, H: H,
                        dayA: dayA, mA: h.y * 12 + h.m, lo: start.map { $0 - 1 }, hi: nil, steps: steps)
    }

    static func prepRepeating(_ it: Repeating) -> Prepared? {
        guard let H = Day.parse(it.start) else { return nil }
        let h = Day.ymd(H)
        let p = it.freq == "Weekly" ? 7 : (it.freq == "Every 2 weeks" ? 14 : 0)
        return Prepared(name: it.category, amt: it.amount, auto: it.amount > 0, n: p > 0 ? 0 : (monthsStep[it.freq] ?? 1), p: p,
                        H: H, dayA: h.d, mA: h.y * 12 + h.m, lo: H - 1, hi: Day.parse(it.end), label: it.title)
    }

    /// Index of the latest occurrence on or before day x.
    static func k(_ pi: Prepared, _ x: Int) -> Int {
        if pi.n > 0 {
            let t = Day.ymd(x)
            let passed = t.d < min(pi.dayA, Day.eom(t.y, t.m)) ? 1 : 0
            return floorDiv(t.y * 12 + t.m - passed - pi.mA, pi.n)
        }
        return floorDiv(x - pi.H, pi.p)
    }

    /// Occurrences in (a, b].
    static func occ(_ pi: Prepared, _ a: Int, _ b: Int) -> Int { b <= a ? 0 : max(0, k(pi, b) - k(pi, a)) }

    /// What a line's occurrences in (low, high] come to, each at the amount in force on its date, leaving out
    /// the dates in `skipping`.
    static func total(_ pi: Prepared, _ low: Int, _ high: Int, skipping: [Int] = []) -> Double {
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
        for d in skipping where d > low && d <= high { sum -= pi.amount(on: d) }
        return sum
    }

    /// What a self-counting line adds in (a, b], never past today. Dates in `skipping` were settled by a
    /// logged entry instead, so they are not counted here as well.
    static func autoAmount(_ pi: Prepared, _ a: Int, _ b: Int, today: Int, skipping: [Int] = []) -> Double {
        guard pi.auto, let lo = pi.lo else { return 0 }
        let low = max(a, lo)
        var high = min(b, today)
        if let hi = pi.hi { high = min(high, hi) }
        return total(pi, low, high, skipping: skipping)
    }

    /// Whether a line falls on exactly this day, with an amount.
    static func isDue(_ pi: Prepared, _ day: Int) -> Bool {
        if let lo = pi.lo, day <= lo { return false }
        if let hi = pi.hi, day > hi { return false }
        return occ(pi, day - 1, day) == 1 && pi.amount(on: day) > 0
    }

    /// The occurrences of one Setup line that an entry was logged in place of. An entry pointing at a day the
    /// line does not fall on is an ordinary entry, and so is a second entry pointing at the same day.
    static func settled(_ pi: Prepared, rows: [Row]) -> [Settled] {
        var out: [Settled] = []
        for r in rows where r.c == pi.name {
            guard let due = r.covers, isDue(pi, due) else { continue }
            if out.contains(where: { $0.due == due }) { continue }
            out.append(Settled(due: due, paid: r.d, amount: r.a))
        }
        return out
    }

    /// The next date on or after a day that a line falls on and that has not been settled already.
    static func nextUnpaid(_ model: BudgetModel, _ cat: BudgetCategory, from day: Int) -> Int? {
        guard let pi = cat.pi, pi.everUsed else { return nil }
        let done = model.settled(cat.name)
        var start = day
        if let lo = pi.lo { start = max(start, lo + 1) }
        var when = nextDate(pi, from: start)
        for _ in 0..<120 {
            if let hi = pi.hi, when > hi { return nil }
            if pi.amount(on: when) > 0 && !done.contains(where: { $0.due == when }) { return when }
            when = nextDate(pi, from: when + 1)
        }
        return nil
    }

    /// The unsettled dates of a line closest to a day: the latest one on or before it, if that is recent (within
    /// about three weeks, or one period for weekly lines), and the next one after it. These are what an entry
    /// logged on that day could be the payment for.
    static func openDates(_ model: BudgetModel, _ cat: BudgetCategory, near day: Int) -> [Int] {
        guard let pi = cat.pi, pi.everUsed else { return [] }
        let done = model.settled(cat.name)
        var out: [Int] = []
        let reach = pi.p > 0 ? pi.p - 1 : 20
        let back = dates(pi, from: day - reach, through: day).filter { d in
            pi.amount(on: d) > 0 && !done.contains(where: { $0.due == d })
        }
        if let last = back.last { out.append(last) }
        if let next = nextUnpaid(model, cat, from: day + 1) { out.append(next) }
        return out
    }

    /// Which of those dates an entry logged on a day most likely pays, if either is close enough to guess.
    /// For a line you log yourself the guess stays inside the entry's own month: such lines are often logged
    /// several times a month, and a guess across the month end would move next month's plan into this one.
    static func likelyDate(_ model: BudgetModel, _ cat: BudgetCategory, near day: Int) -> Int? {
        guard let pi = cat.pi else { return nil }
        let reach = pi.p > 0 ? (pi.p - 1) / 2 : (pi.n == 1 ? 15 : 31)   // never as far as halfway to the next one
        let t = Day.ymd(day)
        let near = openDates(model, cat, near: day).filter { d in
            if abs(d - day) > reach { return false }
            if pi.auto { return true }
            let o = Day.ymd(d)
            return o.y == t.y && o.m == t.m
        }
        return near.min { abs($0 - day) < abs($1 - day) }
    }

    static func nextDate(_ pi: Prepared, from today: Int) -> Int {
        if pi.n > 0 {
            let mi = pi.mA + (k(pi, today - 1) + 1) * pi.n
            let y = floorDiv(mi - 1, 12)
            let m = (mi - 1) - y * 12 + 1
            return Day.of(y, m, min(pi.dayA, Day.eom(y, m)))
        }
        return pi.H + (floorDiv(today - 1 - pi.H, pi.p) + 1) * pi.p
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
            for it in cfg.items(g) { add(BudgetCategory(group: g, name: it.name, item: it, budget: 0, pi: prepItem(it, cfg, year: year))) }
        }
        for e in cfg.expenses { add(BudgetCategory(group: .expenses, name: e.name, item: nil, budget: e.budget, pi: nil)) }
        for g in [MoneyGroup.savings, .debt] {
            for it in cfg.items(g) { add(BudgetCategory(group: g, name: it.name, item: it, budget: 0, pi: prepItem(it, cfg, year: year))) }
        }
        var settledByName: [String: [Settled]] = [:]
        if rows.contains(where: { $0.covers != nil }) {
            for c in cats {
                guard let pi = c.pi, pi.everUsed else { continue }
                let list = settled(pi, rows: rows)
                if !list.isEmpty { settledByName[c.name] = list }
            }
        }
        return BudgetModel(cfg: cfg, cats: cats, rep: (cfg.repeating ?? []).compactMap(prepRepeating), rows: rows,
                           settled: settledByName)
    }

    static func catActual(_ model: BudgetModel, _ cat: BudgetCategory, _ a: Int, _ b: Int, today: Int) -> Double {
        var v = 0.0
        if let pi = cat.pi {
            v = autoAmount(pi, a, b, today: today, skipping: model.settled(cat.name).map { $0.due })
        }
        for r in model.rep where r.name == cat.name { v += autoAmount(r, a, b, today: today) }
        for r in model.rows where r.c == cat.name && r.d > a && r.d <= b { v += r.a }
        return v
    }

    /// The plan for (a, b]. Something paid on another day than its own is planned for the day it was paid, so
    /// the month it was paid in is not shown as over and the month it was due in is not shown as still owing.
    static func catPlan(_ model: BudgetModel, _ cat: BudgetCategory, _ a: Int, _ b: Int) -> Double {
        if cat.group == .expenses { return cat.budget }
        guard let pi = cat.pi, pi.everUsed else { return 0 }
        var plan = total(pi, a, b)
        for e in model.settled(cat.name) {
            let planned = pi.amount(on: e.due)
            if e.due > a && e.due <= b { plan -= planned }
            if e.paid > a && e.paid <= b { plan += planned }
        }
        return max(0, plan)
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
    /// day has come, and anything else is paid once enough has been logged against it this month.
    static func due(_ model: BudgetModel, y: Int, m: Int, today: Int, groups: [MoneyGroup]) -> [Due] {
        let a = Day.of(y, m, 1)
        let b = Day.monthEnd(y, m)
        var out: [Due] = []
        for c in model.cats where groups.contains(c.group) {
            guard let pi = c.pi, pi.everUsed else { continue }
            let done = model.settled(c.name)
            var logged = 0.0
            for r in model.rows where r.c == c.name && r.d >= a && r.d <= b {
                // An entry that stands in for one date settles that date only, not whichever comes first.
                if let covered = r.covers, done.contains(where: { $0.due == covered }) { continue }
                logged += r.a
            }
            var needed = 0.0
            for d in dates(pi, from: a, through: b) {
                let amount = pi.amount(on: d)
                if amount <= 0 { continue }
                if let e = done.first(where: { $0.due == d }) {
                    out.append(Due(name: c.name, category: c.name, group: c.group, amount: amount, day: d, auto: pi.auto,
                                   paid: true, paidOn: e.paid, paidAmount: e.amount))
                    continue
                }
                needed += amount
                let paid = pi.auto ? d <= today : logged + 0.005 >= needed
                out.append(Due(name: c.name, category: c.name, group: c.group, amount: amount, day: d, auto: pi.auto, paid: paid))
            }
        }
        for r in model.rep where r.amt > 0 {
            guard let group = model.cat(r.name)?.group, groups.contains(group) else { continue }
            for d in dates(r, from: a, through: b) {
                out.append(Due(name: r.label ?? r.name, category: r.name, group: group, amount: r.amt, day: d, auto: true,
                               paid: d <= today, fromSetup: false))
            }
        }
        return out.sorted { $0.day != $1.day ? $0.day < $1.day : $0.name < $1.name }
    }

    /// What each group actually came to in one month, without the rollover arithmetic.
    static func groupActuals(_ model: BudgetModel, y: Int, m: Int, today: Int) -> [MoneyGroup: Double] {
        let a = Day.of(y, m, 1) - 1
        let b = Day.monthEnd(y, m)
        var out: [MoneyGroup: Double] = [:]
        for c in model.cats { out[c.group, default: 0] += catActual(model, c, a, b, today: today) }
        return out
    }

    static func comingUp(_ model: BudgetModel, today: Int, count: Int) -> [Upcoming] {
        var list: [Upcoming] = []
        for c in model.cats where c.group == .bills || c.group == .debt {
            guard let pi = c.pi, let when = nextUnpaid(model, c, from: today) else { continue }
            list.append(Upcoming(name: c.name, group: c.group, amount: pi.amount(on: when), when: when))
        }
        return Array(list.sorted { $0.when < $1.when }.prefix(count))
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

    /// The dates on which self-counting lines were counted inside one month, newest first.
    static func counted(_ model: BudgetModel, y: Int, m: Int, today: Int) -> [Occurrence] {
        let a0 = Day.of(y, m, 1)
        let a1 = min(Day.monthEnd(y, m), today)
        var out: [Occurrence] = []
        func walk(_ pi: Prepared, skipping: [Int]) {
            guard pi.auto, let lo = pi.lo else { return }
            var x = nextDate(pi, from: max(a0, lo + 1))
            var guardCount = 0
            let end = pi.hi.map { min($0, a1) } ?? a1
            while x <= end && guardCount < 40 {
                let amount = pi.amount(on: x)
                if amount > 0 && !skipping.contains(x) { out.append(Occurrence(name: pi.name, d: x, a: amount)) }
                x = nextDate(pi, from: x + 1)
                guardCount += 1
            }
        }
        // A date settled by a logged entry shows as that entry, not as something counted automatically.
        for c in model.cats {
            if let pi = c.pi { walk(pi, skipping: model.settled(c.name).map { $0.due }) }
        }
        for r in model.rep { walk(r, skipping: []) }
        return out.sorted { $0.d > $1.d }
    }
}
