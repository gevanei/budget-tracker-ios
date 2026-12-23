# Budget Tracker for iPhone: notes for Claude Code

A SwiftUI budgeting app (iOS 17+, iPhone only, portrait). It is the phone companion to an Excel budget
tracker and uses the same arithmetic, but keeps its own data on the phone. Nothing is sent anywhere.

## The developer has no Mac
- They work on **Windows**. Nothing here can be compiled locally. GitHub Actions is the compiler.
- After every push to `main`, and by hand on any branch, `.github/workflows/ci.yml` runs three jobs:
  - `compile` (about 4 minutes): builds for a generic iPhone and force-pushes the result to the
    **`ci-errors`** branch as `errors.txt` (`git fetch origin ci-errors && git show FETCH_HEAD:errors.txt`).
  - `build-and-test` (about 20 minutes): runs the unit tests in a simulator, takes screenshots of every
    screen with made-up sample data, and force-pushes them to the **`ci-shots`** branch
    (`shots/*.png` and `test-summary.txt`). Look at the screenshots after any visual change.
  - `ui-tests`: taps through the app (`UITests/`, two halves at the same time) and force-pushes a picture of
    each dialog and sheet to the **`ci-ui`** branch (`ui/*.png` and `ui-summary-*.txt`). A failed test leaves a
    `failed-<test>.png` there, which usually says why, next to `failed-<test>.txt` (what was on the screen) and
    `ui-steps-<part>.txt` (every step with its time).
  - For a UI test that passes one time and fails the next, start the workflow with `repeat` set to it (for example
    `SetupUITests/testANewPhoneStartsAtSetup`). That runs only that test, eight times on a quiet machine and eight
    times on a busy one, with a recording of the screen. A green tick there says nothing about the rest of the app.
- Never commit an `.xcodeproj`. Project settings live in `project.yml` (XcodeGen) and `Config/App.xcconfig`.
  New Swift files under `App/`, `Tests/` or `UITests/` are picked up automatically.
- Never commit `.p12`, `.p8`, `.mobileprovision` or anything from a `signing/` folder.
- A commit message containing `[skip ci]` skips the build; use it for documentation-only commits.
- The Swift type checker times out on long arithmetic with `??` and optionals in one expression. Split
  such expressions into typed `let`s.

## TestFlight
- `.github/workflows/testflight.yml` is started by hand (Actions tab, or
  `gh workflow run testflight.yml`). It signs with the account's Apple Distribution certificate and the
  "Budget Tracker App Store" profile, then uploads. Build number is `<run number>.<attempt>`.
- Six repository secrets are already set (see README). `scripts/setup-secrets.sh` sets them again if needed.
- App record: "Budget Tracker: Left to Spend", bundle ID `com.gavany.budgettracker`, team `6U8YL8LQ8B`.
  An "Internal" TestFlight group with automatic distribution delivers every build to the owner.

## Layout (all app files are flat in `App/`)
- Pure logic, Foundation only, unit tested:
  - `Engine.swift`: day-number calendar (`Day`), repeating-line arithmetic (`prepItem`, `k`, `occ`,
    `nextDate`, `dates`), month totals (`monthView`, `groupActuals`), `due` (bills checklist), balances.
    It mirrors the spreadsheet's hidden Calc tab; the tests check it against totals the spreadsheet produced.
  - `Payoff.swift`: debt payoff simulator (same logic as the spreadsheet's).
  - `BankImport.swift`: CSV reading, column detection, description cleaning, merchant rules, and `review`,
    which decides what each bank row is (new, already logged, the payment of a bill or subscription, ...).
  - `Typed.swift`: every number typed by hand goes through `Typed.number`, which is safe for any text.
  - `SavedFile.swift`: reading and writing `budget.json`, with a copy from before the last session.
  - `Models.swift`: `Config` (the Setup), `Item`, `ExpenseCategory`, `Repeating`, `ImportRule`, `Entry`.
    Decoding is forgiving: every new field must be optional or have a default, so older saved files load.
- `Store.swift`: the one `ObservableObject`. Saves `budget.json` in Application Support on every change. A file
  that is there but cannot be opened or read is **never** treated as an empty budget and never written over.
- Screens: `HomeView`, `ActivityView`, `PlanView`, `ToolsView` (hub for `BillsView`, `SubscriptionsView`,
  `PayoffView`, `YearView`, `ImportView`, `RulesView`, `BalanceCheckView`), `SetupView`, `AddEntryView`.
  `LineSheet` (one line of the plan) and `DueButton` (a row for one date of a bill, and what can be done
  with it) are shared by several of them. Attach a `confirmationDialog` to the row or button that opens it: iOS 26
  draws an arrow to whatever it is attached to. Where there is no such button, use an `alert`.
- `Theme.swift` (palette, `Icons`, `Fmt`) and `Components.swift` (`Card`, `HeroCard`, `IconRow`, `Screen`…).

## Conventions that matter here
- **Money signs.** An `Entry` amount is positive when it is money in to an income line or money out to any
  other line. A refund is negative.
- **One date of a line, settled by an entry.** A line that "counts itself" on Setup must never count the same
  payment twice. An entry whose `covers` holds one of the line's dates is the real payment for that date
  (early, late, a different amount, or 0 for skipped): the engine leaves that date out of the automatic count
  and moves its plan to the day the entry is dated (`Engine.settled`, `BudgetModel.settled`). With `sub` it
  stands for a charge of that subscription instead. `covers == Entry.extra` means someone said it is on top.
  An entry that says nothing is on top of a line that counts itself, but for a line logged by hand it is taken
  to be that month's payment when the amount is close (`guessed`). The Bills list, Home, Activity, the bank
  import and the add sheet's "Counts as" picker all go through `Due`, `Slot` and `Store.settle/skip/undo`.
- **Subscriptions under a line** you log yourself are part of its amount, not on top (`Engine.asked`). A line
  with no amount of its own is planned at what its subscriptions come to.
- **Amounts change, lines stop.** `Item.changes` holds "from this date the amount is this" (0 = stopped), so
  earlier months keep what they had. Read an amount with `item.amount(on:)` / `Prepared.amount(on:)`, never
  `item.amount` alone, and total a line with `Engine.total`. Deleting a line or subscription rewrites the
  months it was counted in, so the screens offer stopping or cancelling first. `Repeating.changes` and
  `ExpenseCategory.changes` work the same way for prices and budgets.
- **Days move, the past stays.** `Item.was` holds the days a line used to fall on, and whether it counted itself
  then. Change days with `Store.reschedule` and "Counts itself" with `Item.counting(itself:after:)`, never by
  setting `freq`, `day`, `date` or `auto` on a line that earlier months depend on. Correcting a mistake is a
  separate choice, and then `Store.followDays` moves what was settled along with it.
- **Accounts.** `Config.accountsOffMain` are the ones the balance check leaves out (a credit card).
- Entries, subscriptions and bank rules point at a line by name; `Store.followRenames` moves them when a
  line is renamed on Setup.
- **Design.** Cream canvas, white cards, espresso ink, terracotta accent, serif for headings and big
  numbers. One dark hero block per screen holds the one big number. Keep it calm: the owner called a busier
  dashboard overwhelming. Every row starts with a round `IconBadge`. Overspend is terracotta text, not red.
- **Surfaces come from three modifiers in `Components.swift`**, so depth stays the same everywhere:
  `cardSurface()` (white, soft shadow), `heroSurface()` (espresso with a warm glow) and `accentSurface()`
  (terracotta button). Screens sit on `Backdrop()`. Do not hand-roll `background` + `clipShape` for these.
  Badges are coins: the group's gradient with a white symbol.
- The tab bar floats over the content. Every scrolling screen ends with `.tabBarShelf()` (already inside
  `Screen` and the three month tabs) so rows fade out above the bar instead of showing through it.
- One accent: terracotta for buttons and selected chips. Group colours are for badges and chart marks only.
- Only SwiftUI, Swift Charts and SF Symbols. No third-party packages, custom fonts or image assets.
- `Tests/Fixtures` holds made-up budgets only. **No real financial data belongs in this repository.**
- Debug-only launch environment used by the CI screenshots: `BT_DEMO` (sample file), `BT_TAB`,
  `BT_SHEET=add`, `BT_PICK` (a category for the add sheet), `BT_TOOL` (bills, subs, payoff, year, import,
  balance, rules), `BT_IMPORT` (a CSV path), `BT_TODAY` (pins the day; CI uses 2026-12-12). `BT_DEMO=new` is a
  phone with nothing on it.
- The pure-logic files (`Engine`, `Models`, `Payoff`, `BankImport`, `Typed`, `SavedFile`) and their tests also build with Linux
  Swift, which is a quick check before waiting on CI. Everything that imports SwiftUI needs the Mac build.
