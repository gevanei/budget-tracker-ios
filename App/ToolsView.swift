import SwiftUI

struct ToolsView: View {
    @EnvironmentObject var store: Store
    @State private var path: [String] = []

    private struct Tool: Identifiable {
        let id: String
        let title: String
        let summary: String
        let symbol: String
        let group: MoneyGroup
    }

    var body: some View {
        NavigationStack(path: $path) {
            Screen {
                ForEach(tools()) { tool in
                    NavigationLink(value: tool.id) { toolCard(tool) }.buttonStyle(.plain)
                }
            }
            .navigationTitle("Tools")
            .navigationDestination(for: String.self) { id in destination(id) }
            #if DEBUG
            .onAppear {
                if let tool = ProcessInfo.processInfo.environment["BT_TOOL"], tool != "none", path.isEmpty { path = [tool] }
            }
            #endif
        }
    }

    @ViewBuilder
    private func destination(_ id: String) -> some View {
        switch id {
        case "bills": BillsView()
        case "subs": SubscriptionsView()
        case "payoff": PayoffView()
        case "year": YearView()
        case "import": ImportView()
        case "balance": BalanceCheckView()
        default: EmptyView()
        }
    }

    private func toolCard(_ tool: Tool) -> some View {
        HStack(spacing: 14) {
            IconBadge(symbol: tool.symbol, group: tool.group, size: 46, filled: true)
            VStack(alignment: .leading, spacing: 3) {
                Text(tool.title).font(Theme.display(19)).foregroundStyle(Theme.ink)
                Text(tool.summary).font(.footnote).foregroundStyle(Theme.sub).lineLimit(2)
            }
            Spacer(minLength: 4)
            Image(systemName: "chevron.right").font(.footnote.weight(.semibold)).foregroundStyle(Theme.sub)
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Theme.card)
        .clipShape(RoundedRectangle(cornerRadius: Theme.radius, style: .continuous))
        .contentShape(Rectangle())
    }

    private func tools() -> [Tool] {
        let s = store.snapshot
        let t = Day.ymd(s.today)

        let due = Engine.due(s.model, y: t.y, m: t.m, today: s.today, groups: [.bills, .debt])
        let unpaid = due.filter { !$0.paid }
        let unpaidTotal = unpaid.reduce(0.0) { $0 + $1.amount }
        let billsLine = due.isEmpty ? "A checklist and calendar of what is due"
            : (unpaid.isEmpty ? "Everything is paid for \(Fmt.months[t.m - 1])"
               : "\(unpaid.count) still to pay this month · \(Fmt.money(unpaidTotal))")

        let subs = store.config.repeating ?? []
        let subsMonthly = subs.reduce(0.0) { $0 + Engine.monthly($1.amount, freq: $1.freq) }
        let subsLine = subs.isEmpty ? "Track what renews and let it count itself"
            : "\(subs.count) repeating · about \(Fmt.money(subsMonthly, cents: true)) a month"

        let debts = PayoffView.debts(s)
        let plan = Payoff.simulate(debts, extra: store.config.payoffExtra ?? 0,
                                   smallestFirst: store.config.payoffSmallestFirst ?? false)
        let payoffLine: String
        if debts.isEmpty {
            payoffLine = "See when you could be debt-free"
        } else if let months = plan.monthsPlan {
            payoffLine = "Debt-free \(Fmt.monthYear(after: s.today, months: months)) with your plan"
        } else {
            payoffLine = "More than 20 years at this rate"
        }

        let balanceLine: String
        if let expected = store.bankExpected(today: s.today), let now = store.config.bankNow {
            let diff = now - expected
            balanceLine = abs(diff) < 1 ? "The app and your bank agree" : "Off by \(Fmt.money(abs(diff), cents: true))"
        } else {
            balanceLine = "Check the app against your bank balance"
        }

        return [
            Tool(id: "bills", title: "Bills", summary: billsLine, symbol: "calendar", group: .bills),
            Tool(id: "subs", title: "Subscriptions", summary: subsLine, symbol: "arrow.triangle.2.circlepath", group: .expenses),
            Tool(id: "payoff", title: "Debt payoff", summary: payoffLine, symbol: "flag.checkered", group: .debt),
            Tool(id: "year", title: "Year overview", summary: "\(String(store.year)) month by month", symbol: "chart.bar.fill", group: .income),
            Tool(id: "import", title: "Bank import", summary: "Bring in a download from your bank", symbol: "square.and.arrow.down.fill", group: .savings),
            Tool(id: "balance", title: "Balance check", summary: balanceLine, symbol: "checkmark.seal.fill", group: .income),
        ]
    }
}
