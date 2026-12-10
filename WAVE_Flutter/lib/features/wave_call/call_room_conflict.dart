import 'package:flutter/material.dart';

import '../../core/native/wave_native.dart';
import '../translation_broadcast/translation_group_room_screen.dart';

enum CallRoomPhase { idle, pausing, calling, resumeAvailable, resuming, resumeFailed }

/// Serializes call audio ownership with room controls for either call direction.
class CallRoomConflict extends ChangeNotifier {
  CallRoomConflict._() {
    _native.addListener(_restoreFinishedHold);
  }
  static final instance = CallRoomConflict._();

  final _native = WaveNative.instance;
  CallRoomPhase phase = CallRoomPhase.idle;
  Object? _lease;
  String? _room;
  bool _translation = false;

  void _restoreFinishedHold() {
    if (phase != CallRoomPhase.idle || _lease != null ||
        _native.state['callRoomHeld'] != true ||
        _native.state['callOwnsRoomAudio'] == true) return;
    _room = _native.currentRoom;
    _translation = _native.currentFeature == 'translation';
    _phase(CallRoomPhase.resumeAvailable);
  }

  void _phase(CallRoomPhase next) {
    phase = next;
    notifyListeners();
  }

  Future<Object?> prepare(BuildContext context) async {
    if (phase != CallRoomPhase.idle) {
      throw StateError('Finish the call or resume the paused room first.');
    }
    final lease = Object();
    _lease = lease;
    _phase(CallRoomPhase.pausing);
    try {
      await _native.refresh();
      if (_native.running) {
        final id = _native.currentRoom;
        final translation = _native.currentFeature == 'translation';
        final feature = translation ? 'Live Translation' : 'Audio Share';
        final role = _native.hosting ? 'Host' : 'Receiver';
        if (!context.mounted) {
          await finish(lease);
          return null;
        }
        final proceed = await showDialog<bool>(
          context: context,
          builder: (dialog) => AlertDialog(
            title: Text('Pause $feature for this call?'),
            content: Text(
              'Your $role room stays open. The call uses your microphone and '
              'speaker. You can resume the same room after the call.',
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(dialog, false),
                child: const Text('Cancel'),
              ),
              FilledButton(
                onPressed: () => Navigator.pop(dialog, true),
                child: const Text('Pause and continue'),
              ),
            ],
          ),
        );
        if (proceed != true || !context.mounted) {
          await finish(lease);
          return null;
        }
        _room = id;
        _translation = translation;
        await _native.callRoomCommand('holdRoomForCall', room: id);
        if (translation) await TranslationGroupRoomScreen.holdRoomAudio(id);
      }
      _phase(CallRoomPhase.calling);
      return lease;
    } catch (_) {
      await finish(lease);
      rethrow;
    }
  }

  Future<void> finish(Object lease) async {
    if (!identical(_lease, lease)) return;
    _lease = null;
    final id = _room;
    if (id == null) {
      _phase(CallRoomPhase.idle);
      return;
    }
    try {
      await _native.callRoomCommand('roomCallEnded');
    } catch (_) {
      _phase(CallRoomPhase.resumeFailed);
      return;
    }
    if (_native.state['callRoomHeld'] != true) {
      if (_translation) TranslationGroupRoomScreen.allowRoomAudio(id);
      _room = null;
      _phase(CallRoomPhase.idle);
      return;
    }
    _phase(CallRoomPhase.resumeAvailable);
  }

  Future<void> resume() async {
    if (phase != CallRoomPhase.resumeAvailable &&
        phase != CallRoomPhase.resumeFailed) return;
    final id = _room;
    if (id == null) return;
    _phase(CallRoomPhase.resuming);
    try {
      await _native.callRoomCommand('roomCallEnded');
      if (_native.state['callRoomHeld'] == true) {
        await _native.callRoomCommand('resumeHeldRoom', room: id);
      }
      if (_translation) TranslationGroupRoomScreen.allowRoomAudio(id);
      _room = null;
      _phase(CallRoomPhase.idle);
    } catch (_) {
      _phase(CallRoomPhase.resumeFailed);
    }
  }
}

class ResumeCallRoomBanner extends StatelessWidget {
  const ResumeCallRoomBanner({super.key});

  @override
  Widget build(BuildContext context) {
    final manager = CallRoomConflict.instance;
    return ListenableBuilder(
      listenable: manager,
      builder: (context, _) {
        final phase = manager.phase;
        if (phase != CallRoomPhase.resumeAvailable &&
            phase != CallRoomPhase.resumeFailed &&
            phase != CallRoomPhase.resuming) return const SizedBox.shrink();
        return SafeArea(
          child: Padding(
            padding: const EdgeInsets.all(12),
            child: Material(
              elevation: 4,
              borderRadius: BorderRadius.circular(16),
              child: Padding(
                padding: const EdgeInsets.all(10),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    if (phase == CallRoomPhase.resumeFailed)
                      const Flexible(child: Text('Room could not resume.')),
                    FilledButton(
                      onPressed: phase == CallRoomPhase.resuming ? null : manager.resume,
                      child: Text(phase == CallRoomPhase.resuming
                          ? 'Resuming…' : 'Resume Session'),
                    ),
                  ],
                ),
              ),
            ),
          ),
        );
      },
    );
  }
}
