import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter_webrtc/flutter_webrtc.dart';
import 'package:http/http.dart' as http;
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../../../core/config/wave_supabase.dart';
import '../../domain/entities/translation_models.dart';
import '../../domain/repositories/translation_provider.dart';

/// Android WebRTC client for OpenAI's dedicated Realtime Translation API.
/// The permanent OpenAI key remains in Supabase Edge Function Secrets.
class SupabaseRealtimeTranslationProvider
    implements
        TranslationProvider,
        ProviderOwnsMicrophone,
        CloudTranslationSessionContext {
  SupabaseRealtimeTranslationProvider({
    required this.supabaseUrl,
    required this.publishableKey,
  });

  final String supabaseUrl;
  final String publishableKey;
  final StreamController<TranslationSegment> _segments =
      StreamController<TranslationSegment>.broadcast();

  RTCPeerConnection? _peer;
  RTCDataChannel? _events;
  MediaStream? _microphone;
  Timer? _disconnectGrace;
  String _roomId = '';
  String _role = '';
  String _roomProof = '';
  String _sourceText = '';
  String _translatedText = '';
  String _utteranceId = '';
  int _sequence = 0;
  bool _closed = false;
  bool _connectionFailureSignaled = false;

  @override
  bool get isMock => false;

  @override
  Stream<TranslationSegment> get segments => _segments.stream;

  @override
  void configureCloudSession({
    required String roomId,
    required String role,
    required String roomProof,
  }) {
    _roomId = roomId;
    _role = role;
    _roomProof = roomProof;
  }

  static Future<SupabaseClient> ensureClient({
    required String supabaseUrl,
    required String publishableKey,
  }) async {
    final client = await WaveSupabase.client();
    final user = client.auth.currentUser;
    if (client.auth.currentSession == null ||
        user == null ||
        user.isAnonymous) {
      throw const TranslationProviderFailure(
        'Sign in to WAVE before starting translation.',
      );
    }
    return client;
  }

  Future<SupabaseClient> _client() =>
      ensureClient(supabaseUrl: supabaseUrl, publishableKey: publishableKey);

  @override
  Future<void> connect({
    required TranslationLanguage source,
    required TranslationLanguage target,
  }) async {
    if (target == TranslationLanguage.tamil) {
      throw const TranslationProviderFailure(
        'Tamil voice output is not supported by the selected realtime provider. '
        'Use the WAVE segmented gateway (WAVE_AI_PROVIDER=gateway).',
      );
    }
    if (_closed) {
      throw const TranslationProviderFailure('Translation provider is closed.');
    }
    if (_roomId.isEmpty ||
        _roomProof.isEmpty ||
        (_role != 'host' && _role != 'receiver')) {
      throw const TranslationProviderFailure(
        'Secure WAVE room proof is unavailable. Rejoin using the full invite.',
      );
    }
    final client = await _client();
    final response = await client.functions.invoke(
      'openai-realtime-token',
      body: {
        'room_id': _roomId,
        'role': _role,
        'room_proof': _roomProof,
        'source_language': source.code,
        'target_language': target.code,
      },
    );
    if (response.status != 200 || response.data is! Map) {
      throw TranslationProviderFailure(
        _safeFunctionError(response.data, response.status),
      );
    }
    final payload = Map<String, dynamic>.from(response.data as Map);
    final clientSecret = payload['client_secret']?.toString() ?? '';
    if (clientSecret.isEmpty) {
      throw const TranslationProviderFailure(
        'Translation authorization returned no client credential.',
      );
    }

    try {
      final peer = await createPeerConnection(<String, dynamic>{});
      _peer = peer;
      final microphone = await navigator.mediaDevices.getUserMedia({
        'audio': {
          'echoCancellation': true,
          'noiseSuppression': true,
          'autoGainControl': true,
        },
        'video': false,
      });
      _microphone = microphone;
      for (final track in microphone.getAudioTracks()) {
        await peer.addTrack(track, microphone);
      }
      // Captions are the current milestone. Never play the translated remote
      // track back into the speaking phone and risk an echo loop.
      peer.onTrack = (event) {
        if (event.track.kind == 'audio') event.track.enabled = false;
      };
      final events = await peer.createDataChannel(
        'oai-events',
        RTCDataChannelInit(),
      );
      _events = events;
      events.onMessage = _onDataMessage;
      peer.onConnectionState = (state) {
        if (state == RTCPeerConnectionState.RTCPeerConnectionStateConnected ||
            state == RTCPeerConnectionState.RTCPeerConnectionStateConnecting) {
          _disconnectGrace?.cancel();
          _disconnectGrace = null;
          return;
        }
        if (state == RTCPeerConnectionState.RTCPeerConnectionStateFailed) {
          _signalConnectionFailure();
          return;
        }
        if (state ==
            RTCPeerConnectionState.RTCPeerConnectionStateDisconnected) {
          // Android radios commonly report a short DISCONNECTED transition
          // during ICE route changes. Treating it as fatal caused a receiver
          // reconnect storm and exhausted the token quota. Give ICE time to
          // recover; CONNECTED/CONNECTING above cancels this timer.
          _disconnectGrace?.cancel();
          _disconnectGrace = Timer(
            const Duration(seconds: 10),
            _signalConnectionFailure,
          );
        }
      };
      final offer = await peer.createOffer();
      await peer.setLocalDescription(offer);
      final sdp = (await peer.getLocalDescription())?.sdp ?? offer.sdp;
      if (sdp == null || sdp.isEmpty) {
        throw const TranslationProviderFailure(
          'Could not create WebRTC offer.',
        );
      }
      final answer = await http
          .post(
            Uri.parse('https://api.openai.com/v1/realtime/translations/calls'),
            headers: {
              'Authorization': 'Bearer $clientSecret',
              'Content-Type': 'application/sdp',
            },
            body: sdp,
          )
          .timeout(const Duration(seconds: 25));
      if (answer.statusCode < 200 || answer.statusCode >= 300) {
        throw const TranslationProviderFailure(
          'OpenAI rejected the translation connection.',
        );
      }
      await peer.setRemoteDescription(
        RTCSessionDescription(answer.body, 'answer'),
      );
    } on TranslationProviderFailure {
      rethrow;
    } on Object {
      await _disposeRtc();
      throw const TranslationProviderFailure(
        'Could not establish the secure translation media session.',
      );
    }
  }

  String _safeFunctionError(Object? data, int status) {
    if (data is Map) {
      final code = data['code']?.toString();
      if (code == 'openai_not_configured') {
        return 'OpenAI translation is not configured by the project owner.';
      }
      if (code == 'quota_exceeded') return 'Translation test quota reached.';
      if (code == 'room_forbidden') return 'Cloud room authorization failed.';
    }
    return status == 401
        ? 'Supabase sign-in expired. Restart translation.'
        : 'Supabase translation authorization failed.';
  }

  void _onDataMessage(RTCDataChannelMessage message) {
    if (message.isBinary || _segments.isClosed) return;
    try {
      final event = jsonDecode(message.text) as Map<String, dynamic>;
      final type = event['type']?.toString();
      if (type == 'session.input_transcript.delta') {
        _sourceText += event['delta']?.toString() ?? '';
      } else if (type == 'session.output_transcript.delta') {
        final delta = event['delta']?.toString() ?? '';
        if (delta.isEmpty) return;
        _utteranceId =
            event['item_id']?.toString() ??
            event['output_id']?.toString() ??
            _utteranceId;
        if (_utteranceId.isEmpty) _utteranceId = 'rt-${++_sequence}';
        _translatedText += delta;
        _emit();
      } else if (type == 'session.output_transcript.done') {
        final transcript = event['transcript']?.toString();
        if (transcript != null && transcript.isNotEmpty) {
          _translatedText = transcript;
          _emit();
        }
        _sourceText = '';
        _translatedText = '';
        _utteranceId = '';
      } else if (type == 'error') {
        _segments.addError(
          const TranslationProviderFailure(
            'OpenAI reported a translation session error.',
          ),
        );
      }
    } on Object {
      // Ignore unknown forward-compatible event shapes; never log content.
    }
  }

  void _emit() {
    _segments.add(
      TranslationSegment(
        id: _utteranceId,
        original: _sourceText,
        translated: _translatedText,
        receivedAt: DateTime.now(),
        isMock: false,
        captionOnly: true,
        streamingAudio: false,
      ),
    );
  }

  void _signalConnectionFailure() {
    if (_closed || _segments.isClosed || _connectionFailureSignaled) return;
    _connectionFailureSignaled = true;
    _segments.addError(
      const TranslationProviderFailure(
        'OpenAI translation connection was interrupted.',
      ),
    );
  }

  @override
  Future<void> sendMicrophonePcm(Uint8List data) async {
    // WebRTC owns the native microphone media track.
  }

  Future<void> _disposeRtc() async {
    _disconnectGrace?.cancel();
    _disconnectGrace = null;
    for (final track in _microphone?.getTracks() ?? <MediaStreamTrack>[]) {
      track.stop();
    }
    await _events?.close();
    await _peer?.close();
    await _microphone?.dispose();
    _events = null;
    _peer = null;
    _microphone = null;
  }

  @override
  Future<void> close() async {
    if (_closed) return;
    _closed = true;
    await _disposeRtc();
    await _segments.close();
  }
}
