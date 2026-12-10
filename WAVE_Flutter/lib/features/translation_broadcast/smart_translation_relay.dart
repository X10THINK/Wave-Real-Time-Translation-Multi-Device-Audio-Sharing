import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';
import 'dart:typed_data';

import 'package:pointycastle/export.dart';

/// One playback timeline for cloud delivery and local fallback.
class TranslationDelivery {
  TranslationDelivery({int Function()? elapsedMs})
      : _now = elapsedMs ?? (() => _clock.elapsedMilliseconds);

  static final _clock = Stopwatch()..start();
  final int Function() _now;
  final _retired = <String>{};
  String? _epoch;
  int _sequence = 0;
  int _lastDirect = 0;
  int _directRun = 0;
  bool usingRelay = false;

  bool get needsRelay => usingRelay || _now() - _lastDirect > 2000;

  void reset() {
    _retired.clear();
    _epoch = null;
    _sequence = 0;
    _lastDirect = _now();
    _directRun = 0;
    usingRelay = false;
  }

  bool accept(String epoch, int sequence, {required bool relayed}) {
    if (sequence <= 0 || _retired.contains(epoch)) return false;
    if (relayed && !needsRelay) return false;
    if (!relayed) {
      final now = _now();
      _directRun = now - _lastDirect <= 600 ? _directRun + 1 : 1;
      _lastDirect = now;
      if (_directRun >= 2) usingRelay = false;
    }
    if (epoch != _epoch) {
      if (_epoch != null) _retired.add(_epoch!);
      if (_retired.length > 32) _retired.remove(_retired.first);
      _epoch = epoch;
      _sequence = 0;
    }
    if (sequence <= _sequence) return false;
    _sequence = sequence;
    if (relayed) usingRelay = true;
    return true;
  }
}

class _Lease {
  _Lease(this.slot, this.key, this.expiresAt);
  final int slot;
  final Uint8List key;
  final int expiresAt;
}

class _Assembly {
  _Assembly(this.at, int count) : parts = List.filled(count, null);
  final int at;
  final List<Uint8List?> parts;
}

/// A short-lived, room-scoped LAN link. Only direct cloud frames are sent.
class SmartTranslationRelay {
  SmartTranslationRelay({required this.wantsRelay, required this.onFrame});

  final bool Function() wantsRelay;
  final void Function(Map<String, dynamic>) onFrame;
  static const _port = 41873;
  static const _chunkSize = 820;
  static const _maxParts = 8;
  final _random = Random.secure();
  final _clock = Stopwatch()..start();
  final _requests = <InternetAddress, int>{};
  final _pending = <String, _Assembly>{};
  RawDatagramSocket? _socket;
  Timer? _pulse;
  _Lease? _lease;
  InternetAddress? _broadcast;
  InternetAddress? _address;
  InternetAddress? _donor;
  int _prefix = 0;
  int _donorAt = 0;
  int _lastCloudAudio = -10000;
  int _generation = 0;
  int _gatewayClockOffsetMs = 0;

  int get _now => _clock.elapsedMilliseconds;
  bool get authorized => _lease != null && _now < _lease!.expiresAt;
  bool get available => authorized && _socket != null && _donor != null;

  Future<void> start(String address, String broadcast, int prefix) async {
    if (prefix < 1 || prefix > 30) return;
    final ip = InternetAddress.tryParse(address);
    final bcast = InternetAddress.tryParse(broadcast);
    if (ip?.type != InternetAddressType.IPv4 ||
        bcast?.type != InternetAddressType.IPv4) return;
    if (_address == ip && _socket != null && _prefix == prefix) return;
    _closeSocket();
    _address = ip;
    _broadcast = bcast;
    _prefix = prefix;
    final generation = _generation;
    try {
      final socket = await RawDatagramSocket.bind(InternetAddress.anyIPv4, _port);
      if (generation != _generation) {
        socket.close();
        return;
      }
      _socket = socket..broadcastEnabled = true;
      socket.listen((event) {
        if (event != RawSocketEvent.read) return;
        for (var i = 0; i < 8; i++) {
          final datagram = socket.receive();
          if (datagram == null) break;
          _receive(datagram);
        }
      }, onError: (Object _) {
        if (identical(_socket, socket)) _closeSocket();
      });
      _pulse = Timer.periodic(const Duration(milliseconds: 400), (_) => _discover());
    } on SocketException {
      // Discovery is optional and does not interrupt the cloud stream.
    }
  }

  void grant(int slot, String encoded, int validMs, int serverTimeMs) {
    if (slot < 0 || slot > 0xffffffff || validMs <= 0 || validMs > 30000) return;
    try {
      final key = base64Decode(encoded);
      if (key.length != 32) return;
      _gatewayClockOffsetMs = serverTimeMs - _now;
      _lease = _Lease(slot, key, _now + validMs);
    } on FormatException {
      clearLease();
    }
  }

  void clearLease() {
    _lease = null;
    _requests.clear();
    _pending.clear();
    _donor = null;
    _lastCloudAudio = -10000;
  }

  void _discover() {
    _requests.removeWhere((_, at) => _now - at > 1200);
    _pending.removeWhere((_, part) => _now - part.at > 350);
    if (!authorized || !wantsRelay()) {
      _donor = null;
      return;
    }
    if (_now - _donorAt > 850) _donor = null;
    final address = _donor ?? _broadcast;
    if (address != null) _send(Uint8List.fromList([0]), address);
  }

  void forwardCloud(Map<String, dynamic> packet) {
    if (!authorized || _socket == null) return;
    if (packet['type'] == 'audio_delta') _lastCloudAudio = _now;
    if (_requests.isEmpty) return;
    final sentAt = packet['relay_time_ms'];
    if (sentAt is! int || !_fresh(sentAt)) return;
    final bytes = utf8.encode(jsonEncode(packet));
    final count = (bytes.length + _chunkSize - 1) ~/ _chunkSize;
    if (count == 0 || count > _maxParts) return;
    final id = _random.nextInt(0x7fffffff);
    for (var i = 0; i < count; i++) {
      final start = i * _chunkSize;
      final end = min(start + _chunkSize, bytes.length);
      final frame = Uint8List(7 + end - start);
      frame[0] = 1;
      frame.buffer.asByteData().setUint32(1, id);
      frame[5] = i;
      frame[6] = count;
      frame.setRange(7, frame.length, bytes, start);
      final wire = _seal(frame);
      for (final peer in _requests.entries) {
        if (_now - peer.value <= 1200) _sendWire(wire, peer.key);
      }
    }
  }

  bool _fresh(int at) {
    final age = _gatewayClockOffsetMs + _now - at;
    return age >= -1500 && age <= 1500;
  }

  bool _sameLink(InternetAddress source) {
    final local = _address;
    if (local == null || local == source || source.type != InternetAddressType.IPv4) return false;
    final mask = (0xffffffff << (32 - _prefix)) & 0xffffffff;
    final from = ByteData.sublistView(source.rawAddress).getUint32(0);
    final here = ByteData.sublistView(local.rawAddress).getUint32(0);
    return (from & mask) == (here & mask);
  }

  Uint8List _crypt(bool encrypt, Uint8List nonce, Uint8List bytes) {
    final lease = _lease!;
    final scope = ByteData(4)..setUint32(0, lease.slot);
    final cipher = GCMBlockCipher(AESEngine())
      ..init(encrypt, AEADParameters(KeyParameter(lease.key), 128, nonce, scope.buffer.asUint8List()));
    return cipher.process(bytes);
  }

  Uint8List _seal(Uint8List frame) {
    final nonce = Uint8List.fromList(List.generate(12, (_) => _random.nextInt(256)));
    return Uint8List.fromList([...nonce, ..._crypt(true, nonce, frame)]);
  }

  void _send(Uint8List frame, InternetAddress peer) => _sendWire(_seal(frame), peer);

  void _sendWire(Uint8List frame, InternetAddress peer) {
    try { _socket?.send(frame, peer, _port); } on SocketException {
      // Unreachable peers expire and never block local playback.
    }
  }

  void _receive(Datagram datagram) {
    final wire = datagram.data;
    if (!authorized || !_sameLink(datagram.address) ||
        wire.length < 29 || wire.length > 855 || datagram.port != _port) return;
    try {
      final frame = _crypt(false, Uint8List.sublistView(wire, 0, 12),
          Uint8List.sublistView(wire, 12));
      if (frame.length == 1 && frame[0] == 0) {
        if (_now - _lastCloudAudio < 650 &&
            (_requests.containsKey(datagram.address) || _requests.length < 3)) {
          _requests[datagram.address] = _now;
        }
        return;
      }
      if (frame.length <= 7 || frame[0] != 1 || !wantsRelay() ||
          (_donor != null && _donor != datagram.address)) return;
      final count = frame[6];
      final index = frame[5];
      if (count > _maxParts || index >= count) return;
      final serial = ByteData.sublistView(frame).getUint32(1);
      final sender = datagram.address.address;
      final key = '$sender/$serial';
      if (_pending.length >= 16 && !_pending.containsKey(key)) {
        _pending.remove(_pending.keys.first);
      }
      final item = _pending.putIfAbsent(key, () => _Assembly(_now, count));
      if (item.parts.length != count || _now - item.at > 350) return;
      item.parts[index] = Uint8List.sublistView(frame, 7);
      if (item.parts.any((p) => p == null)) return;
      _pending.remove(key);
      final packet = jsonDecode(utf8.decode(item.parts.expand((p) => p!).toList()));
      if (packet is! Map<String, dynamic>) return;
      final at = packet['relay_time_ms'];
      if (at is! int || !_fresh(at)) return;
      _donor = datagram.address;
      _donorAt = _now;
      onFrame(packet);
    } on FormatException {
      return;
    } on InvalidCipherTextException {
      return;
    }
  }

  void _closeSocket() {
    _generation++;
    _pulse?.cancel();
    _socket?.close();
    _socket = null;
    _donor = null;
    _requests.clear();
    _pending.clear();
  }

  void close() {
    clearLease();
    _closeSocket();
  }
}
