import SwiftUI
import Charts

struct YearView: View {
    @EnvironmentObject var store: Store

    private struct MonthRow: Identifiable {
        let m: Int
        let income: Double
        let out: Double
        let groups: [MoneyGroup: Double]
        let future: Bool
        let early: Bool   // before counting started, with nothing in it
        var id: Int { m }
        var kept: Double { income - out }
    }

    private struct Bar: Identifiable {
        let id: String
        let month: String
        let kind: String
        let value: Double
    }

    var body: some View {
        let s = store.snapshot
        let rows = monthRows(s)
        let past = rows.filter { !$0.future }
        let shown = past.filter { !$0.early }
        let income = past.reduce(0.0) { $0 + $1.income }
        let out = past.reduce(0.0) { $0 + $1.out }
        Screen {
            Stepper2(label: String(store.year), back: { store.stepYear(-1) }, forward: { store.stepYear(1) })
            HeroCard {
                Overline(text: "KEPT IN \(String(store.year))")
                MoneyDisplay(value: income - out, size: 48, color: income - out < 0 ? Color(hex: 0xF0A79C) : Theme.onHero,
                             centsColor: Theme.onHero.opacity(0.55), showCents: false)
                Text("\(Fmt.money(income)) in · \(Fmt.money(out)) out").font(.subheadline).foregroundStyle(Theme.onHero.opacity(0.7))
            }
            if shown.isEmpty {
                Card { EmptyNote(text: "Nothing has been counted in \(String(store.year)) yet.") }
            } else {
                chartCard(shown)
                tableCard(shown, income: income, out: out)
                groupsCard(past)
            }
        }
        .navigationTitle("Year overview")
        .navigationBarTitleDisplayMode(.inline)
    }

    private func monthRows(_ s: Snapshot) -> [MonthRow] {
        let t = Day.ymd(s.today)
        var startIndex: Int? = nil
        if let startDay = Day.parse(store.config.start) {
            let st = Day.ymd(startDay)
            startIndex = st.y * 12 + st.m
        }
        var rows: [MonthRow] = []
        for m in 1...12 {
            let actual = Engine.groupActuals(s.model, y: store.year, m: m, today: s.today)
            let bills: Double = actual[.bills] ?? 0
            let spending: Double = actual[.expenses] ?? 0
            let savings: Double = actual[.savings] ?? 0
            let debt: Double = actual[.debt] ?? 0
            let income: Double = actual[.income] ?? 0
            let out: Double = bills + spending + savings + debt
            let laterYear: Bool = store.year > t.y
            let laterMonth: Bool = store.year == t.y && m > t.m
            var beforeStart = false
            if let startIndex { beforeStart = store.year * 12 + m < startIndex }
            let nothing: Bool = income == 0 && out == 0
            rows.append(MonthRow(m: m, income: income, out: out, groups: actual, future: laterYear || laterMonth,
                                 early: beforeStart && nothing))
        }
        return rows
    }

    private func chartCard(_ rows: [MonthRow]) -> some View {
        var bars: [Bar] = []
        for r in rows {
            let label = String(Fmt.months[r.m - 1].prefix(3))
            bars.append(Bar(id: "in-\(r.m)", month: label, kind: "In", value: r.income))
            bars.append(Bar(id: "out-\(r.m)", month: label, kind: "Out", value: r.out))
        }
        // With only a few months, keep each pair of bars slim instead of letting it fill the card.
        let few = rows.count <= 6
        let pair: MarkDimension = rows.count > 8 ? .automatic : .fixed(30)
        return Card(title: "In and out", trailing: span(rows)) {
            Chart(bars) { b in
                BarMark(x: .value("Month", b.month), y: .value("Amount", b.value))
                    .position(by: .value("Kind", b.kind), axis: .horizontal, span: pair)
                    .foregroundStyle(by: .value("Kind", b.kind))
                    .cornerRadius(3)
            }
            .chartForegroundStyleScale(["In": barFill(.income), "Out": barFill(.expenses)])
            .chartXAxis {
                AxisMarks { value in
                    AxisValueLabel {
                        if let label = value.as(String.self) { Text(few ? label : String(label.prefix(1))) }
                    }
                }
            }
            .chartYAxis {
                AxisMarks(position: .leading, values: .automatic(desiredCount: 4)) { value in
                    AxisGridLine().foregroundStyle(Theme.line)
                    AxisValueLabel {
                        if let v = value.as(Double.self) { Text(Fmt.short(v)) }
                    }
                }
            }
            .frame(height: 190)
            .padding(.top, 6)
        }
    }

    private func barFill(_ g: MoneyGroup) -> LinearGradient {
        LinearGradient(colors: [Theme.coinTop(g), Theme.color(g)], startPoint: .top, endPoint: .bottom)
    }

    /// "Jul to Dec" when the year is not complete.
    private func span(_ rows: [MonthRow]) -> String? {
        guard rows.count < 12, let first = rows.first, let last = rows.last else { return nil }
        let a = String(Fmt.months[first.m - 1].prefix(3))
        let b = String(Fmt.months[last.m - 1].prefix(3))
        return first.m == last.m ? a : "\(a) to \(b)"
    }

    private func keptColor(_ v: Double) -> Color {
        if v < -0.5 { return Theme.accent }
        return v > 0.5 ? Theme.deep(.income) : Theme.ink
    }

    private func cell(_ text: String, bold: Bool = false, color: Color = Theme.ink) -> some View {
        Text(text).font(.footnote.weight(bold ? .bold : .regular)).foregroundStyle(color).monospacedDigit()
            .lineLimit(1).minimumScaleFactor(0.7).frame(width: 76, alignment: .trailing)
    }

    private func tableCard(_ rows: [MonthRow], income: Double, out: Double) -> some View {
        Card(title: "Month by month") {
            HStack(spacing: 0) {
                Text("").frame(maxWidth: .infinity, alignment: .leading)
                cell("In", bold: true, color: Theme.sub)
                cell("Out", bold: true, color: Theme.sub)
                cell("Kept", bold: true, color: Theme.sub)
            }
            ForEach(rows) { r in
                Divider().overlay(Theme.line)
                HStack(spacing: 0) {
                    Text(Fmt.months[r.m - 1]).font(.footnote.weight(.medium))
                        .foregroundStyle(Theme.ink).frame(maxWidth: .infinity, alignment: .leading)
                    cell(Fmt.money(r.income))
                    cell(Fmt.money(r.out))
                    cell(Fmt.money(r.kept), bold: true, color: keptColor(r.kept))
                }
                .padding(.vertical, 1)
            }
            Divider().overlay(Theme.ink.opacity(0.4))
            HStack(spacing: 0) {
                Text("Total").font(.footnote.weight(.bold)).foregroundStyle(Theme.ink).frame(maxWidth: .infinity, alignment: .leading)
                cell(Fmt.money(income), bold: true)
                cell(Fmt.money(out), bold: true)
                cell(Fmt.money(income - out), bold: true, color: keptColor(income - out))
            }
        }
    }

    private func groupsCard(_ past: [MonthRow]) -> some View {
        Card(title: "Where it went") {
            Rows(data: MoneyGroup.allCases, empty: "") { g in
                IconRow(symbol: Icons.group(g), group: g, title: g.label) {
                    RowAmount(value: past.reduce(0.0) { $0 + ($1.groups[g] ?? 0) })
                }
            }
        }
    }
}
