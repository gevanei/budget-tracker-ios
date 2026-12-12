import SwiftUI

struct HomeView: View {
    @EnvironmentObject var store: Store

    var body: some View {
        let s = store.snapshot
        ScrollView {
            VStack(spacing: Theme.gap) {
                if !store.isSetUp {
                    Card {
                        Text("Nothing is set up yet. Open the Setup tab, type your income and bills, and this page fills itself in.")
                            .foregroundStyle(Theme.ink)
                    }
                }
                hero(s)
                inAndOut(s)
                comingUp(s)
                topSpending(s)
                goals(s)
            }
            .padding(.horizontal, Theme.margin)
            .padding(.bottom, 32)
        }
    }

    private struct Part: Identifiable {
        let id: String
        let label: String
        let value: Double
        let color: Color
    }

    private func parts(_ mv: MonthView) -> [Part] {
        [Part(id: "bills", label: "Bills", value: mv.actual[.bills] ?? 0, color: Theme.color(.bills)),
         Part(id: "spend", label: "Spending", value: mv.actual[.expenses] ?? 0, color: Theme.color(.expenses)),
         Part(id: "saved", label: "Saved + debt", value: (mv.actual[.savings] ?? 0) + (mv.actual[.debt] ?? 0), color: Theme.color(.savings)),
         Part(id: "left", label: "Still yours", value: max(0, mv.left), color: Theme.left)]
    }

    // MARK: The one big number

    private func hero(_ s: Snapshot) -> some View {
        let mv = s.month
        let income = mv.actual[.income] ?? 0
        let toCome = (mv.plan[.income] ?? 0) - income
        let ps = parts(mv)
        let shown = ps.filter { $0.value > 0 }
        let total = shown.reduce(0) { $0 + $1.value }
        let subline = income <= 0 ? "Nothing has come in yet this month"
            : "of \(Fmt.money(income)) in" + (toCome > 0.5 ? " · \(Fmt.money(toCome)) to come" : "")
        return VStack(alignment: .leading, spacing: 12) {
            Text(store.config.rollover ? "LEFT TO SPEND · WITH ROLLOVER" : "LEFT TO SPEND")
                .font(.caption.weight(.semibold)).kerning(0.8).foregroundStyle(Theme.onHero.opacity(0.6))
            MoneyDisplay(value: mv.left, size: 56, color: mv.left < 0 ? Color(hex: 0xF0A79C) : Theme.onHero,
                         centsColor: Theme.onHero.opacity(0.55))
                .padding(.top, -6)
            Text(subline).font(.subheadline).foregroundStyle(Theme.onHero.opacity(0.7))
            GeometryReader { geo in
                HStack(spacing: 3) {
                    ForEach(shown) { p in
                        Capsule().fill(p.color)
                            .frame(width: segmentWidth(full: geo.size.width, count: shown.count, fraction: p.value / max(total, 0.01)))
                    }
                    if shown.isEmpty { Capsule().fill(Theme.onHero.opacity(0.15)) }
                }
            }
            .frame(height: 8)
            .padding(.top, 4)
            .accessibilityLabel("Where this month's money has gone")
            HStack(alignment: .top, spacing: 6) {
                ForEach(ps) { p in
                    VStack(alignment: .leading, spacing: 3) {
                        HStack(spacing: 4) {
                            Circle().fill(p.color).frame(width: 6, height: 6)
                            Text(p.label).font(.caption2).foregroundStyle(Theme.onHero.opacity(0.65))
                                .lineLimit(1).minimumScaleFactor(0.75)
                        }
                        Text(Fmt.money(p.value)).font(.footnote.weight(.semibold)).foregroundStyle(Theme.onHero).monospacedDigit()
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
            }
            HStack(spacing: 8) {
                if let safe = mv.safe, safe > 0 {
                    Pill(text: "About \(Fmt.money(safe)) a day", fill: Theme.left.opacity(0.25), ink: Color(hex: 0xA6E3DC))
                }
                if store.isSetUp {
                    Pill(text: mv.onTrack ? "On track" : "Over budget",
                         fill: (mv.onTrack ? Theme.color(.income) : Theme.color(.expenses)).opacity(0.28),
                         ink: mv.onTrack ? Color(hex: 0xA9D9BC) : Color(hex: 0xF3B8AB))
                }
            }
            .padding(.top, 2)
        }
        .padding(22)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Theme.hero)
        .clipShape(RoundedRectangle(cornerRadius: 26, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 26, style: .continuous).stroke(Theme.heroStroke, lineWidth: 1))
        .animation(.spring(duration: 0.5), value: store.month)
    }

    private func segmentWidth(full: CGFloat, count: Int, fraction: Double) -> CGFloat {
        let gaps = CGFloat(max(0, count - 1)) * 3
        let width = (full - gaps) * CGFloat(fraction)
        return max(3, width)
    }

    // MARK: In and out

    private func inAndOut(_ s: Snapshot) -> some View {
        HStack(spacing: Theme.gap) {
            flowCard(label: "In so far", value: s.month.actual[.income] ?? 0, symbol: "arrow.down.left", group: .income)
            flowCard(label: "Out so far", value: s.month.out, symbol: "arrow.up.right", group: .expenses)
        }
    }

    private func flowCard(label: String, value: Double, symbol: String, group: MoneyGroup) -> some View {
        HStack(spacing: 10) {
            IconBadge(symbol: symbol, group: group, size: 34)
            VStack(alignment: .leading, spacing: 1) {
                Text(label).font(.caption).foregroundStyle(Theme.sub)
                Text(Fmt.money(value)).font(Theme.display(20)).foregroundStyle(Theme.ink).monospacedDigit()
                    .lineLimit(1).minimumScaleFactor(0.7)
            }
            Spacer(minLength: 0)
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Theme.card)
        .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
    }

    // MARK: Coming up

    private func comingUp(_ s: Snapshot) -> some View {
        Card(title: "Coming up") {
            Rows(data: Array(s.upcoming.prefix(4)), empty: "No bills or debts set up yet") { u in
                IconRow(symbol: Icons.symbol(for: u.name, group: u.group), group: u.group, title: u.name,
                        subtitle: "due \(Fmt.when(u.when, today: s.today))",
                        subtitleColor: u.when - s.today <= 1 ? Theme.accent : Theme.sub) {
                    RowAmount(value: u.amount)
                }
            }
        }
    }

    // MARK: Top spending

    private func topSpending(_ s: Snapshot) -> some View {
        let mv = s.month
        let top = Array(mv.lines.filter { $0.group == .expenses && $0.actual > 0 }.sorted { $0.actual > $1.actual }.prefix(6))
        let planned = mv.plan[.expenses] ?? 0
        let spent = mv.actual[.expenses] ?? 0
        return VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .firstTextBaseline) {
                Text("Top spending").font(Theme.display(20)).foregroundStyle(Theme.ink)
                Spacer()
                Text(planned > 0 ? "\(Fmt.money(spent)) of \(Fmt.money(planned))" : Fmt.money(spent))
                    .font(.footnote.weight(.semibold)).foregroundStyle(Theme.sub).monospacedDigit()
            }
            .padding(.horizontal, 4)
            .padding(.top, 6)
            if top.isEmpty {
                Card { EmptyNote(text: "Nothing logged yet. Tap + to add your first one.") }
            } else {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 10) {
                        ForEach(top) { l in tile(l) }
                    }
                    .padding(.horizontal, Theme.margin)
                }
                .padding(.horizontal, -Theme.margin)
            }
        }
    }

    private func tile(_ l: BudgetLine) -> some View {
        let over = l.plan > 0 && l.actual > l.plan + 0.005
        let status = l.plan <= 0 ? "no budget" : (over ? "\(Fmt.money(l.actual - l.plan)) over" : "\(Fmt.money(l.plan - l.actual)) left")
        return VStack(alignment: .leading, spacing: 4) {
            IconBadge(symbol: Icons.symbol(for: l.name, group: .expenses), group: .expenses, size: 34)
            Spacer(minLength: 4)
            Text(l.name).font(.footnote.weight(.semibold)).foregroundStyle(Theme.sub).lineLimit(1)
            Text(Fmt.money(l.actual)).font(Theme.display(22)).foregroundStyle(Theme.ink).monospacedDigit().lineLimit(1)
            Text(status).font(.caption.weight(over ? .semibold : .regular)).foregroundStyle(over ? Theme.accent : Theme.sub).lineLimit(1)
        }
        .padding(14)
        .frame(width: 146, height: 142, alignment: .leading)
        .background(Theme.card)
        .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
    }

    // MARK: Goals and debt

    private func goals(_ s: Snapshot) -> some View {
        let goals = Array(s.balances.goals.prefix(3))
        return Card(title: "Goals and debt") {
            if goals.isEmpty && s.balances.debts.isEmpty {
                EmptyNote(text: "No goals or debts yet")
            } else {
                VStack(spacing: 4) {
                    ForEach(goals) { g in
                        VStack(spacing: 6) {
                            IconRow(symbol: Icons.symbol(for: g.name, group: .savings), group: .savings, title: g.name,
                                    subtitle: g.target > 0 ? "\(Fmt.percent(g.pct ?? 0)) of \(Fmt.money(g.target))" : "no target set") {
                                RowAmount(value: g.total)
                            }
                            if g.target > 0 { Meter(value: g.pct ?? 0, color: Theme.color(.savings), height: 4).padding(.leading, 48) }
                        }
                        .padding(.bottom, 6)
                    }
                    if !s.balances.debts.isEmpty {
                        VStack(spacing: 6) {
                            IconRow(symbol: "creditcard.fill", group: .debt, title: "Debt left to pay",
                                    subtitle: s.balances.paidOff.map { "\(Fmt.percent($0)) paid off" }) {
                                RowAmount(value: s.balances.owed)
                            }
                            Meter(value: s.balances.paidOff ?? 0, color: Theme.color(.debt), height: 4).padding(.leading, 48)
                        }
                    }
                }
            }
        }
    }
}
