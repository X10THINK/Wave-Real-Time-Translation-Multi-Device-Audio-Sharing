@echo off
setlocal
set ROOT=%~dp0
cd /d "%ROOT%WAVE_Flutter"
python -m compileall -q translation_gateway\gateway tools || exit /b 1
python -m pytest -q translation_gateway\gateway || exit /b 1
python tools\verify_build31_posttest_workorder.py || exit /b 1
python tools\verify_locked_ui_20261201.py || exit /b 1
python tools\verify_build26_notifications.py || exit /b 1
python tools\source_audit.py || exit /b 1
python tools\direct_only_source_audit.py || exit /b 1
python tools\v6_source_audit.py || exit /b 1
python tools\uiux_report_source_audit.py || exit /b 1
python tools\verify_wave_final_source.py || exit /b 1
python tools\verify_audio_share_hard_lock.py || exit /b 1
cd /d "%ROOT%wave-calling-gateway"
python -m pytest -q gateway || exit /b 1
echo Build 31 source checks complete. Kotlin policy tests run by the shell script when kotlinc/java are available; no APK build or device acceptance is implied.
endlocal
