# Budget Tracker for iPhone

A small SwiftUI budgeting app. Everything is kept on the phone; nothing is sent anywhere.

- **Home**: what is left to spend this month, bills coming up, top spending, goals and debt.
- **Activity**: what you logged and what counted itself from Setup.
- **Plan**: every line, planned against actual.
- **Setup**: income, bills, spending budgets, savings goals and debts. Paychecks and bills can count
  themselves on their day (monthly, every 2 weeks, weekly, every 3 or 6 months, yearly).

## Building

There is no Xcode project in the repository. `project.yml` describes it and
[XcodeGen](https://github.com/yonaskolb/XcodeGen) generates it.

- **CI** (`.github/workflows/ci.yml`) runs on every push: it builds the app, runs the tests and takes
  screenshots in a simulator using made-up sample data.
- **TestFlight** (`.github/workflows/testflight.yml`) is started by hand from the Actions tab. It archives
  the app, signs it with Apple cloud signing and uploads the build.

### Secrets the TestFlight workflow needs

Add these under Settings → Secrets and variables → Actions:

| Secret | What it is |
| --- | --- |
| `ASC_KEY_ID` | Key ID of an App Store Connect API key (Admin role) |
| `ASC_ISSUER_ID` | Issuer ID shown above the key list |
| `ASC_KEY_P8` | The whole text of the downloaded `AuthKey_XXXX.p8` file |
| `APPLE_TEAM_ID` | The 10-character team ID from the developer account's Membership page |

The app record for bundle ID `com.gavany.budgettracker` has to exist in App Store Connect before the first upload.

## Tests

`Tests/EngineTests.swift` checks the arithmetic against totals worked out by a spreadsheet for made-up
budgets in `Tests/Fixtures`. No real financial data belongs in this repository.
