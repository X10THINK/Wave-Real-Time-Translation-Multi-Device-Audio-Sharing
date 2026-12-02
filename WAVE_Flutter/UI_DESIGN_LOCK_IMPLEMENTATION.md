# WAVE 6.3.1 — Final Locked UI Skin Integration

**Source baseline:** user-supplied `WAVE_6_3_1_BugsTxt_Source_Patch(1).zip` (`WAVE_Flutter`, version `6.3.1+12`).

**Scope: Flutter UI only.** Preserves existing functional source. The design-system review was finalized with 22 locked component categories and two skipped (05 Bottom Navigation; 22 Onboarding). The approved global identity is White + Turquoise, Pearl Raised icons, Capsule UI and accessible contrast treatment.

## Applied to current source

- Centralized palette, typography and Material styles (rounded fields/dropdowns, pills, chips, switches, sliders, dialogs, bottom sheets, snackbars and progress) in `lib/core/theme/wave_theme.dart` and new `wave_design_tokens.dart`.
- Shared UI surfaces upgraded in `lib/core/ui/wave_widgets.dart`: **Halo Card**, **Neumorphic Pill CTA**, **Pearl Raised Icons**, **Capsule Command Bar**, **Capsule Rows**, **Status Capsule**, **Pearl Note**, **Pearl Center Empty State**, **Pearl Capsule Input**, and reusable **Liquid Signal / Capsule Panel**.
- Existing navigation/callbacks from 30+ existing page/screen routes remain connected to the same `WavePage`, `WavePrimaryButton`, `WaveOptionTile`, `WaveGlassCard` public APIs; no route handlers changed.
- Audio Share Home hero/mini cards and active room cards now use White/Icy Teal Halo surfaces and Pearl arrow artwork instead of the unrelated purple/bright-blue blends.
- Audio dashboard and live Host/Receiver hero cards use matching Halo surface treatment. Decorative waveform contrast adjusted.
- Existing Settings cards now use the **Capsule Preference** surface, while all actual display-name, volume, language and Android permission callbacks remain intact.
- Existing Host Invite QR uses rounded **Capsule Ticket** panel with a white QR area. Native invitation/QR generator and copy actions remain unchanged.
- The network panel uses **Capsule Network Hub** surface, and the actual connecting state uses **Liquid Signal** presentation.
- Live Translation Host heading card adopts White/Icy Teal while existing gateway, consent, source/target language and caption logic remains untouched.
- In `test/wave_ui_skin_test.dart`, regression tests are provided for callbacks, capsule selection, disabled CTA, and bottom navigation. Existing tests are preserved.

## Excluded, preserved or not implemented

- **Component 05** (`WaveGlassBottomNav` implementation and `main_shell.dart`) is byte-for-byte preserved from the uploaded source. The core original `NavigationBar` route and order remain unchanged.
- **Component 22** Onboarding source content, callbacks, images and layout are preserved; the two shared widgets it references were intentionally replaced with copies of their **original V6.3.1 implementations**, inside a legacy-only theme so the newly styled shared widgets do not alter the skipped onboarding visuals.
- No new authentication, payment, subscription purchase, credit-balance, backend or entitlement screens invented: these flows are **not implemented as functional UI** in the uploaded source. The reusable capsule/status/card styling is prepared for those screens when their original functionality exists; final prices, credit allocations, payment provider and renewals remain unresolved.
- There is no real-world verification of Bluetooth/relay capacity, synchronized playback, translation, billing or accessibility merely from this UI package.
- No Kotlin/Java Android code, Python gateway, domain model, repository, controller, method channel, or session/business logic modified.
- No `pubspec.yaml` dependency changes; the approved app icons and source artwork remain untouched.

## Validate on a computer with Flutter SDK

From the `WAVE_Flutter` directory:

```bash
flutter pub get
flutter analyze
flutter test
flutter build apk --debug
```

Run real-device regression on Host, Receiver, discovery, QR, network recovery, media playback, session controls and Live Translation. Check large font, TalkBack, dark contrast, 48dp touch surfaces and keyboard navigation. Fix any errors against this **same source** before calling the migration release-ready.

**Validation in this environment:** Flutter and Dart executables are unavailable. Static file-scope, archive-integrity, and delimiter checks are performed separately and are NOT equivalent to Flutter compilation or real-device QA. No APK is claimed.
