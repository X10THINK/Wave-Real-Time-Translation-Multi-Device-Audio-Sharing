@echo off
setlocal
cd /d "%~dp0"
where flutter >nul 2>nul || (echo ERROR: Flutter SDK is not on PATH.& exit /b 2)
findstr /x /c:"version: 6.3.7+32" pubspec.yaml >nul || (echo ERROR: Expected pubspec version 6.3.7+32.& exit /b 3)
call ..\RUN_WAVE_BUILD32_SOURCE_CHECKS.bat
if errorlevel 1 exit /b 1
flutter doctor -v
if errorlevel 1 exit /b 1
flutter pub get
if errorlevel 1 exit /b 1
flutter analyze
if errorlevel 1 exit /b 1
flutter test
if errorlevel 1 exit /b 1
flutter build apk --debug
if errorlevel 1 exit /b 1
if not exist artifacts mkdir artifacts
copy /Y build\app\outputs\flutter-apk\app-debug.apk artifacts\WAVE_6.3.7+32-debug.apk >nul || exit /b 1
certutil -hashfile artifacts\WAVE_6.3.7+32-debug.apk SHA256 > artifacts\WAVE_6.3.7+32-debug.apk.sha256
echo Build 32 debug APK created: artifacts\WAVE_6.3.7+32-debug.apk
echo Physical four-phone Bluetooth acceptance is still required.
endlocal
