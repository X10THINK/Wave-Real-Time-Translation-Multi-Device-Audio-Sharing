@echo off
setlocal
cd /d "%~dp0"
call flutter pub get
if errorlevel 1 exit /b 1
call flutter analyze --no-pub
if errorlevel 1 exit /b 1
call flutter test --no-pub
if errorlevel 1 exit /b 1
call flutter build apk --debug --no-pub
if errorlevel 1 exit /b 1
