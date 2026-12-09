# WAVE 6.3.7+27 implementation report

Build 27 changes how Android receivers choose a playback time and how the built-in player timestamps shared audio. The downloadable APK is debug-signed for device testing. The release still needs acoustic and multi-phone qualification.

## What changed in the audio path

| Area | Build 26 source | Build 27 source |
|---|---|---|
| Receiver clock | LAN could schedule from packet arrival before obtaining an offset. | Receivers use a four-timestamp host clock and wait for a valid estimate. A LAN relay can still forward encrypted audio while its own speaker waits. |
| Clock stability | A single exchange could move the playback estimate. | Retain eight accepted samples, select the median offset among the best three RTTs, limit correction to 2 ms per accepted update, cap drift extrapolation at 250 ppm and expire samples after seven seconds. |
| Shared deadline | Bluetooth could assign different deadlines to listeners in one group. | Live capture uses a group target based on the largest active peer requirement. LAN uses receiver feedback to adapt its room target. |
| Receiver queue | Fixed Bluetooth and LAN limits held 240 and 320 ms of 20 ms frames respectively. Both transports allowed a target up to 600 ms. | Admission considers the frame deadline, rejects frames over 720 ms ahead or more than 15 ms late, and caps queued frames at 40. |
| Capture | Blocking read completion approximated capture time. | AudioRecord frame position anchors the first sample to Android boot time. When the timestamp is unavailable or implausible, estimate from the read time and frame length. |
| Device output | Limited visibility into actual AudioTrack presentation. | Compare platform playback timestamps with scheduled output every tenth frame when available. Track software jitter, sequence gaps, write failures, queue state and underruns. Partial writes retry for up to 40 ms. |
| Built-in movie | The decoded PCM callback supplied no media presentation timestamp. | The Media3 sink observes the PCM bytes actually consumed, including partial writes. It maps their media PTS to the latest video release anchor, then uses sink position or a 160 ms estimate if needed. |
| Seek and reconnect | Older LAN stream origins could become eligible again. | Retire up to 32 previous origins, reset the playout timeline and reject their delayed frames. |

The live-capture starting targets remain 160 ms for Wi-Fi, 200 ms for hotspot and 180 ms for Bluetooth. Floors are 120, 160 and 120 ms respectively, with a 600 ms ceiling. These are software settings. Built-in media uses its mapped presentation deadline. It does not delay the host movie to accommodate a slow receiver. Audio routes and downstream speaker latency can affect what listeners hear.

Bluetooth retains direct host connections for up to four receivers. Wi-Fi retains up to ten and hotspot up to eight, subject to host capacity. Existing invitation handling, encryption and audio packet framing remain in use. PCM16 mono at 16 kHz in 20 ms frames remains the default profile. Higher-rate stereo needs bandwidth and device qualification. Host-video timing applies to the WAVE player. Arbitrary other apps expose no equivalent video timing here.

## UI and lifecycle changes

| Handoff area | Build 27 work |
|---|---|
| Bluetooth | In-app discovery, service UUID lookup, host discoverability, Android pairing and continuation into the room approval flow. Unknown service records are labelled as unconfirmed. |
| Notifications and Recents | Local foreground-session cleanup on task removal and authenticated LAN room-end/leave messages, including relay forwarding. Disconnected peers still depend on timeout. |
| Calls and Settings | Native clipboard actions and numeric editing with the custom dial pad, saved contact names in history, detail navigation that preserves the parent page, separate language and volume cards and account-backed WAVE Call Number. |
| Music | Full and mini-player media-volume controls use the Android music stream. The Music screen omits the app tab bar. Artwork double-taps seek ten seconds within track bounds. The media UI poll stops when its final listener detaches. |
| Translation | Retain the active room across Back and reopen it through the current session. A permission-gated, draggable translation overlay exposes Open, Mute and End. Android device lifecycle and overlay interactions still require testing. |
| Motion and Sleep Timer | Shared route transitions follow the app theme and reduced-motion preference. The design handoff leaves the Sleep Timer decision open. |

## Files and verification

The changelog lists the changed and added source files by path. It includes the build configuration, targeted source checks and the updated Audio Share lock. The test report records the results, the older checks that still fail, and the hardware matrix. The source includes a six-second flash/beep clip at tools/fixtures/wave_flash_beep.mp4 for measuring movie timing on a host and one or more receivers.

## Release decision

Use this APK for acceptance testing. On the same phones and output routes, compare Build 26 and Build 27 microphone delay, receiver-to-receiver skew and the flash-to-beep offset. Repeat across a join, seek, pause, route change and network interruption. Record P50/P95/P99, queue peaks, late frames, underruns and recovery time before selecting lower buffer defaults.

## Automated result summary

* **Dependencies.** PASS. flutter pub get --offline resolved the lockfile.
* **Flutter tests.** PASS. 97 tests using flutter test --no-pub --concurrency=1 --reporter=expanded.
* **Kotlin/JVM policies.** PASS. All 16 test programs compiled and ran. Clock acquisition/expiry, RTT rejection, drift limits, timeline retirement, direct-peer policy and LAN adaptation were covered. Encrypted localhost UDP delivered and decoded 100 of 100 frames.
* **Python source audits.** 12 PASS and 13 FAIL out of 25 on Build 27. Each script returned the same overall status on the Build 26 source. Some older manifests report additional file-level differences in Build 27.
* **Static analysis.** FAIL. flutter analyze --no-pub returned 8 findings (2 warnings, 6 informational findings, zero errors).
* **Debug Android build.** PASS. Flutter assembled debug Android assets for ARMv7, ARM64 and x86-64. Gradle :app:assembleDebug --offline packaged those assets using one worker. The packaged kernel matched the final compiled file by SHA-256.
* **APK identity.** PASS. apksigner verify reported v2 signature valid. aapt dump badging reported com.x10think.wave, version 6.3.7, code 27 and minimum Android API 26.
* **Release signing.** NOT RUN. The Android project has no production signing configuration.
* **Hardware tests.** NOT RUN. adb devices listed zero attached devices. There are no measured device latency, skew or lip-sync results for either build.
