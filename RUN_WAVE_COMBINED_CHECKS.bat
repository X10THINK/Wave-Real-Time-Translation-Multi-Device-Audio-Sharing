@echo off
setlocal
cd /d "%~dp0WAVE_Flutter"
call RUN_TRANSLATION_CHECKS.bat
if errorlevel 1 exit /b 1
cd /d "%~dp0wave-calling-gateway"
call RUN_CALL_GATEWAY_TESTS.bat
if errorlevel 1 exit /b 1
echo WAVE combined source checks completed. No APK build or gateway deployment was performed.
