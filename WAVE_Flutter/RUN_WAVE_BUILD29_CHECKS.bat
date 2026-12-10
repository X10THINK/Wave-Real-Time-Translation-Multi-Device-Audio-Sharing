@echo off
setlocal
cd /d "%~dp0"
where flutter >nul 2>nul
if errorlevel 1 (
  echo ERROR: Flutter SDK is not installed or not on PATH.
  echo Install Flutter >= 3.12.0, configure Android SDK/JDK, then rerun.
  exit /b 2
)
if not exist artifacts mkdir artifacts
flutter doctor -v || exit /b 1
flutter pub get || exit /b 1
flutter analyze || exit /b 1
flutter test || exit /b 1
python tools\verify_build29_second_round_fixes.py || exit /b 1
python tools\verify_audio_share_hard_lock.py || exit /b 1
python tools\direct_only_source_audit.py || exit /b 1
python tools\verify_android12_splash.py || exit /b 1
python tools\verify_build26_notifications.py || exit /b 1
python tools\verify_dual_audio_engine_merge.py || exit /b 1
python tools\verify_locked_ui_20261201.py || exit /b 1
python -m pytest -q translation_gateway\gateway || exit /b 1
pushd ..\wave-calling-gateway || exit /b 1
call RUN_CALL_GATEWAY_TESTS.bat
if errorlevel 1 (popd & exit /b 1)
popd
flutter build apk --debug || exit /b 1
copy /Y build\app\outputs\flutter-apk\app-debug.apk artifacts\WAVE_6.3.7+29-debug.apk >nul || exit /b 1
certutil -hashfile artifacts\WAVE_6.3.7+29-debug.apk SHA256 > artifacts\WAVE_6.3.7+29-debug.apk.sha256
 echo Build 29 debug APK created: artifacts\WAVE_6.3.7+29-debug.apk
endlocal
