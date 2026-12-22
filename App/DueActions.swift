import SwiftUI

/// What can be done with one date of a bill, a payday or a subscription. The same choices open wherever that date
/// is shown: the Bills list, Coming up on Home, and what counted itself on Activity.
private struct DueActions: ViewModifier {
    @EnvironmentObject var store: Store
    @Binding var chosen: Due?
    @State private var changing: Entry?

    func body(content: Content) -> some View {
        let today = store.snapshot.today
        content
            .confirmationDialog(chosen.map { "\($0.name), \(Fmt.when($0.day, today: today))" } ?? "",
                                isPresented: Binding(get: { chosen != nil }, set: { if !$0 { chosen = nil } }),
                                titleVisibility: .visible, presenting: chosen) { d in
                options(d, today: today)
            }
            .sheet(item: $changing) { e in
                // A date that has an entry already opens that entry; otherwise a new one, filled in.
                AddEntryView(editing: store.entries.contains(where: { $0.id == e.id }) ? e : nil, preset: e)
            }
    }

    @ViewBuilder
    private func options(_ d: Due, today: Int) -> some View {
        if d.guessed {
            // Paid by something logged without saying so: nothing to undo, only that entry to look at.
            Button("Open the entry that paid it") { changing = store.draft(for: d, today: today) }
        } else if d.skipped {
            Button("It happened after all") { changing = unskipped(d, today: today) }
            Button("Undo the skip") { store.undo(d) }
        } else if d.paidOn != nil {
            Button("Change the amount or the date") { changing = store.draft(for: d, today: today) }
            Button(d.auto ? "Undo, and let it count on its day" : "Undo, it is not done yet") { store.undo(d) }
        } else {
            if !d.paid { Button(d.doneWords(today: today)) { store.settle(d, today: today) } }
            Button("It was a different amount or day") { changing = store.draft(for: d, today: today) }
            Button(d.group == .income ? "It did not come in" : "Skip this one") { store.skip(d) }
        }
    }

    /// The skipped entry again, at the planned amount.
    private func unskipped(_ d: Due, today: Int) -> Entry {
        var e = store.draft(for: d, today: today)
        e.amount = d.amount
        e.date = Day.iso(min(d.day, today))
        if e.note.lowercased().hasSuffix("skipped") { e.note = "" }
        return e
    }
}

extension Due {
    /// The words on the button that marks it done.
    func doneWords(today: Int) -> String {
        let early = day > today
        switch group {
        case .income: return early ? "It came in early, today" : "Mark received"
        case .savings: return early ? "Moved early, today" : "Mark done"
        default: return early ? "Paid early, today" : "Mark paid"
        }
    }

    /// The quiet second line under its name.
    func words(today: Int) -> String {
        let when = Fmt.when(day, today: today)
        let verb = group == .income ? "received" : (group == .savings ? "set aside" : "paid")
        if skipped { return "skipped · was for \(when)" }
        if let on = paidOn {
            let date = "\(verb) \(Fmt.when(on, today: today))"
            return on == day ? date : "\(date) · due \(when)"
        }
        if paid { return "\(verb) \(when)" }
        return (day < today ? "was due \(when)" : "due \(when)") + (auto ? " · counts itself" : "")
    }

    func isLate(today: Int) -> Bool { !paid && day < today }
}

extension View {
    func dueActions(_ chosen: Binding<Due?>) -> some View { modifier(DueActions(chosen: chosen)) }
}
