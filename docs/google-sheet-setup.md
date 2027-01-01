# Google Sheets as the database

Setup is done **in the app** (Setup tab). The spreadsheet is the
database; the app talks to the Sheets v4 REST API with a
service-account JWT. No SQL server, no Apps Script backend, no
`--dart-define`.

## One-time setup (in Google Cloud)

1. Create a service account in Google Cloud Console and download its
   JSON key. Enable the **Google Sheets API** for the project.
2. If you already have a spreadsheet, share it with the service
   account's e-mail (Editor). The app creates a new spreadsheet when
   the ID given does not exist yet.

## Setup in the app

1. Open the **Setup** tab.
2. Paste the spreadsheet URL (or ID).
3. Upload the service-account JSON.
4. Tap **Check / create sheet**. The app:
   - reads the spreadsheet (creating a new one on 404),
   - creates the `Transactions` and `Budgets` tabs when missing,
   - writes headers only — never seeded/sample rows.
5. The URL + JSON are stored encrypted on-device only.

## Schema (workbook shape)

| Tab | Columns |
|---|---|
| `Transactions` (`A:M`) | `Date`, `Amount` (always positive, rupees), `Note`, `FromAccount`, `ToAccount`, `Category`, `SubCategory`, `SpentFor`, `TransactionType`, `PaymentMode`, `NeedOrWant`, `IsRecurring`, `_UniqueIdentifier` |
| `Budgets` (`A:B`) | `category`, `limit_cents` |

Direction is From → To: expenses go to `Expense`, salary comes from
`Ginni System Limited` to HDFC. Income = `TransactionType` Income;
expense = paid to `Expense` excluding Adjustment.

## Behaviour

| Action | Sheet |
|---|---|
| App start | Stored config → check/create, then read both tabs |
| Add transaction | Append one row to `Transactions` |
| Import Excel (.xlsx) / CSV | Parse the `Transactions` sheet from the file, append the rows (bad rows skipped with warnings) |
| Load sample data | Explicit action only — appends demo rows |
| No config / Sheet error | App starts empty; error shown, nothing seeded |

## Limits

- The service-account JSON is a powerful key: keep it on-device only
  (it is stored in encrypted storage, never committed).
- Dates are read as strings (`UNFORMATTED_VALUE`); amounts are read as
  numbers. Editing cells by hand with formulas may break parsing.
