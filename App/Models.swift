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

    enum CodingKeys: String, CodingKey { case name, amount, freq, day, date, auto, target, saved, balance, apr, orig, changes }

    /// The amount in force on a day: the latest change on or before it, or the first amount.
    func amount(on day: Int) -> Double {
        var best: (from: Int, amount: Double)? = nil
        for c in changes ?? [] {
            guard let from = Day.parse(c.from), from <= day else { continue }
            if best == nil || from >= best!.from { best = (from, c.amount) }
        }
        return best?.amount ?? amount
    }

    /// Whether the line has ever had an amount, now or at any earlier or later date.
    var everUsed: Bool { amount > 0 || (changes ?? []).contains { $0.amount > 0 } }
}

/// "From this date the amount is this." An amount of 0 means the line stops on that date.
struct AmountChange: Codable, Identifiable, Equatable {
    var id = UUID()
    var from: String
    var amount: Double

    enum CodingKeys: String, CodingKey { case from, amount }
}

struct ExpenseCategory: Codable, Identifiable, Equatable {
    var id = UUID()
    var name = ""
    var budget = 0.0

    enum CodingKeys: String, CodingKey { case name, budget }
}

/// A subscription or other repeating charge that counts itself under one category.
struct Repeating: Codable, Identifiable, Equatable {
    var id = UUID()
    var category: String
    var amount: Double
    var freq: String
    var start: String
    var end: String? = nil
    var name: String? = nil

    enum CodingKeys: String, CodingKey { case category, amount, freq, start, end, name }

    var title: String { (name ?? "").isEmpty ? category : (name ?? category) }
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
    var rules: [ImportRule]? = nil         // merchant memory for the bank import
    var bankStart: Double? = nil           // main account balance on the balance date
    var bankNow: Double? = nil             // what the bank shows today
    var payoffExtra: Double? = nil         // extra per month in the debt payoff plan
    var payoffSmallestFirst: Bool? = nil   // false or nil = highest interest first

    enum CodingKeys: String, CodingKey {
        case start, asof, rollover, groups, expenses, repeating, accounts, rules, bankStart, bankNow, payoffExtra, payoffSmallestFirst
    }

    func items(_ g: MoneyGroup) -> [Item] { groups[g.rawValue] ?? [] }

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
    /// count that date as well.
    var covers: String? = nil
    /// "bank" for an entry that came from a bank file; nil for one typed in by hand.
    var source: String? = nil
}

struct SavedState: Codable {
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
    }
}

extension ExpenseCategory {
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.init()
        name = try c.decodeIfPresent(String.self, forKey: .name) ?? ""
        budget = try c.decodeIfPresent(Double.self, forKey: .budget) ?? 0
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
        rules = try c.decodeIfPresent([ImportRule].self, forKey: .rules)
        bankStart = try c.decodeIfPresent(Double.self, forKey: .bankStart)
        bankNow = try c.decodeIfPresent(Double.self, forKey: .bankNow)
        payoffExtra = try c.decodeIfPresent(Double.self, forKey: .payoffExtra)
        payoffSmallestFirst = try c.decodeIfPresent(Bool.self, forKey: .payoffSmallestFirst)
    }
}
