# Money Tracker

A SwiftUI app for the iPhone that tracks income and expenses in Turkish lira. It keeps a ledger of entries by
category, money lent and paid back, installments and recurring payments, and shows each month's result and the
balance over time.

There is no server and no account. Everything lives in a local SwiftData store on the phone, with JSON export and
import for backups. The interface is Turkish.

<p align="center">
  <img src="docs/screenshots/entries.png" width="250" alt="Entries of the month">
  &nbsp;
  <img src="docs/screenshots/month-table.png" width="250" alt="The month table by category">
  &nbsp;
  <img src="docs/screenshots/summary.png" width="250" alt="The summary with the balance">
</p>

## What it does

- **Entries.** Income, expense, money lent and money paid back. Amounts are whole kuruş, so sums never drift.
  Entries dated after today count as planned.
- **Quick entry.** "Yeni hareket" sits above the tab bar. Under the amount, six category chips show the kind's most
  used categories, and the description field suggests earlier descriptions.
- **Month table.** Every category group with its total for the month and a detail page per category.
- **Summary.** The balance from a starting balance and day, month results, and averages over completed months.
- **Installments and templates.** An installment purchase splits into monthly parts (the leftover kuruş on the
  first). A recurring template waits for approval on its day, once per month.
- **Receivables.** Money lent and paid back moves the balance but is neither income nor expense.
- **Widget.** "Bu ay" on the Home Screen and the Lock Screen shows the month's net, and a Control Center control
  opens the new-entry form.
- **Backup.** JSON export and import (importing the same file twice adds nothing), and CSV export. The app's
  Documents folder shows in the Files app.

## Requirements

- Xcode 27 (Swift 6). The app targets iOS 27, iPhone only.
- [XcodeGen](https://github.com/yonaskolb/XcodeGen): the `.xcodeproj` is generated from `project.yml`.
- No third-party Swift packages.

## Build and run

```sh
cp Config/Local.xcconfig.example Config/Local.xcconfig   # put your Apple team ID in it
xcodegen generate
open MoneyTracker.xcodeproj
```

Change the bundle identifier prefix in `project.yml` (`bundleIdPrefix`) and the App Group
(`group.com.alperenelbiz.moneytracker`, in `project.yml` and `AppSchema.swift`) before you sign it with your own
team.

Launch arguments: `-uiTesting` starts with an empty in-memory store, `-seedFinance` with a small made-up ledger.

## Tests

```sh
xcodebuild test -project MoneyTracker.xcodeproj -scheme MoneyTracker \
  -destination 'platform=iOS Simulator,name=iPhone 17' -derivedDataPath build
```

Unit tests use Swift Testing; UI tests use XCTest. All test data is made up.

## Keeping personal data out of git

```sh
git config core.hooksPath .githooks
```

The pre-commit hook refuses a commit that stages a store, an export (`exports/`), screenshots taken with real data
(`screenshots/`), `Config/Local.xcconfig` or `.env`, or lines holding the signing team ID or values from a local
export.

## License

MIT, see [LICENSE](LICENSE). Your ledger is your own data and is not part of this repository.
