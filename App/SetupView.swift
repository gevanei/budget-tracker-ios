import SwiftUI
import UniformTypeIdentifiers

struct SetupView: View {
    @EnvironmentObject var store: Store
    @State private var importing = false
    @State private var confirmReset = false

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    DatePicker("Count things from", selection: dateBinding(\.start), displayedComponents: .date)
                } footer: {
                    Text("Usually the 1st of this month. Anything set to count itself is counted from this date on.")
                }
                .listRowBackground(Theme.card)
                ForEach([MoneyGroup.income, .bills]) { g in itemSection(g) }
                Section {
                    ForEach($store.config.expenses) { $e in
                        HStack(spacing: 12) {
                            IconBadge(symbol: Icons.symbol(for: e.name, group: .expenses), group: .expenses, size: 30)
                            TextField("Category", text: $e.name)
                            Spacer()
                            AmountField(value: $e.budget).frame(width: 96)
                        }
                    }
                    .onDelete { offsets in store.config.expenses.remove(atOffsets: offsets) }
                    addButton { store.config.expenses.append(ExpenseCategory(name: "New category")) }
                } header: {
                    sectionHeader(.expenses, total: store.config.expenses.reduce(0) { $0 + $1.budget })
                } footer: {
                    Text("A monthly budget for each kind of everyday spending.")
                }
                .listRowBackground(Theme.card)
                ForEach([MoneyGroup.savings, .debt]) { g in itemSection(g) }
                if let repeating = store.config.repeating, !repeating.isEmpty {
                    Section {
                        ForEach(Array(repeating.enumerated()), id: \.offset) { _, r in
                            HStack {
                                Text(r.category)
                                Spacer()
                                Text("\(Fmt.money(r.amount, cents: true)) · \(r.freq)").foregroundStyle(.secondary)
                            }
                        }
                        .onDelete { offsets in store.config.repeating?.remove(atOffsets: offsets) }
                    } header: {
                        Text("Repeating charges")
                    } footer: {
                        Text("These count themselves on top of the lines above. Swipe to remove one.")
                    }
                    .listRowBackground(Theme.card)
                }
                Section {
                    DatePicker("Balances are as of", selection: dateBinding(\.asof), displayedComponents: .date)
                    Toggle("Roll unspent money into next month", isOn: $store.config.rollover)
                } header: {
                    Text("Options")
                } footer: {
                    Text("The balance date is the day you typed the savings and debt balances. Money moved after it is added on top.")
                }
                .listRowBackground(Theme.card)
                Section {
                    Button("Load a setup file") { importing = true }
                    Button("Clear everything and start over", role: .destructive) { confirmReset = true }
                } footer: {
                    Text(store.notice ?? "Everything stays on this iPhone. Nothing is sent anywhere.")
                }
                .listRowBackground(Theme.card)
            }
            .navigationTitle("Setup")
            .scrollContentBackground(.hidden)
            .background(Theme.bg.ignoresSafeArea())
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
                        IconBadge(symbol: Icons.symbol(for: it.name, group: g), group: g, size: 30)
                        Text(it.name.isEmpty ? "Unnamed" : it.name).foregroundStyle(Theme.ink).lineLimit(1)
                        Spacer()
                        if it.amount > 0 {
                            Text(Fmt.money(it.amount, cents: it.amount != it.amount.rounded()))
                                .fontWeight(.semibold).foregroundStyle(Theme.ink).monospacedDigit()
                            if it.freq != "Monthly" { Text(short(it.freq)).font(.caption).foregroundStyle(Theme.sub) }
                        } else {
                            Text("Not used").font(.subheadline).foregroundStyle(Theme.sub)
                        }
                    }
                }
            }
            .onDelete { offsets in store.config.groups[g.rawValue]?.remove(atOffsets: offsets) }
            addButton { store.config.groups[g.rawValue, default: []].append(Item(name: "New \(singular(g))")) }
        } header: {
            sectionHeader(g, total: store.config.items(g).reduce(0) { $0 + monthly($1) })
        }
        .listRowBackground(Theme.card)
    }

    private func sectionHeader(_ g: MoneyGroup, total: Double) -> some View {
        HStack(spacing: 8) {
            Text(g.label).font(Theme.display(18)).foregroundStyle(Theme.ink)
            Spacer()
            if total > 0 {
                Text("\(Fmt.money(total)) a month").font(.footnote.weight(.semibold)).foregroundStyle(Theme.sub).monospacedDigit()
            }
        }
        .textCase(nil)
        .padding(.bottom, 4)
    }

    private func addButton(_ action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Label("Add another", systemImage: "plus.circle.fill").foregroundStyle(Theme.accent)
        }
    }

    /// What a line comes to per month on average, whatever its frequency.
    private func monthly(_ it: Item) -> Double {
        switch it.freq {
        case "Weekly": return it.amount * 52 / 12
        case "Every 2 weeks": return it.amount * 26 / 12
        case "Every 3 months": return it.amount / 3
        case "Every 6 months": return it.amount / 6
        case "Yearly": return it.amount / 12
        default: return it.amount
        }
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

/// A number box that updates its value on every keystroke.
struct AmountField: View {
    @Binding var value: Double
    var scale = 1.0
    @State private var text = ""
    @FocusState private var focused: Bool

    var body: some View {
        TextField("0", text: $text)
            .keyboardType(.decimalPad)
            .multilineTextAlignment(.trailing)
            .focused($focused)
            .onAppear { text = Self.show(value * scale) }
            .onChange(of: text) { _, newText in
                let v = Self.parse(newText) / scale
                if abs(v - value) > 0.0000001 { value = v }
            }
            .onChange(of: value) { _, newValue in
                if !focused && abs(Self.parse(text) - newValue * scale) > 0.0000001 { text = Self.show(newValue * scale) }
            }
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
    @Binding var item: Item
    var group: MoneyGroup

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
                HStack {
                    Text(amountLabel)
                    Spacer()
                    AmountField(value: $item.amount).frame(width: 130)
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
                Text(item.freq == "Monthly"
                     ? "Counts itself: the amount is counted on that day every month, so you never log it. Turn it off for anything you would rather log yourself."
                     : "Pick one real date it happens, such as your next payday or the next due date. Every other date is worked out from it.")
            }
            if group == .savings {
                Section("Goal") {
                    OptionalAmountField(title: "Goal target", value: $item.target)
                    OptionalAmountField(title: "Already saved", value: $item.saved)
                }
            }
            if group == .debt {
                Section("Balance") {
                    OptionalAmountField(title: "Balance now", value: $item.balance)
                    OptionalAmountField(title: "APR %", value: $item.apr, scale: 100)
                    OptionalAmountField(title: "Original balance", value: $item.orig)
                }
            }
        }
        .scrollContentBackground(.hidden)
        .background(Theme.bg.ignoresSafeArea())
        .tint(Theme.accent)
        .scrollDismissesKeyboard(.immediately)
        .navigationTitle(item.name.isEmpty ? group.label : item.name)
        .navigationBarTitleDisplayMode(.inline)
        .onChange(of: item.freq) { _, newValue in
            if newValue != "Monthly" && item.date == nil { item.date = Day.iso(Day.today()) }
        }
    }
}
