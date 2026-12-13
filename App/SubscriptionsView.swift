import SwiftUI

struct SubscriptionsView: View {
    @EnvironmentObject var store: Store
    @State private var editing: Repeating?

    var body: some View {
        let today = Day.today()
        let items = store.config.repeating ?? []
        let live = items.filter { nextDate($0, today: today) != nil }
        let monthly = live.reduce(0.0) { $0 + Engine.monthly($1.amount, freq: $1.freq) }
        Screen {
            HeroCard {
                Overline(text: "REPEATING CHARGES")
                MoneyDisplay(value: monthly, size: 48, color: Theme.onHero, centsColor: Theme.onHero.opacity(0.55))
                Text("a month · about \(Fmt.money(monthly * 12)) a year").font(.subheadline).foregroundStyle(Theme.onHero.opacity(0.7))
            }
            Card {
                Rows(data: items, empty: "Nothing here yet. Add the things that renew by themselves: streaming, apps, memberships.") { r in
                    Button { editing = r } label: { row(r, today: today) }.buttonStyle(.plain)
                }
            }
            Button {
                editing = Repeating(category: defaultCategory(), amount: 0, freq: "Monthly", start: Day.iso(today))
            } label: {
                Label("Add a subscription", systemImage: "plus.circle.fill").font(.headline)
                    .frame(maxWidth: .infinity, minHeight: 50)
            }
            .accentSurface()
            Text("Each one counts itself under its category on the date it renews, so you never log it.")
                .font(.footnote).foregroundStyle(Theme.sub).frame(maxWidth: .infinity, alignment: .leading)
        }
        .navigationTitle("Subscriptions")
        .navigationBarTitleDisplayMode(.inline)
        .sheet(item: $editing) { r in
            SubscriptionEditor(original: r, isNew: !items.contains(where: { $0.id == r.id }))
        }
    }

    private func defaultCategory() -> String {
        let bills = store.names(.bills)
        if bills.contains("Subscriptions") { return "Subscriptions" }
        return bills.first ?? store.names(.expenses).first ?? ""
    }

    private func nextDate(_ r: Repeating, today: Int) -> Int? {
        guard let p = Engine.prepRepeating(r) else { return nil }
        let next = Engine.nextDate(p, from: max(today, (p.lo ?? today) + 1))
        if let hi = p.hi, next > hi { return nil }
        return next
    }

    private func row(_ r: Repeating, today: Int) -> some View {
        let group = store.group(of: r.category) ?? .bills
        let next = nextDate(r, today: today)
        let second = next.map { "\(r.freq.lowercased()) · next \(Fmt.when($0, today: today))" } ?? "ended"
        return IconRow(symbol: Icons.symbol(for: r.title, group: group), group: group, title: r.title, subtitle: second) {
            RowAmount(value: r.amount, cents: true)
        }
    }
}

struct SubscriptionEditor: View {
    @EnvironmentObject var store: Store
    @Environment(\.dismiss) private var dismiss
    @State private var draft: Repeating
    @State private var hasEnd: Bool
    @State private var problem: String?
    @State private var askPrice = false
    @State private var confirmDelete = false
    private let isNew: Bool
    private let original: Repeating

    init(original: Repeating, isNew: Bool) {
        _draft = State(initialValue: original)
        _hasEnd = State(initialValue: original.end != nil)
        self.isNew = isNew
        self.original = original
    }

    /// The next charge of the subscription as it was before editing, if it has charged before and is still running.
    private var nextRenewal: Int? {
        let today = Day.today()
        guard !isNew, let p = Engine.prepRepeating(original), let first = Day.parse(original.start), first < today else { return nil }
        let next = Engine.nextDate(p, from: today)
        if let hi = p.hi, next > hi { return nil }
        return next
    }

    private var categories: [String] {
        store.names(.bills) + store.names(.expenses) + store.names(.savings) + store.names(.debt) + store.names(.income)
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    TextField("Name, such as Netflix", text: Binding(get: { draft.name ?? "" }, set: { draft.name = $0 }))
                    HStack {
                        Text("Amount")
                        Spacer()
                        AmountField(value: $draft.amount).frame(width: 130)
                    }
                    Picker("How often", selection: $draft.freq) {
                        ForEach(Engine.frequencies, id: \.self) { f in Text(f).tag(f) }
                    }
                    DatePicker("First charge",
                               selection: Binding(get: { Day.parse(draft.start).map(Day.date) ?? Date() },
                                                  set: { draft.start = Day.iso(Day.from($0)) }),
                               displayedComponents: .date)
                    Toggle("It has an end date", isOn: $hasEnd)
                    if hasEnd {
                        DatePicker("Last charge by",
                                   selection: Binding(get: { Day.parse(draft.end).map(Day.date) ?? Date() },
                                                      set: { draft.end = Day.iso(Day.from($0)) }),
                                   displayedComponents: .date)
                    }
                }
                .listRowBackground(Theme.card)
                Section {
                    Picker("Counts under", selection: $draft.category) {
                        ForEach(categories, id: \.self) { c in Text(c).tag(c) }
                    }
                } footer: {
                    Text(store.countsItself(draft.category)
                         ? "\(draft.category) also counts its own amount on Setup, so this adds on top of it."
                         : "The charge is added to this category each time it renews.")
                }
                .listRowBackground(Theme.card)
                if let problem {
                    Section { Text(problem).foregroundStyle(Theme.bad) }.listRowBackground(Theme.card)
                }
                if !isNew {
                    Section {
                        if nextRenewal != nil {
                            Button("I cancelled it") { cancelNow() }
                        }
                        Button("Delete this subscription", role: .destructive) {
                            if nextRenewal != nil || original.end != nil { confirmDelete = true } else { delete() }
                        }
                    } footer: {
                        Text("Cancelling keeps what it already charged in earlier months. Deleting takes those charges out as well.")
                    }
                    .listRowBackground(Theme.card)
                }
            }
            .scrollContentBackground(.hidden)
            .background(Theme.bg.ignoresSafeArea())
            .scrollDismissesKeyboard(.immediately)
            .navigationTitle(isNew ? "New subscription" : "Subscription")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) { Button("Save") { save() } }
            }
            .confirmationDialog("Did the price change, or was \(Fmt.money(original.amount, cents: true)) never right?",
                                isPresented: $askPrice, titleVisibility: .visible) {
                if let next = nextRenewal {
                    Button("It is \(Fmt.money(draft.amount, cents: true)) from \(Fmt.shortDate(next))") { commit(newPriceFrom: next) }
                }
                Button("It was always \(Fmt.money(draft.amount, cents: true))") { commit(newPriceFrom: nil) }
            } message: {
                Text("A new price from the next charge leaves earlier months at the old price.")
            }
            .confirmationDialog("Delete it from every month?", isPresented: $confirmDelete, titleVisibility: .visible) {
                Button("Delete it and its past charges", role: .destructive) { delete() }
            } message: {
                Text("Its charges in earlier months are taken out too, which changes those months.")
            }
        }
    }

    private func delete() {
        store.config.repeating?.removeAll { $0.id == draft.id }
        dismiss()
    }

    /// Ends it today: nothing more is charged, and everything it charged so far stays where it was.
    private func cancelNow() {
        var list = store.config.repeating ?? []
        if let i = list.firstIndex(where: { $0.id == original.id }) {
            list[i].end = Day.iso(Day.today())
            store.config.repeating = list
        }
        dismiss()
    }

    private func save() {
        guard draft.amount > 0 else { problem = "Type the amount it charges."; return }
        guard !draft.category.isEmpty else { problem = "Choose the category it counts under."; return }
        // A different amount on something that has charged before: ask whether the price went up or the old one was wrong.
        if nextRenewal != nil && original.amount > 0 && abs(original.amount - draft.amount) > 0.004 {
            askPrice = true
            return
        }
        commit(newPriceFrom: nil)
    }

    private func commit(newPriceFrom next: Int?) {
        var item = draft
        if !hasEnd { item.end = nil } else if item.end == nil { item.end = Day.iso(Day.today()) }
        if (item.name ?? "").trimmingCharacters(in: .whitespaces).isEmpty { item.name = nil }
        var list = store.config.repeating ?? []
        if let next, let i = list.firstIndex(where: { $0.id == item.id }) {
            // The old price ends the day before the next charge, and a copy at the new price starts on it.
            var old = item
            old.amount = original.amount
            old.end = Day.iso(next - 1)
            list[i] = old
            var fresh = item
            fresh.id = UUID()
            fresh.start = Day.iso(next)
            list.append(fresh)
        } else if let i = list.firstIndex(where: { $0.id == item.id }) {
            list[i] = item
        } else {
            list.append(item)
        }
        store.config.repeating = list
        dismiss()
    }
}
