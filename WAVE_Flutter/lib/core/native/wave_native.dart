import 'dart:async';
import 'dart:convert';
import 'dart:math';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:permission_handler/permission_handler.dart';
import '../media/wave_media_playback.dart';
import '../../domain/models/wave_session.dart';

/// Production native bridge: audio bytes never flow across Flutter's platform channel.
/// Actual packets/decoding/clock estimates remain inside the Android foreground service.
class WaveNative extends ChangeNotifier {
  WaveNative._() {
    _listen();
  }
  static final WaveNative instance = WaveNative._();
  static const MethodChannel _api = MethodChannel('wave.native/commands');
  static const EventChannel _events = EventChannel('wave.native/events');
  static const MethodChannel _systemControls = MethodChannel('wave.floating/controls');
  StreamSubscription<dynamic>? _stream;
  Map<String, dynamic> _state = {'running': false, 'connected': 0};
  bool _transitionBusy = false;
  bool get transitionBusy => _transitionBusy;
  String? _hostInvite;
  Future<String> inviteSecret() async {
    if (_hostInvite?.isNotEmpty == true) return _hostInvite!;
    final secret = await _api.invokeMethod<String>('invite') ?? '';
    if (secret.isNotEmpty) _hostInvite = secret;
    return secret;
  }

  // A compact authenticated code is readable/copyable without the Host IP.
  // 128 random bits is not a 4-digit PIN: it prevents room-code guessing.
  Future<String> compactInvite({required String room}) async {
    final secret = await inviteSecret();
    if (secret.isEmpty) throw StateError('Session invitation unavailable');
    return 'W6:$room#$secret';
  }

  Future<String> invite({required String room, String? ip}) async {
    final secret = await inviteSecret();
    if (secret.isEmpty) throw StateError('Session invitation unavailable');
    final endpoint = (ip == null || ip.isEmpty) ? '' : '@$ip';
    return 'W6:$room$endpoint#$secret';
  }

  String newSecret() {
    final bytes = List<int>.generate(16, (_) => Random.secure().nextInt(256));
    return base64UrlEncode(bytes).replaceAll('=', '');
  }

  Map<String, dynamic> get state => Map.unmodifiable(_state);
  bool get running => _state['running'] == true;
  bool get joined =>
      _state['joined'] ==
      true; // A paired peer alone is not a verified Host route.
  bool get hosting => _state['host'] == true;
  int get connected => (_state['connected'] as num?)?.toInt() ?? 0;
  String get currentRoom => (_state['room'] ?? '').toString();
  String get currentMode => (_state['mode'] ?? '').toString();
  String get currentFeature => (_state['feature'] ?? '').toString();
  String get localIp => (_state['localIp'] ?? '').toString();
  String get hostIp => (_state['hostIp'] ?? '').toString();
  String get captureSource => (_state['captureSource'] ?? 'off').toString();
  List<Map<String, dynamic>> get peers => _items('peers');
  List<Map<String, dynamic>> get pending => _items('pending');
  List<Map<String, dynamic>> _items(String key) =>
      ((_state[key] as List?) ?? const [])
          .whereType<Map>()
          .map((m) => m.map((k, v) => MapEntry(k.toString(), v)))
          .toList();

  String modeName(TransferMethod m) => switch (m) {
    TransferMethod.wifi => 'wifi',
    TransferMethod.bluetooth => 'bluetooth',
    TransferMethod.hotspot => 'hotspot',
  };

  void _listen() {
    _stream = _events.receiveBroadcastStream().listen(
      (event) {
        if (event is Map) {
          final wasRunning = running;
          _state = event.map((k, v) => MapEntry(k.toString(), v));
          if (wasRunning && !running) {
            _hostInvite = null;
            // Android notification Stop bypasses Flutter's Stop command.
            unawaited(WaveMediaPlayback.instance.stop());
          }
          notifyListeners();
        }
      },
      onError: (Object error) {
        debugPrint('WAVE native events: $error');
      },
    );
  }

  Future<bool> permissions({
    required TransferMethod method,
    bool host = true,
  }) async {
    return await _api.invokeMethod<bool>('permissions', {
          'bluetooth': method == TransferMethod.bluetooth,
          'host':
              host, // Receiver never needs microphone permission merely to listen.
        }) ??
        false;
  }

  Future<void> start({
    required SessionDraft draft,
    required String code,
  }) async {
    if (_transitionBusy)
      throw StateError('A WAVE network operation is already running.');
    _transitionBusy = true;
    try {
      // Refresh the OS-owned transport state; Flutter widgets may have been recreated.
      await refresh();
      if (running) {
        throw StateError(
          'A WAVE $currentMode session ($currentRoom) is already active. Resume or end it first.',
        );
      }
      if (!(await permissions(method: draft.method!, host: false))) {
        throw StateError('Required Android permissions were not granted.');
      }
      if (draft.role == SessionRole.host) {
        draft.inviteSecret = newSecret();
        _hostInvite = draft.inviteSecret;
      }
      if (draft.inviteSecret.isEmpty)
        throw StateError('Secure WAVE join invitation required');
      // Notification permission is optional for the room engine, but WAVE asks
      // before starting so the separate feature notification can be visible.
      try {
        final notificationStatus = await Permission.notification.status;
        if (!notificationStatus.isGranted) await Permission.notification.request();
      } catch (_) {}
      final next = await _api.invokeMapMethod<String, dynamic>('start', {
        'mode': modeName(draft.method!),
        'feature': draft.feature.name,
        'room': code,
        'invite': draft.inviteSecret,
        'host': draft.role == SessionRole.host,
        'approval': draft.joinApproval,
        'capacity': draft.maxParticipants,
        'name': draft.roomName,
        'displayName': draft.displayName,
        'sourceLanguage': draft.sourceLanguage,
        'targetLanguage': draft.targetLanguage,
        'volume': draft.volume,
      });
      if (next != null) {
        _state = next;
        notifyListeners();
      }
    } finally {
      _transitionBusy = false;
    }
  }

  Future<void> join({String? hostIp}) async {
    await _api.invokeMethod('join', {'ip': hostIp});
    await refresh();
  }

  Future<void> refresh() async {
    final data = await _api.invokeMapMethod<String, dynamic>('state');
    if (data != null) {
      _state = data;
      notifyListeners();
    }
  }

  Future<void> stop() async {
    if (_transitionBusy)
      throw StateError(
        'Network is still starting; finish that operation first.',
      );
    _transitionBusy = true;
    try {
      await WaveMediaPlayback.instance.stop();
      final data = await _api.invokeMapMethod<String, dynamic>('stop');
      _state = data ?? {'running': false, 'connected': 0};
      _hostInvite = null;
      notifyListeners();
    } finally {
      _transitionBusy = false;
    }
  }


  Future<bool> hasFloatingOverlayPermission() async =>
      await _systemControls.invokeMethod<bool>('hasPermission') ?? false;

  Future<void> requestFloatingOverlayPermission() =>
      _systemControls.invokeMethod<void>('requestPermission');

  Future<void> hideFloatingControls() =>
      _systemControls.invokeMethod<void>('hide');

  Future<bool> hasNotificationPermission() async =>
      await _systemControls.invokeMethod<bool>('hasNotificationPermission') ?? true;

  Future<void> requestNotificationPermission() =>
      _systemControls.invokeMethod<void>('requestNotificationPermission');

  Future<void> openBatteryOptimizationSettings() =>
      _systemControls.invokeMethod<void>('openBatterySettings');

  Future<void> openAppSettings() => _api.invokeMethod<void>('appSettings');
  Future<bool> wifiReady() async =>
      await _api.invokeMethod<bool>('wifiReady') ?? false;
  Future<bool> bluetoothReady() async =>
      await _api.invokeMethod<bool>('bluetoothReady') ?? false;
  /// Shared Host play/pause, separate from a receiver's individual state.
  /// For imported local media, call WaveMediaPlayback.play/pause instead so
  /// the actual Media3 source and this network state stay in lockstep.
  Future<void> roomPlayback(bool playing) async {
    if (!running || !hosting) throw StateError('Active Host room required');
    final next = await _api.invokeMapMethod<String, dynamic>(
      'roomPlayback',
      {'play': playing},
    );
    if (next != null) {
      _state = next;
      notifyListeners();
    }
  }

  Future<void> callRoomCommand(String command, {String? room}) async {
    final next = await _api.invokeMapMethod<String, dynamic>(
      command, room == null ? null : {'room': room},
    );
    if (next == null) throw StateError('Room audio command did not finish.');
    _state = next;
    notifyListeners();
  }

  Future<void> receiverPlayback(bool playing) async {
    final state = await _api.invokeMapMethod<String, dynamic>(
      'receiverPlayback',
      {'play': playing},
    );
    if (state != null) {
      _state = state;
      notifyListeners();
    }
  }

  /// Only translated caption text crosses the Flutter/native bridge.
  /// The native WAVE room transport authenticates and encrypts deliveries.
  Future<void> broadcastTranslatedCaption({
    required String language,
    required String text,
  }) async {
    if (!hosting || !running || currentFeature != 'translation') {
      throw StateError('Live Translation Host session required');
    }
    if (language != 'ta' && language != 'en') {
      throw ArgumentError('Unsupported language');
    }
    await _api.invokeMethod<void>('translationCaption', {
      'language': language,
      'text': text,
    });
  }

  Future<void> controlReceiver({
    required String peerId,
    required String action,
    int value = 100,
  }) async {
    if (!hosting) throw StateError('Host permission required');
    await _api.invokeMethod<void>('receiverControl', {
      'id': peerId,
      'action': action,
      'value': value.clamp(0, 100),
    });
    await refresh();
  }

  Future<List<Map<String, String>>> pairedBluetoothDevices({bool scan = false}) async {
    final result = await _api.invokeListMethod<dynamic>(scan ? 'scanDevices' : 'pairedDevices') ?? [];
    return result
        .whereType<Map>()
        .map((x) => x.map((k, v) => MapEntry(k.toString(), v.toString())))
        .toList();
  }

  Future<void> cancelBluetoothScan() => _api.invokeMethod<void>('cancelScan');
  Future<void> makeDiscoverable() => _api.invokeMethod<void>('discoverable');
  Future<void> connectBluetooth(String address) =>
      _api.invokeMethod<void>('connectBluetooth', {'address': address});
  Future<void> approve(String id, bool allow) =>
      _api.invokeMethod<void>('approve', {'id': id, 'allow': allow});
  Future<void> captureDeviceAudio() async {
    final method = TransferMethod.values.firstWhere(
      (m) => m.name == currentMode,
      orElse: () => TransferMethod.wifi,
    );
    if (!await permissions(method: method, host: true))
      throw StateError('Playback capture requires Android audio permission');
    await _api.invokeMethod<void>('captureDeviceAudio');
  }

  Future<void> internalMedia(bool enabled) async {
    await _api.invokeMethod<void>('internalMedia', {'enabled': enabled});
    await refresh();
  }

  Future<void> removePeer(String id, String room) =>
      _api.invokeMethod<void>('remove', {'id': id, 'room': room});

  Future<void> stopSharedAudio() async {
    final data = await _api.invokeMapMethod<String, dynamic>('stopSharedAudio');
    if (data != null) {
      _state = data;
      notifyListeners();
    }
  }

  Future<void> mic(bool enabled) async {
    if (enabled && hosting) {
      final method = TransferMethod.values.firstWhere(
        (m) => m.name == currentMode,
        orElse: () => TransferMethod.wifi,
      );
      if (!await permissions(method: method, host: true))
        throw StateError('Microphone permission not granted');
    }
    await _api.invokeMethod<void>('mic', {'enabled': enabled});
  }

  Future<void> volume(double value, {bool enabled = true}) =>
      _api.invokeMethod<void>('volume', {'enabled': enabled, 'volume': value});
  Future<bool> enableOpus(bool value) async =>
      await _api.invokeMethod<bool>('opus', {'enabled': value}) ?? false;
  Future<void> targetDelay(int ms) =>
      _api.invokeMethod<void>('targetDelay', {'milliseconds': ms});
  Future<void> openNetworkSettings(TransferMethod method) =>
      _api.invokeMethod<void>(
        method == TransferMethod.bluetooth
            ? 'bluetoothSettings'
            : method == TransferMethod.hotspot
            ? 'hotspotSettings'
            : 'wifiSettings',
      );

  @override
  void dispose() {
    _stream?.cancel();
    super.dispose();
  }
}
