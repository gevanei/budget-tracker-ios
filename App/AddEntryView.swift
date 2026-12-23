import SwiftUI

struct AddEntryView: View {
    @EnvironmentObject var store: Store
    @Environment(\.dismiss) private var dismiss

    var editing: Entry?
    /// The fields to start with: one date of a line from the bills list, or the entry above with a change in it.
    var preset: Entry? = nil
    /// The category a new entry starts on.
    var startCategory: String? = nil

    @State private var amountText = ""
    @State private var group: MoneyGroup = .expenses
    @State private var category = ""
    @State private var date = Date()
    @State private var account = ""
    @State private var note = ""
    @State private var problem: String?
    @State private var savedCount = 0
    /// The one date of a line or subscription this entry is the real payment for, or nil when it is extra.
    @State private var settles: OneDate? = nil
    @State private var settleChosen = false
    /// Money that came back, or for an income line money that was taken back.
    @State private var refund = false
    @State private var confirmDelete = false
    @State private var loaded = false
    @FocusState private var focus: Field?

    private enum Field { case amount, note }

    private struct OneDate: Hashable {
        let day: Int
        let sub: String?
        init(_ s: Slot) { day = s.day; sub = s.sub }
        init(day: Int, sub: String?) { self.day = day; self.sub = sub }
    }

    private let groupOrder: [MoneyGroup] = [.expenses, .bills, .income, .savings, .debt]

    private var names: [String] {
        if group == .expenses { return store.config.expenses.map { $0.name }.filter { !$0.isEmpty } }
        let items = store.config.items(group).filter { !$0.name.isEmpty }
        let today = store.snapshot.today
        let used = items.filter { $0.amount(on: today) > 0 }
        return (used + items.filter { $0.amount(on: today) <= 0 }).map { $0.name }
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 18) {
                    amountField
                    groupPills
                    categoryGrid
                    settleCard
                    details
                    if let problem {
                        Text(problem).font(.footnote.weight(.semibold)).foregroundStyle(Theme.bad)
                            .frame(maxWidth: .infinity, alignment: .leading)
                    }
                    if editing != nil {
                        Button(role: .destructive) { confirmDelete = true } label: {
                            Text("Delete this entry").frame(maxWidth: .infinity, minHeight: 44)
                        }
                        .confirmationDialog("Delete this entry?", isPresented: $confirmDelete, titleVisibility: .visible) {
                            Button("Delete it", role: .destructive) {
                                if let e = editing { store.delete(e) }
                                dismiss()
                            }
                        }
                    }
                }
                .padding(.horizontal, Theme.margin)
                .padding(.top, 4)
                .padding(.bottom, 20)
            }
            .background(Theme.bg.ignoresSafeArea())
            .scrollDismissesKeyboard(.interactively)
            // The big button shows once the keypad is down; while typing, Save is at the top.
            .safeAreaInset(edge: .bottom) { if focus == nil { saveBar } }
            .navigationTitle(editing == nil ? "Log a transaction" : "Edit entry")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) { Button("Save", action: save).fontWeight(.semibold) }
            }
            .onChange(of: group) { _, _ in if !names.contains(category) { category = "" } }
            .onChange(of: category) { _, newCategory in
                // An entry being changed keeps the date it was for; anything else gets a fresh guess.
                if let e = preset ?? editing, e.category == newCategory {
                    takeSettled(from: e)
                } else {
                    settleChosen = false
                    guess()
                }
            }
            .onChange(of: date) { _, _ in guess() }
            .onChange(of: amountText) { _, _ in guess() }
            .onAppear(perform: load)
            .sensoryFeedback(.success, trigger: savedCount)
        }
        .presentationDetents([.large])
    }

    // MARK: Pieces

    private var amountField: some View {
        HStack(alignment: .firstTextBaseline, spacing: 4) {
            Text("$").font(Theme.display(32)).foregroundStyle(Theme.sub)
            TextField("0", text: $amountText)
                .keyboardType(.decimalPad)
                .font(Theme.display(56))
                .foregroundStyle(Theme.ink)
                .fixedSize(horizontal: true, vertical: false)
                .focused($focus, equals: .amount)
        }
        .frame(maxWidth: .infinity)
        .contentShape(Rectangle())
        .onTapGesture { focus = .amount }
    }

    private var groupPills: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                ForEach(groupOrder) { g in
                    Button { group = g } label: {
                        Text(g.label).font(.subheadline.weight(.semibold))
                            .padding(.horizontal, 16).padding(.vertical, 4).frame(minHeight: 36)
                            .background {
                                if group == g { Theme.coin(g) } else { Theme.card }
                            }
                            .foregroundStyle(group == g ? Color.white : Theme.ink)
                            .clipShape(Capsule())
                            .shadow(color: Theme.shadow, radius: 6, x: 0, y: 3)
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(.horizontal, Theme.margin)
        }
        .padding(.horizontal, -Theme.margin)
    }

    private var categoryGrid: some View {
        // Two columns of tiles, so long names such as "Health & Medical" sit on one line beside their badge.
        LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 8), count: 2), spacing: 8) {
            ForEach(names, id: \.self) { n in
                Button {
                    category = n
                    // With an amount typed, picking the category puts the keypad away and shows the rest.
                    if !amountText.isEmpty { focus = nil }
                } label: {
                    categoryTile(n, picked: category == n)
                }
                .buttonStyle(.plain)
            }
        }
    }

    private func categoryTile(_ name: String, picked: Bool) -> some View {
        let shape = RoundedRectangle(cornerRadius: 16, style: .continuous)
        return HStack(spacing: 10) {
            IconBadge(symbol: Icons.symbol(for: name, group: group), group: group, size: 32)
            // One line where it fits, a touch smaller if that is what it takes, and two lines only as a last resort.
            ViewThatFits(in: .horizontal) {
                Text(name).font(.subheadline.weight(.medium)).lineLimit(1)
                Text(name).font(.footnote.weight(.medium)).lineLimit(1)
                Text(name).font(.footnote.weight(.medium)).lineLimit(2).multilineTextAlignment(.leading)
            }
            .foregroundStyle(Theme.ink)
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.vertical, 4)
        .frame(minHeight: 54)
        .background(picked ? Theme.color(group).opacity(0.16) : Color.clear)
        .cardSurface(16)
        .overlay(shape.stroke(picked ? Theme.deep(group) : Color.clear, lineWidth: 2))
        .contentShape(Rectangle())
    }

    /// For a line that has dates of its own, or subscriptions under it: is this entry one of those, or something
    /// extra? Without this, something that counts itself would count the same payment a second time on its day.
    @ViewBuilder
    private var settleCard: some View {
        let slots = settleSlots
        if !slots.isEmpty && !refund {
            Card {
                ViewThatFits(in: .horizontal) {
                    HStack {
                        Text("Counts as").foregroundStyle(Theme.ink)
                        Spacer(minLength: 8)
                        settlePicker(slots).fixedSize()
                    }
                    VStack(alignment: .leading, spacing: 4) {
                        Text("Counts as").foregroundStyle(Theme.ink)
                        settlePicker(slots)
                    }
                }
                Text(settleNote(slots)).font(.footnote).foregroundStyle(settles == nil && countsItself(slots) ? Theme.accent : Theme.sub)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
    }

    private func settlePicker(_ slots: [Slot]) -> some View {
        Picker("Counts as", selection: Binding(get: { settles }, set: { settles = $0; settleChosen = true })) {
            ForEach(slots, id: \.self) { s in
                Text(s.sub == nil ? "the \(Fmt.monthDay(s.day)) one" : "\(s.title), \(Fmt.monthDay(s.day))").tag(Optional(OneDate(s)))
            }
            Text(extraWords).tag(Optional<OneDate>.none)
        }
        .labelsHidden()
    }

    private var extraWords: String {
        switch group {
        case .income: return "extra money in"
        case .expenses: return "everyday spending"
        default: return "an extra one"
        }
    }

    private var settleSlots: [Slot] {
        if category.isEmpty { return [] }
        var slots = store.openSlots(category, near: Day.from(date), amount: typed, text: note, ignoring: editing).all
        if let s = settles, !slots.contains(where: { OneDate($0) == s }) {
            let title = (store.config.repeating ?? []).first { $0.id.uuidString == s.sub }?.title ?? category
            slots.append(Slot(day: s.day, sub: s.sub, title: title, amount: typed ?? 0, auto: s.sub != nil || store.countsItself(category)))
        }
        return slots.sorted { ($0.day, $0.title) < ($1.day, $1.title) }
    }

    private func countsItself(_ slots: [Slot]) -> Bool { slots.contains { $0.auto } }

    private func settleNote(_ slots: [Slot]) -> String {
        if let s = settles, let slot = slots.first(where: { OneDate($0) == s }) {
            let when = Fmt.monthDay(s.day)
            if s.sub != nil { return "\(slot.title) will not count \(when) by itself as well, so it is counted once, as this entry." }
            return slot.auto ? "Setup will not count \(when) by itself as well, so it is counted once, as this entry."
                : "It ticks \(when) off on the Bills list."
        }
        if store.countsItself(category) { return "\(category) still counts itself on Setup on its own days. This is added on top." }
        if group == .expenses { return "Pick the subscription if this is its charge, or it is counted twice." }
        return countsItself(slots) ? "The subscriptions under it still count themselves. This is added on top."
            : "It is added on top of the planned ones."
    }

    /// The best guess at which date this pays, until someone has said so.
    private func guess() {
        if settleChosen || !loaded { return }
        let slot = store.openSlots(category, near: Day.from(date), amount: typed, text: note, ignoring: editing).likely
        settles = slot.map(OneDate.init)
    }

    private func takeSettled(from e: Entry) {
        if let day = Day.parse(e.covers) {
            settles = OneDate(day: day, sub: e.sub)
        } else if e.covers == nil, let g = store.snapshot.model.settled(e.category).first(where: { $0.entry == e.id }) {
            settles = OneDate(day: g.due, sub: nil)   // it never said so, and this is what the app made of it
        } else {
            settles = nil
        }
        settleChosen = true
    }

    /// The number typed so far, always without a sign.
    private var typed: Double? { Typed.number(amountText).map { Typed.cents(abs($0)) } }

    private var details: some View {
        Card {
            DatePicker("Date", selection: $date, displayedComponents: .date).foregroundStyle(Theme.ink)
            Divider().overlay(Theme.line)
            HStack {
                Text("Account").foregroundStyle(Theme.ink)
                Spacer()
                Picker("Account", selection: $account) {
                    ForEach(store.config.accounts, id: \.self) { a in Text(a).tag(a) }
                }
                .labelsHidden()
            }
            Divider().overlay(Theme.line)
            Toggle(group == .income ? "This was taken back" : "This is a refund", isOn: $refund).foregroundStyle(Theme.ink).tint(Theme.accent)
            Divider().overlay(Theme.line)
            TextField("Note (optional)", text: $note).foregroundStyle(Theme.ink).padding(.vertical, 4)
                .focused($focus, equals: .note)
        }
    }

    private var saveBar: some View {
        Button(action: save) {
            Text("Save").font(.headline).frame(maxWidth: .infinity, minHeight: 52)
        }
        .accentSurface()
        .padding(.horizontal, Theme.margin)
        .padding(.vertical, 10)
        .background(Theme.bg)
    }

    // MARK: Loading and saving

    private func load() {
        if loaded { return }
        account = store.config.accounts.first ?? ""
        date = Day.date(store.snapshot.today)
        if let e = preset ?? editing {
            amountText = String(format: "%.2f", abs(e.amount))
            refund = e.amount < 0
            group = store.group(of: e.category) ?? .expenses
            category = store.group(of: e.category) == nil ? "" : e.category
            date = Day.parse(e.date).map(Day.date) ?? date
            if !e.account.isEmpty { account = e.account }
            note = e.note
            takeSettled(from: e)
            loaded = true
            return
        }
        loaded = true
        if let start = startCategory, let g = store.group(of: start) {
            group = g
            category = start
        }
        #if DEBUG
        // Screenshots in CI: BT_PICK names a category to open the sheet on.
        if let pick = ProcessInfo.processInfo.environment["BT_PICK"], let g = store.group(of: pick) {
            group = g
            category = pick
            amountText = "140"
            return
        }
        #endif
        focus = .amount
    }

    private func save() {
        let slots = refund ? [] : settleSlots
        let covered = slots.isEmpty ? nil : settles
        guard let amount = typed else { problem = "Type an amount first."; return }
        // Zero is only an amount for one date of a line that did not happen.
        guard amount != 0 || covered != nil else { problem = "Type an amount first."; return }
        guard !category.isEmpty else { problem = "Pick a category."; return }
        var e = editing ?? preset ?? Entry(date: "", category: "", amount: 0)
        // Someone who had the choice and picked "extra" meant it, so the app does not guess otherwise later.
        e.covers = covered.map { Day.iso($0.day) } ?? (slots.isEmpty && !refund ? nil : Entry.extra)
        e.sub = covered?.sub
        e.date = Day.iso(Day.from(date))
        e.category = category
        e.amount = refund ? -amount : amount
        e.note = String(note.trimmingCharacters(in: .whitespaces).prefix(60))
        e.account = account
        if e.source == Entry.ticked { e.source = nil }   // typed in by hand from here on
        if let covered { store.clearSettled(category: category, sub: covered.sub, due: covered.day, keeping: e.id) }
        store.upsert(e)
        savedCount += 1
        dismiss()
    }
}
