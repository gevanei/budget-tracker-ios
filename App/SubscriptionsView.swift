import SwiftUI

struct SubscriptionsView: View {
    @EnvironmentObject var store: Store
    @State private var editing: Repeating?

    var body: some View {
        let today = store.snapshot.today
        let items = store.config.repeating ?? []
        let live = items.filter { Self.nextDate($0, today: today) != nil }
            .sorted { (Self.nextDate($0, today: today) ?? 0) < (Self.nextDate($1, today: today) ?? 0) }
        let ended = items.filter { Self.nextDate($0, today: today) == nil }
        let monthly = live.reduce(0.0) { $0 + Engine.monthly($1.amount(on: today), freq: $1.freq) }
        Screen {
            HeroCard {
                Overline(text: "REPEATING CHARGES")
                MoneyDisplay(value: monthly, size: 48, color: Theme.onHero, centsColor: Theme.onHero.opacity(0.55))
                Text("a month · about \(Fmt.money(monthly * 12)) a year").font(.subheadline).foregroundStyle(Theme.onHero.opacity(0.7))
            }
            Card {
                Rows(data: live, empty: "Nothing here yet. Add the things that renew by themselves: streaming, apps, memberships.") { r in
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
            if !ended.isEmpty {
                Card(title: "Ended") {
                    Rows(data: ended, empty: "") { r in
                        Button { editing = r } label: { row(r, today: today) }.buttonStyle(.plain)
                    }
                }
            }
            Text("Each one counts itself under its category on the date it renews, so you never log it. If a charge was different or did not happen, tap it on the Bills list.")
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

    static func nextDate(_ r: Repeating, today: Int) -> Int? {
        guard let p = Engine.prepRepeating(r) else { return nil }
        let next = Engine.nextDate(p, from: max(today, (p.lo ?? today) + 1))
        if let hi = p.hi, next > hi { return nil }
        return next
    }

    private func row(_ r: Repeating, today: Int) -> some View {
        let known = store.group(of: r.category)
        let group = known ?? .bills
        var second = "ended" + (Day.parse(r.end).map { " \(Fmt.monthDay($0))" } ?? "")
        if let next = Self.nextDate(r, today: today) {
            let price = r.amount(on: next)
            // A new price is said ahead of time.
            let change = abs(price - r.amount(on: today)) > 0.004 ? " at \(Fmt.money(price, cents: true))" : ""
            second = "\(r.freq.lowercased()) · next \(Fmt.when(next, today: today))\(change)"
        }
        if known == nil { second = "not counted: choose a category" }
        return IconRow(symbol: Icons.symbol(for: r.title, group: group), group: group, title: r.title, subtitle: second,
                       subtitleColor: known == nil ? Theme.accent : Theme.sub) {
            RowAmount(value: r.amount(on: today), cents: true)
        }
    }
}

struct SubscriptionEditor: View {
    @EnvironmentObject var store: Store
    @Environment(\.dismiss) private var dismiss
    @State private var draft: Repeating
    @State private var price: Double
    @State private var hasEnd: Bool
    /// When how often it charges changes: the charges so far stay, and the new way starts on `switchOn`.
    @State private var keepPast = true
    @State private var switchOn: Date
    @State private var problem: String?
    @State private var askPrice = false
    @State private var confirmDelete = false
    private let isNew: Bool
    private let original: Repeating
    private let today = Day.today()

    init(original: Repeating, isNew: Bool) {
        let today = Day.today()
        _draft = State(initialValue: original)
        _price = State(initialValue: original.amount(on: today))
        _hasEnd = State(initialValue: original.end != nil)
        _switchOn = State(initialValue: Day.date(SubscriptionsView.nextDate(original, today: today + 1) ?? today))
        self.isNew = isNew
        self.original = original
    }

    /// The next charge of the subscription as it was before editing, if it has charged before and is still running.
    private var nextRenewal: Int? {
        guard hasCharged else { return nil }
        return SubscriptionsView.nextDate(original, today: today)
    }

    private var hasCharged: Bool {
        guard !isNew, let first = Day.parse(original.start) else { return false }
        return first < today
    }

    private var newRhythm: Bool { hasCharged && draft.freq != original.freq }
    private var priceChanged: Bool { abs(original.amount(on: today) - price) > 0.004 }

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
                        AmountField(value: $price).frame(width: 130)
                    }
                    Picker("How often", selection: $draft.freq) {
                        ForEach(Engine.frequencies, id: \.self) { f in Text(f).tag(f) }
                    }
                    if newRhythm {
                        Toggle("Keep the charges so far", isOn: $keepPast)
                        if keepPast { DatePicker("First one this way", selection: $switchOn, displayedComponents: .date) }
                    }
                    if !(newRhythm && keepPast) {
                        DatePicker("First charge",
                                   selection: Binding(get: { Day.parse(draft.start).map(Day.date) ?? Day.date(today) },
                                                      set: { draft.start = Day.iso(Day.from($0)) }),
                                   displayedComponents: .date)
                    }
                    Toggle("It has an end date", isOn: $hasEnd)
                    if hasEnd {
                        DatePicker("Last charge by",
                                   selection: Binding(get: { Day.parse(draft.end).map(Day.date) ?? Day.date(today) },
                                                      set: { draft.end = Day.iso(Day.from($0)) }),
                                   displayedComponents: .date)
                    }
                } footer: {
                    if newRhythm {
                        Text(keepPast ? "What it charged before that day stays as it was."
                             : "Every month since the first charge is worked out again, as if it had always been \(draft.freq.lowercased()).")
                    }
                }
                .listRowBackground(Theme.card)
                Section {
                    Picker("Counts under", selection: $draft.category) {
                        if !categories.contains(draft.category) { Text("Choose one").tag(draft.category) }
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
                if let changes = draft.changes, !changes.isEmpty {
                    Section("Price over time") {
                        timeRow("At first", original.amount)
                        ForEach(changes.sorted { $0.from < $1.from }) { c in
                            timeRow("From " + (Day.parse(c.from).map { Fmt.shortDate($0) } ?? c.from), c.amount)
                        }
                    }
                    .listRowBackground(Theme.card)
                }
                if !isNew {
                    Section {
                        if nextRenewal != nil {
                            Button("I cancelled it") { cancelNow() }
                        }
                        Button("Delete this subscription", role: .destructive) {
                            if hasCharged { confirmDelete = true } else { delete() }
                        }
                        .confirmationDialog("Delete it from every month?", isPresented: $confirmDelete, titleVisibility: .visible) {
                            Button("Delete it and its past charges", role: .destructive) { delete() }
                        } message: {
                            Text("Its charges in earlier months are taken out too, which changes those months.")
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
            .doneKey()
            .navigationTitle(isNew ? "New subscription" : "Subscription")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) { Button("Save") { save() } }
            }
            .alert("Did the price change, or was \(Fmt.money(original.amount(on: today), cents: true)) never right?",
                   isPresented: $askPrice) {
                if let next = nextRenewal {
                    Button("It is \(Fmt.money(price, cents: true)) from \(Fmt.monthDay(next))") { commit(newPriceFrom: next) }
                }
                Button("It was always \(Fmt.money(price, cents: true))") { commit(newPriceFrom: nil) }
                Button("Cancel", role: .cancel) {}
            } message: {
                Text("A new price from the next charge leaves earlier months at the old price.")
            }
        }
    }

    private func timeRow(_ label: String, _ amount: Double) -> some View {
        HStack {
            Text(label)
            Spacer()
            Text(Fmt.money(amount, cents: true)).foregroundStyle(Theme.sub).monospacedDigit()
        }
    }

    private func delete() {
        store.config.repeating?.removeAll { $0.id == original.id }
        dismiss()
    }

    /// Ends it today: nothing more is charged, and everything it charged so far stays where it was.
    private func cancelNow() {
        var ended = original
        ended.end = Day.iso(today)
        store.save(ended)
        dismiss()
    }

    private func save() {
        guard price > 0 else { problem = "Type the amount it charges."; return }
        guard categories.contains(draft.category) else { problem = "Choose the category it counts under."; return }
        if hasEnd, let end = Day.parse(draft.end) ?? Optional(today), let first = Day.parse(draft.start), end < first {
            problem = "It ends before its first charge."
            return
        }
        // A different amount on something that has charged before: ask whether the price went up or the old one was wrong.
        if nextRenewal != nil && priceChanged && !(newRhythm && keepPast) {
            askPrice = true
            return
        }
        commit(newPriceFrom: nil)
    }

    private func commit(newPriceFrom next: Int?) {
        var item = draft
        if !hasEnd { item.end = nil } else if item.end == nil { item.end = Day.iso(today) }
        if (item.name ?? "").trimmingCharacters(in: .whitespaces).isEmpty { item.name = nil }
        let value = Typed.cents(price)
        if newRhythm && keepPast {
            // The old one ends the day before, and the same subscription goes on the new way from that day.
            let start = Day.from(switchOn)
            var fresh = item
            fresh.id = UUID()
            fresh.start = Day.iso(start)
            fresh.amount = value
            fresh.changes = nil
            var old = original
            old.name = item.name
            old.category = item.category
            old.end = Day.iso(start - 1)
            store.save(old)
            store.save(fresh)
            dismiss()
            return
        }
        if priceChanged {
            if let next {
                item.changes = (item.changes ?? []).filter { (Day.parse($0.from) ?? next) < next } + [AmountChange(from: Day.iso(next), amount: value)]
            } else {
                AmountChange.correct(&item.amount, &item.changes, on: today, to: value)
            }
        }
        store.save(item)
        dismiss()
    }
}
