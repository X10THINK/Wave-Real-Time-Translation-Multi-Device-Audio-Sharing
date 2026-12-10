# WAVE Audio Share hard lock — 25 November 2026

## Superseding user-approved dual-engine baseline — 3 December 2026

The user explicitly approved a new source merge using the previously supplied `Audio share worked.zip` as the Audio Share engine donor and WAVE 6.3.7+21 as the current application/Calls base. This is an approved baseline change, not an unreviewed edit.

- Restored byte-for-byte from the Audio Share donor: `AudioPipeline.kt`, `LanEngine.kt`, and `MeshEngine.kt`.
- Preserved from WAVE 6.3.7+21: the independent translated-call player, queue policy, `Pcm16AudioTrackIO.kt`, `MainActivity.kt` call channels, Flutter WAVE Calls feature and `wave-calling-gateway/`.
- Audio Share playback no longer calls the Call PCM helper; WAVE Calls uses its own 24 kHz voice-communication AudioTrack and bounded queue.
- The previous Build16 baseline below is historical. The current exact hashes are recorded in `docs/WAVE_DUAL_AUDIO_ENGINE_MERGE_MANIFEST.json` and the refreshed `docs/WAVE_AUDIO_SHARE_HARD_LOCK_20261125.json`.
- This approval does not certify APK compilation, live provider operation, or physical-device performance. Those checks remain separate.

---

## User-approved boundary

- **Live Translation**: separate implementation work, starting with an OpenAI dedicated realtime translations proof. This package DOES NOT claim that the S2S requirement is implemented.
- **PRESERVED and SHA-256 locked**: all existing non-translation files, including Audio Share Flutter screens, Kotlin `AudioPipeline.kt`, `LanEngine.kt`, `MeshEngine.kt`, shared UI/Glass Navbar, auth flows, player and session logic, packet codecs, Gradle and app configuration.
- **Editable**: existing files in the listed dedicated translation modules and gateway, plus translation-only tests/migrations. No other existing files may change.
- **No edits to existing Audio Share/shared native code without user approval**, even when the requested change is to integrate translated audio. Implement a translation-only adapter and request approval for any strictly necessary bridge in shared files.
- **No new unrelated files**: the verifier rejects files added outside translation-only prefixes, selected test naming, and the explicit guard files.

## Baseline

Source: `WAVE_Build16_Translation_DeepFix_20261124_Source.zip`
SHA-256: `eb35d49ad0bc35ddd69086b00f5e0272d1d903d582644fd0be5007b4947b4745`
Original files: **253**; locked **172**; existing translation-editable **81**.

## Check

From the Flutter project root:

```bash
python3 tools/verify_audio_share_hard_lock.py
```

You can point it at another extracted project using `--root /path/to/WAVE_Flutter`. A non-zero exit code means the protected baseline changed or an unapproved new file exists.

The `.github/workflows/wave_audio_share_hard_lock.yml` workflow runs it on pushes/PRs. For genuine protection in GitHub, require that check through branch protection and restrict who can approve changes to this manifest/verifier/workflow. A local hash file by itself cannot stop someone deliberately editing both the code and verification machinery.

## OpenAI Translation scope / critical language limitation

The attached V1.1 PDF requires streaming **voice and captions while speech continues**, not the legacy STT -> translate -> full MP3 -> send path. OpenAI proof should start with a provider-supported language pair such as English → Spanish. The dedicated OpenAI `gpt-realtime-translate` **target output list does not include Tamil or Sinhala** according to the referenced documentation. Therefore OpenAI-only Tamil/Sinhala realtime voice translation must not be claimed as supported or tested. Provider fallback/replacement requires a separate compatible adapter and tests.

The user selected OpenAI to begin the translation work; this package only enforces scope protection and records the implementation boundary. **No translation behavior changes or APK build are claimed here.**

## Constraints and exceptions

1. Never modify protected files in-place as part of translation work and silently update hashes.
2. Preserve original Audio Share behavior with unchanged outputs at this baseline.
3. If a needed translation adapter must call into `MainActivity.kt` or another existing native/shared file, stop, request explicit approval, audit the minimum patch, and rerun Audio Share regression tests on real devices.
4. New native translator adapter files may only be added under `android/app/src/main/kotlin/com/x10think/wave/translation/`; existing shared `MainActivity.kt`/engines remain byte-locked.
5. New Kotlin/Flutter/audio integration cannot be certified by these source checks; Flutter/Android/phone testing remains necessary.
