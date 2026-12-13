import SwiftUI
import Charts

struct ActivityView: View {
    @EnvironmentObject var store: Store
    var onEdit: (Entry) -> Void

    private struct DayGroup: Identifiable {
        let day: Int
        let entries: [Entry]
        var id: Int { day }
    }

    private struct TrendPoint: Identifiable {
        let label: String
        let spent: Double
        let current: Bool
        var id: String { label }
    }

    var body: some View {
        let s = store.snapshot
        let groups = dayGroups()
        let points = trend(s)
        let monthsWithSpending = points.filter { $0.spent > 0 }.count
        ScrollView {
            VStack(spacing: Theme.gap) {
                if monthsWithSpending >= 2 {
                    trendCard(points, plan: (s.month.plan[.bills] ?? 0) + (s.month.plan[.expenses] ?? 0))
                }
                if groups.isEmpty {
                    Card(title: "Logged this month") {
                        EmptyNote(text: "Nothing logged for this month. Tap + to add one.")
                    }
                }
                ForEach(groups) { g in dayCard(g, s) }
                Card(title: "Counted automatically", trailing: "from Setup") {
                    Rows(data: s.counted, empty: "Nothing has counted itself yet this month") { o in
                        countedRow(o, s)
                    }
                }
            }
            .padding(.horizontal, Theme.margin)
            .padding(.bottom, 32)
        }
    }

    // MARK: Six months at a glance

    private func trend(_ s: Snapshot) -> [TrendPoint] {
        var points: [TrendPoint] = []
        var y = store.year
        var m = store.month
        for i in 0..<6 {
            let actual = Engine.groupActuals(s.model, y: y, m: m, today: s.today)
            let spent = (actual[.bills] ?? 0) + (actual[.expenses] ?? 0)
            points.append(TrendPoint(label: String(Fmt.months[m - 1].prefix(3)), spent: spent, current: i == 0))
            m -= 1
            if m < 1 {
                m = 12
                y -= 1
            }
        }
        return points.reversed()
    }

    private func trendCard(_ points: [TrendPoint], plan: Double) -> some View {
        Card(title: "Bills and spending", trailing: "6 months") {
            Chart {
                ForEach(points) { p in
                    BarMark(x: .value("Month", p.label), y: .value("Spent", p.spent), width: .ratio(0.62))
                        .cornerRadius(6)
                        .foregroundStyle(barFill(current: p.current))
                        .annotation(position: .top, spacing: 4) {
                            if p.current {
                                Text(Fmt.money(p.spent)).font(.caption.weight(.semibold)).foregroundStyle(Theme.ink)
                            }
                        }
                }
                if plan > 0 {
                    RuleMark(y: .value("Plan", plan))
                        .lineStyle(StrokeStyle(lineWidth: 1, dash: [4, 4]))
                        .foregroundStyle(Theme.sub.opacity(0.7))
                }
            }
            .chartYAxis(.hidden)
            .chartXAxis {
                AxisMarks { _ in
                    AxisValueLabel().foregroundStyle(Theme.sub)
                }
            }
            .frame(height: 132)
            .padding(.top, 6)
            if plan > 0 {
                Text("The dashed line is this month's plan of \(Fmt.money(plan)).").font(.caption).foregroundStyle(Theme.sub)
            }
        }
    }

    private func barFill(current: Bool) -> LinearGradient {
        let top: Color = current ? Theme.accentTop : Theme.color(.expenses).opacity(0.55)
        let bottom: Color = current ? Theme.accentBottom : Theme.color(.expenses).opacity(0.25)
        return LinearGradient(colors: [top, bottom], startPoint: .top, endPoint: .bottom)
    }

    // MARK: What was logged, by day

    private func dayGroups() -> [DayGroup] {
        var byDay: [Int: [Entry]] = [:]
        for e in store.entriesThisMonth() {
            guard let d = Day.parse(e.date) else { continue }
            byDay[d, default: []].append(e)
        }
        return byDay.keys.sorted(by: >).map { DayGroup(day: $0, entries: byDay[$0] ?? []) }
    }

    private func dayCard(_ g: DayGroup, _ s: Snapshot) -> some View {
        let out = g.entries.reduce(0.0) { $0 + (store.group(of: $1.category) == .income ? 0 : $1.amount) }
        return VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text(Fmt.dayHeader(g.day, today: s.today)).font(.footnote.weight(.semibold)).foregroundStyle(Theme.sub)
                Spacer()
                if out > 0 {
                    Text(Fmt.money(out, cents: true)).font(.footnote.weight(.semibold)).foregroundStyle(Theme.sub).monospacedDigit()
                }
            }
            .padding(.horizontal, 4)
            .padding(.top, 4)
            Card {
                Rows(data: g.entries, empty: "") { e in
                    Button { onEdit(e) } label: { entryRow(e, s) }.buttonStyle(.plain)
                }
            }
        }
    }

    private func entryRow(_ e: Entry, _ s: Snapshot) -> some View {
        let known = store.group(of: e.category)
        let group = known ?? .expenses
        let hasNote = !e.note.isEmpty
        var second = known == nil ? "\(e.category) · not on Setup, so not counted" : (hasNote ? e.category : e.account)
        // An entry that is the real payment for one date of a line says which date.
        if known != nil, let due = Day.parse(e.covers), s.model.settled(e.category).contains(where: { $0.due == due }) {
            let which = "for \(Fmt.when(due, today: s.today))"
            second = second.isEmpty ? which : "\(second) · \(which)"
        }
        return IconRow(symbol: Icons.symbol(for: e.category, group: group), group: group,
                       title: hasNote ? BankImport.tidy(e.note) : e.category, subtitle: second,
                       subtitleColor: known == nil ? Theme.accent : Theme.sub) {
            RowAmount(value: e.amount, cents: true, prefix: group == .income ? "+" : "",
                      color: group == .income ? Theme.deep(.income) : Theme.ink)
        }
    }

    private func countedRow(_ o: Occurrence, _ s: Snapshot) -> some View {
        let group = s.model.cat(o.name)?.group ?? .bills
        return IconRow(symbol: Icons.symbol(for: o.name, group: group), group: group, title: o.name,
                       subtitle: Fmt.when(o.d, today: s.today)) {
            RowAmount(value: o.a, cents: true, prefix: group == .income ? "+" : "",
                      color: group == .income ? Theme.deep(.income) : Theme.ink)
        }
    }
}
