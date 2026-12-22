import SwiftUI

/// The merchants the bank import files by itself, to correct or forget.
struct RulesView: View {
    @EnvironmentObject var store: Store

    var body: some View {
        let rules = store.config.rules ?? []
        List {
            Section {
                if rules.isEmpty {
                    EmptyNote(text: "Nothing yet. A merchant is remembered when you pick its category during an import.")
                }
                ForEach(rules) { rule in row(rule) }
                    .onDelete { offsets in
                        var list = rules
                        list.remove(atOffsets: offsets)
                        store.config.rules = list
                    }
            } footer: {
                Text("When a bank row contains the text on the left, it goes to that category. Swipe one away to forget it. Entries already logged do not change.")
            }
            .listRowBackground(Theme.card).listRowSeparatorTint(Theme.line)
        }
        .scrollContentBackground(.hidden)
        .contentMargins(.horizontal, Theme.margin, for: .scrollContent)
        .background(Backdrop())
        .tabBarShelf()
        .navigationTitle("Remembered merchants")
        .navigationBarTitleDisplayMode(.inline)
    }

    private func row(_ rule: ImportRule) -> some View {
        let group = store.group(of: rule.category)
        let left = rule.category == BankImport.skip
        return HStack(spacing: 12) {
            IconBadge(symbol: group.map { Icons.symbol(for: rule.category, group: $0) } ?? (left ? "minus" : "questionmark"), group: group ?? .bills)
            Text(BankImport.tidy(rule.key)).font(.body.weight(.medium)).foregroundStyle(Theme.ink).lineLimit(2)
            Spacer(minLength: 8)
            CategoryMenu(label: left ? "Left out" : (group == nil ? "Choose a category" : rule.category), needs: group == nil && !left) { picked in
                store.config.rules = (store.config.rules ?? []).map { r in
                    var r = r
                    if r.id == rule.id { r.category = picked }
                    return r
                }
            } extra: {
                Button("Always leave it out") {
                    store.config.rules = (store.config.rules ?? []).map { r in
                        var r = r
                        if r.id == rule.id { r.category = BankImport.skip }
                        return r
                    }
                }
            }
        }
        .padding(.vertical, 4)
    }
}

/// A small capsule that opens every category, by group.
struct CategoryMenu<Extra: View>: View {
    @EnvironmentObject var store: Store
    var label: String
    var needs: Bool
    var pick: (String) -> Void
    @ViewBuilder var extra: () -> Extra

    var body: some View {
        Menu {
            ForEach(MoneyGroup.allCases) { g in
                Section(g.label) {
                    ForEach(store.names(g), id: \.self) { name in Button(name) { pick(name) } }
                }
            }
            Section { extra() }
        } label: {
            HStack(spacing: 4) {
                Text(label).lineLimit(1)
                Image(systemName: "chevron.up.chevron.down").font(.caption2)
            }
            .font(.caption.weight(.semibold))
            .padding(.horizontal, 10).padding(.vertical, 6)
            .background(needs ? Theme.accent : Theme.bg)
            .foregroundStyle(needs ? Color.white : Theme.ink)
            .clipShape(Capsule())
        }
    }
}
