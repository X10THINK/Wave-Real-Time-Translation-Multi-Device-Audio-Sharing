import 'dart:async';

import 'package:flutter/services.dart';

class WaveSharedMediaItem {
  const WaveSharedMediaItem({
    required this.uri,
    required this.name,
    required this.mimeType,
    required this.kind,
  });

  final String uri;
  final String name;
  final String mimeType;
  final String kind;

  bool get isVideo => kind == 'video';

  static WaveSharedMediaItem? fromMap(Object? value) {
    if (value is! Map) return null;
    final uri = (value['uri'] ?? '').toString();
    final kind = (value['kind'] ?? '').toString();
    if (uri.isEmpty || (kind != 'audio' && kind != 'video')) return null;
    return WaveSharedMediaItem(
      uri: uri,
      name: (value['name'] ?? 'Shared media').toString(),
      mimeType: (value['mimeType'] ?? '').toString(),
      kind: kind,
    );
  }
}

/// Receives Android Sharesheet ACTION_SEND content URIs without broad storage
/// access. Android retains the URI grant for the receiving WAVE package.
class WaveSharedMediaService {
  WaveSharedMediaService._();
  static final WaveSharedMediaService instance = WaveSharedMediaService._();

  static const MethodChannel _channel = MethodChannel('wave.share/intent');
  final StreamController<WaveSharedMediaItem> _events =
      StreamController<WaveSharedMediaItem>.broadcast();
  bool _initialized = false;
  String? _lastUri;
  DateTime? _lastAt;

  Stream<WaveSharedMediaItem> get events => _events.stream;

  Future<void> initialize() async {
    if (_initialized) return;
    _initialized = true;
    _channel.setMethodCallHandler((call) async {
      if (call.method == 'onSharedMedia') _emit(call.arguments);
    });
    try {
      final pending = await _channel.invokeMethod<Object?>('getPendingSharedMedia');
      _emit(pending);
    } on PlatformException {
      // The Sharesheet entry point is optional on older or restricted devices.
    } on MissingPluginException {
      // Non-Android platforms simply do not expose this native channel.
    }
  }

  void _emit(Object? value) {
    final item = WaveSharedMediaItem.fromMap(value);
    if (item == null) return;
    final now = DateTime.now();
    if (_lastUri == item.uri &&
        _lastAt != null &&
        now.difference(_lastAt!) < const Duration(seconds: 2)) {
      return;
    }
    _lastUri = item.uri;
    _lastAt = now;
    _events.add(item);
  }
}
