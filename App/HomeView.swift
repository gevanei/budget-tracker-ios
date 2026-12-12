import SwiftUI

struct HomeView: View {
    @EnvironmentObject var store: Store

    var body: some View {
        let s = store.snapshot
        ScrollView {
            VStack(spacing: 12) {
                if !store.isSetUp {
                    Card { Text("Nothing is set up yet. Open the Setup tab, type your income and bills, and this page fills itself in.")
                        .foregroundStyle(Theme.ink) }
                }
                leftCard(s)
                Card(title: "Coming up") {
                    Rows(data: s.upcoming, empty: "No bills or debts set up yet") { u in
                        InfoRow(name: u.name, amount: Fmt.money(u.amount), right: Fmt.when(u.when, today: s.today),
                                rightStrong: u.when - s.today <= 1)
                    }
                }
                spendingCard(s)
                goalsCard(s)
            }
            .padding(.horizontal, 16)
            .padding(.bottom, 24)
        }
    }

    private struct Part: Identifiable {
        let id: String
        let label: String
        let value: Double
        let color: Color
    }

    private func parts(_ mv: MonthView) -> [Part] {
        [Part(id: "bills", label: "BILLS", value: mv.actual[.bills] ?? 0, color: Theme.color(.bills)),
         Part(id: "spend", label: "SPENDING", value: mv.actual[.expenses] ?? 0, color: Theme.color(.expenses)),
         Part(id: "saved", label: "SAVED + DEBT", value: (mv.actual[.savings] ?? 0) + (mv.actual[.debt] ?? 0), color: Theme.color(.savings)),
         Part(id: "left", label: "STILL YOURS", value: max(0, mv.left), color: Theme.left)]
    }

    private func leftCard(_ s: Snapshot) -> some View {
        let mv = s.month
        let income = mv.actual[.income] ?? 0
        let toCome = (mv.plan[.income] ?? 0) - income
        let ps = parts(mv)
        let total = ps.reduce(0) { $0 + max(0, $1.value) }
        return Card {
            Text(store.config.rollover ? "LEFT TO SPEND · ROLLOVER INCLUDED" : "LEFT TO SPEND THIS MONTH")
                .font(.caption2.weight(.bold)).kerning(0.6).foregroundStyle(Theme.sub)
            Text(Fmt.money(mv.left)).font(Theme.display(44)).foregroundStyle(mv.left < 0 ? Theme.bad : Theme.ink)
                .monospacedDigit().minimumScaleFactor(0.6).lineLimit(1)
            Text(income <= 0 ? "Nothing has come in yet this month"
                 : "of \(Fmt.money(income)) in so far" + (toCome > 0.5 ? " · \(Fmt.money(toCome)) still to come" : ""))
                .foregroundStyle(Theme.sub)
            GeometryReader { geo in
                HStack(spacing: 2) {
                    ForEach(ps.filter { $0.value > 0 }) { p in
                        Rectangle().fill(p.color).frame(width: max(0, (geo.size.width - 6) * (total > 0 ? p.value / total : 0)))
                    }
                    Spacer(minLength: 0)
                }
            }
            .frame(height: 14)
            .background(Theme.line)
            .clipShape(Capsule())
            .padding(.vertical, 4)
            .accessibilityLabel("Where this month's money has gone")
            LazyVGrid(columns: [GridItem(.flexible(), alignment: .leading), GridItem(.flexible(), alignment: .leading)], spacing: 10) {
                ForEach(ps) { p in
                    VStack(alignment: .leading, spacing: 2) {
                        HStack(spacing: 6) {
                            Circle().fill(p.color).frame(width: 8, height: 8)
                            Text(p.label).font(.caption2.weight(.bold)).kerning(0.6).foregroundStyle(Theme.sub)
                        }
                        Text(Fmt.money(p.value)).font(.headline).foregroundStyle(Theme.ink).monospacedDigit()
                    }
                }
            }
            if let safe = mv.safe, safe > 0 {
                Text("About \(Fmt.money(safe)) a day of everyday spending until the month ends.")
                    .font(.footnote).foregroundStyle(Theme.sub)
            }
        }
    }

    private func spendingCard(_ s: Snapshot) -> some View {
        let mv = s.month
        let top = Array(mv.lines.filter { $0.group == .expenses && $0.actual > 0 }.sorted { $0.actual > $1.actual }.prefix(5))
        let planned = mv.plan[.expenses] ?? 0
        let spent = mv.actual[.expenses] ?? 0
        return Card(title: "Top spending", trailing: planned > 0 ? "\(Fmt.money(spent)) of \(Fmt.money(planned))" : Fmt.money(spent)) {
            Rows(data: top, empty: "Nothing logged yet") { l in
                InfoRow(name: l.name,
                        detail: l.plan > 0 ? "\(Fmt.percent(l.actual / l.plan)) of \(Fmt.money(l.plan))" : "no budget set",
                        amount: Fmt.money(l.actual),
                        meter: MeterSpec(value: l.plan > 0 ? l.actual / l.plan : 0, color: l.plan > 0 && l.actual > l.plan ? Theme.bad : Theme.color(.expenses)))
            }
        }
    }

    private func goalsCard(_ s: Snapshot) -> some View {
        let goals = Array(s.balances.goals.prefix(3))
        return Card(title: "Goals and debt") {
            if goals.isEmpty && s.balances.debts.isEmpty {
                EmptyNote(text: "No goals or debts yet")
            } else {
                VStack(spacing: 0) {
                    ForEach(goals) { g in
                        InfoRow(name: g.name,
                                detail: g.target > 0 ? "\(Fmt.percent(g.pct ?? 0)) of \(Fmt.money(g.target))" : "no target set",
                                amount: Fmt.money(g.total),
                                meter: g.target > 0 ? MeterSpec(value: g.pct ?? 0, color: Theme.color(.savings)) : nil)
                        Divider().overlay(Theme.line)
                    }
                    if !s.balances.debts.isEmpty {
                        InfoRow(name: "Debt left to pay",
                                detail: s.balances.paidOff.map { "\(Fmt.percent($0)) paid off" },
                                amount: Fmt.money(s.balances.owed),
                                meter: MeterSpec(value: s.balances.paidOff ?? 0, color: Theme.color(.debt)))
                    }
                }
            }
        }
    }
}
