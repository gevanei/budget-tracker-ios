import SwiftUI

struct AddEntryView: View {
    @EnvironmentObject var store: Store
    @Environment(\.dismiss) private var dismiss

    var editing: Entry?
    /// A new entry with its fields filled in already, such as one date of a line from the bills list.
    var preset: Entry? = nil

    @State private var amountText = ""
    @State private var group: MoneyGroup = .expenses
    @State private var category = ""
    @State private var date = Date()
    @State private var account = ""
    @State private var note = ""
    @State private var problem: String?
    @State private var savedCount = 0
    /// The one date of a Setup line this entry is the real payment for, or nil when it is something extra.
    @State private var settles: Int? = nil
    @State private var settleChosen = false
    @FocusState private var focus: Field?

    private enum Field { case amount, note }

    private let groupOrder: [MoneyGroup] = [.expenses, .bills, .income, .savings, .debt]

    private var names: [String] {
        if group == .expenses { return store.config.expenses.map { $0.name }.filter { !$0.isEmpty } }
        let items = store.config.items(group).filter { !$0.name.isEmpty }
        let today = Day.today()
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
                        Button(role: .destructive) {
                            if let e = editing { store.delete(e) }
                            dismiss()
                        } label: {
                            Text("Delete this entry").frame(maxWidth: .infinity, minHeight: 44)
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
                if let e = editing ?? preset, e.category == newCategory {
                    settles = Day.parse(e.covers)
                    settleChosen = true
                } else {
                    settleChosen = false
                    settles = store.openDates(newCategory, near: Day.from(date), ignoring: editing).likely
                }
            }
            .onChange(of: date) { _, newDate in
                if !settleChosen { settles = store.openDates(category, near: Day.from(newDate), ignoring: editing).likely }
            }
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
                            .padding(.horizontal, 16).frame(height: 36)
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
        .frame(height: 54)
        .background(picked ? Theme.color(group).opacity(0.16) : Color.clear)
        .cardSurface(16)
        .overlay(shape.stroke(picked ? Theme.deep(group) : Color.clear, lineWidth: 2))
        .contentShape(Rectangle())
    }

    /// For a line on Setup that has dates of its own: is this entry one of those, or something extra? Without
    /// this, a line that counts itself would count the same payment a second time on its day.
    @ViewBuilder
    private var settleCard: some View {
        let dates = settleDates
        if !dates.isEmpty {
            let today = Day.today()
            Card {
                HStack {
                    Text("This is").foregroundStyle(Theme.ink)
                    Spacer()
                    Picker("This is", selection: Binding(get: { settles }, set: { settles = $0; settleChosen = true })) {
                        ForEach(dates, id: \.self) { d in
                            Text("the one for \(Fmt.when(d, today: today))").tag(Optional(d))
                        }
                        Text(group == .income ? "extra money in" : "an extra one").tag(Optional<Int>.none)
                    }
                    .labelsHidden()
                }
                Text(settleNote).font(.footnote).foregroundStyle(settles == nil && store.countsItself(category) ? Theme.accent : Theme.sub)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
    }

    private var settleDates: [Int] {
        if category.isEmpty || group == .expenses { return [] }
        var dates = store.openDates(category, near: Day.from(date), ignoring: editing).all
        if let s = settles, !dates.contains(s) { dates.append(s) }
        return dates.sorted()
    }

    private var settleNote: String {
        let itself = store.countsItself(category)
        if let s = settles {
            let when = Fmt.when(s, today: Day.today())
            return itself ? "Setup will not count \(when) by itself as well, so it is counted once, as this entry."
                : "It ticks \(when) off on the Bills list."
        }
        return itself ? "\(category) still counts itself on Setup on its own days. This is added on top."
            : "It is added on top of the planned ones."
    }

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
        account = store.config.accounts.first ?? ""
        if let e = editing ?? preset {
            amountText = String(format: "%.2f", e.amount)
            group = store.group(of: e.category) ?? .expenses
            category = e.category
            date = Day.parse(e.date).map(Day.date) ?? Date()
            if !e.account.isEmpty { account = e.account }
            note = e.note
            settles = Day.parse(e.covers)
            settleChosen = true
        }
        #if DEBUG
        // Screenshots in CI: BT_PICK names a category to open the sheet on.
        if editing == nil, preset == nil, let pick = ProcessInfo.processInfo.environment["BT_PICK"], let g = store.group(of: pick) {
            group = g
            category = pick
            amountText = "140"
            return
        }
        #endif
        if editing == nil { focus = .amount }
    }

    private func save() {
        let cleaned = amountText.replacingOccurrences(of: ",", with: "").replacingOccurrences(of: "$", with: "")
            .trimmingCharacters(in: .whitespaces)
        let covered = settleDates.isEmpty ? nil : settles
        // Zero is only an amount for one date of a line that did not happen.
        guard let raw = Double(cleaned), raw != 0 || covered != nil else { problem = "Type an amount first."; return }
        guard !category.isEmpty else { problem = "Pick a category."; return }
        var e = editing ?? Entry(date: "", category: "", amount: 0)
        e.covers = covered.map { Day.iso($0) }
        e.date = Day.iso(Day.from(date))
        e.category = category
        e.amount = (raw * 100).rounded() / 100
        e.note = String(note.trimmingCharacters(in: .whitespaces).prefix(60))
        e.account = account
        // One date of a line has one entry: this one takes the place of any other.
        if let covered { store.undoSettled(category: category, due: covered, keeping: e.id) }
        store.upsert(e)
        savedCount += 1
        dismiss()
    }
}
