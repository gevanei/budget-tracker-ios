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
                OptionalAmountField(title: "On \(asofLabel)", value: $store.config.bankStart)
                Divider().overlay(Theme.line)
                OptionalAmountField(title: "Right now", value: $store.config.bankNow)
            }
            Text("Type what the account held on the balance date and what it holds now. The app adds everything in and takes off everything out since that date, then compares. Entries logged to Credit Card are left out, because they have not touched this account yet. The balance date is set on Setup, under Options.")
                .font(.footnote).foregroundStyle(Theme.sub).frame(maxWidth: .infinity, alignment: .leading)
        }
        .scrollDismissesKeyboard(.immediately)
        .navigationTitle("Balance check")
        .navigationBarTitleDisplayMode(.inline)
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
                    Text("The app expects \(Fmt.money(expected, cents: true)). Look for a missing or doubled entry since \(asofLabel).")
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
