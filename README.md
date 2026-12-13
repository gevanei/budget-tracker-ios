# Budget Tracker for iPhone

A small SwiftUI budgeting app. Everything is kept on the phone; nothing is sent anywhere.

- **Home**: what is left to spend this month, bills coming up, top spending, goals and debt.
- **Activity**: what you logged and what counted itself from Setup.
- **Plan**: every line, planned against actual.
- **Setup**: income, bills, spending budgets, savings goals and debts. Paychecks and bills can count
  themselves on their day (monthly, every 2 weeks, weekly, every 3 or 6 months, yearly).

Real life is allowed for. A bill paid early, late, at a different amount or skipped is logged in place
of its day, so a line that counts itself never counts it twice. An amount can change from a date on, and
a line or subscription can stop, without rewriting earlier months. Renaming a line keeps what was logged
to it. The bank import leaves out rows you already logged by hand. A backup file holds everything.

## Building

There is no Xcode project in the repository. `project.yml` describes it and
[XcodeGen](https://github.com/yonaskolb/XcodeGen) generates it.

- **CI** (`.github/workflows/ci.yml`) runs on every push: it builds the app, runs the tests and takes
  screenshots in a simulator using made-up sample data.
- **TestFlight** (`.github/workflows/testflight.yml`) is started by hand from the Actions tab. It archives
  the app, signs it and uploads the build.

### Signing and secrets

The TestFlight workflow signs with the account's Apple Distribution certificate and an App Store
provisioning profile for `com.gavany.budgettracker`, then uploads with an App Store Connect API key.
It reads six repository secrets:

| Secret | What it is |
| --- | --- |
| `DIST_CERT_P12_BASE64` | The distribution certificate and its private key as a `.p12`, base64 |
| `DIST_CERT_P12_PASSWORD` | The password of that `.p12` |
| `PROFILE_BASE64` | The App Store provisioning profile, base64 |
| `ASC_KEY_ID` | Key ID of the App Store Connect API key |
| `ASC_ISSUER_ID` | Issuer ID shown above the key list |
| `ASC_PRIVATE_KEY` | The whole text of the `AuthKey_XXXX.p8` file |

`scripts/setup-secrets.sh` sets all six in one go from Git Bash. It asks only for the certificate
password and the Issuer ID.

## Tests

`Tests/EngineTests.swift` checks the arithmetic against totals worked out by a spreadsheet for made-up
budgets in `Tests/Fixtures`. No real financial data belongs in this repository.
