# FinTrack

> Personal finance tracker in ₹ (Indian grouping), modelled on a
> personal-finance workbook: accounts, From/To, categories, Need/Want/
> Obligation, payment modes, recurring flags. **Database: Google Sheets**
> — set up in the app (Setup tab: spreadsheet URL + service-account JSON
> upload). Sheets are created clean (tabs + headers only). Data can also
> be imported from a `Transactions` Excel (.xlsx) or CSV file; sample
> data loads only on an explicit action.

**App ID:** `io.github.arrashid.ledger` (fixed; never changes after first release).
**Version:** `0.1.0+1` — released as `v0.1.0` on GitHub and in the
F-Droid repo (`arrashid.gitlab.io/fdroid/repo`). Web page:
`arrashid.github.io/fintrack/` (Pages enablement still needed once).

## What it shows

| Tab | UI |
|---|---|
| Overview | Balance, income/spent, spending by category, Needs/Wants/Obligations, account balances, recent |
| Transactions | Search + All/Income/Expense/Transfer chips + category dropdown |
| Budgets | Per-category limits with spent / left progress |
| Insights | Savings rate, top expense, daily average, largest expense, payment modes |
| Setup | Google Sheet config, Excel/CSV import, sample data |

## Build

```bash
cd Ledger
flutter pub get
flutter analyze
flutter test
flutter run            # device or emulator, e.g. nf36
flutter build apk --debug
```

Toolchain on this PC: Flutter 3.50.4 / Dart 3.14.4 at
`C:\Users\arras\Android\flutter\bin\flutter.bat` (the shell script in the
same folder fails on Windows with a CRLF error; use `flutter.bat`).

## Structure

```
lib/main.dart                       UI: five tabs + dropdown-driven add-transaction sheet
lib/models/transaction.dart        Workbook-shaped Transaction, ₹ formatting
lib/data/catalog.dart             Indian accounts / categories / payment modes
lib/data/importer.dart           CSV + XLSX (Transactions sheet) import
lib/data/sheet_repository.dart    Google Sheets REST / local repositories
lib/data/sheet_config.dart        Sheet URL + service-account JSON
lib/data/sheet_store.dart        Encrypted on-device config storage
lib/data/dummy_data.dart          Sample data, loaded only on explicit action
test/                            Model, Sheets and widget tests
docs/google-sheet-setup.md       One-time Sheet setup
docs/runbook-ledger-release.md   Release steps (not done yet)
```

## Database

See [docs/google-sheet-setup.md](docs/google-sheet-setup.md). The app
checks the spreadsheet and its `Transactions`/`Budgets` tabs and
creates anything missing (tabs, headers only — no seed rows), then
reads both on start and appends a row when a transaction is added or
imported.

## Release

Not done. See [docs/runbook-ledger-release.md](docs/runbook-ledger-release.md).
Signing key, GitHub repo, web page and F-Droid listing all still need
to be created before this is a public app.

## Licence

Apache-2.0 — see [LICENSE](LICENSE).
