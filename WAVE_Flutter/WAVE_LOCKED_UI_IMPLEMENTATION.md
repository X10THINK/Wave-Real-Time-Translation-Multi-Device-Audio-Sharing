# WAVE 6.3.1 — Approved UI + ORIGINAL Old Glass Nav Patch

**Source:** `WAVE_6_3_1_Old_Glass_Nav_Single_Arrow_Patch (3).zip`.

## Scope / guarantees

UI-only styling migration using the 22 approved universal component design references. Keeps original White + Turquoise theme identity and all original WAVE/ZAEROX images, and applies the explicitly approved contrast correction for white CTA text. **No engine/repository/network/session/authentication/translation logic was intentionally modified.** All original files retained.

### Old glass navigation bar — highest priority

- `WaveGlassBottomNav` class code copied byte-for-byte from the uploaded Old Glass Nav patch. Same **235×66 floating glass capsule**, blur, colors, icon sizes, 3 circle controls, animation, order **Audio Share | Home | Sessions**, and original tab callback contract. No new navigation bar design.
- The existing `WaveMainShell` keeps its original `IndexedStack` and bottom nav positioning; a tiny **UI-only tab-selection intent** is registered to make the same bar work from secondary top-level screens.
- Added bar only where useful and safe: **Settings**, **Session History**, and **Music Library when no native session is running**. These bars return to main tab without creating new routes or network sessions.
- No bar is forcibly added to wizard steps (Transfer Method, Role, Join, Create), Host/Receiver live controls, playback fullscreen, initial splash/onboarding, or dialogs: those would obstruct task-specific controls and alter existing navigation behavior.

### UI components implemented

| Original lock | Applied screen/control |
|---|---|
| 01 Turquoise + White Rounded Pill Neumorphism | `WavePrimaryButton`; retains original **single forward arrow** policy and destructive/outlined/disabled states |
| 02 Halo Card | Universal `WaveGlassCard`, Home feature cards, live Host/Receiver cards |
| 03 Pearl Raised | `WavePearlIcon`, `WaveIconTile`, top-bar and device icons |
| 04 Floating Capsule selectors | Material dropdown/input control theme |
| 05 Bottom Navigation | **SKIPPED; exact original implementation preserved and reused** |
| 06 Pearl Capsule text fields | `WaveField`, global input decoration and music search |
| 07 Pearl Halo dialogs and sheets | Global Material dialog and sheet themes (existing action handlers unchanged) |
| 08 Liquid Signal loading/status | `WaveLiquidSignal` for connection waiting, global progress indicator styling |
| 09 Floating Capsule tabs, chips, switches | Global Material chip and switch themes, Sessions filter controls |
| 10 Airy Editorial Roboto | Existing Roboto typography preserved; consistent rounded surfaces, hierarchy and spacing |
| 11 Pearl Glide | Existing implicit animations preserved; capsule selected/press ripples |
| 12 Pearl Deck audio controls | Material slider and playback control styles; original seek/pause callbacks unchanged |
| 13 Pearl Capsule Rows | `WaveOptionTile`, device and participant rows, session tiles |
| 14 Capsule Ticket | `WaveCapsuleTicket` using **real** QR payload and compact join code, original copy callbacks |
| 15 Pearl Center feedback | `WaveEmptyState` and media search empty results |
| 16 Capsule Command Bar | `WaveTopBar`, `WavePage`, music player header |
| 17 Capsule Signal notifications | `WaveStatusBadge`, `waveToast` / SnackbarTheme, existing connection alerts |
| 18 Capsule Network Hub | `LiveNetworkPanel` status panel, device rows |
| 19 Capsule Fix Flow | Setup network cards, permission prompts and existing instructions via universal palette and rows |
| 20 Pearl Search Shelf | Music Library search panel; Session Hub existing chips and rows styled; no new search logic invented |
| 21 Capsule Source Dock | Host Audio Source selection via `WaveOptionTile` |
| 22 Onboarding | **SKIPPED; original 6.3.1 onboarding screen renderers and theme preserved** |
| 23 Capsule Preference Dock | Settings grouped capsule controls, account/settings entry styles where present |
| 24 Capsule Billing Dock | Reusable capsule panel styling available; **no payment/subscription screens exist in uploaded source**; not fabricated |

**Important:** The original source does not implement production subscription purchases, credit accounting or payment provider selection. This redesign does not invent those. The Flutter project currently contains its original functional Live Translation UI and gateway integration; no changes to its operational logic or entitlement model were introduced.

## Verification and what is not yet verified

- Static audit (`UI_SOURCE_AUDIT.json`): original Glass Nav extracted class is byte-for-byte identical; protected Kotlin/Android, backend, state, repository, controllers, `flow_coordinator.dart`, pubspec and asset files were not modified; no original files removed.
- Added `test/approved_wave_ui_nav_test.dart` for Original Glass Nav, single-arrow CTA, disabled controls, selected tiles, secondary nav and original onboarding widgets. Existing tests remain.
- **Flutter/Dart SDK not installed in this execution container. `flutter analyze`, `flutter test` and `flutter build apk` could not be run. The ZIP is updated source, not a verified APK.**

On a developer PC with Flutter SDK installed:

```bash
cd WAVE_Flutter
flutter pub get
flutter analyze
flutter test
flutter build apk --debug
```

Then perform on-device Host/Receiver, Audio Share, Live Translation, media player, QR/copy, session resume, network/reconnection, background playback and screen-off regression checks, plus TalkBack, large text, touch-target and contrast review. Fix against this same source if issues are found before releasing.
