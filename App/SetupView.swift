import SwiftUI
import UniformTypeIdentifiers

struct SetupView: View {
    @EnvironmentObject var store: Store
    @Environment(\.dynamicTypeSize) private var typeSize
    @State private var importing = false
    @State private var exporting = false
    @State private var backup: BackupFile?
    @State private var confirmReset = false
    @State private var doomed: Doomed?

    /// A line someone swiped to delete that earlier months depend on, waiting for a decision.
    private struct Doomed {
        let group: MoneyGroup
        let id: UUID
        let name: String
        let logged: Int
        let subs: Int
        let canStop: Bool

        var message: String {
            var words = group == .expenses
                ? (logged > 0 ? "\(logged) logged \(logged == 1 ? "entry uses" : "entries use") this category. Without it they are no longer counted in any month." : "")
                : (logged > 0 || canStop ? "Deleting it takes it out of the months it was already counted in, which changes their totals." : "")
            if subs > 0 {
                words += (words.isEmpty ? "" : " ") + "\(subs) \(subs == 1 ? "subscription counts" : "subscriptions count") under it and would stop counting until you move \(subs == 1 ? "it" : "them")."
            }
            return words
        }
    }

    var body: some View {
        NavigationStack {
            Form {
                if !store.config.repeatedNames.isEmpty {
                    Section {
                        Label("More than one line is called \(store.config.repeatedNames.joined(separator: " or ")). Only the first one is counted, so give the other another name.",
                              systemImage: "exclamationmark.circle.fill")
                            .font(.subheadline).foregroundStyle(Theme.accent)
                    }
                    .setupRows()
                }
                Section {
                    DatePicker("Count things from", selection: dateBinding(\.start), displayedComponents: .date)
                } footer: {
                    Text("Usually the 1st of this month. Anything set to count itself is counted from this date on.")
                }
                .setupRows()
                ForEach([MoneyGroup.income, .bills]) { g in itemSection(g) }
                Section {
                    ForEach($store.config.expenses) { $e in
                        HStack(spacing: 12) {
                            IconBadge(symbol: Icons.symbol(for: e.name, group: .expenses), group: .expenses)
                            TextField("Category", text: $e.name).font(.body.weight(.medium)).foregroundStyle(Theme.ink)
                            Spacer()
                            Text("$").foregroundStyle(Theme.sub)
                            AmountField(value: budget($e), grouped: true).frame(width: 76)
                                .font(.body.weight(.semibold)).monospacedDigit().foregroundStyle(Theme.ink)
                        }
                    }
                    .onDelete { offsets in askDelete(.expenses, offsets) }
                    addButton { store.config.expenses.append(ExpenseCategory(name: store.config.freeName("New category"))) }
                } header: {
                    sectionHeader(.expenses, total: store.config.expenses.reduce(0) { $0 + $1.budget(on: Day.today()) })
                } footer: {
                    Text("A monthly budget for each kind of everyday spending. A new amount counts from this month on; earlier months keep theirs.")
                }
                .setupRows()
                ForEach([MoneyGroup.savings, .debt]) { g in itemSection(g) }
                Section {
                    DatePicker("Balances are as of", selection: dateBinding(\.asof), displayedComponents: .date)
                    Toggle("Roll unspent money into next month", isOn: $store.config.rollover)
                    NavigationLink {
                        AccountsView()
                    } label: {
                        HStack {
                            Text("Accounts")
                            Spacer()
                            Text("\(store.config.accounts.count)").foregroundStyle(Theme.sub).monospacedDigit()
                        }
                    }
                } header: {
                    sectionTitle("Options")
                } footer: {
                    Text("The balance date is the day you typed the savings and debt balances. Money moved after it is added on top.")
                }
                .setupRows()
                Section {
                    Button("Save a backup file") {
                        backup = BackupFile(data: store.backupData())
                        exporting = true
                    }
                    .fileExporter(isPresented: $exporting, document: backup, contentType: .json,
                                  defaultFilename: "Budget backup \(Day.iso(Day.today()))") { result in
                        if case .success = result { store.notice = "Backup saved." }
                    }
                    Button("Load a backup or setup file") { importing = true }
                    if store.before != nil {
                        Button("Put back what was here before") { store.putBack() }
                    }
                    Button("Clear everything and start over", role: .destructive) { confirmReset = true }
                    .confirmationDialog("Clear all setup and every logged entry?", isPresented: $confirmReset, titleVisibility: .visible) {
                        Button("Clear everything", role: .destructive) { store.clearEverything() }
                    } message: {
                        Text("Save a backup file first if you may want it again.")
                    }
                } footer: {
                    Text(store.notice ?? "Everything stays on this iPhone. Nothing is sent anywhere. A backup file holds your setup and every entry, for a new phone or to undo a mistake.")
                }
                .setupRows()
            }
            .navigationTitle("Setup")
            .scrollContentBackground(.hidden)
            .contentMargins(.horizontal, Theme.margin, for: .scrollContent)
            .background(Backdrop())
            .tabBarShelf()
            .scrollDismissesKeyboard(.immediately)
            .doneKey()
            .onDisappear { store.notice = nil }
            .fileImporter(isPresented: $importing, allowedContentTypes: [.json]) { result in
                if case .success(let url) = result { store.importSetup(from: url) }
            }
            .alert(doomed.map { "Delete \($0.name)?" } ?? "",
                   isPresented: Binding(get: { doomed != nil }, set: { if !$0 { doomed = nil } }), presenting: doomed) { d in
                if d.canStop {
                    Button("Stop it from now on and keep the past") { store.stop(d.group, id: d.id) }
                }
                Button("Delete it from every month", role: .destructive) { store.remove(d.group, id: d.id) }
                Button("Cancel", role: .cancel) {}
            } message: { d in
                Text(d.message)
            }
            .alert("Replace everything on this iPhone with this backup?",
                   isPresented: Binding(get: { store.pendingBackup != nil },
                                        set: { if !$0 && store.pendingBackup != nil { store.pendingBackup = nil } }),
                   presenting: store.pendingBackup) { saved in
                Button("Replace everything", role: .destructive) { store.restore(saved) }
                Button("Cancel", role: .cancel) {}
            } message: { saved in
                Text("The backup holds \(saved.entries.count) \(saved.entries.count == 1 ? "entry" : "entries"). What is on the phone now is replaced by it.")
            }
        }
    }

    /// Deleting a line that earlier months depend on asks first, and offers to stop it instead.
    private func askDelete(_ g: MoneyGroup, _ offsets: IndexSet) {
        let today = Day.today()
        if g == .expenses {
            let list = store.config.expenses
            for i in offsets where i < list.count {
                let logged = store.entries.filter { $0.category == list[i].name }.count
                let subs = subscriptions(under: list[i].name)
                if logged + subs > 0 && !list[i].name.isEmpty {
                    doomed = Doomed(group: g, id: list[i].id, name: list[i].name, logged: logged, subs: subs, canStop: false)
                } else {
                    store.remove(g, id: list[i].id)
                }
            }
            return
        }
        let items = store.config.items(g)
        for i in offsets where i < items.count {
            let it = items[i]
            let subs = subscriptions(under: it.name)
            if store.hasPast(it) || subs > 0 {
                let logged = store.entries.filter { $0.category == it.name }.count
                doomed = Doomed(group: g, id: it.id, name: it.name, logged: logged, subs: subs, canStop: it.amount(on: today) > 0)
            } else {
                store.remove(g, id: it.id)
            }
        }
    }

    private func subscriptions(under name: String) -> Int {
        name.isEmpty ? 0 : (store.config.repeating ?? []).filter { $0.category == name }.count
    }

    /// The budget of a category now. Typing a new one leaves earlier months as they were.
    private func budget(_ e: Binding<ExpenseCategory>) -> Binding<Double> {
        Binding(get: { e.wrappedValue.budget(on: Day.today()) },
                set: { e.wrappedValue = e.wrappedValue.budgeting($0, today: Day.today(), start: Day.parse(store.config.start)) })
    }

    private func itemsBinding(_ g: MoneyGroup) -> Binding<[Item]> {
        Binding(get: { store.config.groups[g.rawValue] ?? [] }, set: { store.config.groups[g.rawValue] = $0 })
    }

    private func dateBinding(_ key: WritableKeyPath<Config, String?>) -> Binding<Date> {
        Binding(get: { Day.parse(store.config[keyPath: key]).map(Day.date) ?? Date() },
                set: { store.config[keyPath: key] = Day.iso(Day.from($0)) })
    }

    private func itemSection(_ g: MoneyGroup) -> some View {
        Section {
            ForEach(itemsBinding(g)) { $it in
                NavigationLink {
                    ItemEditor(item: $it, group: g)
                } label: {
                    // With very large text the amount goes under the name, so neither is cut short.
                    let big = typeSize.isAccessibilitySize
                    let line = big ? AnyLayout(VStackLayout(alignment: .leading, spacing: 2)) : AnyLayout(HStackLayout(spacing: 12))
                    HStack(spacing: 12) {
                        IconBadge(symbol: Icons.symbol(for: it.name, group: g), group: g)
                        line {
                            Text(it.name.isEmpty ? "Unnamed" : it.name).font(.body.weight(.medium)).foregroundStyle(Theme.ink)
                                .lineLimit(big ? 3 : 1).frame(maxWidth: .infinity, alignment: .leading)
                            HStack(spacing: 12) { amountNow(it) }
                        }
                    }
                }
            }
            .onDelete { offsets in askDelete(g, offsets) }
            addButton { store.config.groups[g.rawValue, default: []].append(Item(name: store.config.freeName("New \(singular(g))"))) }
        } header: {
            sectionHeader(g, total: store.config.items(g).reduce(0) { $0 + monthly($1) })
        }
        .setupRows()
    }

    /// What a line comes to today, at the end of its row.
    @ViewBuilder private func amountNow(_ it: Item) -> some View {
        let now = it.amount(on: Day.today())
        if now > 0 {
            Text(Fmt.money(now, cents: now != now.rounded()))
                .fontWeight(.semibold).foregroundStyle(Theme.ink).monospacedDigit()
            if it.freq != "Monthly" { Text(short(it.freq)).font(.caption).foregroundStyle(Theme.sub) }
        } else if it.everUsed, let next = (it.changes ?? []).filter({ $0.amount > 0 && (Day.parse($0.from) ?? 0) > Day.today() }).map({ $0.from }).min() {
            Text("from \(Day.parse(next).map { Fmt.monthDay($0) } ?? next)").font(.subheadline).foregroundStyle(Theme.sub)
        } else {
            Text(it.everUsed ? "Stopped" : "Not used").font(.subheadline).foregroundStyle(Theme.sub)
        }
    }

    private func sectionTitle(_ text: String) -> some View {
        Text(text).font(Theme.display(20)).foregroundStyle(Theme.ink).textCase(nil).padding(.bottom, 4)
            .listRowInsets(headerInsets)
    }

    private func sectionHeader(_ g: MoneyGroup, total: Double) -> some View {
        HStack(spacing: 8) {
            Text(g.label).font(Theme.display(20)).foregroundStyle(Theme.ink)
            Spacer()
            if total > 0 {
                Text("\(Fmt.money(total)) a month").font(.footnote.weight(.semibold)).foregroundStyle(Theme.sub).monospacedDigit()
            }
        }
        .textCase(nil)
        .padding(.bottom, 4)
        .listRowInsets(headerInsets)
    }

    /// Headings line up with the headings above the cards on the other screens.
    private var headerInsets: EdgeInsets { EdgeInsets(top: 0, leading: 4, bottom: 0, trailing: 4) }

    private func addButton(_ action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Label("Add another", systemImage: "plus.circle.fill").foregroundStyle(Theme.accent)
        }
    }

    /// What a line comes to per month on average at today's amount, whatever its frequency.
    private func monthly(_ it: Item) -> Double {
        Engine.monthly(it.amount(on: Day.today()), freq: it.freq)
    }

    private func singular(_ g: MoneyGroup) -> String {
        switch g {
        case .income: return "income"
        case .bills: return "bill"
        case .savings: return "goal"
        case .debt: return "debt"
        case .expenses: return "category"
        }
    }

    private func short(_ freq: String) -> String {
        switch freq {
        case "Every 2 weeks": return "/ 2 wks"
        case "Weekly": return "/ week"
        case "Every 3 months": return "/ 3 mo"
        case "Every 6 months": return "/ 6 mo"
        case "Yearly": return "/ year"
        default: return ""
        }
    }
}

/// The backup as a file the Files app can save.
struct BackupFile: FileDocument {
    static var readableContentTypes: [UTType] { [.json] }
    var data: Data

    init(data: Data) { self.data = data }

    init(configuration: ReadConfiguration) throws {
        data = configuration.file.regularFileContents ?? Data()
    }

    func fileWrapper(configuration: WriteConfiguration) throws -> FileWrapper {
        FileWrapper(regularFileWithContents: data)
    }
}

private extension View {
    /// Setup rows look like the cards everywhere else: white, with the same faint divider.
    func setupRows() -> some View {
        listRowBackground(Theme.card).listRowSeparatorTint(Theme.line)
    }
}

/// A number box that updates its value on every keystroke.
struct AmountField: View {
    @Binding var value: Double
    var scale = 1.0
    /// Show thousands separators when the box is not being typed in.
    var grouped = false
    /// Can be below zero, like an overdrawn account. The number pad has no minus sign, so these get another keyboard.
    var signed = false
    @State private var text = ""
    @FocusState private var focused: Bool

    var body: some View {
        TextField("0", text: $text)
            .keyboardType(signed ? .numbersAndPunctuation : .decimalPad)
            .submitLabel(.done)
            .multilineTextAlignment(.trailing)
            .focused($focused)
            .onAppear { text = shown(value * scale) }
            .onChange(of: text) { _, newText in
                let v = parse(newText) / scale
                if abs(v - value) > 0.0000001 { value = v }
            }
            .onChange(of: value) { _, newValue in
                if !focused && abs(parse(text) - newValue * scale) > 0.0000001 { text = shown(newValue * scale) }
            }
            .onChange(of: focused) { _, isFocused in
                if grouped && !isFocused { text = shown(value * scale) }
            }
    }

    private func shown(_ v: Double) -> String {
        if grouped { return v == 0 ? "" : Fmt.plain(v) }
        return Self.show(v)
    }

    private func parse(_ s: String) -> Double {
        let v = Typed.number(s) ?? 0
        return signed ? v : max(0, v)
    }

    static func show(_ v: Double) -> String {
        if v == 0 { return "" }
        let r = Typed.cents(v)
        return String(format: r == r.rounded() ? "%.0f" : "%.2f", r)
    }
}

struct OptionalAmountField: View {
    var title: String
    @Binding var value: Double?
    var scale = 1.0

    var body: some View {
        HStack {
            Text(title)
            Spacer()
            AmountField(value: Binding(get: { value ?? 0 }, set: { value = $0 }), scale: scale).frame(width: 130)
        }
    }
}

struct ItemEditor: View {
    @EnvironmentObject var store: Store
    @Binding var item: Item
    var group: MoneyGroup
    /// How the amount is edited, decided once when the screen opens so it does not flip while typing.
    private enum AmountMode {
        case direct   // the budget started this month: the number is simply the number
        case fresh    // an unused line in a budget that started earlier: it counts from this month on
        case locked   // it was in use in an earlier month: it changes from a date on, the past is kept
    }
    @State private var mode: AmountMode = .direct
    @State private var changing = false
    @State private var moving = false
    /// Waiting for an answer: whether the line counts itself (or not) from now on, or always should have.
    @State private var askAuto: Bool? = nil

    private var monthStart: String {
        let t = Day.ymd(Day.today())
        return Day.iso(Day.of(t.y, t.m, 1))
    }

    /// The amount of a line that starts this month: kept as a change from the 1st, so the months before stay empty.
    private var freshAmount: Binding<Double> {
        Binding(get: { item.changes?.first?.amount ?? 0 },
                set: { value in
                    if value <= 0 {
                        item.changes = nil
                    } else if var first = item.changes?.first {
                        first.amount = value
                        item.changes = [first]
                    } else {
                        item.changes = [AmountChange(from: monthStart, amount: value)]
                    }
                })
    }

    private var amountLabel: String {
        switch group {
        case .income: return "Amount each time"
        case .bills: return "Amount"
        case .savings: return "Put in each time"
        default: return "Payment"
        }
    }

    var body: some View {
        Form {
            Section {
                TextField("Name", text: $item.name)
                if mode == .fresh {
                    HStack {
                        Text(amountLabel)
                        Spacer()
                        AmountField(value: freshAmount).frame(width: 130)
                    }
                } else if mode == .locked {
                    let now = item.amount(on: Day.today())
                    HStack {
                        Text(amountLabel)
                        Spacer()
                        Text(now > 0 ? Fmt.money(now, cents: now != now.rounded()) : "Stopped")
                            .fontWeight(.semibold).foregroundStyle(Theme.ink).monospacedDigit()
                    }
                    Button("Change the amount") { changing = true }
                    if now > 0 && !endsSoon { Button("It has stopped") { item = store.stopped(item) } }
                } else {
                    HStack {
                        Text(amountLabel)
                        Spacer()
                        AmountField(value: $item.amount).frame(width: 130)
                    }
                }
                if mode == .locked {
                    HStack {
                        Text("When")
                        Spacer()
                        Text(Self.days(item.freq, item.day, item.date)).foregroundStyle(Theme.sub).multilineTextAlignment(.trailing)
                    }
                    Button("Move it to other days") { moving = true }
                } else {
                    Picker("How often", selection: $item.freq) {
                        ForEach(Engine.frequencies, id: \.self) { f in Text(f).tag(f) }
                    }
                    if item.freq == "Monthly" {
                        Picker("Day of the month", selection: Binding(get: { item.day ?? Day.parse(item.date).map { Day.ymd($0).d } ?? 1 },
                                                                      set: { item.day = $0; item.date = nil })) {
                            ForEach(1...31, id: \.self) { d in Text("\(d)").tag(d) }
                        }
                    } else {
                        DatePicker("A date it happens",
                                   selection: Binding(get: { Day.parse(item.date).map(Day.date) ?? Day.date(Day.today()) },
                                                      set: { item.date = Day.iso(Day.from($0)); item.day = nil }),
                                   displayedComponents: .date)
                    }
                }
                Toggle("Counts itself", isOn: Binding(get: { askAuto ?? item.auto }, set: { on in
                    if mode == .locked { askAuto = on } else { item.auto = on }
                }))
                .confirmationDialog(askAuto == true ? "Count itself from now on?" : "Stop counting itself?",
                                    isPresented: Binding(get: { askAuto != nil }, set: { if !$0 { askAuto = nil } }), titleVisibility: .visible) {
                    if askAuto == true {
                        Button("From now on") { item = item.counting(itself: true, after: Day.today()) }
                        Button("In every earlier month too") { setAutoAlways(true) }
                    } else {
                        Button("From now on I log it myself") { item = item.counting(itself: false, after: Day.today()) }
                        Button("Take it out of earlier months too") { setAutoAlways(false) }
                    }
                } message: {
                    Text(askAuto == true ? "Earlier months hold what you logged yourself. Counting them as well would add it a second time."
                         : "What it counted so far can stay, or be taken out.")
                }
            } footer: {
                Text(footnote)
            }
            .setupRows()
            if mode == .locked, let past = item.was, !past.isEmpty {
                Section {
                    ForEach(past.sorted { $0.until < $1.until }) { w in
                        VStack(alignment: .leading, spacing: 2) {
                            Text("Until " + (Day.parse(w.until).map { Fmt.shortDate($0) } ?? w.until))
                            Text(Self.days(w.freq, w.day, w.date) + ((w.auto ?? item.auto) ? ", counted itself" : ", logged by you"))
                                .font(.footnote).foregroundStyle(Theme.sub)
                        }
                    }
                    .onDelete { _ in takeBackMove() }
                } header: {
                    Text("Earlier days")
                } footer: {
                    Text("Those months keep the days they had. Swipe to take the last change back.")
                }
                .setupRows()
            }
            if mode != .fresh && !(item.changes ?? []).isEmpty {
                Section {
                    HStack {
                        Text("At first")
                        Spacer()
                        Text(item.amount > 0 ? Fmt.money(item.amount, cents: item.amount != item.amount.rounded()) : "Nothing")
                            .foregroundStyle(Theme.sub).monospacedDigit()
                    }
                    ForEach(sortedChanges) { c in
                        HStack {
                            Text((c.amount > 0 ? "From " : ((Day.parse(c.from) ?? 0) > Day.today() ? "Stops " : "Stopped ")) + (Day.parse(c.from).map { Fmt.shortDate($0) } ?? c.from))
                            Spacer()
                            if c.amount > 0 {
                                Text(Fmt.money(c.amount, cents: c.amount != c.amount.rounded())).foregroundStyle(Theme.sub).monospacedDigit()
                            }
                        }
                    }
                    .onDelete { offsets in
                        let ids = offsets.map { sortedChanges[$0].id }
                        let kept = (item.changes ?? []).filter { !ids.contains($0.id) }
                        item.changes = kept.isEmpty ? nil : kept
                    }
                } header: {
                    Text("Over time")
                } footer: {
                    Text("Each month keeps the amount it had at the time. Swipe a line to take that change back.")
                }
                .setupRows()
            }
            if group == .savings {
                Section("Goal") {
                    OptionalAmountField(title: "Goal target", value: $item.target)
                    OptionalAmountField(title: "Already saved", value: $item.saved)
                }
                .setupRows()
            }
            if group == .debt {
                Section("Balance") {
                    OptionalAmountField(title: "Balance now", value: $item.balance)
                    OptionalAmountField(title: "APR %", value: $item.apr, scale: 100)
                    OptionalAmountField(title: "Original balance", value: $item.orig)
                }
                .setupRows()
            }
        }
        .scrollContentBackground(.hidden)
        .contentMargins(.horizontal, Theme.margin, for: .scrollContent)
        .background(Theme.bg.ignoresSafeArea())
        .tabBarShelf()
        .tint(Theme.accent)
        .scrollDismissesKeyboard(.immediately)
        .navigationTitle(item.name.isEmpty ? group.label : item.name)
        .navigationBarTitleDisplayMode(.inline)
        .onChange(of: item.freq) { _, newValue in
            if newValue != "Monthly" && item.date == nil {
                // The day it was on, coming up next, rather than today.
                item.date = Day.iso(Engine.nextDate(Engine.prepItem(Item(name: item.name, amount: 1, day: item.day ?? 1), store.config,
                                                                    year: store.year), from: Day.today()))
                item.day = nil
            }
        }
        .onAppear {
            let today = Day.ymd(Day.today())
            let thisMonth = Day.of(today.y, today.m, 1)
            let startedEarlier = (Day.parse(store.config.start) ?? thisMonth) < thisMonth
            let changes = item.changes ?? []
            let onlyThisMonth = item.amount == 0 && changes.count == 1 && changes.first?.from == monthStart
            if startedEarlier && (!item.everUsed || onlyThisMonth) {
                mode = .fresh
            } else if item.everUsed && (startedEarlier || !changes.isEmpty || item.was != nil) {
                mode = .locked
            } else {
                mode = .direct
            }
        }
        .sheet(isPresented: $changing) { AmountChangeSheet(item: $item) }
        .sheet(isPresented: $moving) { ScheduleSheet(item: $item) }
        .doneKey()
    }

    private var footnote: String {
        if mode == .locked {
            return item.auto ? "It is counted on its day, so you never log it. Changes start from the date you pick, and earlier months stay as they were."
                : "You log it yourself, or tick it off on the Bills list. Changes start from the date you pick, and earlier months stay as they were."
        }
        let how = item.freq == "Monthly"
            ? "Counts itself: the amount is counted on that day every month, so you never log it. Turn it off for anything you would rather log yourself."
            : "Pick one real date it happens, such as your next payday or the next due date. Every other date is worked out from it."
        return how + (mode == .fresh ? " It is counted from the 1st of this month on, so earlier months stay as they were." : "")
    }

    /// "Monthly on the 15th", or "Every 2 weeks, next Dec 18".
    static func days(_ freq: String, _ day: Int?, _ date: String?) -> String {
        if freq == "Monthly" { return "Monthly on the \(Fmt.ordinal(day ?? Day.parse(date).map { Day.ymd($0).d } ?? 1))" }
        guard let anchor = Day.parse(date) else { return freq }
        if freq == "Weekly" || freq == "Every 2 weeks" {
            let weekday = Fmt.dayHeader(anchor, today: anchor + 400).prefix(3)
            return freq == "Weekly" ? "Weekly, on \(weekday)" : "Every 2 weeks, on \(weekday)"
        }
        return "\(freq), counted from \(Fmt.monthDay(anchor))"
    }

    /// Already down to stop on a later day.
    private var endsSoon: Bool {
        (item.changes ?? []).contains { $0.amount == 0 && (Day.parse($0.from) ?? 0) > Day.today() }
    }

    private func setAutoAlways(_ on: Bool) {
        item.auto = on
        item.was = item.was?.map { w in
            var w = w
            w.auto = on
            return w
        }
    }

    /// Goes back to the days before the last move.
    private func takeBackMove() {
        var past = (item.was ?? []).sorted { $0.until < $1.until }
        guard let last = past.popLast() else { return }
        var out = item
        out.freq = last.freq
        out.day = last.day
        out.date = last.date
        out.auto = last.auto ?? item.auto
        out.was = past.isEmpty ? nil : past
        item = out
    }

    private var sortedChanges: [AmountChange] {
        (item.changes ?? []).sorted { $0.from < $1.from }
    }
}

/// Other days for a line, from a date on, so the months before it keep the days they had.
struct ScheduleSheet: View {
    @EnvironmentObject var store: Store
    @Environment(\.dismiss) private var dismiss
    @Binding var item: Item
    @State private var freq = "Monthly"
    @State private var day = 1
    @State private var first = 0
    @State private var date = Date()
    @State private var mistake = false
    @State private var ready = false

    private var monthly: Bool { freq == "Monthly" }
    private var today: Int { Day.today() }
    private var firstDay: Int { monthly ? first : Day.from(date) }

    /// The line on the new days alone, as if it had always been on them.
    private var plain: Item {
        var it = item
        it.was = nil
        it.freq = freq
        it.day = monthly ? day : nil
        it.date = monthly ? nil : Day.iso(Day.from(date))
        return it
    }

    private var result: Item {
        if mistake {
            var it = plain
            it.was = item.was
            return it
        }
        return store.reschedule(item, freq: freq, day: monthly ? day : nil, date: monthly ? nil : Day.iso(Day.from(date)), first: firstDay)
    }

    private func prep(_ it: Item) -> Prepared { Engine.prepItem(it, store.config, year: store.year) }

    private var choices: [Int] {
        var days = Engine.dates(prep(plain), from: today - 31, through: today + 100)
        if !days.contains(first) && first > 0 { days.append(first) }
        return days.sorted()
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    Picker("How often", selection: $freq) {
                        ForEach(Engine.frequencies, id: \.self) { f in Text(f).tag(f) }
                    }
                    if monthly {
                        Picker("Day of the month", selection: $day) {
                            ForEach(1...31, id: \.self) { d in Text("\(d)").tag(d) }
                        }
                        if !mistake {
                            Picker("First one on that day", selection: $first) {
                                ForEach(choices, id: \.self) { d in Text(Fmt.monthDay(d)).tag(d) }
                            }
                        }
                    } else {
                        DatePicker(mistake ? "A date it happens" : "First one on the new days", selection: $date, displayedComponents: .date)
                    }
                    Toggle("The old days were a mistake", isOn: $mistake)
                } footer: {
                    Text(mistake ? "Every month is worked out again on the new days." : outcome)
                }
                .listRowBackground(Theme.card)
            }
            .scrollContentBackground(.hidden)
            .background(Theme.bg.ignoresSafeArea())
            .navigationTitle("Move it to other days")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") {
                        item = result
                        dismiss()
                    }
                }
            }
        }
        .presentationDetents([.medium, .large])
        .onAppear {
            if ready { return }
            freq = item.freq
            day = item.day ?? Day.parse(item.date).map { Day.ymd($0).d } ?? 1
            date = Day.date(Engine.nextDate(prep(item), from: today + 1))
            suggest()
            ready = true
        }
        .onChange(of: day) { _, _ in if ready { suggest() } }
        .onChange(of: freq) { _, _ in if ready { suggest() } }
    }

    /// The first date on the new days that does not come too soon after the last one on the old days.
    private func suggest() {
        first = Engine.firstAfterMove(from: prep(item), to: prep(plain), today: today)
    }

    private var outcome: String {
        let last = Engine.dates(prep(result), from: firstDay - 400, through: firstDay - 1).last
        let before = last.map { "The last one on the old days is \(Fmt.monthDay($0)). " } ?? ""
        return before + "Then \(Fmt.monthDay(firstDay)) and on from there. Earlier months stay as they were."
    }
}

/// A new amount for a line, from a date on, so the months before it keep the old one.
struct AmountChangeSheet: View {
    @Environment(\.dismiss) private var dismiss
    @Binding var item: Item
    @State private var amount: Double
    @State private var from = Day.date(Day.today())
    @State private var mistake = false

    init(item: Binding<Item>) {
        _item = item
        _amount = State(initialValue: item.wrappedValue.amount(on: Day.today()))
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    HStack {
                        Text("New amount")
                        Spacer()
                        AmountField(value: $amount).frame(width: 130)
                    }
                    if !mistake {
                        DatePicker("From", selection: $from, displayedComponents: .date)
                    }
                    Toggle("The old amount was a mistake", isOn: $mistake)
                } footer: {
                    Text(mistake
                         ? "The new amount takes the place of the old one in every month the old one was used."
                         : "Pick the day of the first one at the new amount. Everything before it keeps the old amount. An amount of 0 means it stops then.")
                }
                .listRowBackground(Theme.card)
            }
            .scrollContentBackground(.hidden)
            .background(Theme.bg.ignoresSafeArea())
            .scrollDismissesKeyboard(.immediately)
            .doneKey()
            .navigationTitle("Change the amount")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) { Button("Save") { save() } }
            }
        }
        .presentationDetents([.medium])
    }

    private func save() {
        let value = max(0, (amount * 100).rounded() / 100)
        var out = item
        if mistake {
            AmountChange.correct(&out.amount, &out.changes, on: Day.today(), to: value)
        } else {
            let iso = Day.iso(Day.from(from))
            out.changes = (item.changes ?? []).filter { $0.from != iso } + [AmountChange(from: iso, amount: value)]
        }
        item = out
        dismiss()
    }
}

/// The accounts an entry can be on, and which of them are part of the balance check.
struct AccountsView: View {
    @EnvironmentObject var store: Store
    @State private var renaming: String?
    @State private var adding = false
    @State private var text = ""

    var body: some View {
        Form {
            Section {
                ForEach(store.config.accounts, id: \.self) { name in
                    HStack {
                        Menu { choices(name) } label: {
                            VStack(alignment: .leading, spacing: 2) {
                                Text(name).font(.body.weight(.medium)).foregroundStyle(Theme.ink)
                                if name == store.config.accounts.first {
                                    Text("new entries start here").font(.footnote).foregroundStyle(Theme.sub)
                                }
                            }
                            .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
                            .contentShape(Rectangle())
                        }
                        Toggle(name, isOn: Binding(get: { !store.config.accountsOffMain.contains(name) },
                                                   set: { store.setAccount(name, inMain: $0) }))
                            .labelsHidden()
                    }
                }
                Button {
                    text = ""
                    adding = true
                } label: {
                    Label("Add another", systemImage: "plus.circle.fill").foregroundStyle(Theme.accent)
                }
            } header: {
                HStack {
                    Text("Account")
                    Spacer()
                    Text("In the balance check")
                }
                .font(.footnote.weight(.semibold)).foregroundStyle(Theme.sub).textCase(nil)
            } footer: {
                Text("Switched on means money on it comes out of your main bank account, and the balance check counts it. Leave a credit card off. Tap a name to rename or delete it; entries already on a deleted account keep its name.")
            }
            .setupRows()
        }
        .scrollContentBackground(.hidden)
        .contentMargins(.horizontal, Theme.margin, for: .scrollContent)
        .background(Backdrop())
        .tabBarShelf()
        .tint(Theme.accent)
        .navigationTitle("Accounts")
        .navigationBarTitleDisplayMode(.inline)
        .alert("Rename \(renaming ?? "")", isPresented: Binding(get: { renaming != nil }, set: { if !$0 { renaming = nil } }),
               presenting: renaming) { name in
            TextField("Name", text: $text)
            Button("Save") { store.renameAccount(name, to: text) }
            Button("Cancel", role: .cancel) {}
        } message: { _ in
            Text("Entries on it take the new name.")
        }
        .alert("New account", isPresented: $adding) {
            TextField("Name", text: $text)
            Button("Add") {
                let name = text.trimmingCharacters(in: .whitespaces)
                if !name.isEmpty && !store.config.accounts.contains(name) { store.config.accounts.append(name) }
            }
            Button("Cancel", role: .cancel) {}
        }
    }

    @ViewBuilder
    private func choices(_ name: String) -> some View {
        Button("Rename it") {
            text = name
            renaming = name
        }
        if name != store.config.accounts.first {
            Button("Start new entries here") {
                store.config.accounts = [name] + store.config.accounts.filter { $0 != name }
            }
        }
        if store.config.accounts.count > 1 {
            Button("Delete it", role: .destructive) { store.config.accounts.removeAll { $0 == name } }
        }
    }
}
