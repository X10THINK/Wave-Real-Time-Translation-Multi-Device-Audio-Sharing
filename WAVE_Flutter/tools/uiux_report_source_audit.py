#!/usr/bin/env python3
"""Static source checks for the nine requirements in the 04 Dec WAVE UIUX report."""
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
def read(path: str) -> str:
    return (ROOT / path).read_text(encoding='utf-8')

setup = read('lib/features/session_flow/presentation/setup_screens.dart')
call_ui = read('lib/features/wave_call/wave_call_pages.dart')
call_api = read('lib/features/wave_call/wave_call_api.dart')
translation = read('lib/features/translation_chat/presentation/views/translation_chat_home.dart')
service = read('android/app/src/main/kotlin/com/x10think/wave/MeshForegroundService.kt')
main_shell = read('lib/core/navigation/main_shell.dart')
app = read('lib/app.dart')
main = read('lib/main.dart')
auth = read('lib/features/auth/presentation/viewmodels/auth_view_model.dart')
flow = read('lib/features/session_flow/flow_coordinator.dart')
performance = read('lib/core/performance/wave_performance_diagnostics.dart')

transfer = setup[setup.index('class _TransferMethodScreenState'):setup.index('class RoleSelectionScreen')]
checks = {
    'UIUX-001 direct cards; no Continue footer': all(x in transfer for x in (
        'choose(TransferMethod.wifi)', 'choose(TransferMethod.bluetooth)',
        'choose(TransferMethod.hotspot)', 'widget.onContinue(method)'))
        and 'footer: WavePrimaryButton' not in transfer,
    'UIUX-002 lifecycle resume revalidation': 'WidgetsBindingObserver' in setup
        and 'didChangeAppLifecycleState' in transfer
        and '_revalidateAfterSettings' in transfer,
    'UIUX-003 conservative UNKNOWN hotspot fallback': 'return null;' in transfer
        and 'Check Mobile Hotspot' in transfer
        and 'I enabled it' in transfer,
    'UIUX-004 editable dialer validates pasted numbers': 'controller: number, keyboardType: TextInputType.none' in call_ui
        and 'FilteringTextInputFormatter.digitsOnly' in call_ui and 'LengthLimitingTextInputFormatter(12)' in call_ui
        and 'isValidWaveNumber(dialed)' in call_ui and 'selection = value.selection' in call_ui and 'text.replaceRange(start, end, insert)' in call_ui,
    'UIUX-005 receiver Live Translation QR scanner': 'MobileScannerController' in translation
        and 'parseSecureWaveInvite(raw)' in translation
        and 'Scan Host QR invitation' in translation
        and 'WaveNative.instance.openAppSettings()' in translation,
    'UIUX-006 notification cleanup and native-state validation': 'finishWithoutActiveSession' in service
        and 'STOP_FOREGROUND_REMOVE' in service
        and 'onTaskRemoved' in service and 'MeshRuntime.get(this).stop()' not in service.split('override fun onTaskRemoved',1)[1].split('override fun onDestroy',1)[0]
        and 'await WaveNative.instance.refresh();' in main_shell
        and 'Leave current connection to rejoin' in translation
        and '_resume(session);' in main_shell,
    'UIUX-007 cloud init no longer blocks runApp; frame diagnostics': 'runApp(const WaveApp())' in main
        and 'await WaveSupabase.client();' in app and 'useRepository' in auth
        and 'addTimingsCallback' in performance,
    'UIUX-008 setup Back follows route history': 'backToHome: true' not in setup
        and 'pushAndRemoveUntil' in flow,
    'UIUX-009 caller language belongs to caller; receiver chooses on answer': 'recipientLanguage' not in call_ui
        and 'Receiver hears' not in call_ui
        and "'receiver_language': 'en'" in call_api
        and 'setListeningLanguage(widget.callId, incomingLanguage)' in call_ui,
}
failed = []
for label, passed in checks.items():
    print(('PASS ' if passed else 'FAIL ') + label)
    if not passed:
        failed.append(label)
if failed:
    raise SystemExit(f'{len(failed)} UIUX source check(s) failed')
print(f'PASS: {len(checks)} UIUX source checks (static only; not a Flutter build/device test)')
