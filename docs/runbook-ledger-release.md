# FinTrack release runbook

Status: **released `0.1.0` (v0.1.0)** — GitHub release holds
`Ledger-0.1.0.apk` (signed, cert SHA-256
`80a8c841858f29f4c26d1ac540c47d4e3531993ed3d9e3464c58e9155d60ec06`),
F-Droid index contains it. Verified: `flutter analyze` clean,
17 tests pass, release APK built locally and checked (apksigner +
zipalign), installed and run on the `nf36` emulator (empty state,
import actions). The web page still needs Pages enabled once in the
repo Settings (Source: GitHub Actions) — the workflow cannot create
the Pages site itself; after that, re-run the Website workflow.

Follow the shared rules in `K:\AiProject\Android\AGENTS.md` and
`K:\AiProject\Android\ANDROID-RELEASE.md`.

## Before the first release

1. Replace dummy data with real storage (encrypted local store) — design
   first; nothing financial is persisted today.
2. Create signing key `ledger-release.keystore` + password file in
   `C:\Users\arras\Android\keys`; back both up to the private
   `ArRashid/signing-keys` repo and record the certificate SHA-256 there.
3. Create GitHub repo `ArRashid/fintrack` (was `ArRashid/ledger`), set secrets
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
   the `arrashid.github.io/fintrack/` page.
