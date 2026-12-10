# WAVE Calls Aqua UI — Reference-aligned Revision (2026-12-01)

## Scope

Replaces only the prior grey WAVE Calls UI implementation, using the six
reference images in `design_references/WAVE_Calls_Aqua_2026-12-01/`.

The app's existing reusable Flutter components and assets are used:
`WaveBackground`, `WavePearlIcon`, `WaveGlassCard`, `WavePrimaryButton`,
`WaveDesign`, `WaveColors`, `wave_icon.png`, and `wave_wordmark.png`.

## Screens & mapping

- WAVE Calls tab starts on **Call History**; large pearl header, colored
  outgoing/incoming/missed indicators, real timestamps, more-menu, and floating
  dialpad/contacts actions. Only authenticated real backend records are shown.
- **Dial Pad** has centered number, 3x4 large pearl/white round keys, aqua
  background, language selector and available time badge. All validation,
  calling gateway readiness checks and billing checks remain unchanged.
- **Contacts** uses white expandable pills with real device-saved WAVE contacts;
  call, copy-to-share, info, edit and delete remain accessible.
- **Outgoing Ringing** and **Ongoing** use official WAVE Calls branding, small
  horizontal contact identification, language/time row, and three-action
  dock (Bluetooth, End Call, Speaker). Mic mute remains available on live calls.
- **Incoming** uses an elevated central avatar, call details, decorative
  aqua waveform, language selector and large accept/decline controls.

## Preserved behavior

`wave_call_api.dart`, `wave_call_media.dart`,
`wave_call_translated_media.dart`, and `wave_call_incoming_monitor.dart` are
unchanged. The Home/nav, audio player V2, theater removal and static info-card
changes from the preceding locked UI/UX ZIP are retained.

No sample call data, fake balances, fictional contact records or mock backend
are used. The user-supplied reference images are design documentation only;
Flutter UI is composed from working widgets, not from flattened screenshots.

## Validation status

- Source token/bracket consistency: checked.
- Changes limited to Calls presentation and a Calls UI widget test.
- ZIP CRC integrity: checked after packaging.
- `flutter analyze`, `flutter test`, Android APK / device testing: **NOT RUN**
  because Flutter/Dart SDK is unavailable in this authoring environment.

To validate locally:

```bash
flutter pub get
flutter analyze
flutter test test/wave_call_aqua_ui_test.dart
flutter run
```

For an actual calling session, configured Supabase and translated-call FastAPI
services and valid paid minutes remain required by the existing app logic.
