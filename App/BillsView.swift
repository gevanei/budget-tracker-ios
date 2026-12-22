import SwiftUI

struct BillsView: View {
    @EnvironmentObject var store: Store
    @State private var selected: Int? = nil
    @State private var chosen: Due?
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        let s = store.snapshot
        let all = Engine.due(s.model, y: store.year, m: store.month, today: s.today)
        let bills = all.filter { $0.isBill }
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
                }
                if selected != nil {
                    Button("Show the whole month") { selected = nil }
                        .font(.footnote.weight(.semibold)).foregroundStyle(Theme.accent).padding(.top, 4)
                }
            }
            Text("Anything set to count itself is ticked once its day comes. Tap its circle if you pay it early, and it is counted today instead of a second time on its day. Tap a line if the amount was different or it did not happen.")
                .font(.footnote).foregroundStyle(Theme.sub).frame(maxWidth: .infinity, alignment: .leading)
        }
        .navigationTitle("Bills")
        .navigationBarTitleDisplayMode(.inline)
        .dueActions($chosen)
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
            Flow(spacing: 14) {
                ForEach([MoneyGroup.income, .bills, .savings, .debt] + (all.contains { $0.group == .expenses } ? [.expenses] : [])) { g in
                    HStack(spacing: 5) {
                        Circle().fill(Theme.deep(g)).frame(width: 6, height: 6)
                        Text(g == .income ? "Payday" : (g == .expenses ? "Renewal" : g.label)).font(.caption2).foregroundStyle(Theme.sub)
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
        .accessibilityLabel(Fmt.monthDay(day) + (items.isEmpty ? "" : ", " + items.map { $0.name }.joined(separator: ", ")))
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }

    // MARK: Checklist

    /// The row opens the choices; the circle or button at its end marks it done in one tap.
    private func dueRow(_ d: Due, today: Int) -> some View {
        let shown: Double = d.paidAmount ?? d.amount
        // With very large text the button goes under the row, so the name keeps its width.
        let layout = typeSize.isAccessibilitySize ? AnyLayout(VStackLayout(alignment: .trailing, spacing: 0)) : AnyLayout(HStackLayout(spacing: 8))
        return layout {
            Button { chosen = d } label: {
                IconRow(symbol: Icons.symbol(for: d.name, group: d.group), group: d.group, title: d.name,
                        subtitle: d.words(today: today), subtitleColor: d.isLate(today: today) ? Theme.accent : Theme.sub) {
                    RowAmount(value: shown, cents: shown != shown.rounded())
                }
            }
            .buttonStyle(.plain)
            mark(d, today: today)
        }
    }

    @ViewBuilder
    private func mark(_ d: Due, today: Int) -> some View {
        if d.skipped {
            Image(systemName: "minus.circle").foregroundStyle(Theme.sub.opacity(0.7)).accessibilityLabel("Skipped")
        } else if d.paid {
            Image(systemName: "checkmark.circle.fill").foregroundStyle(Theme.deep(d.group)).accessibilityLabel("Done")
        } else if d.auto {
            // Not due yet and it counts itself: ticking it now logs it today in place of its day.
            Button { store.settle(d, today: today) } label: {
                Image(systemName: "circle").foregroundStyle(Theme.sub.opacity(0.6))
                    .frame(width: 32, height: 44).contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .padding(.horizontal, -6)
            .accessibilityLabel("\(d.name): \(d.doneWords(today: today))")
        } else {
            Button { store.settle(d, today: today) } label: {
                Text(d.group == .income ? "Received" : (d.group == .savings ? "Done" : "Mark paid")).font(.caption.weight(.semibold))
                    .padding(.horizontal, 10).padding(.vertical, 6)
                    .background(Theme.accent.opacity(0.15)).foregroundStyle(Theme.accent).clipShape(Capsule())
                    .frame(minHeight: 44).contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("\(d.name): \(d.doneWords(today: today))")
        }
    }
}
