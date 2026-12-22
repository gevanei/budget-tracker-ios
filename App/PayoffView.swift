import SwiftUI
import Charts

struct PayoffView: View {
    @EnvironmentObject var store: Store

    private struct Point: Identifiable {
        let id: String
        let month: Int
        let owed: Double
        let scenario: String
    }

    private struct Step: Identifiable {
        let id: Int
        let debt: PayoffDebt
        let cleared: Int?
    }

    /// The debts on Setup as they stand today, with payments turned into a monthly figure.
    static func debts(_ s: Snapshot) -> [PayoffDebt] {
        s.balances.debts.filter { $0.now > 0 }.map { d in
            let freq = s.model.cat(d.name)?.item?.freq ?? "Monthly"
            return PayoffDebt(name: d.name, balance: d.now, apr: d.apr, payment: Engine.monthly(d.payment, freq: freq))
        }
    }

    var body: some View {
        let s = store.snapshot
        let debts = PayoffView.debts(s)
        let extra = store.config.payoffExtra ?? 0
        let smallest = store.config.payoffSmallestFirst ?? false
        let result = Payoff.simulate(debts, extra: extra, smallestFirst: smallest)
        Screen {
            if debts.isEmpty {
                Card {
                    EmptyNote(text: "No debts with a balance yet. On Setup, open a debt and add its balance, rate and payment.")
                }
            } else {
                hero(result, today: s.today)
                controls
                chartCard(result)
                orderCard(result, debts: debts, today: s.today)
                Text("The plan adds your extra to the first debt in line and, each time one is cleared, rolls its payment onto the next. Today's pace means every debt keeps its own payment and nothing rolls over. These are estimates: they assume rates and payments stay the same and nothing new is borrowed.")
                    .font(.footnote).foregroundStyle(Theme.sub).frame(maxWidth: .infinity, alignment: .leading)
            }
        }
        .doneKey()
        .scrollDismissesKeyboard(.immediately)
        .navigationTitle("Debt payoff")
        .navigationBarTitleDisplayMode(.inline)
    }

    private func hero(_ r: PayoffResult, today: Int) -> some View {
        let headline = r.monthsPlan.map { Fmt.monthYear(after: today, months: $0) } ?? "20+ years"
        let pace = r.monthsPace.map { "At today's pace: \(Fmt.monthYear(after: today, months: $0))" }
            ?? "At today's pace it never ends: \(r.tooLow.joined(separator: ", ")) needs a bigger payment"
        return HeroCard {
            Overline(text: "DEBT-FREE WITH THIS PLAN")
            Text(headline).font(Theme.display(46)).foregroundStyle(Theme.onHero).lineLimit(1).minimumScaleFactor(0.6)
            Text(pace).font(.subheadline).foregroundStyle(Theme.onHero.opacity(0.7))
            Text("\(Fmt.money(r.owed)) owed today").font(.subheadline).foregroundStyle(Theme.onHero.opacity(0.7))
            HStack(spacing: 8) {
                if let sooner = r.monthsSooner, sooner > 0 {
                    Pill(text: "\(sooner) \(sooner == 1 ? "month" : "months") sooner", fill: Theme.left.opacity(0.25), ink: Color(hex: 0xA6E3DC))
                }
                if let saved = r.interestSaved, saved >= 1 {
                    Pill(text: "Saves \(Fmt.money(saved)) interest", fill: Theme.color(.income).opacity(0.28), ink: Color(hex: 0xA9D9BC))
                }
            }
        }
    }

    private var controls: some View {
        let extra = Binding(get: { store.config.payoffExtra ?? 0 }, set: { store.config.payoffExtra = $0 })
        let smallest = Binding(get: { store.config.payoffSmallestFirst ?? false }, set: { store.config.payoffSmallestFirst = $0 })
        return Card {
            HStack {
                Text("Extra each month").foregroundStyle(Theme.ink)
                Spacer()
                Text("$").foregroundStyle(Theme.sub)
                AmountField(value: extra).frame(width: 90)
                    .padding(.vertical, 6).padding(.horizontal, 10)
                    .background(Theme.bg).clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
            }
            HStack(spacing: 8) {
                ForEach([0.0, 50, 100, 200], id: \.self) { v in
                    Button { store.config.payoffExtra = v } label: {
                        Text(v == 0 ? "None" : "+\(Fmt.money(v))").font(.footnote.weight(.semibold))
                            .padding(.horizontal, 12).padding(.vertical, 7)
                            .background {
                                if extra.wrappedValue == v { Theme.accentGradient } else { Theme.bg }
                            }
                            .foregroundStyle(extra.wrappedValue == v ? Color.white : Theme.ink)
                            .clipShape(Capsule())
                    }
                    .buttonStyle(.plain)
                }
            }
            Divider().overlay(Theme.line)
            Text("Put it toward").font(.footnote).foregroundStyle(Theme.sub)
            Picker("Put it toward", selection: smallest) {
                Text("Highest rate first").tag(false)
                Text("Smallest balance first").tag(true)
            }
            .pickerStyle(.segmented)
        }
    }

    private func chartCard(_ r: PayoffResult) -> some View {
        var points: [Point] = []
        for (i, v) in r.planBalances.enumerated() {
            points.append(Point(id: "plan-\(i)", month: i, owed: v, scenario: "With this plan"))
        }
        for (i, v) in r.paceBalances.enumerated() {
            points.append(Point(id: "pace-\(i)", month: i, owed: v, scenario: "Today's pace"))
        }
        var wash: [Point] = []
        for (i, v) in r.planBalances.enumerated() {
            wash.append(Point(id: "wash-\(i)", month: i, owed: v, scenario: "Wash"))
        }
        let washFill = LinearGradient(colors: [Theme.accent.opacity(0.3), Theme.accent.opacity(0.02)],
                                      startPoint: .top, endPoint: .bottom)
        let last = max(r.planBalances.count, r.paceBalances.count) - 1
        let step = last <= 60 ? 12 : (last <= 120 ? 24 : 60)
        let ticks = Array(stride(from: 0, through: max(last, step), by: step))
        return Card(title: "What you owe over time") {
            Chart {
                // A soft wash under the plan line, so the faster route reads as the one that matters.
                ForEach(wash) { p in
                    AreaMark(x: .value("Month", p.month), y: .value("Owed", p.owed))
                        .foregroundStyle(washFill)
                        .interpolationMethod(.monotone)
                }
                ForEach(points) { p in
                    LineMark(x: .value("Month", p.month), y: .value("Owed", p.owed))
                        .foregroundStyle(by: .value("Scenario", p.scenario))
                        .lineStyle(StrokeStyle(lineWidth: 3, lineCap: .round))
                        .interpolationMethod(.monotone)
                }
            }
            .chartForegroundStyleScale(["With this plan": Theme.accent, "Today's pace": Theme.sub.opacity(0.7)])
            .chartXAxis {
                AxisMarks(values: ticks) { value in
                    AxisGridLine().foregroundStyle(Theme.line)
                    AxisValueLabel {
                        if let m = value.as(Int.self) { Text(m == 0 ? "now" : "\(m / 12) yr") }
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
            .frame(height: 200)
            .padding(.top, 6)
        }
    }

    private func orderCard(_ r: PayoffResult, debts: [PayoffDebt], today: Int) -> some View {
        var steps: [Step] = []
        for (i, name) in r.order.enumerated() {
            if let d = debts.first(where: { $0.name == name }) {
                steps.append(Step(id: i, debt: d, cleared: r.clearedMonth[name]))
            }
        }
        return Card(title: "The order") {
            Rows(data: steps, empty: "") { step in
                IconRow(symbol: Icons.symbol(for: step.debt.name, group: .debt), group: .debt,
                        title: "\(step.id + 1). \(step.debt.name)",
                        subtitle: "\(Fmt.money(step.debt.balance)) at \(String(format: "%.2f", step.debt.apr * 100))% · \(Fmt.money(step.debt.payment)) a month") {
                    Text(step.cleared.map { Fmt.monthYear(after: today, months: $0) } ?? "20+ yr")
                        .font(.footnote.weight(.semibold)).foregroundStyle(Theme.deep(.debt))
                }
            }
        }
    }
}
