@echo off
setlocal
cd /d "%~dp0WAVE_Flutter"
python -m compileall -q translation_gateway\gateway tools
if errorlevel 1 exit /b 1
python -m pytest -q translation_gateway\gateway
if errorlevel 1 exit /b 1
python tools\verify_build31_posttest_workorder.py || exit /b 1
python tools\verify_locked_ui_20261201.py || exit /b 1
python tools\verify_build26_notifications.py || exit /b 1
python tools\source_audit.py || exit /b 1
python tools\direct_only_source_audit.py || exit /b 1
python tools\v6_source_audit.py || exit /b 1
python tools\uiux_report_source_audit.py || exit /b 1
python tools\verify_wave_final_source.py || exit /b 1
python tools\verify_audio_share_hard_lock.py || exit /b 1
python tools\verify_build32_bluetooth_audio.py || exit /b 1
cd /d "%~dp0wave-calling-gateway"
python -m pytest -q gateway
if errorlevel 1 exit /b 1
cd /d "%~dp0WAVE_Flutter"
set TMPDIR=%TEMP%\wave-build32-kotlin
if exist "%TMPDIR%" rmdir /s /q "%TMPDIR%"
mkdir "%TMPDIR%"
kotlinc android\app\src\main\kotlin\com\x10think\wave\TranslationCaptionWire.kt tools\TranslationCaptionWireTest.kt android\app\src\main\kotlin\com\x10think\wave\DirectPeerPolicy.kt tools\DirectPeerPolicyTest.kt android\app\src\main\kotlin\com\x10think\wave\DirectGroupManager.kt tools\DirectGroupManagerTest.kt android\app\src\main\kotlin\com\x10think\wave\AdaptivePlayoutPolicy.kt tools\AdaptivePlayoutPolicyTest.kt android\app\src\main\kotlin\com\x10think\wave\CallPcmQueuePolicy.kt tools\CallPcmQueuePolicyTest.kt android\app\src\main\kotlin\com\x10think\wave\LanQualityPolicy.kt tools\LanQualityPolicyTest.kt android\app\src\main\kotlin\com\x10think\wave\MeshProtocol.kt android\app\src\main\kotlin\com\x10think\wave\BluetoothCodecPolicy.kt tools\BluetoothCodecPolicyTest.kt tools\MeshProtocolCodecCapabilityTest.kt -include-runtime -d "%TMPDIR%\build32-policy-tests.jar"
if errorlevel 1 exit /b 1
for %%T in (TranslationCaptionWireTestKt DirectPeerPolicyTestKt DirectGroupManagerTestKt AdaptivePlayoutPolicyTestKt CallPcmQueuePolicyTestKt LanQualityPolicyTestKt BluetoothCodecPolicyTestKt MeshProtocolCodecCapabilityTestKt) do java -cp "%TMPDIR%\build32-policy-tests.jar" com.x10think.wave.%%T || exit /b 1
echo Build 32 source checks complete. Flutter/Android build and four-phone physical acceptance are not implied.
endlocal
