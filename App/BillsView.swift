import SwiftUI

struct BillsView: View {
    @EnvironmentObject var store: Store
    @State private var selected: Int? = nil
    @State private var chosen: Due?
    @State private var changing: Entry?

    var body: some View {
        let s = store.snapshot
        let all = Engine.due(s.model, y: store.year, m: store.month, today: s.today, groups: [.income, .bills, .savings, .debt])
        let bills = all.filter { $0.group == .bills || $0.group == .debt }
        let shown = selected == nil ? bills : all.filter { $0.day == selected }
        let paid = bills.filter { $0.paid }.reduce(0.0) { $0 + ($1.paidAmount ?? $1.amount) }
        let unpaid = bills.filter { !$0.paid }.reduce(0.0) { $0 + $1.amount }
        Screen {
            Stepper2(label: "\(Fmt.months[store.month - 1]) \(String(store.year))",
                     back: { selected = nil; store.stepMonth(-1) }, forward: { selected = nil; store.stepMonth(1) })
            calendar(all, today: s.today)
            StatPair(left: StatCard(label: "Paid so far", value: Fmt.money(paid), symbol: "checkmark", group: .income),
                     right: StatCard(label: "Still to pay", value: Fmt.money(unpaid), symbol: "hourglass", group: .bills))
            Card(title: selected.map { Fmt.dayHeader($0, today: s.today) } ?? "Bills and debt payments") {
                Rows(data: shown, empty: selected == nil ? "No bills or debts set up yet" : "Nothing on this day") { d in
                    dueRow(d, today: s.today)
                        .contentShape(Rectangle())
                        .onTapGesture { if d.fromSetup { chosen = d } }
                }
                if selected != nil {
                    Button("Show the whole month") { selected = nil }
                        .font(.footnote.weight(.semibold)).foregroundStyle(Theme.accent).padding(.top, 4)
                }
            }
            Text("Anything set to count itself on Setup is ticked once its day comes. Tap its circle if you pay it early, and it is counted today instead of a second time on its day. Tap a line if the amount was different or it did not happen.")
                .font(.footnote).foregroundStyle(Theme.sub).frame(maxWidth: .infinity, alignment: .leading)
        }
        .navigationTitle("Bills")
        .navigationBarTitleDisplayMode(.inline)
        .confirmationDialog(chosen.map { "\($0.name), \(Fmt.when($0.day, today: s.today))" } ?? "",
                            isPresented: Binding(get: { chosen != nil }, set: { if !$0 { chosen = nil } }),
                            titleVisibility: .visible, presenting: chosen) { d in
            options(d, today: s.today)
        }
        .sheet(item: $changing) { e in
            // A date that has an entry already opens that entry; otherwise a new one, filled in.
            AddEntryView(editing: store.entries.contains(where: { $0.id == e.id }) ? e : nil, preset: e)
        }
    }

    /// What can be done with one line of the list.
    @ViewBuilder
    private func options(_ d: Due, today: Int) -> some View {
        if d.paidOn != nil {
            Button("Change the amount or the date") { changing = store.draft(for: d, today: today) }
            Button(d.auto ? "Undo, and let it count on its day" : "Undo, it is not done yet") {
                store.undoSettled(category: d.category, due: d.day)
            }
        } else {
            if !d.paid { Button(doneLabel(d, today: today)) { store.settle(d, today: today) } }
            Button("It was a different amount") { changing = store.draft(for: d, today: today) }
            Button(d.group == .income ? "It did not come in" : "Skip this one") { store.skip(d) }
        }
    }

    private func doneLabel(_ d: Due, today: Int) -> String {
        let early = d.day > today
        switch d.group {
        case .income: return early ? "It came in early, today" : "Mark received"
        case .savings: return early ? "Moved early, today" : "Mark done"
        default: return early ? "Paid early, today" : "Mark paid"
        }
    }

    // MARK: Calendar

    private func calendar(_ all: [Due], today: Int) -> some View {
        let first = Day.of(store.year, store.month, 1)
        let count = Day.eom(store.year, store.month)
        let lead = (first + 4) % 7   // 1 January 1970 was a Thursday; Sunday comes first
        var cells: [Int?] = Array(repeating: nil, count: lead)
        for i in 0..<count { cells.append(first + i) }
        let letters = ["S", "M", "T", "W", "T", "F", "S"]
        return Card {
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 0), count: 7), spacing: 4) {
                ForEach(Array(letters.enumerated()), id: \.offset) { _, letter in
                    Text(letter).font(.caption2.weight(.semibold)).foregroundStyle(Theme.sub)
                }
                ForEach(Array(cells.enumerated()), id: \.offset) { _, day in
                    if let day {
                        dayCell(day, items: all.filter { $0.day == day }, today: today)
                    } else {
                        Color.clear.frame(height: 44)
                    }
                }
            }
            HStack(spacing: 14) {
                ForEach([MoneyGroup.income, .bills, .savings, .debt]) { g in
                    HStack(spacing: 5) {
                        Circle().fill(Theme.deep(g)).frame(width: 6, height: 6)
                        Text(g == .income ? "Payday" : g.label).font(.caption2).foregroundStyle(Theme.sub)
                    }
                }
            }
            .padding(.top, 4)
        }
    }

    private func dayCell(_ day: Int, items: [Due], today: Int) -> some View {
        let isSelected = selected == day
        let isToday = day == today
        let groups = MoneyGroup.allCases.filter { g in items.contains(where: { $0.group == g }) }
        return Button {
            selected = isSelected ? nil : day
        } label: {
            VStack(spacing: 4) {
                Text("\(Day.ymd(day).d)")
                    .font(.footnote.weight(isToday ? .bold : .regular))
                    .foregroundStyle(isSelected ? Theme.onStatus : (isToday ? Theme.accent : Theme.ink))
                HStack(spacing: 2) {
                    ForEach(groups) { g in
                        Circle().fill(isSelected ? Theme.onStatus : Theme.deep(g)).frame(width: 5, height: 5)
                    }
                }
                .frame(height: 5)
            }
            .frame(maxWidth: .infinity)
            .frame(height: 44)
            .background(
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .fill(isSelected ? Theme.accent : (isToday ? Theme.accent.opacity(0.12) : Color.clear))
            )
        }
        .buttonStyle(.plain)
    }

    // MARK: Checklist

    private func dueRow(_ d: Due, today: Int) -> some View {
        let when = Fmt.when(d.day, today: today)
        let late = !d.paid && d.day < today
        let verb = d.group == .income ? "received" : (d.group == .savings ? "set aside" : "paid")
        let skipped = d.paidOn != nil && (d.paidAmount ?? 0) == 0
        var subtitle = (late ? "was due \(when)" : "due \(when)") + (d.auto ? " · counts itself" : "")
        if skipped {
            subtitle = "skipped · was for \(when)"
        } else if let on = d.paidOn {
            subtitle = "\(verb) \(Fmt.when(on, today: today))" + (on == d.day ? "" : " · due \(when)")
        } else if d.paid {
            subtitle = "\(verb) \(when)"
        }
        let shown: Double = d.paidAmount ?? d.amount
        return IconRow(symbol: Icons.symbol(for: d.name, group: d.group), group: d.group, title: d.name,
                       subtitle: subtitle, subtitleColor: late ? Theme.accent : Theme.sub) {
            HStack(spacing: 8) {
                RowAmount(value: shown, cents: shown != shown.rounded())
                if skipped {
                    Image(systemName: "minus.circle").foregroundStyle(Theme.sub.opacity(0.7))
                } else if d.paid {
                    Image(systemName: "checkmark.circle.fill").foregroundStyle(Theme.deep(d.group))
                } else if d.auto && d.fromSetup {
                    // Not due yet and it counts itself: ticking it now logs it today in place of its day.
                    Button { store.settle(d, today: today) } label: {
                        Image(systemName: "circle").foregroundStyle(Theme.sub.opacity(0.6))
                            .frame(width: 32, height: 32).contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .padding(.horizontal, -6)
                    .accessibilityLabel(doneLabel(d, today: today))
                } else if d.auto {
                    Image(systemName: "circle").foregroundStyle(Theme.sub.opacity(0.6))
                } else {
                    Button { store.settle(d, today: today) } label: {
                        Text("Mark paid").font(.caption.weight(.semibold))
                            .padding(.horizontal, 10).padding(.vertical, 6)
                            .background(Theme.accent.opacity(0.15)).foregroundStyle(Theme.accent).clipShape(Capsule())
                    }
                    .buttonStyle(.plain)
                }
            }
        }
    }
}
