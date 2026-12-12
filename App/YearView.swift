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
            chartCard(rows)
            tableCard(rows, income: income, out: out)
            groupsCard(past)
        }
        .navigationTitle("Year overview")
        .navigationBarTitleDisplayMode(.inline)
    }

    private func monthRows(_ s: Snapshot) -> [MonthRow] {
        let t = Day.ymd(s.today)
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
            rows.append(MonthRow(m: m, income: income, out: out, groups: actual, future: laterYear || laterMonth))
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
        return Card(title: "In and out") {
            Chart(bars) { b in
                BarMark(x: .value("Month", b.month), y: .value("Amount", b.value))
                    .position(by: .value("Kind", b.kind))
                    .foregroundStyle(by: .value("Kind", b.kind))
                    .cornerRadius(3)
            }
            .chartForegroundStyleScale(["In": Theme.color(.income), "Out": Theme.color(.expenses)])
            .chartXAxis {
                AxisMarks { value in
                    AxisValueLabel {
                        if let label = value.as(String.self) { Text(String(label.prefix(1))) }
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
                        .foregroundStyle(r.future ? Theme.sub : Theme.ink).frame(maxWidth: .infinity, alignment: .leading)
                    if r.future {
                        cell("–", color: Theme.sub)
                        cell("–", color: Theme.sub)
                        cell("–", color: Theme.sub)
                    } else {
                        cell(Fmt.money(r.income))
                        cell(Fmt.money(r.out))
                        cell(Fmt.money(r.kept), bold: true, color: r.kept < -0.5 ? Theme.accent : Theme.deep(.income))
                    }
                }
                .padding(.vertical, 1)
            }
            Divider().overlay(Theme.ink.opacity(0.4))
            HStack(spacing: 0) {
                Text("Total").font(.footnote.weight(.bold)).foregroundStyle(Theme.ink).frame(maxWidth: .infinity, alignment: .leading)
                cell(Fmt.money(income), bold: true)
                cell(Fmt.money(out), bold: true)
                cell(Fmt.money(income - out), bold: true, color: income - out < -0.5 ? Theme.accent : Theme.deep(.income))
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
