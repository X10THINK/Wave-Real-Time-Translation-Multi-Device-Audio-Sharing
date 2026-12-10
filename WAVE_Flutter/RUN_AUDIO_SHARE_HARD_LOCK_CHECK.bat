@echo off
cd /d "%~dp0"
python tools\verify_audio_share_hard_lock.py
if errorlevel 1 exit /b 1
