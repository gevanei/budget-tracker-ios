import Foundation

enum MoneyGroup: String, Codable, CaseIterable, Identifiable {
    case income = "Income"
    case bills = "Bills"
    case expenses = "Expenses"
    case savings = "Savings"
    case debt = "Debt"

    var id: String { rawValue }
    var label: String { self == .expenses ? "Spending" : rawValue }
}

/// One line on Setup: a paycheck, a bill, a savings goal or a debt.
struct Item: Codable, Identifiable, Equatable {
    var id = UUID()
    var name = ""
    var amount = 0.0
    var freq = "Monthly"
    var day: Int? = nil          // day of the month, for Monthly lines
    var date: String? = nil      // one real date it happens (yyyy-MM-dd), for everything else
    var auto = true              // counts itself on its day
    var target: Double? = nil    // savings: goal target
    var saved: Double? = nil     // savings: already saved on the balance date
    var balance: Double? = nil   // debt: balance on the balance date
    var apr: Double? = nil       // debt: yearly rate, 0.2499 = 24.99%
    var orig: Double? = nil      // debt: original balance
    var changes: [AmountChange]? = nil   // the amount from later dates on; `amount` is what it was before the first
    var was: [PastSchedule]? = nil       // the days it used to fall on; `freq`, `day` and `date` are the days it falls on now

    enum CodingKeys: String, CodingKey { case name, amount, freq, day, date, auto, target, saved, balance, apr, orig, changes, was }

    /// The amount in force on a day: the latest change on or before it, or the first amount.
    func amount(on day: Int) -> Double { AmountChange.amount(amount, changes, on: day) }

    /// Whether the line has ever had an amount, now or at any earlier or later date.
    var everUsed: Bool { amount > 0 || (changes ?? []).contains { $0.amount > 0 } }

    /// Whether it counted itself on a day.
    func auto(on day: Int) -> Bool {
        let then = (was ?? []).sorted { $0.until < $1.until }.first { (Day.parse($0.until) ?? Int.min) >= day }
        return then?.auto ?? auto
    }

    /// The same line counting itself, or not, from the day after `today`. What it did so far stays.
    func counting(itself on: Bool, after today: Int) -> Item {
        if on == auto { return self }
        var out = self
        var past = (was ?? []).sorted { $0.until < $1.until }
        let begun = (past.last.flatMap { Day.parse($0.until) } ?? Int.min) < today
        if begun { past.append(PastSchedule(until: Day.iso(today), freq: freq, day: day, date: date, auto: auto)) }
        out.auto = on
        // Switched there and back on one day: nothing happened.
        if let last = past.last, last.auto == on, last.freq == freq, last.day == day, last.date == date { past.removeLast() }
        out.was = past.isEmpty ? nil : past
        return out
    }
}

/// "From this date the amount is this." An amount of 0 means the line stops on that date.
struct AmountChange: Codable, Identifiable, Equatable {
    var id = UUID()
    var from: String
    var amount: Double

    enum CodingKeys: String, CodingKey { case from, amount }

    /// The amount in force on a day: the latest change on or before it, or the first amount.
    static func amount(_ first: Double, _ changes: [AmountChange]?, on day: Int) -> Double {
        var best: (from: Int, amount: Double)? = nil
        for c in changes ?? [] {
            guard let from = Day.parse(c.from), from <= day else { continue }
            if best == nil || from >= best!.from { best = (from, c.amount) }
        }
        return best?.amount ?? first
    }

    /// Puts right whichever amount is in force on a day: the latest change so far, or the first amount.
    static func correct(_ first: inout Double, _ changes: inout [AmountChange]?, on day: Int, to value: Double) {
        var latest: Int? = nil
        let list = changes ?? []
        for (i, c) in list.enumerated() {
            guard let from = Day.parse(c.from), from <= day else { continue }
            if latest == nil || c.from >= list[latest!].from { latest = i }
        }
        if let latest { changes?[latest].amount = value } else { first = value }
    }
}

/// "Until this date it came on these days, and did or did not count itself." Kept when a payday or a due date
/// moves, or a line starts or stops counting itself, so earlier months stay put.
struct PastSchedule: Codable, Identifiable, Equatable {
    var id = UUID()
    var until: String            // the last day these days were in force
    var freq: String
    var day: Int? = nil
    var date: String? = nil
    var auto: Bool? = nil

    enum CodingKeys: String, CodingKey { case until, freq, day, date, auto }
}

struct ExpenseCategory: Codable, Identifiable, Equatable {
    var id = UUID()
    var name = ""
    var budget = 0.0
    var changes: [AmountChange]? = nil   // new budgets, each from the first of a month on

    enum CodingKeys: String, CodingKey { case name, budget, changes }

    func budget(on day: Int) -> Double { AmountChange.amount(budget, changes, on: day) }
    var everUsed: Bool { budget > 0 || (changes ?? []).contains { $0.amount > 0 } }

    /// A new budget from the month `today` is in. Earlier months keep theirs; `start` is when counting began.
    func budgeting(_ value: Double, today: Int, start: Int?) -> ExpenseCategory {
        var out = self
        let t = Day.ymd(today)
        let first = Day.of(t.y, t.m, 1)
        let earlier = (start ?? first) < first
        if !earlier && (changes ?? []).isEmpty {
            out.budget = value
            return out
        }
        out.changes = (changes ?? []).filter { (Day.parse($0.from) ?? first) < first } + [AmountChange(from: Day.iso(first), amount: value)]
        return out
    }
}

/// A subscription or other repeating charge that counts itself under one category.
struct Repeating: Codable, Identifiable, Equatable {
    var id = UUID()              // saved, because an entry can point at one charge of a subscription
    var category: String
    var amount: Double
    var freq: String
    var start: String
    var end: String? = nil
    var name: String? = nil
    var changes: [AmountChange]? = nil   // new prices, each from a date on

    enum CodingKeys: String, CodingKey { case id, category, amount, freq, start, end, name, changes }

    var title: String { (name ?? "").isEmpty ? category : (name ?? category) }

    func amount(on day: Int) -> Double { AmountChange.amount(amount, changes, on: day) }
}

/// "Anything whose description contains this text goes to this category." Used by the bank import.
struct ImportRule: Codable, Identifiable, Equatable {
    var id = UUID()
    var key: String
    var category: String

    enum CodingKeys: String, CodingKey { case key, category }
}

struct Config: Codable, Equatable {
    var start: String? = nil       // things count themselves from this date
    var asof: String? = nil        // savings and debt balances are as of this date
    var rollover = false
    var groups: [String: [Item]] = [:]
    var expenses: [ExpenseCategory] = []
    var repeating: [Repeating]? = nil
    var accounts: [String] = ["Checking", "Savings", "Credit Card", "Debit Card", "Cash", "Other"]
    var offMain: [String]? = nil           // accounts the balance check leaves out; nil = just "Credit Card"
    var rules: [ImportRule]? = nil         // merchant memory for the bank import
    var bankStart: Double? = nil           // main account balance on the balance date
    var bankNow: Double? = nil             // what the bank shows today
    var payoffExtra: Double? = nil         // extra per month in the debt payoff plan
    var payoffSmallestFirst: Bool? = nil   // false or nil = highest interest first

    enum CodingKeys: String, CodingKey {
        case start, asof, rollover, groups, expenses, repeating, accounts, offMain, rules, bankStart, bankNow, payoffExtra, payoffSmallestFirst
    }

    func items(_ g: MoneyGroup) -> [Item] { groups[g.rawValue] ?? [] }

    func group(of category: String) -> MoneyGroup? {
        for g in MoneyGroup.allCases where g != .expenses {
            if items(g).contains(where: { $0.name == category }) { return g }
        }
        return expenses.contains { $0.name == category } ? .expenses : nil
    }

    /// Whether a line counts itself on a day.
    func countsItself(_ category: String, on day: Int) -> Bool {
        for g in MoneyGroup.allCases where g != .expenses {
            if let it = items(g).first(where: { $0.name == category }) { return it.auto(on: day) && it.amount(on: day) > 0 }
        }
        return false
    }

    /// Accounts whose entries never touch the main bank account.
    var accountsOffMain: [String] { offMain ?? ["Credit Card"] }

    /// Names that more than one line has. Entries point at a line by name, so only the first of them is counted.
    var repeatedNames: [String] {
        var seen = Set<String>()
        var twice: [String] = []
        let all = MoneyGroup.allCases.flatMap { g in g == .expenses ? expenses.map { $0.name } : items(g).map { $0.name } }
        for name in all where !name.isEmpty {
            if !seen.insert(name).inserted && !twice.contains(name) { twice.append(name) }
        }
        return twice
    }

    /// "New bill", or "New bill 2" when that name is taken.
    func freeName(_ wanted: String) -> String {
        let all = Set(MoneyGroup.allCases.flatMap { g in g == .expenses ? expenses.map { $0.name } : items(g).map { $0.name } })
        if !all.contains(wanted) { return wanted }
        var n = 2
        while all.contains("\(wanted) \(n)") { n += 1 }
        return "\(wanted) \(n)"
    }

    static func starter(today: Int) -> Config {
        let t = Day.ymd(today)
        func make(_ names: [String]) -> [Item] { names.map { Item(name: $0) } }
        var c = Config()
        c.start = Day.iso(Day.of(t.y, t.m, 1))
        c.asof = Day.iso(today)
        c.groups = [
            "Income": make(["Paycheck 1", "Paycheck 2", "Side Hustle", "Bonus", "Interest & Dividends", "Other Income"]),
            "Bills": make(["Rent / Mortgage", "Electricity", "Water & Trash", "Internet", "Phone", "Car Insurance",
                           "Renters Insurance", "Health Insurance", "Subscriptions", "Gym", "Childcare", "Other Bills"]),
            "Savings": make(["Emergency Fund", "Vacation Fund", "Retirement / Investing", "New Car Fund", "Holiday Fund",
                             "Home Down Payment"]),
            "Debt": make(["Credit Card 1", "Credit Card 2", "Student Loan", "Car Loan", "Personal Loan", "Other Debt"]),
        ]
        c.expenses = ["Groceries", "Dining Out", "Gas & Transport", "Shopping", "Personal Care", "Entertainment", "Household",
                      "Health & Medical", "Pets", "Gifts", "Travel", "Education", "Kids", "Miscellaneous"]
            .map { ExpenseCategory(name: $0) }
        return c
    }
}

struct Entry: Codable, Identifiable, Equatable {
    var id = UUID()
    var date: String
    var category: String
    var amount: Double
    var note = ""
    var account = ""
    var createdAt = Date()
    /// The date (yyyy-MM-dd) of the one occurrence of a Setup line that this entry is the real payment for:
    /// paid early, paid late, a different amount, or skipped (amount 0). A line that counts itself does not
    /// count that date as well. `Entry.extra` when it was marked as something on top of the planned ones.
    var covers: String? = nil
    /// The subscription whose charge `covers` is about; nil when it is about the line itself.
    var sub: String? = nil
    /// `Entry.fromBank` when it came from a bank file, `Entry.ticked` when it was ticked off on the bills list
    /// at the planned amount; nil when it was typed in by hand.
    var source: String? = nil
    /// The bank's own row for it, so that bringing in the same file again never adds it twice, even after the
    /// note, the amount or the date was changed here.
    var bank: String? = nil

    enum CodingKeys: String, CodingKey { case id, date, category, amount, note, account, createdAt, covers, sub, source, bank }

    static let extra = "extra"
    static let fromBank = "bank"
    static let ticked = "tick"
}

struct SavedState: Codable, Equatable {
    var config: Config
    var entries: [Entry]
}

// Decoding is forgiving so a setup file with missing or empty fields still loads.
extension Item {
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.init()
        name = try c.decodeIfPresent(String.self, forKey: .name) ?? ""
        amount = try c.decodeIfPresent(Double.self, forKey: .amount) ?? 0
        freq = try c.decodeIfPresent(String.self, forKey: .freq) ?? "Monthly"
        day = try c.decodeIfPresent(Int.self, forKey: .day)
        date = try c.decodeIfPresent(String.self, forKey: .date)
        auto = try c.decodeIfPresent(Bool.self, forKey: .auto) ?? true
        target = try c.decodeIfPresent(Double.self, forKey: .target)
        saved = try c.decodeIfPresent(Double.self, forKey: .saved)
        balance = try c.decodeIfPresent(Double.self, forKey: .balance)
        apr = try c.decodeIfPresent(Double.self, forKey: .apr)
        orig = try c.decodeIfPresent(Double.self, forKey: .orig)
        changes = try c.decodeIfPresent([AmountChange].self, forKey: .changes)
        was = try c.decodeIfPresent([PastSchedule].self, forKey: .was)
    }
}

extension Repeating {
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.init(category: try c.decodeIfPresent(String.self, forKey: .category) ?? "",
                  amount: try c.decodeIfPresent(Double.self, forKey: .amount) ?? 0,
                  freq: try c.decodeIfPresent(String.self, forKey: .freq) ?? "Monthly",
                  start: try c.decodeIfPresent(String.self, forKey: .start) ?? "")
        if let saved = try? c.decodeIfPresent(UUID.self, forKey: .id) { id = saved }
        end = try c.decodeIfPresent(String.self, forKey: .end)
        name = try c.decodeIfPresent(String.self, forKey: .name)
        changes = try c.decodeIfPresent([AmountChange].self, forKey: .changes)
    }
}

extension ImportRule {
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.init(key: try c.decodeIfPresent(String.self, forKey: .key) ?? "",
                  category: try c.decodeIfPresent(String.self, forKey: .category) ?? "")
    }
}

extension Entry {
    /// One odd entry must never cost the whole file, so anything missing or unreadable gets a default.
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.init(date: try c.decodeIfPresent(String.self, forKey: .date) ?? "",
                  category: try c.decodeIfPresent(String.self, forKey: .category) ?? "",
                  amount: try c.decodeIfPresent(Double.self, forKey: .amount) ?? 0)
        if let saved = try? c.decodeIfPresent(UUID.self, forKey: .id) { id = saved }
        if let saved = try? c.decodeIfPresent(Date.self, forKey: .createdAt) { createdAt = saved }
        note = try c.decodeIfPresent(String.self, forKey: .note) ?? ""
        account = try c.decodeIfPresent(String.self, forKey: .account) ?? ""
        covers = try c.decodeIfPresent(String.self, forKey: .covers)
        sub = try c.decodeIfPresent(String.self, forKey: .sub)
        source = try c.decodeIfPresent(String.self, forKey: .source)
        bank = try c.decodeIfPresent(String.self, forKey: .bank)
    }
}

extension ExpenseCategory {
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.init()
        name = try c.decodeIfPresent(String.self, forKey: .name) ?? ""
        budget = try c.decodeIfPresent(Double.self, forKey: .budget) ?? 0
        changes = try c.decodeIfPresent([AmountChange].self, forKey: .changes)
    }
}

extension Config {
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.init()
        start = try c.decodeIfPresent(String.self, forKey: .start)
        asof = try c.decodeIfPresent(String.self, forKey: .asof)
        rollover = try c.decodeIfPresent(Bool.self, forKey: .rollover) ?? false
        groups = try c.decodeIfPresent([String: [Item]].self, forKey: .groups) ?? [:]
        expenses = try c.decodeIfPresent([ExpenseCategory].self, forKey: .expenses) ?? []
        repeating = try c.decodeIfPresent([Repeating].self, forKey: .repeating)
        if let a = try c.decodeIfPresent([String].self, forKey: .accounts), !a.isEmpty { accounts = a }
        offMain = try c.decodeIfPresent([String].self, forKey: .offMain)
        rules = try c.decodeIfPresent([ImportRule].self, forKey: .rules)
        bankStart = try c.decodeIfPresent(Double.self, forKey: .bankStart)
        bankNow = try c.decodeIfPresent(Double.self, forKey: .bankNow)
        payoffExtra = try c.decodeIfPresent(Double.self, forKey: .payoffExtra)
        payoffSmallestFirst = try c.decodeIfPresent(Bool.self, forKey: .payoffSmallestFirst)
    }
}
