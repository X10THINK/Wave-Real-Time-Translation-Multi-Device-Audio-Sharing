@echo off
setlocal
cd /d "%~dp0"
python -m pytest translation_gateway\gateway -q
if errorlevel 1 exit /b 1
python tools\verify_locked_ui_20261201.py
python tools\verify_build26_notifications.py
if errorlevel 1 exit /b 1
python tools\source_audit.py
if errorlevel 1 exit /b 1
python tools\direct_only_source_audit.py
if errorlevel 1 exit /b 1
python tools\v6_source_audit.py
if errorlevel 1 exit /b 1
python tools\uiux_report_source_audit.py
if errorlevel 1 exit /b 1
python tools\verify_wave_final_source.py
if errorlevel 1 exit /b 1
python tools\verify_audio_share_hard_lock.py
if errorlevel 1 exit /b 1
where kotlinc >nul 2>nul
if not errorlevel 1 (
  set BASE=android\app\src\main\kotlin\com\x10think\wave
  kotlinc "%BASE%\TranslationCaptionWire.kt" tools\TranslationCaptionWireTest.kt "%BASE%\DirectPeerPolicy.kt" tools\DirectPeerPolicyTest.kt "%BASE%\DirectGroupManager.kt" tools\DirectGroupManagerTest.kt "%BASE%\AdaptivePlayoutPolicy.kt" tools\AdaptivePlayoutPolicyTest.kt "%BASE%\CallPcmQueuePolicy.kt" tools\CallPcmQueuePolicyTest.kt "%BASE%\LanQualityPolicy.kt" tools\LanQualityPolicyTest.kt "%BASE%\MeshProtocol.kt" "%BASE%\MediaPcmBridge.kt" tools\WaveV5MediaPcmTest.kt tools\MediaSinkOwnershipTest.kt -include-runtime -d "%TEMP%\wave-policy-tests.jar"
  if errorlevel 1 exit /b 1
  java -cp "%TEMP%\wave-policy-tests.jar" com.x10think.wave.TranslationCaptionWireTestKt
  if errorlevel 1 exit /b 1
  java -cp "%TEMP%\wave-policy-tests.jar" com.x10think.wave.DirectPeerPolicyTestKt
  if errorlevel 1 exit /b 1
  java -cp "%TEMP%\wave-policy-tests.jar" com.x10think.wave.DirectGroupManagerTestKt
  if errorlevel 1 exit /b 1
  java -cp "%TEMP%\wave-policy-tests.jar" com.x10think.wave.AdaptivePlayoutPolicyTestKt
  if errorlevel 1 exit /b 1
  java -cp "%TEMP%\wave-policy-tests.jar" com.x10think.wave.CallPcmQueuePolicyTestKt
  if errorlevel 1 exit /b 1
  java -cp "%TEMP%\wave-policy-tests.jar" com.x10think.wave.LanQualityPolicyTestKt
  if errorlevel 1 exit /b 1
  java -cp "%TEMP%\wave-policy-tests.jar" com.x10think.wave.WaveV5MediaPcmTestKt
  if errorlevel 1 exit /b 1
  java -cp "%TEMP%\wave-policy-tests.jar" com.x10think.wave.MediaSinkOwnershipTestKt
  if errorlevel 1 exit /b 1
)
where flutter >nul 2>nul
if errorlevel 1 (
  echo Flutter unavailable: Dart analysis, Flutter tests and APK build NOT RUN.
) else (
  call flutter pub get
  if errorlevel 1 exit /b 1
  call flutter analyze
  if errorlevel 1 exit /b 1
  call flutter test
  if errorlevel 1 exit /b 1
  call flutter build apk --debug
  if errorlevel 1 exit /b 1
)
echo WAVE 6.3.7+26 source checks completed. This script does not prove physical-device latency.
