@echo off
setlocal
cd /d "%~dp0"
echo This compatibility entry point now runs executable analysis and behavior tests.
call RUN_TESTS.bat
exit /b %errorlevel%
