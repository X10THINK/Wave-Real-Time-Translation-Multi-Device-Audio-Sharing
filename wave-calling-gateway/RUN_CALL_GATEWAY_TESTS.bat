@echo off
setlocal
cd /d "%~dp0"
python -m pytest gateway\test_call_translate_app.py gateway\test_gemini_live_s2s.py gateway\test_audio_pacing.py -q
if errorlevel 1 exit /b 1
