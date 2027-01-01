# Ledger release runbook

Status: **not released.** Unreleased `0.1.0+1`: Indian ₹ UI, workbook
model, clean Sheets creation, Excel/CSV import. Verified by
`flutter analyze` / `flutter test` / debug APK build only — no live
Sheet, phone install, or F-Droid listing yet.

Follow the shared rules in `K:\AiProject\Android\AGENTS.md` and
`K:\AiProject\Android\ANDROID-RELEASE.md`.

## Before the first release

1. Replace dummy data with real storage (encrypted local store) — design
   first; nothing financial is persisted today.
2. Create signing key `ledger-release.keystore` + password file in
   `C:\Users\arras\Android\keys`; back both up to the private
   `ArRashid/signing-keys` repo and record the certificate SHA-256 there.
3. Create GitHub repo `ArRashid/ledger`, set secrets
   `LEDGER_KEYSTORE_BASE64` / `LEDGER_KEYSTORE_PASSWORD`.
4. Add `.github/workflows/release.yml` (Flutter), fastlane metadata,
   `website/` + `website.yml`, and the F-Droid entry in `fdroid/`.
5. Raise version name and code, write `fastlane/.../changelogs/<code>.txt`.

## Every release

1. Raise version in `pubspec.yaml`; update `CHANGELOG.md`.
2. `flutter analyze`, `flutter test`, install the release APK and use
   the main feature on a phone (an emulator run is not a phone test).
3. Commit, tag `v<version>`, push.
4. Check GitHub workflow/release, then the GitLab F-Droid pipeline and
   the `arrashid.github.io/ledger/` page.
