import 'dart:async';

import 'package:flutter_webrtc/flutter_webrtc.dart';

import 'wave_call_api.dart';

/// Standard WebRTC DTLS-SRTP audio. SDP/ICE only go through private Supabase
/// call signaling. Existing WAVE Audio Share native code is not involved.
class WaveCallMedia {
  WaveCallMedia({
    required this.api,
    required this.callId,
    required this.isCaller,
    required this.onState,
  });

  final WaveCallApi api;
  final String callId;
  final bool isCaller;
  final void Function(String) onState;

  static const _turnUrl = String.fromEnvironment('WAVE_TURN_URL');
  static const _turnUsername = String.fromEnvironment('WAVE_TURN_USERNAME');
  static const _turnCredential = String.fromEnvironment('WAVE_TURN_CREDENTIAL');

  RTCPeerConnection? _peer;
  MediaStream? _local;
  final RTCVideoRenderer remoteRenderer = RTCVideoRenderer();
  bool _rendererReady = false;
  bool get rendererReady => _rendererReady;
  bool _remoteDescriptionSet = false;
  bool _closed = false;
  bool muted = false;
  bool speakerOn = true;
  final List<RTCIceCandidate> _pending = [];

  Future<void> open() async {
    if (_closed || _peer != null) return;
    await remoteRenderer.initialize();
    _rendererReady = true;

    final iceServers = <Map<String, dynamic>>[
      {'urls': 'stun:stun.l.google.com:19302'},
      if (_turnUrl.isNotEmpty &&
          _turnUsername.isNotEmpty &&
          _turnCredential.isNotEmpty)
        {
          'urls': _turnUrl,
          'username': _turnUsername,
          'credential': _turnCredential,
        },
    ];
    _peer = await createPeerConnection({
      'iceServers': iceServers,
      'sdpSemantics': 'unified-plan',
    });

    _peer!.onIceCandidate = (candidate) {
      if (_closed || candidate.candidate == null) return;
      unawaited(api.signal(callId, 'ice', {
        'candidate': candidate.candidate,
        'sdpMid': candidate.sdpMid,
        'sdpMLineIndex': candidate.sdpMLineIndex,
      }).catchError((Object _) {
        if (!_closed) onState('Signaling temporarily unavailable');
      }));
    };
    _peer!.onTrack = (event) {
      if (_closed || event.streams.isEmpty) return;
      remoteRenderer.srcObject = event.streams.first;
    };
    _peer!.onConnectionState = (state) {
      if (_closed) return;
      final text = state.toString();
      if (text.endsWith('Connected')) {
        onState('Connected · Encrypted WebRTC audio');
      } else if (text.endsWith('Failed')) {
        onState('Peer connection failed · check internet / TURN server');
      } else if (text.endsWith('Disconnected')) {
        onState('Reconnecting');
      }
    };

    // Microphone is captured only for a caller's explicit dial or
    // the recipient's explicit Accept action.
    _local = await navigator.mediaDevices.getUserMedia({
      'audio': {
        'echoCancellation': true,
        'noiseSuppression': true,
        'autoGainControl': true,
      },
      'video': false,
    });
    for (final track in _local!.getAudioTracks()) {
      await _peer!.addTrack(track, _local!);
    }
    await Helper.setSpeakerphoneOn(true);
    onState('Preparing encrypted audio');
  }

  Future<void> offer() async {
    final pc = _peer;
    if (pc == null || _closed) throw StateError('Call audio is unavailable');
    final sdp = await pc.createOffer();
    await pc.setLocalDescription(sdp);
    await api.signal(callId, 'offer', {
      'sdp': sdp.sdp,
      'type': sdp.type,
    });
  }

  Future<void> receive(String kind, Map<String, dynamic> value) async {
    final pc = _peer;
    if (pc == null || _closed) return;
    if (kind == 'ice') {
      final candidateText = value['candidate']?.toString() ?? '';
      if (candidateText.isEmpty) return;
      final index = value['sdpMLineIndex'];
      final candidate = RTCIceCandidate(
        candidateText,
        value['sdpMid']?.toString(),
        index is int ? index : (index is num ? index.toInt() : null),
      );
      if (!_remoteDescriptionSet) {
        _pending.add(candidate);
      } else {
        await pc.addCandidate(candidate);
      }
      return;
    }
    if (kind == 'offer' && !isCaller && !_remoteDescriptionSet) {
      final sdp = value['sdp']?.toString();
      if (sdp == null || sdp.isEmpty) return;
      await pc.setRemoteDescription(RTCSessionDescription(sdp, 'offer'));
      _remoteDescriptionSet = true;
      await _flushCandidates();
      final answer = await pc.createAnswer();
      await pc.setLocalDescription(answer);
      await api.signal(callId, 'answer', {
        'sdp': answer.sdp,
        'type': answer.type,
      });
      onState('Connecting encrypted call');
    } else if (kind == 'answer' && isCaller && !_remoteDescriptionSet) {
      final sdp = value['sdp']?.toString();
      if (sdp == null || sdp.isEmpty) return;
      await pc.setRemoteDescription(RTCSessionDescription(sdp, 'answer'));
      _remoteDescriptionSet = true;
      await _flushCandidates();
      onState('Connecting encrypted call');
    }
  }

  Future<void> _flushCandidates() async {
    final pc = _peer;
    if (pc == null) return;
    for (final c in _pending) {
      await pc.addCandidate(c);
    }
    _pending.clear();
  }

  void setMuted(bool value) {
    muted = value;
    for (final track in _local?.getAudioTracks() ?? <MediaStreamTrack>[]) {
      track.enabled = !value;
    }
  }

  Future<void> setSpeaker(bool value) async {
    await Helper.setSpeakerphoneOn(value);
    speakerOn = value;
  }

  Future<void> close() async {
    if (_closed) return;
    _closed = true;
    for (final track in _local?.getTracks() ?? <MediaStreamTrack>[]) {
      track.stop();
    }
    await _peer?.close();
    await _peer?.dispose();
    await _local?.dispose();
    if (_rendererReady) {
      remoteRenderer.srcObject = null;
      await remoteRenderer.dispose();
    }
  }
}

