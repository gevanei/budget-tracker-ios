import SwiftUI

struct ActivityView: View {
    @EnvironmentObject var store: Store
    var onEdit: (Entry) -> Void

    var body: some View {
        let s = store.snapshot
        let logged = store.entriesThisMonth()
        ScrollView {
            VStack(spacing: 12) {
                Card(title: "Logged this month", trailing: logged.isEmpty ? nil : "\(logged.count) \(logged.count == 1 ? "entry" : "entries")") {
                    Rows(data: logged, empty: "Nothing logged for this month. Tap + to add one.") { e in
                        Button { onEdit(e) } label: {
                            InfoRow(name: e.category,
                                    detail: detail(e, today: s.today, known: s.model.cat(e.category) != nil),
                                    amount: Fmt.money(e.amount, cents: true))
                        }
                        .buttonStyle(.plain)
                    }
                }
                Card(title: "Counted automatically", trailing: "from Setup") {
                    Rows(data: s.counted, empty: "Nothing has counted itself yet this month") { o in
                        InfoRow(name: o.name, detail: Fmt.when(o.d, today: s.today), amount: Fmt.money(o.a, cents: true))
                    }
                }
            }
            .padding(.horizontal, 16)
            .padding(.bottom, 24)
        }
    }

    private func detail(_ e: Entry, today: Int, known: Bool) -> String {
        var bits: [String] = []
        if !e.note.isEmpty { bits.append(e.note) }
        if let d = Day.parse(e.date) { bits.append(Fmt.when(d, today: today)) }
        if !known { bits.append("category not on Setup, so not counted") }
        return bits.joined(separator: " · ")
    }
}

struct PlanView: View {
    @EnvironmentObject var store: Store

    var body: some View {
        let mv = store.snapshot.month
        ScrollView {
            VStack(spacing: 12) {
                ForEach(MoneyGroup.allCases) { g in
                    let lines = mv.lines.filter { $0.group == g && ($0.plan > 0 || $0.actual > 0) }
                    Card(title: g.label, trailing: "\(Fmt.money(mv.actual[g] ?? 0)) of \(Fmt.money(mv.plan[g] ?? 0))") {
                        Rows(data: lines, empty: "Nothing set up here") { l in
                            let over = g != .income && g != .savings && l.plan > 0 && l.actual > l.plan + 0.005
                            InfoRow(name: l.name,
                                    detail: l.plan > 0 ? "of \(Fmt.money(l.plan)) planned" : "not planned",
                                    amount: Fmt.money(l.actual),
                                    meter: MeterSpec(value: l.plan > 0 ? l.actual / l.plan : (l.actual > 0 ? 1 : 0), color: over ? Theme.bad : Theme.color(g)))
                        }
                    }
                }
            }
            .padding(.horizontal, 16)
            .padding(.bottom, 24)
        }
    }
}
