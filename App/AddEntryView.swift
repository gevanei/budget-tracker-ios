import SwiftUI

struct AddEntryView: View {
    @EnvironmentObject var store: Store
    @Environment(\.dismiss) private var dismiss

    var editing: Entry?

    @State private var amountText = ""
    @State private var group: MoneyGroup = .expenses
    @State private var category = ""
    @State private var date = Date()
    @State private var account = ""
    @State private var note = ""
    @State private var problem: String?
    @State private var savedCount = 0
    @FocusState private var amountFocused: Bool

    private let groupOrder: [MoneyGroup] = [.expenses, .bills, .income, .savings, .debt]

    private var names: [String] {
        if group == .expenses { return store.config.expenses.map { $0.name }.filter { !$0.isEmpty } }
        let items = store.config.items(group).filter { !$0.name.isEmpty }
        let used = items.filter { $0.amount > 0 }
        return (used + items.filter { $0.amount <= 0 }).map { $0.name }
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 18) {
                    amountField
                    groupPills
                    categoryGrid
                    if !category.isEmpty && store.countsItself(category) {
                        Text("\(category) already counts itself on Setup. Logging it here as well would count it twice.")
                            .font(.footnote.weight(.semibold)).foregroundStyle(Theme.accent)
                            .frame(maxWidth: .infinity, alignment: .leading)
                    }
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
            .safeAreaInset(edge: .bottom) { saveBar }
            .navigationTitle(editing == nil ? "Log a transaction" : "Edit entry")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } } }
            .onChange(of: group) { _, _ in if !names.contains(category) { category = "" } }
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
                .font(Theme.display(64))
                .foregroundStyle(Theme.ink)
                .fixedSize(horizontal: true, vertical: false)
                .focused($amountFocused)
        }
        .frame(maxWidth: .infinity)
        .padding(.top, 8)
        .contentShape(Rectangle())
        .onTapGesture { amountFocused = true }
    }

    private var groupPills: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                ForEach(groupOrder) { g in
                    Button { group = g } label: {
                        Text(g.label).font(.subheadline.weight(.semibold))
                            .padding(.horizontal, 16).frame(height: 36)
                            .background(group == g ? Theme.deep(g) : Theme.card)
                            .foregroundStyle(group == g ? Theme.onStatus : Theme.ink)
                            .clipShape(Capsule())
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(.horizontal, Theme.margin)
        }
        .padding(.horizontal, -Theme.margin)
    }

    private var categoryGrid: some View {
        LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 8), count: 4), spacing: 14) {
            ForEach(names, id: \.self) { n in
                Button { category = n } label: {
                    VStack(spacing: 6) {
                        IconBadge(symbol: Icons.symbol(for: n, group: group), group: group, size: 52, filled: category == n)
                            .padding(4)
                            .overlay(Circle().stroke(category == n ? Theme.deep(group) : Color.clear, lineWidth: 2))
                        Text(n).font(.system(size: 11, weight: .medium))
                            .foregroundStyle(category == n ? Theme.ink : Theme.sub)
                            .multilineTextAlignment(.center).lineLimit(2).minimumScaleFactor(0.8)
                            .frame(height: 28, alignment: .top)
                    }
                    .frame(maxWidth: .infinity)
                }
                .buttonStyle(.plain)
            }
        }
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
        }
    }

    private var saveBar: some View {
        Button(action: save) {
            Text("Save").font(.headline).frame(maxWidth: .infinity, minHeight: 52)
        }
        .background(Theme.accent)
        .foregroundStyle(.white)
        .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
        .padding(.horizontal, Theme.margin)
        .padding(.vertical, 10)
        .background(Theme.bg)
    }

    // MARK: Loading and saving

    private func load() {
        account = store.config.accounts.first ?? ""
        if let e = editing {
            amountText = String(format: "%.2f", e.amount)
            group = store.group(of: e.category) ?? .expenses
            category = e.category
            date = Day.parse(e.date).map(Day.date) ?? Date()
            if !e.account.isEmpty { account = e.account }
            note = e.note
        } else {
            amountFocused = true
        }
    }

    private func save() {
        let cleaned = amountText.replacingOccurrences(of: ",", with: "").replacingOccurrences(of: "$", with: "")
            .trimmingCharacters(in: .whitespaces)
        guard let raw = Double(cleaned), raw != 0 else { problem = "Type an amount first."; return }
        guard !category.isEmpty else { problem = "Pick a category."; return }
        var e = editing ?? Entry(date: "", category: "", amount: 0)
        e.date = Day.iso(Day.from(date))
        e.category = category
        e.amount = (raw * 100).rounded() / 100
        e.note = String(note.trimmingCharacters(in: .whitespaces).prefix(60))
        e.account = account
        store.upsert(e)
        savedCount += 1
        dismiss()
    }
}
