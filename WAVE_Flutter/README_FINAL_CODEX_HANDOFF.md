# WAVE — Final Codex Source Package

**Baseline:** WAVE 6.3.7+29 source candidate  
**Prepared:** 08 December 2026  
**Purpose:** Complete source + approved decisions + implementation/build instructions for Codex.

## Important package layout

- `WAVE_Flutter/` — Flutter/Android WAVE app project.
- `wave-calling-gateway/` — separate WAVE Calls FastAPI gateway project. It is not the same as `WAVE_Flutter/translation_gateway/`.
- `RUN_WAVE_COMBINED_CHECKS.bat` / `.sh` — root-level combined check entry points.
- `WAVE_FINAL_DECISION_LOCKS_2026-12-08.md` — approved product decisions, including FIX-016 Option A.
- `CODEX_MASTER_IMPLEMENTATION_AND_APK_BUILD_PROMPT.md` — complete Codex task, source rules, issue list, test/build and deliverable requirements.
- `WAVE_6.3.7+28_Second_Round_Error_and_Source_Audit.pdf` — exact 18-page user-supplied issue review.
- `WAVE_APK_Fix_Scope_and_Smart_Relay_Architecture_Review.pdf` — previous Smart Relay architecture scope.

## Locked Call/Active-Session decision

FIX-016 Option A is approved: pause/hold the active room, run the one-to-one call, then show a user-controlled `Resume Session` action. Do not auto-resume microphone capture or shared media. Full behavior is specified in `WAVE_FINAL_DECISION_LOCKS_2026-12-08.md`.

## Start here in Codex

1. Open the entire extracted package, not only `WAVE_Flutter/`.
2. Read `WAVE_FINAL_DECISION_LOCKS_2026-12-08.md`.
3. Read `CODEX_MASTER_IMPLEMENTATION_AND_APK_BUILD_PROMPT.md`.
4. Implement the issue register and approved Option A call/session behavior.
5. Run all source checks, Flutter tests/analyzer, both Python gateway test suites and Android debug build.
6. After incrementing to 6.3.7+30, run `WAVE_Flutter/RUN_WAVE_BUILD30_FINAL_CHECKS.bat` (Windows) or `.sh` (Linux/macOS). Produce the Build 30 source + APK ZIP and final PDF report requested by the prompt.

## Truthful status at package creation

This is a **final Codex input package**, not a completed release APK. The previous Build 29 candidate's missing sibling WAVE Calls gateway has been restored from the exact original Build 28 archive. The Build 29 candidate contains selected source fixes and passing source/Python checks, but the supplied PDF's remaining issues — especially live Smart Relay forwarding, Call/Active-Session Conflict Manager, physical-device Audio Share qualification and full Flutter/Android build — still require Codex implementation and/or device evidence. No APK is fabricated or included.

The previous Build 29 candidate omitted the sibling `wave-calling-gateway/` project. This package restores it from the original Build 28 archive and fixes the source verifier's gateway path lookup.
