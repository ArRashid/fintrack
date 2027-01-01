# Changelog

All notable changes to FinTrack are documented here. The format is based on
Keep a Changelog.

## [0.1.2] — 2027-01-01

### Added
- Edit and delete transactions from the Transactions tab (Sheets rows
  updated in place by `_UniqueIdentifier`).
- Add and edit budgets (category dropdown + monthly ₹ limit).
- Sort transactions: newest, largest, smallest.
- Local data persists across restarts (JSON in the app's documents
  directory).

## [0.1.1] — 2027-01-01

### Added
- Export transactions as CSV or Excel (.xlsx) in the exact format the
  importer reads: the workbook's `Transactions` sheet (15 columns).
  Export from the Overview and Transactions tabs, via the share sheet.

## [0.1.0] — 2027-01-01

### Added
- App ID `io.github.arrashid.ledger`, version `0.1.0+1`.
- Indian ₹ money (Indian grouping), workbook-shaped `Transaction`
  (accounts From/To, category/sub-category, Need/Want/Obligation,
  payment modes, recurring), dropdown-driven add-transaction sheet.
- Import from Excel (.xlsx) / CSV — the workbook's `Transactions`
  sheet — plus explicit-only sample data. Sheets are created clean
  (tabs + headers only, never seeded).
- Google Sheets as the database, set up in the app: Setup tab takes a
  spreadsheet URL and a service-account JSON upload, then checks the
  sheet and creates missing tabs/headers. `GoogleSheetsRepository`
  reads both tabs on start and appends on add/import. Setup in
  `docs/google-sheet-setup.md`.
- `docs/runbook-ledger-release.md` (release steps not done yet).
