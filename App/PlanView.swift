import SwiftUI
import Charts

/// The line a sheet is open on.
struct LineName: Identifiable { let id: String }

struct PlanView: View {
    @EnvironmentObject var store: Store
    @State private var open: LineName?

    private struct Slice: Identifiable {
        let id: String
        let label: String
        let value: Double
        let color: Color
    }

    private struct LineStatus {
        let text: String
        let color: Color
        let done: Bool
    }

    var body: some View {
        let mv = store.snapshot.month
        ScrollView {
            VStack(spacing: Theme.gap) {
                donut(mv)
                ForEach(MoneyGroup.allCases) { g in groupCard(g, mv) }
            }
            .padding(.horizontal, Theme.margin)
            .padding(.bottom, 32)
        }
        .sheet(item: $open) { LineSheet(name: $0.id) }
    }

    // MARK: Where the month's money went

    private func donut(_ mv: MonthView) -> some View {
        let slices = [
            Slice(id: "bills", label: "Bills", value: mv.actual[.bills] ?? 0, color: Theme.color(.bills)),
            Slice(id: "spend", label: "Spending", value: mv.actual[.expenses] ?? 0, color: Theme.color(.expenses)),
            Slice(id: "saved", label: "Savings", value: mv.actual[.savings] ?? 0, color: Theme.color(.savings)),
            Slice(id: "debt", label: "Debt", value: mv.actual[.debt] ?? 0, color: Theme.color(.debt)),
            Slice(id: "left", label: "Still yours", value: max(0, mv.left), color: Theme.left),
        ]
        let shown = slices.filter { $0.value > 0 }
        return Card {
            ZStack {
                Chart {
                    if shown.isEmpty {
                        SectorMark(angle: .value("Amount", 1.0), innerRadius: .ratio(0.7)).foregroundStyle(Theme.line)
                    }
                    ForEach(shown) { slice in
                        SectorMark(angle: .value("Amount", slice.value), innerRadius: .ratio(0.7), angularInset: 2)
                            .cornerRadius(5)
                            .foregroundStyle(slice.color.gradient)
                    }
                }
                .chartLegend(.hidden)
                .frame(height: 196)
                // The same figure as the Home hero, cents included, so the two tabs never seem to disagree.
                VStack(spacing: 2) {
                    MoneyDisplay(value: mv.left, size: 28, color: mv.left < 0 ? Theme.accent : Theme.ink)
                    Text("left to spend").font(.footnote).foregroundStyle(Theme.sub)
                }
                .frame(width: 126)
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, 6)
            LazyVGrid(columns: [GridItem(.flexible(), alignment: .leading), GridItem(.flexible(), alignment: .leading)], spacing: 10) {
                ForEach(slices) { slice in
                    HStack(spacing: 8) {
                        Circle().fill(slice.color).frame(width: 8, height: 8)
                        Text(slice.label).font(.footnote).foregroundStyle(Theme.sub)
                        Spacer(minLength: 4)
                        Text(Fmt.money(slice.value)).font(.footnote.weight(.semibold)).foregroundStyle(Theme.ink).monospacedDigit()
                    }
                    .padding(.trailing, 10)
                }
            }
        }
    }

    // MARK: One card per group

    private func groupCard(_ g: MoneyGroup, _ mv: MonthView) -> some View {
        let lines = mv.lines.filter { $0.group == g && ($0.plan > 0 || abs($0.actual) > 0.004) }
        let actual = mv.actual[g] ?? 0
        let plan = mv.plan[g] ?? 0
        return Card(title: g.label, trailing: "\(Fmt.money(actual)) of \(Fmt.money(plan))") {
            Meter(value: plan > 0 ? actual / plan : 0, color: Theme.color(g), height: 6)
                .padding(.bottom, 2)
            Rows(data: lines, empty: "Nothing set up here") { l in
                Button { open = LineName(id: l.name) } label: { lineRow(l) }.buttonStyle(.plain)
            }
        }
    }

    private func status(_ l: BudgetLine) -> LineStatus {
        let diff = l.plan - l.actual
        switch l.group {
        case .expenses:
            if l.plan <= 0 { return LineStatus(text: "no budget set", color: Theme.sub, done: false) }
            if diff < -0.005 { return LineStatus(text: "\(Fmt.money(-diff)) over \(Fmt.money(l.plan))", color: Theme.accent, done: false) }
            return LineStatus(text: "\(Fmt.money(diff)) left of \(Fmt.money(l.plan))", color: Theme.sub, done: false)
        case .income:
            if l.plan <= 0 { return LineStatus(text: "not planned", color: Theme.sub, done: false) }
            if diff <= 0.005 { return LineStatus(text: "received", color: Theme.sub, done: true) }
            return LineStatus(text: "\(Fmt.money(diff)) still to come", color: Theme.sub, done: false)
        default:
            if l.plan <= 0 { return LineStatus(text: "not planned", color: Theme.sub, done: false) }
            if diff <= 0.005 { return LineStatus(text: l.group == .bills ? "paid" : "done for this month", color: Theme.sub, done: true) }
            return LineStatus(text: "\(Fmt.money(diff)) to go of \(Fmt.money(l.plan))", color: Theme.sub, done: false)
        }
    }

    private func lineRow(_ l: BudgetLine) -> some View {
        let st = status(l)
        let over = l.group == .expenses && l.plan > 0 && l.actual > l.plan + 0.005
        return VStack(spacing: 4) {
            IconRow(symbol: Icons.symbol(for: l.name, group: l.group), group: l.group, title: l.name,
                    subtitle: st.text, subtitleColor: st.color) {
                HStack(spacing: 6) {
                    if st.done {
                        Image(systemName: "checkmark.circle.fill").font(.footnote).foregroundStyle(Theme.deep(l.group))
                    }
                    RowAmount(value: l.actual)
                }
            }
            if l.group == .expenses && l.plan > 0 {
                Meter(value: l.actual / l.plan, color: over ? Theme.accent : Theme.color(.expenses), height: 3)
                    .padding(.leading, 48)
                    .padding(.bottom, 8)
            }
        }
    }
}
