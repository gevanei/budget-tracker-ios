import SwiftUI

/// One line of the plan in the month on show: how much of it is used, what was logged to it, and what counts
/// itself. Opens from the Plan tab and from the tiles and goals on Home.
struct LineSheet: View {
    @EnvironmentObject var store: Store
    @Environment(\.dismiss) private var dismiss
    let name: String
    @State private var sheet: Kind?
    @State private var chosen: Due?

    private enum Kind: Identifiable {
        case add
        case edit(Entry)
        var id: String {
            switch self {
            case .add: return "add"
            case .edit(let e): return e.id.uuidString
            }
        }
    }

    var body: some View {
        let s = store.snapshot
        let line = s.month.lines.first { $0.name == name }
        let group = line?.group ?? .expenses
        let logged = store.entriesThisMonth().filter { $0.category == name }
        let dates = (s.model.cat(name).map { Engine.due(s.model, $0, y: store.year, m: store.month, today: s.today) } ?? [])
            .filter { $0.paidOn == nil }
        NavigationStack {
            ScrollView {
                VStack(spacing: Theme.gap) {
                    hero(line, group: group)
                    if !logged.isEmpty || dates.isEmpty {
                        Card(title: "Logged") {
                            Rows(data: logged, empty: "Nothing logged to it in \(Fmt.months[store.month - 1]).") { e in
                                Button { sheet = .edit(e) } label: { EntryRow(entry: e, snapshot: s, showsDay: true) }.buttonStyle(.plain)
                            }
                        }
                    }
                    if !dates.isEmpty {
                        Card(title: "This month's dates") {
                            Rows(data: dates, empty: "") { d in
                                Button { chosen = d } label: {
                                    IconRow(symbol: Icons.symbol(for: d.name, group: d.group), group: d.group, title: d.name,
                                            subtitle: d.words(today: s.today),
                                            subtitleColor: d.isLate(today: s.today) ? Theme.accent : Theme.sub) {
                                        RowAmount(value: d.amount, cents: d.amount != d.amount.rounded())
                                    }
                                }
                                .buttonStyle(.plain)
                            }
                        }
                    }
                    Button { sheet = .add } label: {
                        Label("Log to \(name)", systemImage: "plus").font(.headline).lineLimit(1).minimumScaleFactor(0.7)
                            .frame(maxWidth: .infinity, minHeight: 52).padding(.horizontal, 12)
                    }
                    .accentSurface()
                    .padding(.top, 4)
                }
                .padding(.horizontal, Theme.margin)
                .padding(.top, 8)
                .padding(.bottom, 32)
            }
            .background(Backdrop())
            .navigationTitle(name)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } } }
            .dueActions($chosen)
            .sheet(item: $sheet) { kind in
                switch kind {
                case .add: AddEntryView(startCategory: name)
                case .edit(let e): AddEntryView(editing: e)
                }
            }
        }
    }

    private func hero(_ line: BudgetLine?, group: MoneyGroup) -> some View {
        let actual = line?.actual ?? 0
        let plan = line?.plan ?? 0
        let over = group == .expenses && plan > 0 && actual > plan + 0.005
        return HeroCard {
            Overline(text: "\(Fmt.months[store.month - 1].uppercased()) \(String(store.year))")
            MoneyDisplay(value: actual, size: 48, color: Theme.onHero, centsColor: Theme.onHero.opacity(0.55))
            if plan > 0 {
                Meter(value: actual / plan, color: over ? Theme.heroGlow : Theme.color(group), height: 8, track: Theme.onHero.opacity(0.15))
                Text(words(actual: actual, plan: plan, group: group)).font(.subheadline).foregroundStyle(Theme.onHero.opacity(0.7))
            } else {
                Text(group == .expenses ? "No budget set for it" : "Nothing planned for it this month")
                    .font(.subheadline).foregroundStyle(Theme.onHero.opacity(0.7))
            }
        }
    }

    private func words(actual: Double, plan: Double, group: MoneyGroup) -> String {
        let rest = plan - actual
        if rest < -0.005 { return "\(Fmt.money(-rest)) over the \(Fmt.money(plan)) planned" }
        if rest <= 0.005 { return "All of the \(Fmt.money(plan)) planned" }
        return "\(Fmt.money(rest)) \(group == .income ? "still to come" : "left") of \(Fmt.money(plan)) planned"
    }
}

/// One logged entry as a row, the same on Activity and wherever else entries are listed.
struct EntryRow: View {
    @EnvironmentObject var store: Store
    let entry: Entry
    let snapshot: Snapshot
    var showsDay = false

    var body: some View {
        let known = store.group(of: entry.category)
        let group = known ?? .expenses
        let hasNote = !entry.note.isEmpty
        let back = entry.amount < 0 && group != .income   // a refund: money that came in
        let good = back || (group == .income && entry.amount > 0)
        IconRow(symbol: Icons.symbol(for: entry.category, group: group), group: group,
                title: hasNote ? BankImport.tidy(entry.note) : entry.category, subtitle: second(known: known != nil, back: back),
                subtitleColor: known == nil ? Theme.accent : Theme.sub) {
            RowAmount(value: back ? -entry.amount : entry.amount, cents: true, prefix: good ? "+" : "",
                      color: good ? Theme.deep(.income) : Theme.ink)
        }
    }

    private func second(known: Bool, back: Bool) -> String {
        if !known { return "\(entry.category) · not on Setup, so not counted" }
        var parts: [String] = []
        if showsDay, let day = Day.parse(entry.date) {
            parts.append(Fmt.dayHeader(day, today: snapshot.today))
        } else {
            let first = entry.note.isEmpty ? entry.account : entry.category
            if !first.isEmpty { parts.append(first) }
        }
        if back { parts.append("refund") }
        // An entry that is the real payment for one date says which date.
        if let due = Day.parse(entry.covers) {
            let settled = entry.sub == nil ? snapshot.model.settled(entry.category) : snapshot.model.settled(sub: entry.sub)
            if settled.contains(where: { $0.due == due }) && entry.date != entry.covers {
                parts.append("for \(Fmt.when(due, today: snapshot.today))")
            }
        }
        return parts.joined(separator: " · ")
    }
}
