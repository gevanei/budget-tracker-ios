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

    enum CodingKeys: String, CodingKey { case name, amount, freq, day, date, auto, target, saved, balance, apr, orig }
}

struct ExpenseCategory: Codable, Identifiable, Equatable {
    var id = UUID()
    var name = ""
    var budget = 0.0

    enum CodingKeys: String, CodingKey { case name, budget }
}

struct Repeating: Codable, Equatable {
    var category: String
    var amount: Double
    var freq: String
    var start: String
    var end: String?
}

struct Config: Codable, Equatable {
    var start: String? = nil       // things count themselves from this date
    var asof: String? = nil        // savings and debt balances are as of this date
    var rollover = false
    var groups: [String: [Item]] = [:]
    var expenses: [ExpenseCategory] = []
    var repeating: [Repeating]? = nil
    var accounts: [String] = ["Checking", "Savings", "Credit Card", "Debit Card", "Cash", "Other"]

    enum CodingKeys: String, CodingKey { case start, asof, rollover, groups, expenses, repeating, accounts }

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
    }
}
