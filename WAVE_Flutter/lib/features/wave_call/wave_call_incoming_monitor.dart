import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:wave_flutter/core/config/wave_supabase.dart';

import '../translation_broadcast/translation_group_room_screen.dart';
import 'wave_call_api.dart';
import 'wave_call_pages.dart';

/// Signed-in incoming-call watcher. It presents the in-app WAVE call screen
/// while visible and Android CallStyle notifications while the process remains
/// alive in the background. A server push is still required after process death.
class WaveCallIncomingMonitor extends StatefulWidget {
  const WaveCallIncomingMonitor({super.key});
  @override
  State<WaveCallIncomingMonitor> createState() => _WaveCallIncomingMonitorState();
}

class _WaveCallIncomingMonitorState extends State<WaveCallIncomingMonitor>
    with WidgetsBindingObserver {
  final api = WaveCallApi();
  Timer? timer;
  bool querying = false;
  bool presenting = false;
  String? registeredUser;
  String? lastCallId;
  String? _notifiedCallId;
  bool _permissionRequested = false;
  String? _lastHandledActionKey;
  static const MethodChannel _notifications = MethodChannel('wave.call/notification');
  static const MethodChannel _incomingActions = MethodChannel('wave.call/incoming_action');

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _incomingActions.setMethodCallHandler(_handleNotificationAction);
    unawaited(_consumePendingNotificationAction());
    timer = Timer.periodic(const Duration(seconds: 3),
        (_) => unawaited(_check()));
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) unawaited(_check());
    });
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) unawaited(_check());
  }

  Future<void> _check() async {
    if (!mounted || presenting || querying || !WaveSupabase.ready) return;
    final user = Supabase.instance.client.auth.currentUser;
    if (user == null || user.isAnonymous) {
      registeredUser = null;
      return;
    }
    querying = true;
    try {
      if (registeredUser != user.id) {
        await api.myNumber();
        registeredUser = user.id;
      }
      if (!_permissionRequested) {
        _permissionRequested = true;
        final allowed = await _notifications.invokeMethod<bool>('hasPermission') ?? false;
        if (!allowed) await _notifications.invokeMethod<void>('requestPermission');
      }
      final call = await api.incoming();
      if (!mounted) return;
      if (call == null) {
        if (_notifiedCallId != null) {
          await _notifications.invokeMethod<void>('cancel', {'callId': _notifiedCallId});
          _notifiedCallId = null;
        }
        return;
      }
      final id = call['id']?.toString() ?? '';
      if (id.isEmpty) return;
      final lifecycle = WidgetsBinding.instance.lifecycleState;
      if (lifecycle != AppLifecycleState.resumed) {
        if (_notifiedCallId != id) {
          final caller = await api.peerNumber(id);
          final posted = await _notifications.invokeMethod<bool>('showIncoming', {
            'callId': id,
            'caller': caller,
          }) ?? false;
          if (posted) {
            _notifiedCallId = id;
            lastCallId = id;
          }
        }
        return;
      }
      if (id == lastCallId) return;
      lastCallId = id;
      presenting = true;
      TranslationGroupRoomScreen.hide();
      await Navigator.of(context).push<void>(MaterialPageRoute(
        builder: (_) => WaveCallSessionPage(
          callId: id,
          isCaller: false,
        ),
      ));
    } catch (_) {
      // Optional calling failures never block Audio Share, Translation or media.
    } finally {
      querying = false;
      presenting = false;
    }
  }

  Future<void> _consumePendingNotificationAction() async {
    try {
      final pending = await _incomingActions.invokeMapMethod<String, dynamic>('getPendingAction');
      if (pending != null && mounted) {
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted) unawaited(_handleNotificationAction(MethodCall('incomingCallAction', pending)));
        });
      }
    } catch (_) {}
  }

  Future<void> _handleNotificationAction(MethodCall call) async {
    if (call.method != 'incomingCallAction' || !mounted) return;
    final payload = call.arguments;
    if (payload is! Map) return;
    final id = payload['callId']?.toString() ?? '';
    final action = payload['action']?.toString() ?? 'open';
    if (id.isEmpty) return;
    final actionKey = '$id:$action';
    if (_lastHandledActionKey == actionKey) return;
    _lastHandledActionKey = actionKey;
    try { await _incomingActions.invokeMethod<void>('clearPendingAction'); } catch (_) {}
    try { await _notifications.invokeMethod<void>('cancel', {'callId': id}); } catch (_) {}
    _notifiedCallId = null;
    lastCallId = id;
    if (action == 'decline') {
      try { await api.action(id, 'decline'); } catch (_) {}
      return;
    }
    if (presenting) return;
    presenting = true;
    try {
      TranslationGroupRoomScreen.hide();
      await Navigator.of(context).push<void>(MaterialPageRoute(
        builder: (_) => WaveCallSessionPage(
          callId: id,
          isCaller: false,
          autoAccept: action == 'accept',
        ),
      ));
    } finally {
      presenting = false;
    }
  }

  @override
  void dispose() {
    timer?.cancel();
    WidgetsBinding.instance.removeObserver(this);
    _incomingActions.setMethodCallHandler(null);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => const SizedBox.shrink();
}

