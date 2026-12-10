# Android 12+ Splash Configuration Review — Build 27

**Source inspected:** WAVE 6.3.7+27  
**Review date:** 07 Dec 2026  
**Source-only result:** PASS  
**Physical Android 12+ transition test:** PENDING  
**Application source changes:** None required by this inspection

## 1. Inspected configuration

| File / item | Observed source | Result |
|---|---|---|
| `android/app/src/main/res/values-v31/styles.xml` | `LaunchTheme` defines `android:windowSplashScreenBackground` | PASS |
| System splash icon | `@drawable/wave_splash_transparent` | PASS |
| Transparent icon asset | 1×1 PNG; alpha is fully zero | PASS |
| System icon animation duration | `0` ms | PASS |
| Icon background | Same `@color/wave_splash_background` | PASS |
| Splash background | `#F9FFFF` | PASS |
| `NormalTheme` | Present in `values-v31/styles.xml` | PASS |
| Launcher activity | Uses `@style/LaunchTheme` | PASS |
| Flutter theme handoff | `io.flutter.embedding.android.NormalTheme` points to `@style/NormalTheme` | PASS |
| Flutter branded splash | `WaveSplashScreen` is the app's configured `MaterialApp.home` | PASS |
| App entry | `WaveSplashScreen` is configured once in `lib/app.dart` | PASS |

## 2. Decision about `postSplashScreenTheme`

Build 27 uses Flutter's Android embedding theme handoff: the launcher activity starts with `LaunchTheme`, and Flutter's manifest metadata identifies `NormalTheme`.

The inspected project does not show an AndroidX `SplashScreen` installation call or dependency that requires adding the AndroidX `postSplashScreenTheme` item. Therefore this review does **not** add a speculative theme attribute or introduce a second splash implementation. The existing Flutter handoff is preserved.

## 3. Expected launch sequence

1. Android 12+ displays its mandatory system splash using the pale WAVE background and a fully transparent 1×1 icon.
2. Flutter takes over using `NormalTheme`.
3. The single branded `WaveSplashScreen` displays WAVE branding and its loading-wave animation.
4. The app continues to onboarding or Home according to the existing intro state.

The transparent system icon is intentional: it avoids showing a second WAVE logo before the branded Flutter splash.

## 4. What is not certified by source inspection

This static review cannot prove that every OEM/device renders a seamless transition. A physical cold-start test is still required on Android 12+ devices, including an upgrade install and a first-run install. Record a screen capture and check for a white/black flash, duplicate logo, blank interval, clipped status bar or unexpected theme switch.

## 5. Re-run the static check

From the `WAVE_Flutter` project root:

```bash
python tools/verify_android12_splash.py
```

The script checks the Android resources, launcher theme handoff, Flutter splash entry and transparent PNG asset. It does not replace physical-device testing.
