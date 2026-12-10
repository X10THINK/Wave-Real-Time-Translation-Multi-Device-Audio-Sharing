@echo off
setlocal
cd /d "%~dp0"
where flutter >nul 2>nul
if errorlevel 1 (
  echo ERROR: Flutter SDK is not installed or not on PATH.
  exit /b 2
)
findstr /x /c:"version: 6.3.7+30" pubspec.yaml >nul
if errorlevel 1 (
  echo ERROR: Set pubspec.yaml version to 6.3.7+30 after completing the approved fixes.
  exit /b 3
)
if not exist artifacts mkdir artifacts
call flutter doctor -v || exit /b 1
call flutter pub get || exit /b 1
call flutter analyze || exit /b 1
call flutter test || exit /b 1
python tools\verify_build29_second_round_fixes.py || exit /b 1
python tools\verify_audio_share_hard_lock.py || exit /b 1
python tools\direct_only_source_audit.py || exit /b 1
python tools\verify_android12_splash.py || exit /b 1
python tools\verify_build26_notifications.py || exit /b 1
python tools\verify_dual_audio_engine_merge.py || exit /b 1
python tools\verify_locked_ui_20261201.py || exit /b 1
python tools\verify_wave_final_source.py || exit /b 1
python -m pytest -q translation_gateway\gateway || exit /b 1
pushd ..\wave-calling-gateway || exit /b 1
call RUN_CALL_GATEWAY_TESTS.bat
if errorlevel 1 (popd & exit /b 1)
popd
call flutter build apk --debug || exit /b 1
copy /Y build\app\outputs\flutter-apk\app-debug.apk artifacts\WAVE_6.3.7+30-debug.apk >nul || exit /b 1
certutil -hashfile artifacts\WAVE_6.3.7+30-debug.apk SHA256 > artifacts\WAVE_6.3.7+30-debug.apk.sha256
echo Build 30 debug APK created: artifacts\WAVE_6.3.7+30-debug.apk
endlocal
