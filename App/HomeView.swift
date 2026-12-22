import SwiftUI

struct HomeView: View {
    @EnvironmentObject var store: Store
    var onSetup: () -> Void = {}
    var onTool: (String) -> Void = { _ in }
    @State private var chosen: Due?
    @State private var open: LineName?
    @ScaledMetric(relativeTo: .footnote) private var tileWidth = 146.0

    var body: some View {
        let s = store.snapshot
        ScrollView {
            VStack(spacing: Theme.gap) {
                if !store.isSetUp && store.entries.isEmpty {
                    welcome
                } else {
                    hero(s)
                    inAndOut(s)
                    comingUp(s)
                    topSpending(s)
                    goals(s)
                }
            }
            .padding(.horizontal, Theme.margin)
            .padding(.bottom, 32)
        }
        .dueActions($chosen)
        .sheet(item: $open) { LineSheet(name: $0.id) }
    }

    // MARK: A new phone

    private var welcome: some View {
        VStack(spacing: Theme.gap) {
            HeroCard {
                Overline(text: "WELCOME")
                Text("See what is left to spend").font(Theme.display(34)).foregroundStyle(Theme.onHero)
                    .fixedSize(horizontal: false, vertical: true)
                Text("Type in what comes in and what goes out once. After that the app counts it for you.")
                    .font(.subheadline).foregroundStyle(Theme.onHero.opacity(0.7))
            }
            Card(title: "Three things to start") {
                VStack(spacing: 0) {
                    IconRow(symbol: Icons.group(.income), group: .income, title: "Your income", subtitle: "how much, and on which day") { EmptyView() }
                    Divider().overlay(Theme.line).padding(.leading, 48)
                    IconRow(symbol: Icons.group(.bills), group: .bills, title: "Your bills", subtitle: "they count themselves on their day") { EmptyView() }
                    Divider().overlay(Theme.line).padding(.leading, 48)
                    IconRow(symbol: Icons.group(.expenses), group: .expenses, title: "A budget for spending", subtitle: "groceries, gas, eating out") { EmptyView() }
                }
            }
            Button(action: onSetup) { Text("Open Setup").font(.headline).frame(maxWidth: .infinity, minHeight: 52) }
                .accentSurface()
                .padding(.top, 4)
            Text("Everything stays on this iPhone. Coming from another phone? Load its backup file at the bottom of Setup.")
                .font(.footnote).foregroundStyle(Theme.sub).frame(maxWidth: .infinity, alignment: .leading)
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
            MoneyDisplay(value: mv.left, size: 60, color: mv.left < 0 ? Color(hex: 0xF0A79C) : Theme.onHero,
                         centsColor: Theme.onHero.opacity(0.55))
                .padding(.top, -6)
            Text(subline).font(.subheadline).foregroundStyle(Theme.onHero.opacity(0.7))
            GeometryReader { geo in
                HStack(spacing: 3) {
                    ForEach(shown) { p in
                        Capsule().fill(p.color.gradient)
                            .frame(width: segmentWidth(full: geo.size.width, count: shown.count, fraction: p.value / max(total, 0.01)))
                    }
                    if shown.isEmpty { Capsule().fill(Theme.onHero.opacity(0.15)) }
                }
            }
            .frame(height: 10)
            .padding(.top, 4)
            .accessibilityLabel("Where this month's money has gone")
            // Only a key for the bar. The figures themselves are on the Plan tab.
            Flow(spacing: 12) {
                ForEach(ps) { p in
                    HStack(spacing: 4) {
                        Circle().fill(p.color).frame(width: 6, height: 6)
                        Text(p.label).font(.caption2).foregroundStyle(Theme.onHero.opacity(0.65)).lineLimit(1)
                    }
                }
            }
            Flow {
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
        .heroSurface()
        .animation(.spring(duration: 0.5), value: store.month)
    }

    private func segmentWidth(full: CGFloat, count: Int, fraction: Double) -> CGFloat {
        let gaps = CGFloat(max(0, count - 1)) * 3
        let width = (full - gaps) * CGFloat(fraction)
        return max(3, width)
    }

    // MARK: In and out

    private func inAndOut(_ s: Snapshot) -> some View {
        let income: Double = s.month.actual[.income] ?? 0
        return StatPair(left: StatCard(label: "In so far", value: Fmt.money(income), symbol: "arrow.down.left", group: .income),
                        right: StatCard(label: "Out so far", value: Fmt.money(s.month.out), symbol: "arrow.up.right", group: .expenses))
    }

    // MARK: Coming up

    private func comingUp(_ s: Snapshot) -> some View {
        Card(title: "Coming up", trailing: s.upcoming.isEmpty ? nil : "All bills", action: { onTool("bills") }) {
            Rows(data: Array(s.upcoming.prefix(4)), empty: "Nothing to pay is set up yet") { d in
                Button { chosen = d } label: {
                    IconRow(symbol: Icons.symbol(for: d.name, group: d.group), group: d.group, title: d.name,
                            subtitle: (d.isLate(today: s.today) ? "was due " : "due ") + Fmt.when(d.day, today: s.today),
                            subtitleColor: d.day - s.today <= 1 ? Theme.accent : Theme.sub) {
                        RowAmount(value: d.amount, cents: d.amount != d.amount.rounded())
                    }
                }
                .buttonStyle(.plain)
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
            SectionTitle(title: "Top spending",
                         trailing: planned > 0 ? "\(Fmt.money(spent)) of \(Fmt.money(planned))" : Fmt.money(spent))
            if top.isEmpty {
                Card { EmptyNote(text: "Nothing logged yet. Tap + to add your first one.") }
            } else {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 10) {
                        ForEach(top) { l in
                            Button { open = LineName(id: l.name) } label: { tile(l) }.buttonStyle(.plain)
                        }
                    }
                    .padding(.horizontal, Theme.margin)
                }
                .scrollClipDisabled()
                .padding(.horizontal, -Theme.margin)
            }
        }
    }

    private func tile(_ l: BudgetLine) -> some View {
        let over = l.plan > 0 && l.actual > l.plan + 0.005
        let status = l.plan <= 0 ? "no budget" : (over ? "\(Fmt.money(l.actual - l.plan)) over" : "\(Fmt.money(l.plan - l.actual)) left")
        let used: Double = l.plan > 0 ? min(1, l.actual / l.plan) : 0
        return VStack(alignment: .leading, spacing: 4) {
            // The ring around the badge fills as the budget is used.
            ZStack {
                Circle().stroke(Theme.line, lineWidth: 3)
                Circle().trim(from: 0, to: CGFloat(used))
                    .stroke(over ? Theme.accent : Theme.color(.expenses), style: StrokeStyle(lineWidth: 3, lineCap: .round))
                    .rotationEffect(.degrees(-90))
                IconBadge(symbol: Icons.symbol(for: l.name, group: .expenses), group: .expenses, size: 30)
            }
            .frame(width: 44, height: 44)
            Spacer(minLength: 4)
            Text(l.name).font(.footnote.weight(.semibold)).foregroundStyle(Theme.sub).lineLimit(1)
            Text(Fmt.money(l.actual)).font(Theme.display(22)).foregroundStyle(Theme.ink).monospacedDigit().lineLimit(1)
            Text(status).font(.caption.weight(over ? .semibold : .regular)).foregroundStyle(over ? Theme.accent : Theme.sub).lineLimit(1)
        }
        .padding(14)
        .frame(width: min(tileWidth, 260), alignment: .leading)
        .frame(minHeight: 150)
        .cardSurface(18)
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
                        Button { open = LineName(id: g.name) } label: { VStack(spacing: 6) {
                            IconRow(symbol: Icons.symbol(for: g.name, group: .savings), group: .savings, title: g.name,
                                    subtitle: g.target > 0 ? "\(Fmt.percent(g.pct ?? 0)) of \(Fmt.money(g.target))" : "no target set") {
                                RowAmount(value: g.total)
                            }
                            if g.target > 0 { Meter(value: g.pct ?? 0, color: Theme.color(.savings), height: 4).padding(.leading, 48) }
                        } }
                        .buttonStyle(.plain)
                        .padding(.bottom, 6)
                    }
                    if !s.balances.debts.isEmpty {
                        Button { onTool("payoff") } label: { VStack(spacing: 6) {
                            IconRow(symbol: "creditcard.fill", group: .debt, title: "Debt left to pay",
                                    subtitle: s.balances.paidOff.map { "\(Fmt.percent($0)) paid off" }) {
                                RowAmount(value: s.balances.owed)
                            }
                            Meter(value: s.balances.paidOff ?? 0, color: Theme.color(.debt), height: 4).padding(.leading, 48)
                        } }
                        .buttonStyle(.plain)
                    }
                }
            }
        }
    }
}
