import Foundation
import SwiftUI

struct Snapshot {
    let model: BudgetModel
    let month: MonthView
    let upcoming: [Upcoming]
    let balances: Balances
    let counted: [Occurrence]
    let today: Int
}

@MainActor
final class Store: ObservableObject {
    @Published var config: Config { didSet { if config != oldValue { save() } } }
    @Published var entries: [Entry] { didSet { if entries != oldValue { save() } } }
    @Published var year: Int
    @Published var month: Int
    @Published var notice: String?

    private let fileURL: URL

    init() {
        let dir = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? FileManager.default.temporaryDirectory
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        fileURL = dir.appendingPathComponent("budget.json")
        let t = Day.ymd(Day.today())
        year = t.y
        month = t.m
        #if DEBUG
        // Screenshots in CI: BT_DEMO points at a sample file, so no real data is ever needed.
        if let demo = ProcessInfo.processInfo.environment["BT_DEMO"], let loaded = Store.loadDemo(path: demo) {
            config = loaded.config
            entries = loaded.entries
            return
        }
        #endif
        if let data = try? Data(contentsOf: fileURL), let saved = try? Store.decoder.decode(SavedState.self, from: data) {
            config = saved.config
            entries = saved.entries
        } else {
            config = Config.starter(today: Day.today())
            entries = []
        }
    }

    #if DEBUG
    private static func loadDemo(path: String) -> SavedState? {
        struct DemoRow: Decodable { var d: String; var c: String; var a: Double; var n: String? }
        struct Demo: Decodable { var config: Config; var rows: [DemoRow] }
        guard let data = FileManager.default.contents(atPath: path), let demo = try? JSONDecoder().decode(Demo.self, from: data)
        else { return nil }
        return SavedState(config: demo.config,
                          entries: demo.rows.map { Entry(date: $0.d, category: $0.c, amount: $0.a, note: $0.n ?? "") })
    }
    #endif

    static var decoder: JSONDecoder {
        let d = JSONDecoder()
        d.dateDecodingStrategy = .iso8601
        return d
    }

    static var encoder: JSONEncoder {
        let e = JSONEncoder()
        e.dateEncodingStrategy = .iso8601
        e.outputFormatting = [.prettyPrinted, .sortedKeys]
        return e
    }

    private func save() {
        #if DEBUG
        if ProcessInfo.processInfo.environment["BT_DEMO"] != nil { return }
        #endif
        guard let data = try? Store.encoder.encode(SavedState(config: config, entries: entries)) else { return }
        try? data.write(to: fileURL, options: [.atomic, .completeFileProtection])
    }

    var isSetUp: Bool {
        MoneyGroup.allCases.contains { g in config.items(g).contains { $0.amount > 0 } } || config.expenses.contains { $0.budget > 0 }
    }

    var snapshot: Snapshot {
        let today = Day.today()
        let rows = entries.compactMap { e in
            Day.parse(e.date).map { Row(d: $0, c: e.category, a: e.amount, covers: Day.parse(e.covers)) }
        }
        let model = Engine.buildModel(config, rows: rows, year: year)
        return Snapshot(model: model,
                        month: Engine.monthView(model, y: year, m: month, today: today),
                        upcoming: Engine.comingUp(model, today: today, count: 5),
                        balances: Engine.balances(model, today: today),
                        counted: Engine.counted(model, y: year, m: month, today: today),
                        today: today)
    }

    func entriesThisMonth() -> [Entry] {
        let a = Day.of(year, month, 1), b = Day.monthEnd(year, month)
        return entries.filter { e in
            guard let d = Day.parse(e.date) else { return false }
            return d >= a && d <= b
        }.sorted { ($0.date, $0.createdAt) > ($1.date, $1.createdAt) }
    }

    func stepMonth(_ by: Int) {
        var m = month + by, y = year
        if m < 1 { m = 12; y -= 1 }
        if m > 12 { m = 1; y += 1 }
        month = m
        year = y
    }

    func stepYear(_ by: Int) { year += by }

    func addEntries(_ new: [Entry]) {
        if !new.isEmpty { entries.append(contentsOf: new) }
    }

    /// Category names by group, in the order Setup lists them.
    func names(_ g: MoneyGroup) -> [String] {
        if g == .expenses { return config.expenses.map { $0.name }.filter { !$0.isEmpty } }
        return config.items(g).map { $0.name }.filter { !$0.isEmpty }
    }

    /// Remembers that a merchant belongs to a category, newest first so it wins over older rules.
    func learn(key: String, category: String) {
        let trimmed = key.trimmingCharacters(in: .whitespaces)
        if trimmed.isEmpty { return }
        var rules = config.rules ?? []
        rules.removeAll { $0.key.caseInsensitiveCompare(trimmed) == .orderedSame }
        rules.insert(ImportRule(key: trimmed, category: category), at: 0)
        config.rules = rules
    }

    /// What the main bank account should hold today: its balance on the balance date, plus everything in and
    /// minus everything out since. Entries paid by credit card are left out because they never touched it.
    func bankExpected(today: Int) -> Double? {
        guard let start = config.bankStart, let asof = Day.parse(config.asof) else { return nil }
        let rows = entries.filter { $0.account != "Credit Card" }.compactMap { e in
            Day.parse(e.date).map { Row(d: $0, c: e.category, a: e.amount, covers: Day.parse(e.covers)) }
        }
        let model = Engine.buildModel(config, rows: rows, year: year)
        return start + Engine.windowLeft(model, asof, today, today: today)
    }

    func upsert(_ entry: Entry) {
        if let i = entries.firstIndex(where: { $0.id == entry.id }) { entries[i] = entry } else { entries.append(entry) }
    }

    func delete(_ entry: Entry) { entries.removeAll { $0.id == entry.id } }

    func group(of category: String) -> MoneyGroup? {
        for g in MoneyGroup.allCases where g != .expenses {
            if config.items(g).contains(where: { $0.name == category }) { return g }
        }
        return config.expenses.contains { $0.name == category } ? .expenses : nil
    }

    func countsItself(_ category: String) -> Bool {
        for g in MoneyGroup.allCases where g != .expenses {
            if let it = config.items(g).first(where: { $0.name == category }) { return it.auto && it.amount > 0 }
        }
        return false
    }

    /// The next date a Setup line falls due on or after a day, skipping any already paid early.
    func nextDue(_ category: String, onOrAfter day: Int) -> Int? {
        let model = snapshot.model
        guard let cat = model.cat(category) else { return nil }
        return Engine.nextUnpaid(model, cat, from: day)
    }

    /// Removes the entry that was logged in place of one due date, so that date is open again.
    func undoEarly(category: String, due: Int) {
        let iso = Day.iso(due)
        entries.removeAll { $0.category == category && $0.covers == iso }
    }

    /// Reads a setup file: either a bare Setup snapshot or one wrapped as {"config": ...}.
    func importSetup(from url: URL) {
        let scoped = url.startAccessingSecurityScopedResource()
        defer { if scoped { url.stopAccessingSecurityScopedResource() } }
        struct Wrapped: Codable { var config: Config }
        guard let data = try? Data(contentsOf: url) else { notice = "Could not open that file."; return }
        if let w = try? Store.decoder.decode(Wrapped.self, from: data) {
            config = w.config
            notice = "Setup loaded."
        } else if let c = try? Store.decoder.decode(Config.self, from: data), !c.groups.isEmpty {
            config = c
            notice = "Setup loaded."
        } else {
            notice = "That file is not a Budget Tracker setup file."
        }
    }
}
