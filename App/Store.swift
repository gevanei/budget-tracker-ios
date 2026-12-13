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
    @Published var config: Config {
        didSet {
            if config == oldValue { return }
            followRenames()
            save()
        }
    }
    @Published var entries: [Entry] { didSet { if entries != oldValue { save() } } }
    @Published var year: Int
    @Published var month: Int
    @Published var notice: String?
    /// A backup file that was opened and is waiting for a yes before it replaces what is on the phone.
    @Published var pendingBackup: SavedState?

    private let fileURL: URL
    private var lastNames: [UUID: String] = [:]
    private var lastDay = Day.today()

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
            lastNames = Store.names(in: config)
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
        lastNames = Store.names(in: config)
    }

    // MARK: Renaming a line keeps what was logged to it

    private static func names(in config: Config) -> [UUID: String] {
        var out: [UUID: String] = [:]
        for g in MoneyGroup.allCases where g != .expenses {
            for it in config.items(g) { out[it.id] = it.name }
        }
        for e in config.expenses { out[e.id] = e.name }
        return out
    }

    /// Entries, subscriptions and bank rules point at a line by its name. When a line is renamed on Setup they
    /// follow it, so nothing logged falls out of the budget. While the name box is empty, or holds a name another
    /// line already has, the old name is remembered and the move waits.
    private func followRenames() {
        let current = Store.names(in: config)
        var counts: [String: Int] = [:]
        for name in current.values { counts[name, default: 0] += 1 }
        var remembered: [UUID: String] = [:]
        var moves: [(from: String, to: String)] = []
        for (id, name) in current {
            let old = lastNames[id] ?? name
            if name.isEmpty || (counts[name] ?? 0) > 1 {
                remembered[id] = old
                continue
            }
            if !old.isEmpty && old != name && counts[old] == nil { moves.append((old, name)) }
            remembered[id] = name
        }
        lastNames = remembered
        for move in moves {
            if entries.contains(where: { $0.category == move.from }) {
                entries = entries.map { e in
                    var e = e
                    if e.category == move.from { e.category = move.to }
                    return e
                }
            }
            if let repeating = config.repeating, repeating.contains(where: { $0.category == move.from }) {
                config.repeating = repeating.map { r in
                    var r = r
                    if r.category == move.from { r.category = move.to }
                    return r
                }
            }
            if let rules = config.rules, rules.contains(where: { $0.category == move.from }) {
                config.rules = rules.map { r in
                    var r = r
                    if r.category == move.from { r.category = move.to }
                    return r
                }
            }
        }
    }

    /// Called when the app comes back to the front. If the day has changed and the month on show was the current
    /// one, it moves on to the new current month, so January does not open on December.
    func wake() {
        let today = Day.today()
        if today == lastDay { return }
        let was = Day.ymd(lastDay)
        let now = Day.ymd(today)
        lastDay = today
        if year == was.y && month == was.m && (was.y != now.y || was.m != now.m) {
            year = now.y
            month = now.m
        } else {
            objectWillChange.send()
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
        MoneyGroup.allCases.contains { g in config.items(g).contains { $0.everUsed } } || config.expenses.contains { $0.budget > 0 }
    }

    private func rows(_ list: [Entry]) -> [Row] {
        list.compactMap { e in
            Day.parse(e.date).map { Row(d: $0, c: e.category, a: e.amount, covers: Day.parse(e.covers)) }
        }
    }

    var snapshot: Snapshot {
        let today = Day.today()
        let model = Engine.buildModel(config, rows: rows(entries), year: year)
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
        // An entry that settles one date of a line stays in even when it went on a card, so that date is not
        // counted a second time by the line itself; only its amount is left out.
        let kept = entries.compactMap { e -> Entry? in
            if e.account != "Credit Card" { return e }
            if e.covers == nil { return nil }
            var zero = e
            zero.amount = 0
            return zero
        }
        let model = Engine.buildModel(config, rows: rows(kept), year: year)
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

    /// Whether a line counts itself on a given day (today when none is given).
    func countsItself(_ category: String, on day: Int? = nil) -> Bool {
        let when = day ?? Day.today()
        for g in MoneyGroup.allCases where g != .expenses {
            if let it = config.items(g).first(where: { $0.name == category }) { return it.auto && it.amount(on: when) > 0 }
        }
        return false
    }

    // MARK: One date of a line, settled by an entry

    /// The dates of a Setup line that an entry logged on a day could be the real payment for, and the one it
    /// most likely is. When an entry is being edited it is left out first, so its own date is still on offer.
    func openDates(_ category: String, near day: Int, ignoring entry: Entry? = nil) -> (all: [Int], likely: Int?) {
        let others = entries.filter { $0.id != entry?.id }
        let model = Engine.buildModel(config, rows: rows(others), year: year)
        guard let cat = model.cat(category), cat.group != .expenses else { return ([], nil) }
        return (Engine.openDates(model, cat, near: day), Engine.likelyDate(model, cat, near: day))
    }

    private func settleWords(_ group: MoneyGroup, early: Bool) -> String {
        switch group {
        case .income: return early ? "Came in early" : "Marked received"
        case .savings: return early ? "Moved early" : "Marked done"
        default: return early ? "Paid early" : "Marked paid"
        }
    }

    /// An entry that settles one date on the bills list, ready to be saved or changed first. When that date
    /// has an entry already, it is that entry.
    func draft(for d: Due, today: Int) -> Entry {
        let iso = Day.iso(d.day)
        if let existing = entries.first(where: { $0.category == d.category && $0.covers == iso }) { return existing }
        return Entry(date: Day.iso(min(d.day, today)), category: d.category, amount: d.paidAmount ?? d.amount,
              note: settleWords(d.group, early: d.day > today), account: config.accounts.first ?? "", covers: Day.iso(d.day))
    }

    /// Logs one date of a line as done, at its Setup amount. The line does not count that date again.
    func settle(_ d: Due, today: Int) {
        undoSettled(category: d.category, due: d.day)
        upsert(draft(for: d, today: today))
    }

    /// Marks one date of a line as not happening: nothing is counted for it.
    func skip(_ d: Due) {
        undoSettled(category: d.category, due: d.day)
        upsert(Entry(date: Day.iso(d.day), category: d.category, amount: 0, note: "Skipped",
                     account: config.accounts.first ?? "", covers: Day.iso(d.day)))
    }

    /// Removes the entry that was logged in place of one date, so the line handles that date itself again.
    func undoSettled(category: String, due: Int, keeping id: UUID? = nil) {
        let iso = Day.iso(due)
        if entries.contains(where: { $0.category == category && $0.covers == iso && $0.id != id }) {
            entries.removeAll { $0.category == category && $0.covers == iso && $0.id != id }
        }
    }

    // MARK: Stopping or deleting a line

    /// Whether earlier months would change if this line were deleted: something was logged to it, or it has
    /// already counted itself at least once.
    func hasPast(_ item: Item) -> Bool {
        if item.name.isEmpty { return false }
        if entries.contains(where: { $0.category == item.name }) { return true }
        let today = Day.today()
        let pi = Engine.prepItem(item, config, year: year)
        return pi.auto && Engine.autoAmount(pi, -10_000_000, today, today: today) > 0
    }

    /// Ends a line from a day on. Everything before that day stays as it was.
    func stop(_ group: MoneyGroup, id: UUID, from day: Int) {
        guard var items = config.groups[group.rawValue], let i = items.firstIndex(where: { $0.id == id }) else { return }
        var changes = (items[i].changes ?? []).filter { (Day.parse($0.from) ?? day) < day }
        changes.append(AmountChange(from: Day.iso(day), amount: 0))
        items[i].changes = changes
        config.groups[group.rawValue] = items
    }

    func remove(_ group: MoneyGroup, id: UUID) {
        if group == .expenses {
            config.expenses.removeAll { $0.id == id }
        } else {
            config.groups[group.rawValue]?.removeAll { $0.id == id }
        }
    }

    // MARK: Backup

    /// Everything on the phone, setup and entries, as one file.
    func backupData() -> Data {
        (try? Store.encoder.encode(SavedState(config: config, entries: entries))) ?? Data()
    }

    func restore(_ saved: SavedState) {
        config = saved.config
        entries = saved.entries
        lastNames = Store.names(in: config)
        pendingBackup = nil
        notice = "Backup loaded: \(saved.entries.count) \(saved.entries.count == 1 ? "entry" : "entries")."
    }

    /// Reads a file: a backup made by this app (setup and entries), a bare Setup snapshot, or one wrapped as
    /// {"config": ...}. A backup replaces everything, so it waits in `pendingBackup` for a yes first.
    func importSetup(from url: URL) {
        let scoped = url.startAccessingSecurityScopedResource()
        defer { if scoped { url.stopAccessingSecurityScopedResource() } }
        struct Wrapped: Codable { var config: Config }
        guard let data = try? Data(contentsOf: url) else { notice = "Could not open that file."; return }
        if let saved = try? Store.decoder.decode(SavedState.self, from: data) {
            pendingBackup = saved
        } else if let w = try? Store.decoder.decode(Wrapped.self, from: data) {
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
