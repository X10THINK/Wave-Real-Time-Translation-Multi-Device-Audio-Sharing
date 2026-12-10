# WAVE 6.3.3 Build 15 — Account & Payment UI extension

## What was added

The following new Flutter presentation screens reuse the existing WAVE `WaveBackground`,
`WavePage`, `WaveGlassCard`, `WaveCapsulePanel`, `WaveOptionTile`, `WavePrimaryButton`,
`WavePearlIcon`, aqua/pearl theme and font styles:

- My Account hub, login, registration, forgot password, email/OTP verification preview, and profile preview.
- Payments & Credits hub, prepaid vs pay-per-session selection, host/participant cost-sharing preview,
  checkout summary, payment method selection, transaction history empty state, success/failure previews.

**Navigation:** Home profile/settings icon → Settings → `My Account` or `Payments & Credits`.
The Home, Audio Share and Sessions bottom tabs have **not** been replaced.

## Deliberately UI only

- Form validation and password reveal function locally. No identity provider, token persistence,
  password recovery emails or OTP delivery/verification are implemented.
- All payments are disabled. No credit card data fields, live gateway calls, fabricated prices,
  invented balances, transaction IDs or credit grants are included.
- Success and failure screens are clearly labeled **preview** and cannot be mistaken for real receipts.
- Actual usage-minute billing, payment split settlement, payer consent and subscription access
  checks require dedicated backend work and financial decisions.
- No new Flutter package dependency was added. Existing session/media/native code was not edited.

## Files changed

- `lib/features/settings/presentation/settings_screen.dart` — two navigation entries.
- `lib/core/ui/wave_commerce_widgets.dart` — reusable WAVE commerce visual components.
- `lib/features/account/presentation/account_screens.dart` — account UI.
- `lib/features/billing/presentation/billing_screens.dart` — translation payment UI.
- `test/account_billing_ui_test.dart` — widget tests for routes, validation, unavailable checkout.

## Build 15 source lock — IMPORTANT

The uploaded source contains an explicit integrity check: `tools/verify_nonrelay_lock.py`.
It only allows Relay-related files to change. This UI extension legitimately changes one
previously protected Settings file and creates new UI files. Therefore the original
**Build 15 lock check will fail** with `CHANGED protected file` and `NEW unapproved source/build file`.

The lock checker and its baseline are intentionally **not** modified or bypassed.
The team must explicitly approve the UI-extension scope and update its release/CI
allowlist/baseline through the project's own change-control process before merging this
ZIP as an approved Build 15 source. Do not interpret a lock check failure as a Flutter
compile failure; they are separate checks.

## Checks performed

- `python3 tools/wave_6_3_3_source_audit.py`: 11/11 passed (static checks, not Android runtime).
- `python3 tools/verify_nonrelay_lock.py`: expected failure for this out-of-scope UI extension.
- Older `source_audit.py` and `v6_source_audit.py` fail the same way on the original upload,
  independent of these new screens.
- Flutter and Dart SDKs are not installed in this execution environment, so `flutter analyze`,
  `flutter test` and an APK build **could not be run**. Run these on the developer machine.

## Developer verification commands

From the `WAVE_Flutter` directory, with Flutter installed:

```sh
flutter pub get
flutter analyze lib/core/ui/wave_commerce_widgets.dart lib/features/account/presentation/account_screens.dart lib/features/billing/presentation/billing_screens.dart lib/features/settings/presentation/settings_screen.dart
flutter test test/account_billing_ui_test.dart
```

After the UI source change is approved, rebuild/test on Android before shipping.
