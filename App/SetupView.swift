import SwiftUI
import UniformTypeIdentifiers

struct SetupView: View {
    @EnvironmentObject var store: Store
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
        let canStop: Bool
    }

    var body: some View {
        NavigationStack {
            Form {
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
                            AmountField(value: $e.budget, grouped: true).frame(width: 76)
                                .font(.body.weight(.semibold)).monospacedDigit().foregroundStyle(Theme.ink)
                        }
                    }
                    .onDelete { offsets in askDelete(.expenses, offsets) }
                    addButton { store.config.expenses.append(ExpenseCategory(name: "New category")) }
                } header: {
                    sectionHeader(.expenses, total: store.config.expenses.reduce(0) { $0 + $1.budget })
                } footer: {
                    Text("A monthly budget for each kind of everyday spending.")
                }
                .setupRows()
                ForEach([MoneyGroup.savings, .debt]) { g in itemSection(g) }
                Section {
                    DatePicker("Balances are as of", selection: dateBinding(\.asof), displayedComponents: .date)
                    Toggle("Roll unspent money into next month", isOn: $store.config.rollover)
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
                    Button("Clear everything and start over", role: .destructive) { confirmReset = true }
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
            .toolbar {
                ToolbarItemGroup(placement: .keyboard) {
                    Spacer()
                    Button("Done") {
                        UIApplication.shared.sendAction(#selector(UIResponder.resignFirstResponder), to: nil, from: nil, for: nil)
                    }
                }
            }
            .fileImporter(isPresented: $importing, allowedContentTypes: [.json]) { result in
                if case .success(let url) = result { store.importSetup(from: url) }
            }
            .confirmationDialog("Clear all setup and every logged entry?", isPresented: $confirmReset, titleVisibility: .visible) {
                Button("Clear everything", role: .destructive) {
                    store.config = Config.starter(today: Day.today())
                    store.entries = []
                }
            }
            .confirmationDialog(doomed.map { "\($0.name) is part of earlier months" } ?? "",
                                isPresented: Binding(get: { doomed != nil }, set: { if !$0 { doomed = nil } }),
                                titleVisibility: .visible, presenting: doomed) { d in
                if d.canStop {
                    Button("Stop it from today and keep the past") { store.stop(d.group, id: d.id, from: Day.today()) }
                }
                Button("Delete it from every month", role: .destructive) { store.remove(d.group, id: d.id) }
            } message: { d in
                Text(d.group == .expenses
                     ? "\(d.logged) logged \(d.logged == 1 ? "entry uses" : "entries use") this category. Without it they are no longer counted in any month."
                     : "Deleting it takes it out of the months it was already counted in, which changes their totals.")
            }
            .confirmationDialog("Replace everything on this iPhone with this backup?",
                                isPresented: Binding(get: { store.pendingBackup != nil },
                                                     set: { if !$0 && store.pendingBackup != nil { store.pendingBackup = nil } }),
                                titleVisibility: .visible, presenting: store.pendingBackup) { saved in
                Button("Replace everything", role: .destructive) { store.restore(saved) }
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
                if logged > 0 && !list[i].name.isEmpty {
                    doomed = Doomed(group: g, id: list[i].id, name: list[i].name, logged: logged, canStop: false)
                } else {
                    store.remove(g, id: list[i].id)
                }
            }
            return
        }
        let items = store.config.items(g)
        for i in offsets where i < items.count {
            let it = items[i]
            if store.hasPast(it) {
                let logged = store.entries.filter { $0.category == it.name }.count
                doomed = Doomed(group: g, id: it.id, name: it.name, logged: logged, canStop: it.amount(on: today) > 0)
            } else {
                store.remove(g, id: it.id)
            }
        }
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
                    HStack(spacing: 12) {
                        IconBadge(symbol: Icons.symbol(for: it.name, group: g), group: g)
                        Text(it.name.isEmpty ? "Unnamed" : it.name).font(.body.weight(.medium)).foregroundStyle(Theme.ink).lineLimit(1)
                        Spacer()
                        let now = it.amount(on: Day.today())
                        if now > 0 {
                            Text(Fmt.money(now, cents: now != now.rounded()))
                                .fontWeight(.semibold).foregroundStyle(Theme.ink).monospacedDigit()
                            if it.freq != "Monthly" { Text(short(it.freq)).font(.caption).foregroundStyle(Theme.sub) }
                        } else {
                            Text(it.everUsed ? "Stopped" : "Not used").font(.subheadline).foregroundStyle(Theme.sub)
                        }
                    }
                }
            }
            .onDelete { offsets in askDelete(g, offsets) }
            addButton { store.config.groups[g.rawValue, default: []].append(Item(name: "New \(singular(g))")) }
        } header: {
            sectionHeader(g, total: store.config.items(g).reduce(0) { $0 + monthly($1) })
        }
        .setupRows()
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
    @State private var text = ""
    @FocusState private var focused: Bool

    var body: some View {
        TextField("0", text: $text)
            .keyboardType(.decimalPad)
            .multilineTextAlignment(.trailing)
            .focused($focused)
            .onAppear { text = shown(value * scale) }
            .onChange(of: text) { _, newText in
                let v = Self.parse(newText) / scale
                if abs(v - value) > 0.0000001 { value = v }
            }
            .onChange(of: value) { _, newValue in
                if !focused && abs(Self.parse(text) - newValue * scale) > 0.0000001 { text = shown(newValue * scale) }
            }
            .onChange(of: focused) { _, isFocused in
                if grouped && !isFocused { text = shown(value * scale) }
            }
    }

    private func shown(_ v: Double) -> String {
        if grouped { return v == 0 ? "" : Fmt.plain(v) }
        return Self.show(v)
    }

    static func parse(_ s: String) -> Double {
        let cleaned = s.replacingOccurrences(of: ",", with: "").replacingOccurrences(of: "$", with: "")
            .trimmingCharacters(in: .whitespaces)
        return Double(cleaned) ?? 0
    }

    static func show(_ v: Double) -> String {
        if v == 0 { return "" }
        let r = (v * 100).rounded() / 100
        return r == r.rounded() ? String(Int(r)) : String(format: "%.2f", r)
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
                    if now > 0 { Button("It has stopped") { stop() } }
                } else {
                    HStack {
                        Text(amountLabel)
                        Spacer()
                        AmountField(value: $item.amount).frame(width: 130)
                    }
                }
                Picker("How often", selection: $item.freq) {
                    ForEach(Engine.frequencies, id: \.self) { f in Text(f).tag(f) }
                }
                if item.freq == "Monthly" {
                    Picker("Day of the month", selection: Binding(get: { item.day ?? 1 }, set: { item.day = $0; item.date = nil })) {
                        ForEach(1...31, id: \.self) { d in Text("\(d)").tag(d) }
                    }
                } else {
                    DatePicker("A date it happens",
                               selection: Binding(get: { Day.parse(item.date).map(Day.date) ?? Date() },
                                                  set: { item.date = Day.iso(Day.from($0)); item.day = nil }),
                               displayedComponents: .date)
                }
                Toggle("Counts itself", isOn: $item.auto)
            } footer: {
                Text((item.freq == "Monthly"
                      ? "Counts itself: the amount is counted on that day every month, so you never log it. Turn it off for anything you would rather log yourself."
                      : "Pick one real date it happens, such as your next payday or the next due date. Every other date is worked out from it.")
                     + (mode == .fresh ? " It is counted from the 1st of this month on, so earlier months stay as they were." : ""))
            }
            .setupRows()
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
                            Text((c.amount > 0 ? "From " : "Stopped ") + (Day.parse(c.from).map { Fmt.shortDate($0) } ?? c.from))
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
            if newValue != "Monthly" && item.date == nil { item.date = Day.iso(Day.today()) }
        }
        .onAppear {
            let today = Day.ymd(Day.today())
            let thisMonth = Day.of(today.y, today.m, 1)
            let startedEarlier = (Day.parse(store.config.start) ?? thisMonth) < thisMonth
            let changes = item.changes ?? []
            let onlyThisMonth = item.amount == 0 && changes.count == 1 && changes.first?.from == monthStart
            if startedEarlier && (!item.everUsed || onlyThisMonth) {
                mode = .fresh
            } else if item.everUsed && (startedEarlier || !changes.isEmpty) {
                mode = .locked
            } else {
                mode = .direct
            }
        }
        .sheet(isPresented: $changing) { AmountChangeSheet(item: $item) }
    }

    private var sortedChanges: [AmountChange] {
        (item.changes ?? []).sorted { $0.from < $1.from }
    }

    /// Ends the line from today. Anything planned for later is dropped; everything earlier stays.
    private func stop() {
        let today = Day.today()
        var changes = (item.changes ?? []).filter { (Day.parse($0.from) ?? today) < today }
        changes.append(AmountChange(from: Day.iso(today), amount: 0))
        item.changes = changes
    }
}

/// A new amount for a line, from a date on, so the months before it keep the old one.
struct AmountChangeSheet: View {
    @Environment(\.dismiss) private var dismiss
    @Binding var item: Item
    @State private var amount: Double
    @State private var from = Date()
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
        var changes = item.changes ?? []
        if mistake {
            // Correct whichever amount is in force today: the latest change so far, or the first amount.
            let today = Day.today()
            var latest: Int? = nil
            for (i, c) in changes.enumerated() {
                guard let day = Day.parse(c.from), day <= today else { continue }
                if latest == nil || c.from >= changes[latest!].from { latest = i }
            }
            if let latest { changes[latest].amount = value } else { item.amount = value }
        } else {
            let iso = Day.iso(Day.from(from))
            changes.removeAll { $0.from == iso }
            changes.append(AmountChange(from: iso, amount: value))
        }
        item.changes = changes.isEmpty ? nil : changes
        dismiss()
    }
}
