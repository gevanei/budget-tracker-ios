import Foundation
import SwiftUI

struct Snapshot {
    let model: BudgetModel
    let month: MonthView
    let upcoming: [Due]
    let balances: Balances
    let counted: [Due]
    let today: Int
}

@MainActor
final class Store: ObservableObject {
    @Published var config: Config {
        didSet {
            if config == oldValue { return }
            cached = nil
            followRenames()
            followDays(from: oldValue)
            save()
        }
    }
    @Published var entries: [Entry] {
        didSet {
            if entries == oldValue { return }
            cached = nil
            save()
        }
    }
    @Published var year: Int { didSet { cached = nil } }
    @Published var month: Int { didSet { cached = nil } }
    @Published var notice: String?
    /// Something about the saved file the owner has to know, shown over whatever is on screen.
    @Published var trouble: Trouble?
    /// A backup file that was opened and is waiting for a yes before it replaces what is on the phone.
    @Published var pendingBackup: SavedState?
    /// What was here before everything was cleared or replaced, for as long as the app stays open.
    @Published private(set) var before: SavedState?

    struct Trouble: Identifiable {
        let id = UUID()
        let title: String
        let text: String
    }

    private let file: SavedFile
    private var lastNames: [UUID: String] = [:]
    private var lastDay = Day.today()
    private var cached: Snapshot?
    /// The file is there but could not be opened, so nothing may be written over it.
    private var closed = false
    /// Several parts are being put in place together; saving waits until all of them are.
    private var holding = false
    private var copied = false
    private var saveFailed = false

    /// The app keeps its budget in Application Support; the tests bring a folder of their own.
    init(folder: URL? = nil) {
        let dir = folder ?? FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? FileManager.default.temporaryDirectory
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        file = SavedFile(url: dir.appendingPathComponent("budget.json"))
        let t = Day.ymd(Day.today())
        year = t.y
        month = t.m
        config = Config.starter(today: Day.today())
        entries = []
        #if DEBUG
        // Screenshots in CI: BT_DEMO points at a sample file, so no real data is ever needed; "new" is a new phone.
        if folder == nil, let demo = ProcessInfo.processInfo.environment["BT_DEMO"] {
            if let loaded = Store.loadDemo(path: demo) {
                config = loaded.config
                entries = loaded.entries
            }
            lastNames = Store.names(in: config)
            return
        }
        #endif
        open()
    }

    /// Reads the saved file. Anything but "there is no file" and "here it is" leaves the file alone.
    private func open() {
        switch file.load() {
        case .nothing:
            closed = false
        case .state(let saved):
            fill(saved)
            closed = false
        case .locked:
            closed = true
            trouble = Trouble(title: "Your budget could not be opened",
                              text: "It is still on this iPhone and nothing in it has changed. Close the app and open it again. Until then nothing you change here is saved.")
        case .damaged:
            if let saved = file.recover() {
                fill(saved)
                trouble = Trouble(title: "Your budget file was damaged",
                                  text: "The app opened the copy from before you last changed something, so check the last few entries. The damaged file was put aside, not deleted.")
            } else {
                trouble = Trouble(title: "Your budget file could not be read",
                                  text: "The app starts empty. The file was put aside, not deleted. If you have a backup file, load it on Setup.")
            }
        }
        lastNames = Store.names(in: config)
    }

    /// Puts a whole budget in place without saving it halfway, and without anything logged being carried along
    /// while the names on Setup change.
    private func fill(_ state: SavedState) {
        holding = true
        entries = []
        lastNames = Store.names(in: state.config)
        config = state.config
        entries = state.entries
        holding = false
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

    // MARK: Correcting the days of a line keeps what was settled

    /// An entry that settled the 15th still settles that payment when the line is corrected to the 20th. Without
    /// this the entry would point at a day the line no longer falls on, and the same payment would count twice.
    private func followDays(from old: Config) {
        var shifts: [(category: String, sub: String?, pi: Prepared)] = []
        for g in MoneyGroup.allCases where g != .expenses {
            let earlier = old.items(g)
            for it in config.items(g) {
                guard let was = earlier.first(where: { $0.id == it.id }) else { continue }
                if was.freq == it.freq && was.day == it.day && was.date == it.date && was.was == it.was { continue }
                shifts.append((it.name, nil, Engine.prepItem(it, config, year: year)))
            }
        }
        for r in config.repeating ?? [] {
            guard let was = old.repeating?.first(where: { $0.id == r.id }), let pi = Engine.prepRepeating(r) else { continue }
            if was.freq != r.freq || was.start != r.start { shifts.append((r.category, r.id.uuidString, pi)) }
        }
        if shifts.isEmpty { return }
        var list = entries
        for shift in shifts {
            let mine = list.indices.filter { i in
                Day.parse(list[i].covers) != nil && (shift.sub == nil ? list[i].sub == nil && list[i].category == shift.category
                                                     : list[i].sub == shift.sub)
            }
            var taken = Set(mine.compactMap { i in Day.parse(list[i].covers).flatMap { Engine.isDue(shift.pi, $0) ? $0 : nil } })
            for i in mine {
                guard let day = Day.parse(list[i].covers), !Engine.isDue(shift.pi, day) else { continue }
                if let to = Engine.moved(day, to: shift.pi, taken: taken) {
                    taken.insert(to)
                    list[i].covers = Day.iso(to)
                }
            }
        }
        entries = list
    }

    /// Called when the app comes back to the front. If the day has changed and the month on show was the current
    /// one, it moves on to the new current month, so January does not open on December.
    func wake() {
        if closed { open() }
        let today = Day.today()
        if today == lastDay { return }
        cached = nil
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

    private func save() {
        #if DEBUG
        if ProcessInfo.processInfo.environment["BT_DEMO"] != nil { return }
        #endif
        if closed || holding { return }
        if !copied {
            file.keepCopy()
            copied = true
        }
        do {
            try file.write(SavedState(config: config, entries: entries))
            saveFailed = false
        } catch {
            // Said once, not on every keystroke.
            if !saveFailed {
                trouble = Trouble(title: "That change was not saved",
                                  text: "The iPhone would not store the file. It may be out of space. Free some up, then change something here and it is saved again.")
            }
            saveFailed = true
        }
    }

    var isSetUp: Bool {
        MoneyGroup.allCases.contains { g in config.items(g).contains { $0.everUsed } } || config.expenses.contains { $0.everUsed }
    }

    private func rows(_ list: [Entry]) -> [Row] {
        list.compactMap { e in
            Day.parse(e.date).map {
                Row(d: $0, c: e.category, a: e.amount, covers: Day.parse(e.covers), sub: e.sub, extra: e.covers == Entry.extra, id: e.id)
            }
        }
    }

    /// Everything the screens show, worked out once and kept until something changes.
    var snapshot: Snapshot {
        let today = Day.today()
        if let cached, cached.today == today { return cached }
        let model = Engine.buildModel(config, rows: rows(entries), year: year)
        let s = Snapshot(model: model,
                         month: Engine.monthView(model, y: year, m: month, today: today),
                         upcoming: Engine.comingUp(model, today: today, count: 5),
                         balances: Engine.balances(model, today: today),
                         counted: Engine.counted(model, y: year, m: month, today: today),
                         today: today)
        cached = s
        return s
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

    /// Adds what a bank file brought in, and puts back the entries it changed, in one go.
    func addImported(_ list: [Entry]) {
        var all = entries
        for e in list {
            if let i = all.firstIndex(where: { $0.id == e.id }) { all[i] = e } else { all.append(e) }
        }
        entries = all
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
    /// minus everything out since. Entries on an account that is not part of it, such as a credit card, are left
    /// out because they never touched it.
    func bankExpected(today: Int) -> Double? {
        guard let start = config.bankStart, let asof = Day.parse(config.asof) else { return nil }
        // An entry that settles one date of a line stays in even when it went on a card, so that date is not
        // counted a second time by the line itself; only its amount is left out.
        let off = Set(config.accountsOffMain)
        let kept = entries.compactMap { e -> Entry? in
            if !off.contains(e.account) { return e }
            if Day.parse(e.covers) == nil { return nil }
            var zero = e
            zero.amount = 0
            return zero
        }
        let model = Engine.buildModel(config, rows: rows(kept), year: year)
        return start + Engine.windowLeft(model, asof, today, today: today)
    }

    // MARK: Accounts

    func renameAccount(_ from: String, to: String) {
        let name = to.trimmingCharacters(in: .whitespaces)
        if name.isEmpty || name == from || config.accounts.contains(name) { return }
        var c = config
        c.offMain = c.accountsOffMain.map { $0 == from ? name : $0 }
        c.accounts = c.accounts.map { $0 == from ? name : $0 }
        config = c
        if entries.contains(where: { $0.account == from }) {
            entries = entries.map { e in
                var e = e
                if e.account == from { e.account = name }
                return e
            }
        }
    }

    func setAccount(_ name: String, inMain: Bool) {
        var off = config.accountsOffMain.filter { $0 != name }
        if !inMain { off.append(name) }
        config.offMain = off
    }

    func upsert(_ entry: Entry) {
        if let i = entries.firstIndex(where: { $0.id == entry.id }) { entries[i] = entry } else { entries.append(entry) }
    }

    func delete(_ entry: Entry) { entries.removeAll { $0.id == entry.id } }

    func group(of category: String) -> MoneyGroup? { config.group(of: category) }

    /// Whether a line counts itself on a given day (today when none is given).
    func countsItself(_ category: String, on day: Int? = nil) -> Bool {
        config.countsItself(category, on: day ?? Day.today())
    }

    // MARK: One date of a line, settled by an entry

    /// The dates of a line, and of the subscriptions under it, that an entry logged on a day could be the real
    /// payment for, and the one it most likely is. An entry being edited is left out first, so its own date is
    /// still on offer.
    func openSlots(_ category: String, near day: Int, amount: Double?, text: String, ignoring entry: Entry? = nil) -> (all: [Slot], likely: Slot?) {
        if category.isEmpty { return ([], nil) }
        var model = snapshot.model
        if let entry, entries.contains(where: { $0.id == entry.id }) {
            model = Engine.buildModel(config, rows: rows(entries.filter { $0.id != entry.id }), year: year)
        }
        return (Engine.openSlots(model, category, near: day),
                Engine.likelySlot(model, category, near: day, amount: amount, text: text))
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
        if let id = d.entry, let existing = entries.first(where: { $0.id == id }) { return existing }
        let words = settleWords(d.group, early: d.day > today)
        return Entry(date: Day.iso(min(d.day, today)), category: d.category, amount: d.amount,
                     note: d.sub == nil ? words : "\(d.name), \(words.lowercased())",
                     account: config.accounts.first ?? "", covers: Day.iso(d.day), sub: d.sub)
    }

    /// Logs one date of a line as done, at its planned amount. The line does not count that date again.
    func settle(_ d: Due, today: Int) {
        var e = draft(for: d, today: today)
        e.source = Entry.ticked
        clearSettled(category: d.category, sub: d.sub, due: d.day, keeping: e.id)
        upsert(e)
    }

    /// Marks one date of a line as not happening: nothing is counted for it.
    func skip(_ d: Due) {
        let e = Entry(date: Day.iso(d.day), category: d.category, amount: 0, note: d.sub == nil ? "Skipped" : "\(d.name), skipped",
                      account: config.accounts.first ?? "", covers: Day.iso(d.day), sub: d.sub)
        clearSettled(category: d.category, sub: d.sub, due: d.day, keeping: e.id)
        upsert(e)
    }

    /// Removes the entry that stands for one date, so the line handles that date itself again.
    func undo(_ d: Due) {
        if let id = d.entry { entries.removeAll { $0.id == id } }
    }

    /// One date of a line has one entry: a new one takes the place of any other.
    func clearSettled(category: String, sub: String?, due: Int, keeping id: UUID) {
        let iso = Day.iso(due)
        func same(_ e: Entry) -> Bool {
            e.id != id && e.covers == iso && e.sub == sub && (sub != nil || e.category == category)
        }
        if entries.contains(where: same) { entries.removeAll(where: same) }
    }

    // MARK: Moving a line to other days

    /// Puts a line on other days from a date on, and leaves the months before as they were.
    func reschedule(_ item: Item, freq: String, day: Int?, date: String?, first: Int) -> Item {
        let settled = snapshot.model.settled(item.name).filter { !$0.guessed }.map { $0.due }
        return Engine.reschedule(item, freq: freq, day: day, date: date, first: first, settled: settled, cfg: config)
    }

    /// Saves a subscription; entries that stand for one of its charges move with it to another category.
    func save(_ sub: Repeating) {
        var list = config.repeating ?? []
        if let i = list.firstIndex(where: { $0.id == sub.id }) { list[i] = sub } else { list.append(sub) }
        config.repeating = list
        let id = sub.id.uuidString
        if entries.contains(where: { $0.sub == id && $0.category != sub.category }) {
            entries = entries.map { e in
                var e = e
                if e.sub == id { e.category = sub.category }
                return e
            }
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
        return Engine.autoAmount(pi, -10_000_000, today, today: today) > 0
    }

    /// The line ended from now on. Everything so far stays as it was, today's own payment included.
    func stopped(_ item: Item) -> Item {
        let today = Day.today()
        let day = Engine.isDue(Engine.prepItem(item, config, year: year), today) ? today + 1 : today
        var out = item
        out.changes = (item.changes ?? []).filter { (Day.parse($0.from) ?? day) < day } + [AmountChange(from: Day.iso(day), amount: 0)]
        return out
    }

    func stop(_ group: MoneyGroup, id: UUID) {
        guard var items = config.groups[group.rawValue], let i = items.firstIndex(where: { $0.id == id }) else { return }
        items[i] = stopped(items[i])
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
        (try? SavedFile.encoder.encode(SavedState(config: config, entries: entries))) ?? Data()
    }

    private func replace(config new: Config, entries list: [Entry]) {
        before = SavedState(config: config, entries: entries)
        // A file the phone would not open is put aside, now that someone chose what takes its place.
        if closed { file.putAside() }
        closed = false
        fill(SavedState(config: new, entries: list))
        save()
    }

    func restore(_ saved: SavedState) {
        replace(config: saved.config, entries: saved.entries)
        pendingBackup = nil
        notice = "Backup loaded: \(saved.entries.count) \(saved.entries.count == 1 ? "entry" : "entries")."
    }

    func clearEverything() {
        replace(config: Config.starter(today: Day.today()), entries: [])
        notice = "Everything was cleared."
    }

    /// Takes back the last time everything was cleared or replaced.
    func putBack() {
        guard let old = before else { return }
        replace(config: old.config, entries: old.entries)
        before = nil
        notice = "Everything is back as it was."
    }

    /// Reads a file: a backup made by this app (setup and entries), a bare Setup snapshot, or one wrapped as
    /// {"config": ...}. A backup replaces everything, so it waits in `pendingBackup` for a yes first. A bare
    /// Setup keeps what was logged, and can be taken back.
    func importSetup(from url: URL) {
        let scoped = url.startAccessingSecurityScopedResource()
        defer { if scoped { url.stopAccessingSecurityScopedResource() } }
        struct Wrapped: Codable { var config: Config }
        guard let data = try? Data(contentsOf: url) else { notice = "Could not open that file."; return }
        if let saved = SavedFile.read(data) {
            pendingBackup = saved
        } else if let w = try? SavedFile.decoder.decode(Wrapped.self, from: data), !w.config.groups.isEmpty {
            loadSetup(w.config)
        } else if let c = try? SavedFile.decoder.decode(Config.self, from: data), !c.groups.isEmpty {
            loadSetup(c)
        } else {
            notice = "That file is not a Budget Tracker setup file."
        }
    }

    private func loadSetup(_ new: Config) {
        var new = new
        // Entries point at a subscription by its id, which a setup file from elsewhere does not know.
        new.repeating = new.repeating?.map { r in
            var r = r
            if let same = config.repeating?.first(where: { $0.title == r.title && $0.category == r.category }) { r.id = same.id }
            return r
        }
        replace(config: new, entries: entries)
        notice = "Setup loaded. What you logged is still here."
    }
}
