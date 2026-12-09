# WAVE 6.3.7+27 test results

* **Baseline.** Two supplied Build 26 source archives had SHA-256 7256ab9a7e5a2d5d9db3e6323c1264e17644fd7d8c015f65587ed8e54660825e.
* **Dependencies.** PASS. flutter pub get --offline resolved the lockfile.
* **Flutter tests.** PASS. 97 tests using flutter test --no-pub --concurrency=1 --reporter=expanded.
* **Kotlin/JVM policies.** PASS. All 16 test programs compiled and ran. Clock acquisition/expiry, RTT rejection, drift limits, timeline retirement, direct-peer policy and LAN adaptation were covered. Encrypted localhost UDP delivered and decoded 100 of 100 frames.
* **Python source audits.** 12 PASS and 13 FAIL out of 25 on Build 27. Each script returned the same overall status on the Build 26 source. Some older manifests report additional file-level differences in Build 27.
* **Static analysis.** FAIL. flutter analyze --no-pub returned 8 findings (2 warnings, 6 informational findings, zero errors).
* **Debug Android build.** PASS. Flutter assembled debug Android assets for ARMv7, ARM64 and x86-64. Gradle :app:assembleDebug --offline packaged those assets using one worker. The packaged kernel matched the final compiled file by SHA-256.
* **APK identity.** PASS. apksigner verify reported v2 signature valid. aapt dump badging reported com.x10think.wave, version 6.3.7, code 27 and minimum Android API 26.
* **Release signing.** NOT RUN. The Android project has no production signing configuration.
* **Hardware tests.** NOT RUN. adb devices listed zero attached devices. There are no measured device latency, skew or lip-sync results for either build.

## Source audit comparison

| Script | Build 26 | Build 27 |
|---|---|---|
| deep_regression_audit.py | FAIL | FAIL |
| direct_only_source_audit.py | PASS | PASS |
| session_lifecycle_audit.py | FAIL | FAIL |
| source_audit.py | PASS | PASS |
| test_nonrelay_lock.py | PASS | PASS |
| test_translation_integration_lock.py | FAIL | FAIL |
| uiux_report_source_audit.py | PASS | PASS |
| v5_regression_audit.py | FAIL | FAIL |
| v63_1_bugs_txt_audit.py | FAIL | FAIL |
| v63_translation_source_audit.py | FAIL | FAIL |
| v6_source_audit.py | PASS | PASS |
| v7_bugfix_source_audit.py | FAIL | FAIL |
| verify_audio_share_hard_lock.py | PASS | PASS |
| verify_b_auth_translation_gate.py | FAIL | FAIL |
| verify_build26_notifications.py | PASS | PASS |
| verify_dual_audio_engine_merge.py | PASS | PASS |
| verify_locked_ui_20261201.py | PASS | PASS |
| verify_lt_20261124_source.py | FAIL | FAIL |
| verify_nonrelay_lock.py | PASS | PASS |
| verify_translation_audio_v3.py | PASS | PASS |
| verify_translation_deep_fix.py | FAIL | FAIL |
| verify_translation_integration_lock.py | FAIL | FAIL |
| verify_wave_final_source.py | PASS | PASS |
| wave_6_3_2_source_audit.py | FAIL | FAIL |
| wave_6_3_3_source_audit.py | FAIL | FAIL |

The older suites include missing historical paths, exact-source and checksum expectations, session-lifecycle assertions, and prior UI and relay assumptions. A failing historical assertion does not by itself establish that the corresponding runtime behavior works or fails. The current Audio Share hard lock, direct-only checks and Build 27 UI source checks passed.

## Before/after measurements

| Scope | Build 26 | Build 27 |
|---|---|---|
| Starting software targets, Wi-Fi / hotspot / Bluetooth | 160 / 200 / 180 ms | 160 / 200 / 180 ms |
| Receive buffer policy | Fixed 12 Bluetooth or 16 LAN slots | Deadline-dependent, up to 40 slots and 720 ms lookahead |
| Physical device models and Android versions | No device run | No device run |
| Acoustic latency, skew, lip-sync and stability | Unmeasured | Unmeasured |

## Physical qualification still required

* **Transport / receivers.** Bluetooth direct 1-4, Wi-Fi 1-10, hotspot 1-8 including supported relay paths.
* **Source / route.** Microphone, allowed Android playback capture, WAVE music and WAVE video. Phone speakers, wired and Bluetooth outputs.
* **Delay / alignment.** Acoustic end-to-end P50/P95/P99, inter-receiver skew, flash-to-beep offset and reconnect or post-seek recovery.
* **Reliability / soak.** Drops, underruns, queue peaks, drift, thermal state and battery consumption under sustained playback.
* **Android acceptance.** System pairing and host approval, Recents cleanup, notification restore, overlay permission and actions, volume keys, background and lock-screen continuity.

APK SHA-256: 83e82daec44d70328c359f2a4eaeedd3659550094190eb847e46e18fa8761588


## Final packaging addendum — 07 Dec 2026

* **Android 12+ splash static source check.** PASS: 14 checks, 0 failures. The checker validates the `values-v31` splash resources, base/NormalTheme resources, launcher Activity theme, Flutter NormalTheme metadata, pale-white background and fully transparent 1×1 icon. See `ANDROID_12_PLUS_SPLASH_REVIEW.md`.
* **Android 12+ physical transition.** NOT RUN. Cold-start, warm-start, first-run and upgrade-install checks still require a real Android 12+ device.
* **Real-device Audio Share qualification.** NOT RUN. Bluetooth, Wi-Fi, Hotspot, acoustic latency, receiver-to-receiver skew, external Bluetooth route latency and built-in movie lip-sync remain pending. Follow `BUILD27_REAL_DEVICE_AUDIO_SYNC_TEST_PLAN.md` and record measured results in `real_device_audio_test_results.csv`.
* **Uploaded APK Fix / Smart Relay review.** Included as a reference and Codex handoff only. FIX-001–FIX-004 and ARCH-001 are not claimed as implemented by this packaging update.
