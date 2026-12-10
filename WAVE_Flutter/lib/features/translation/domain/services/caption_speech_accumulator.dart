/// Coalesces caption snapshots/deltas into short TTS utterances without
/// repeatedly speaking the entire revised transcript.
class CaptionSpeechAccumulator {
  String _lastSnapshot = '';
  String _pending = '';

  String addSnapshot(String snapshot) {
    if (snapshot.isEmpty) return '';
    final delta = _lastSnapshot.isEmpty
        ? snapshot
        : snapshot.startsWith(_lastSnapshot)
            ? snapshot.substring(_lastSnapshot.length)
            : snapshot == _lastSnapshot
                ? ''
                : snapshot; // Provider revised/replaced the partial transcript.
    _lastSnapshot = snapshot;
    _append(delta);
    return delta;
  }

  void addDelta(String delta) => _append(delta);

  void _append(String delta) {
    if (delta.isEmpty) return;
    _pending += delta;
    if (_pending.length > 2400) {
      _pending = _pending.substring(_pending.length - 2400);
    }
  }

  String takePending() {
    final result = _pending.trim();
    _pending = '';
    return result;
  }

  void clearPending() => _pending = '';

  void reset() {
    _lastSnapshot = '';
    _pending = '';
  }
}
