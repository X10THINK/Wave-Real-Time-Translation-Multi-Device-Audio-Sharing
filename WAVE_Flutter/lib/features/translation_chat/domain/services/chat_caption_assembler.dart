import 'dart:convert';

/// Read-only observer of the FROZEN translated caption snapshots.
/// Never alters the existing translation gateway / session controller.
/// Creates small, bounded, non-duplicated Host-to-Receiver chat phrases.
class ChatCaptionAssembler {
  ChatCaptionAssembler({this.maximumUtf8Bytes = 300});

  final int maximumUtf8Bytes;
  String _lastSnapshot = '';
  String _pending = '';
  bool _hasGap = false;

  String get pending => _pending;
  bool get observedGap => _hasGap;

  void reset() {
    _lastSnapshot = '';
    _pending = '';
    _hasGap = false;
  }

  /// Existing caption provider emits cumulative text; never synthesize
  /// duplicate words by treating each update as an independent message.
  List<String> observe(String snapshot) {
    if (snapshot.isEmpty || snapshot == _lastSnapshot) return const [];
    String delta;
    if (_lastSnapshot.isEmpty || snapshot.startsWith(_lastSnapshot)) {
      delta = snapshot.substring(_lastSnapshot.length);
    } else {
      // Provider bounds UI snapshots to a rolling tail. Find overlap so
      // truncated left prefixes do not produce duplicate receiver speech.
      final maximum = snapshot.length < _lastSnapshot.length
          ? snapshot.length
          : _lastSnapshot.length;
      var overlap = 0;
      for (var size = maximum; size >= 8; size--) {
        if (snapshot.startsWith(
          _lastSnapshot.substring(_lastSnapshot.length - size),
        )) {
          overlap = size;
          break;
        }
      }
      if (overlap == 0) {
        // We cannot prove which words are new. Never invent a message.
        _lastSnapshot = snapshot;
        _pending = '';
        _hasGap = true;
        return const [];
      }
      delta = snapshot.substring(overlap);
    }
    _lastSnapshot = snapshot;
    _pending += delta;
    return _extract();
  }

  List<String> _extract() {
    final output = <String>[];
    while (_pending.trim().isNotEmpty) {
      int cut = -1;
      final punctuation = RegExp(r'[.!?;।。]\s*|\n+').firstMatch(_pending);
      if (punctuation != null) cut = punctuation.end;
      // Keep Bluetooth Audio Share captions small to protect the live audio queue.
      if (cut < 0 && _byteLength(_pending) > 230) {
        cut = _lastWhitespaceBeforeBytes(_pending, 230);
        if (cut <= 0) {
          _hasGap = true;
          break;
        }
      }
      if (cut < 0) break;
      // If long sentence exceeds limit, split at safe whitespace.
      final candidate = _pending.substring(0, cut);
      if (_byteLength(candidate) > maximumUtf8Bytes) {
        final smaller = _lastWhitespaceBeforeBytes(candidate, 230);
        if (smaller <= 0) {
          _hasGap = true;
          break;
        }
        cut = smaller;
      }
      final phrase = _pending.substring(0, cut).trim();
      _pending = _pending.substring(cut);
      if (phrase.isNotEmpty) output.add(phrase);
    }
    return output;
  }

  /// Flush the last complete paused utterance; only call after idle timeout.
  List<String> flushIdle() {
    if (_pending.trim().isEmpty) return const [];
    if (_byteLength(_pending) > maximumUtf8Bytes) return _extract();
    final phrase = _pending.trim();
    _pending = '';
    return [phrase];
  }

  static int _byteLength(String text) => utf8.encode(text).length;

  static int _lastWhitespaceBeforeBytes(String text, int limit) {
    var last = -1;
    for (var i = 0; i < text.length; i++) {
      if (_byteLength(text.substring(0, i + 1)) > limit) break;
      if (RegExp(r'\s').hasMatch(text[i])) last = i + 1;
    }
    return last;
  }
}
