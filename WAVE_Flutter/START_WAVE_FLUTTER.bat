@echo off
setlocal
cd /d "%~dp0"
where flutter >nul 2>nul || (echo Flutter not found on PATH & exit /b 1)
if not exist android\gradlew.bat call flutter create --platforms=android --org com.x10think --project-name wave_flutter .
call flutter pub get || exit /b 1
call flutter run -d android
endlocal
