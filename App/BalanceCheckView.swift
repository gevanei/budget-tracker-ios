import SwiftUI

struct BalanceCheckView: View {
    @EnvironmentObject var store: Store

    var body: some View {
        let today = Day.today()
        let asof = Day.parse(store.config.asof)
        let asofLabel = asof.map { Fmt.shortDate($0) } ?? "the balance date"
        let expected = store.bankExpected(today: today)
        Screen {
            result(expected: expected, asofLabel: asofLabel)
            Card(title: "Your main account") {
                balanceRow("On \(asofLabel)", $store.config.bankStart)
                Divider().overlay(Theme.line)
                balanceRow("Right now", $store.config.bankNow)
            }
            Text("The app starts from the first balance, adds what came in and takes off what went out, then compares. \(leftOut)The date and the accounts are on Setup, under Options.")
                .font(.footnote).foregroundStyle(Theme.sub).frame(maxWidth: .infinity, alignment: .leading)
        }
        .doneKey()
        .scrollDismissesKeyboard(.immediately)
        .navigationTitle("Balance check")
        .navigationBarTitleDisplayMode(.inline)
    }

    private var leftOut: String {
        let off = store.config.accountsOffMain.filter { store.config.accounts.contains($0) }
        if off.isEmpty { return "" }
        return "\(off.joined(separator: ", ")) entries are left out because they never touch this account. "
    }

    private func balanceRow(_ title: String, _ value: Binding<Double?>) -> some View {
        HStack(spacing: 6) {
            Text(title).foregroundStyle(Theme.ink)
            Spacer()
            Text("$").foregroundStyle(Theme.sub)
            AmountField(value: Binding(get: { value.wrappedValue ?? 0 }, set: { value.wrappedValue = $0 }), grouped: true, signed: true)
                .font(.body.weight(.semibold)).monospacedDigit().foregroundStyle(Theme.ink)
                .frame(width: 112)
                .padding(.vertical, 6).padding(.horizontal, 10)
                .background(Theme.bg).clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
        }
    }

    private func result(expected: Double?, asofLabel: String) -> some View {
        HeroCard {
            if let expected, let now = store.config.bankNow {
                let diff = now - expected
                if abs(diff) < 1 {
                    Overline(text: "BALANCE CHECK")
                    Label("Matches", systemImage: "checkmark.seal.fill").font(Theme.display(40)).foregroundStyle(Theme.onHero)
                    Text("The app and your bank agree.").font(.subheadline).foregroundStyle(Theme.onHero.opacity(0.7))
                } else {
                    Overline(text: diff > 0 ? "YOUR BANK SHOWS MORE" : "YOUR BANK SHOWS LESS")
                    MoneyDisplay(value: abs(diff), size: 48, color: Theme.onHero, centsColor: Theme.onHero.opacity(0.55))
                    Text("The app expects \(Fmt.money(expected, cents: true)). Look for \(diff > 0 ? "money that came in, or something counted twice," : "something you paid and did not log") since \(asofLabel).")
                        .font(.subheadline).foregroundStyle(Theme.onHero.opacity(0.7))
                }
            } else {
                Overline(text: "BALANCE CHECK")
                Text("Type both balances").font(Theme.display(30)).foregroundStyle(Theme.onHero)
                Text("and the app checks itself against your bank.").font(.subheadline).foregroundStyle(Theme.onHero.opacity(0.7))
            }
        }
    }
}
