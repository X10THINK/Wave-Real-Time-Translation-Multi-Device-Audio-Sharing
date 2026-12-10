@echo off
cd /d "%~dp0"
python tools\verify_nonrelay_lock.py
if errorlevel 1 (
  echo Direct-Only V2 source audit FAILED.
  exit /b 1
)
echo Direct-Only V2 source audit PASSED.
