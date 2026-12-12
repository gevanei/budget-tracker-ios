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
    @FocusState private var amountFocused: Bool

    private var names: [String] {
        if group == .expenses { return store.config.expenses.map { $0.name }.filter { !$0.isEmpty } }
        let items = store.config.items(group).filter { !$0.name.isEmpty }
        let used = items.filter { $0.amount > 0 }
        return (used + items.filter { $0.amount <= 0 }).map { $0.name }
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    HStack(alignment: .firstTextBaseline, spacing: 6) {
                        Text("$").font(Theme.display(32)).foregroundStyle(Theme.sub)
                        TextField("0.00", text: $amountText)
                            .keyboardType(.decimalPad)
                            .font(Theme.display(40))
                            .foregroundStyle(Theme.ink)
                            .focused($amountFocused)
                    }
                    Picker("Kind", selection: $group) {
                        ForEach([MoneyGroup.expenses, .bills, .income, .savings, .debt]) { g in Text(g.label).tag(g) }
                    }
                    .pickerStyle(.segmented)
                    LazyVGrid(columns: [GridItem(.adaptive(minimum: 104), spacing: 8)], alignment: .leading, spacing: 8) {
                        ForEach(names, id: \.self) { n in
                            Button { category = n } label: {
                                Text(n).font(.subheadline.weight(.semibold)).lineLimit(2).multilineTextAlignment(.center)
                                    .frame(maxWidth: .infinity, minHeight: 40).padding(.horizontal, 6)
                                    .background(category == n ? Theme.accent : Theme.bg)
                                    .foregroundStyle(category == n ? Color.white : Theme.ink)
                                    .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                            }
                            .buttonStyle(.plain)
                        }
                    }
                    if !category.isEmpty && store.countsItself(category) {
                        Text("\(category) already counts itself on Setup. Logging it here as well would count it twice.")
                            .font(.footnote.weight(.semibold)).foregroundStyle(Theme.bad)
                    }
                    DatePicker("Date", selection: $date, displayedComponents: .date)
                    Picker("Account", selection: $account) {
                        ForEach(store.config.accounts, id: \.self) { a in Text(a).tag(a) }
                    }
                    TextField("Note (optional)", text: $note).textFieldStyle(.roundedBorder)
                    if let problem { Text(problem).font(.footnote.weight(.semibold)).foregroundStyle(Theme.bad) }
                    Button(action: save) {
                        Text("Save").fontWeight(.bold).frame(maxWidth: .infinity, minHeight: 48)
                    }
                    .background(Theme.accent).foregroundStyle(.white)
                    .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                    if editing != nil {
                        Button(role: .destructive) {
                            if let e = editing { store.delete(e) }
                            dismiss()
                        } label: { Text("Delete this entry").frame(maxWidth: .infinity, minHeight: 44) }
                    }
                }
                .padding(16)
            }
            .background(Theme.card)
            .scrollDismissesKeyboard(.immediately)
            .navigationTitle(editing == nil ? "Log a transaction" : "Edit entry")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } } }
            .onChange(of: group) { _, _ in if !names.contains(category) { category = "" } }
            .onAppear(perform: load)
        }
    }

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
        dismiss()
    }
}
