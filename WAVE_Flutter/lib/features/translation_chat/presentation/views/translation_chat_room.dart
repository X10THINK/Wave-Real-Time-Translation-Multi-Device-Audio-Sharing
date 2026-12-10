import 'dart:async';
import 'dart:collection';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_tts/flutter_tts.dart';

import 'package:wave_flutter/core/native/wave_native.dart';
import 'package:wave_flutter/core/theme/wave_theme.dart';
import 'package:wave_flutter/core/ui/wave_widgets.dart';
import 'package:wave_flutter/domain/models/wave_session.dart';
import 'package:wave_flutter/features/translation/data/config/translation_configuration.dart';
import 'package:wave_flutter/features/translation/data/services/microphone_input.dart';
import 'package:wave_flutter/features/translation/data/services/voice_output.dart';
import 'package:wave_flutter/features/translation/domain/entities/translation_models.dart';
import 'package:wave_flutter/features/translation/domain/services/caption_speech_accumulator.dart';
import 'package:wave_flutter/features/translation/presentation/viewmodels/translation_session_view_model.dart';
import 'package:wave_flutter/features/translation_chat/data/repositories/supabase_chat_message_repository.dart';
import 'package:wave_flutter/features/translation_chat/domain/entities/chat_message.dart';
import 'package:wave_flutter/features/translation_chat/domain/services/chat_caption_assembler.dart';
import 'package:wave_flutter/features/translation_chat/domain/services/chat_duplex_route.dart';
import 'package:wave_flutter/features/translation_chat/domain/services/chat_link_status.dart';
import 'package:wave_flutter/features/translation_chat/presentation/viewmodels/translation_chat_view_model.dart';
import 'package:wave_flutter/state/wave_scope.dart';

class TranslationChatRoom extends StatefulWidget {
  const TranslationChatRoom({
    super.key,
    required this.roomId,
    required this.method,
    required this.role,
    required this.sourceLanguage,
    required this.targetLanguage,
    this.inviteCode,
    required this.roomProof,
    this.hostIp,
  });
  final String roomId;
  final TransferMethod method;
  final SessionRole role;
  final String sourceLanguage;
  final String targetLanguage;
  final String? inviteCode;
  final String roomProof;
  final String? hostIp;

  @override
  State<TranslationChatRoom> createState() => _TranslationChatRoomState();
}

class _Message {
  _Message({
    required this.id,
    required this.text,
    required this.incoming,
    required this.language,
    required this.timestamp,
    required this.delivery,
  });
  final String id;
  final String text;
  final bool incoming;
  final String language;
  final DateTime timestamp;
  final ChatDeliveryState delivery;
}

class _TranslationChatRoomState extends State<TranslationChatRoom> {
  final ChatCaptionAssembler _assembler = ChatCaptionAssembler();
  final List<_Message> _messages = [];
  final List<_Message> _nativeFallbackMessages = [];
  bool _cloudReplyAuthorized = false;
  final ScrollController _scroll = ScrollController();
  final FlutterTts _receiverTts = FlutterTts();
  final Queue<String> _speechQueue = Queue<String>();
  final CaptionSpeechAccumulator _incomingSpeech = CaptionSpeechAccumulator();
  Timer? _incomingSpeechDebounce;
  String _lastIncomingCaptionText = '';

  TranslationSessionViewModel? _translator;
  TranslationChatViewModel? _chatViewModel;
  SupabaseChatMessageRepository? _chatRepo;
  final Set<String> _spokenCloudReplies = <String>{};
  Timer? _phraseIdle;
  Timer? _translationRetry;
  Future<void> _broadcastTail = Future<void>.value();
  bool _consent = false;
  bool _receiverSpeech = false;
  bool _receiverSpeechBeforeMic = true;
  bool _speaking = false;
  bool _closing = false;
  bool _wantsTranslation = false;
  bool _allowPop = false;
  int _translationRetryAttempt = 0;
  int _incomingRevision = 0;
  String? _lastSegmentId;
  String _lastTranslated = '';
  String? _error;

  bool get isHost => widget.role == SessionRole.host;
  ChatDuplexRoute get direction =>
      ChatDuplexRoute(isHost: isHost, hostSource: widget.sourceLanguage);
  String get localSource => direction.localSource;
  String get localTarget => direction.localTarget;
  String get incomingLanguage => direction.incomingLanguage;
  ChatLinkStatus get link => ChatLinkStatus.fromNative(
    state: WaveNative.instance.state,
    roomId: widget.roomId,
    isHost: isHost,
  );
  bool get roomActive => link.phase != ChatLinkPhase.stopped;
  bool get connected => link.connected;
  // B's native transport permits translated captions from Host only.
  // Receiver MIC replies therefore need verified cloud membership.
  bool get canSpeak => connected && (isHost || _cloudReplyAuthorized);

  @override
  void initState() {
    super.initState();
    WaveNative.instance.addListener(_onNetworkChange);
    // Receivers speak incoming Host captions by default. Hosts stay silent to
    // avoid feeding their own translated voice back into the microphone.
    _receiverSpeech = !isHost;
    // Each verified peer owns one independent MIC->gateway pipeline.
    // Translation output is caption-only on the WAVE encrypted room link.
    final controller = TranslationSessionViewModel(
      microphone: RecordMicrophoneInput(),
      providerFactory: WaveTranslationConfiguration.create,
      voice: DeviceTranslatedVoiceOutput(),
      initialMockMode: WaveTranslationConfiguration.isDevelopmentMock,
    );
    controller.setSource(
      localSource == 'Tamil'
          ? TranslationLanguage.tamil
          : TranslationLanguage.english,
    );
    controller.setTarget(
      localTarget == 'Tamil'
          ? TranslationLanguage.tamil
          : TranslationLanguage.english,
    );
    // No simultaneous local playback + MIC to avoid feedback loops.
    controller.setVoiceEnabled(false);
    controller.configureCloudSession(
      roomId: widget.roomId,
      role: isHost ? 'host' : 'receiver',
      roomProof: widget.roomProof,
    );
    controller.addListener(_onLocalCaption);
    _translator = controller;
    unawaited(_initializeChatViewModel());
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _onNetworkChange();
    });
  }

  @override
  void dispose() {
    WaveNative.instance.removeListener(_onNetworkChange);
    _phraseIdle?.cancel();
    _translationRetry?.cancel();
    _incomingSpeechDebounce?.cancel();
    final chatViewModel = _chatViewModel;
    chatViewModel?.removeListener(_onChatMessagesChanged);
    chatViewModel?.dispose();
    final translator = _translator;
    if (translator != null) {
      translator.removeListener(_onLocalCaption);
      translator.dispose();
    }
    unawaited(_receiverTts.stop());
    _scroll.dispose();
    super.dispose();
  }

  void _onNetworkChange() {
    if (!mounted) return;
    if (!canSpeak && _translator?.active == true) {
      unawaited(_translator!.stop());
    }
    if (canSpeak) {
      unawaited(_chatViewModel?.reconnect());
      _scheduleTranslationRetry();
    }
    if (!roomActive) {
      _speechQueue.clear();
      _incomingSpeechDebounce?.cancel();
      _incomingSpeech.reset();
      unawaited(_receiverTts.stop());
    }
    _readIncomingCaption();
    setState(() {});
  }

  Future<void> _initializeChatViewModel() async {
    final role = isHost ? 'host' : 'receiver';
    final repo = SupabaseChatMessageRepository(
      roomId: widget.roomId,
      localRole: role,
      roomProof: widget.roomProof,
    );
    _chatRepo = repo;
    final viewModel = TranslationChatViewModel(
      repository: repo,
      localRole: role,
    );
    _chatViewModel = viewModel;
    viewModel.addListener(_onChatMessagesChanged);
    await viewModel.initialize();
    if (mounted) {
      setState(() => _cloudReplyAuthorized = repo.authorizedForRoom);
      _onNetworkChange();
    }
  }

  void _onChatMessagesChanged() {
    if (!mounted || _closing) return;
    final stored = _chatViewModel?.allMessages ?? const <ChatMessage>[];
    // B's native engine has no Receiver -> Host caption API. Read cloud
    // replies out loud on Host only when incoming voice playback is enabled.
    if (isHost && _receiverSpeech && _translator?.active != true) {
      for (final message in stored.where((m) => m.senderRole == 'receiver')) {
        if (_spokenCloudReplies.add(message.clientMessageId)) {
          _speechQueue.add(message.text);
          unawaited(_drainSpeech());
        }
      }
    }
    final fromStore = stored.map((message) => _Message(
      id: message.clientMessageId,
      text: message.text,
      incoming: message.senderRole != (isHost ? 'host' : 'receiver'),
      language: message.language == 'ta' ? 'Tamil' : 'English',
      timestamp: message.createdAt,
      delivery: message.delivery,
    )).toList();
    // Native LAN/Bluetooth captions still show even with no cloud account.
    // When Supabase later stores the same phrase, suppress its native duplicate.
    final nativeOnly = _nativeFallbackMessages.where((native) =>
      !fromStore.any((saved) =>
        saved.incoming == native.incoming &&
        saved.language == native.language &&
        saved.text == native.text &&
        saved.timestamp.difference(native.timestamp).inSeconds.abs() < 35
      )
    );
    final combined = <_Message>[...fromStore, ...nativeOnly]
      ..sort((a, b) => a.timestamp.compareTo(b.timestamp));
    setState(() {
      _cloudReplyAuthorized = _chatRepo?.authorizedForRoom == true;
      _messages
        ..clear()
        ..addAll(combined);
    });
    _scrollDown();
  }

  void _addNativeFallback(String text, String code, int revision) {
    if (text.trim().isEmpty) return;
    final id = 'local-native-$revision-$code';
    if (_nativeFallbackMessages.any((m) => m.id == id)) return;
    _nativeFallbackMessages.add(_Message(
      id: id,
      text: text,
      incoming: true,
      language: code == 'ta' ? 'Tamil' : 'English',
      timestamp: DateTime.now(),
      delivery: ChatDeliveryState.delivered,
    ));
    if (_nativeFallbackMessages.length > 100) {
      _nativeFallbackMessages.removeAt(0);
    }
    _onChatMessagesChanged();
  }

  void _onLocalCaption() {
    if (!mounted || _closing) return;
    final translator = _translator;
    final snapshot = translator?.latest;
    if (snapshot != null &&
        !snapshot.isMock &&
        snapshot.translated.isNotEmpty &&
        canSpeak) {
      if (snapshot.translated != _lastTranslated ||
          snapshot.id != _lastSegmentId) {
        // The non-realtime gateway emits a new segment ID per utterance.
        // Flush the prior segment and reset deduplication at that boundary.
        if (_lastSegmentId != null && snapshot.id != _lastSegmentId) {
          _phraseIdle?.cancel();
          for (final phrase in _assembler.flushIdle()) {
            _queueBroadcast(phrase);
          }
          _assembler.reset();
        }
        _lastSegmentId = snapshot.id;
        _lastTranslated = snapshot.translated;
        for (final phrase in _assembler.observe(snapshot.translated)) {
          _queueBroadcast(phrase);
        }
        _phraseIdle?.cancel();
        _phraseIdle = Timer(const Duration(milliseconds: 1200), () {
          if (!mounted || !canSpeak || _translator?.active != true) return;
          for (final phrase in _assembler.flushIdle()) {
            _queueBroadcast(phrase);
          }
        });
      }
    }
    if (translator?.status == AiSessionStatus.unavailable &&
        _wantsTranslation) {
      _scheduleTranslationRetry();
    }
    setState(() {});
  }

  void _queueBroadcast(String phrase) {
    if (phrase.trim().isEmpty) return;
    _broadcastTail = _broadcastTail
        .then((_) async {
          if (!mounted || _closing || !canSpeak) return;
          await _chatViewModel?.send(
            language: direction.outgoingCode,
            text: phrase,
          );
          // Preserve the existing encrypted native route as a low-latency
          // fallback. Supabase is the durable, retryable source of truth.
          try {
            if (isHost) {
              await WaveNative.instance.broadcastTranslatedCaption(
                language: direction.outgoingCode,
                text: phrase,
              );
            }
          } on Object {
            // A cloud-queued message must survive a temporary local-link gap.
          }
          if (mounted) setState(() => _error = null);
        })
        .catchError((Object _) {
          if (mounted)
            setState(
              () => _error =
                  'Chat phrase was not delivered. Check your WAVE connection.',
            );
        });
  }

  void _readIncomingCaption() {
    if (!connected) return;
    final caption = direction.read(
      WaveNative.instance.state,
      _incomingRevision,
    );
    if (caption == null) return;
    _incomingRevision = caption.revision;
    final text = caption.text;
    if (text.trim().isEmpty) return;
    if (caption.code != direction.incomingCode) {
      _error =
          'Incoming language does not match this room. '
          'Both phones must select the same Host speaking language.';
      return;
    }
    _lastIncomingCaptionText = text;
    final speechDelta = _incomingSpeech.addSnapshot(text);
    _addNativeFallback(text, caption.code, caption.revision);
    // The native caption is a low-latency signal. The durable Supabase row is
    // rendered by TranslationChatViewModel, preventing duplicate chat bubbles.
    // Never play TTS through a microphone that is recording cloud input.
    if (_receiverSpeech && _translator?.active != true && speechDelta.isNotEmpty) {
      _scheduleIncomingCaptionSpeech();
    } else if (!_receiverSpeech) {
      _incomingSpeech.clearPending();
    }
  }

  void _scheduleIncomingCaptionSpeech() {
    _incomingSpeechDebounce?.cancel();
    _incomingSpeechDebounce = Timer(const Duration(milliseconds: 420), () {
      _incomingSpeechDebounce = null;
      if (!_receiverSpeech || _translator?.active == true || !connected) {
        _incomingSpeech.clearPending();
        return;
      }
      final phrase = _incomingSpeech.takePending();
      if (phrase.isEmpty) return;
      // Bound spoken backlog: old captions are less useful than current live speech.
      while (_speechQueue.length >= 6) {
        _speechQueue.removeFirst();
      }
      _speechQueue.add(phrase);
      unawaited(_drainSpeech());
    });
  }

  void _scrollDown() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || !_scroll.hasClients) return;
      _scroll.animateTo(
        _scroll.position.maxScrollExtent,
        duration: const Duration(milliseconds: 230),
        curve: Curves.easeOut,
      );
    });
  }

  Future<void> _drainSpeech() async {
    if (_speaking || !_receiverSpeech || _translator?.active == true) return;
    _speaking = true;
    try {
      await _receiverTts.awaitSpeakCompletion(true);
      final locale = switch (incomingLanguage.toLowerCase()) {
        'tamil' => 'ta-IN',
        'sinhala' => 'si-LK',
        'english' => 'en-US',
        _ => 'en-US',
      };
      final dynamic available = await _receiverTts.isLanguageAvailable(locale);
      if (available != true && available != 1) {
        throw StateError('No Android TTS voice installed for $locale');
      }
      await _receiverTts.setLanguage(locale);
      await _receiverTts.setSpeechRate(0.48);
      while (_speechQueue.isNotEmpty &&
          _receiverSpeech &&
          connected &&
          _translator?.active != true &&
          !_closing) {
        final phrase = _speechQueue.removeFirst();
        await _receiverTts.speak(phrase);
      }
    } catch (_) {
      _speechQueue.clear();
      _incomingSpeech.clearPending();
      if (mounted)
        setState(
          () => _error =
              'Android voice unavailable. Install the selected language voice.',
        );
    } finally {
      _speaking = false;
    }
  }

  void _setReceiverVoice(bool enabled) {
    if (enabled && _translator?.active == true) return;
    setState(() => _receiverSpeech = enabled);
    if (!enabled) {
      _incomingSpeechDebounce?.cancel();
      _incomingSpeech.reset();
      _speechQueue.clear();
      unawaited(_receiverTts.stop());
    } else if (!isHost && _lastIncomingCaptionText.isNotEmpty) {
      _incomingSpeech.reset();
      _incomingSpeech.addSnapshot(_lastIncomingCaptionText);
      _scheduleIncomingCaptionSpeech();
    }
  }

  Future<void> _startTranslation() async {
    final translator = _translator;
    if (translator == null || !_consent || !canSpeak || _closing) return;
    if (!WaveTranslationConfiguration.configured) {
      setState(() => _error = 'Translation gateway is not configured.');
      return;
    }
    // Stop any device TTS before starting MIC capture.
    _receiverSpeechBeforeMic = _receiverSpeech;
    setState(() => _receiverSpeech = false);
    _incomingSpeechDebounce?.cancel();
    _incomingSpeech.reset();
    _speechQueue.clear();
    await _receiverTts.stop();
    _assembler.reset();
    _lastSegmentId = null;
    _lastTranslated = '';
    translator.setCloudConsentGiven(true);
    _wantsTranslation = true;
    _translationRetry?.cancel();
    try {
      await translator.start();
      _translationRetryAttempt = 0;
      await _chatViewModel?.reconnect();
      if (mounted) setState(() => _error = null);
    } catch (_) {
      _scheduleTranslationRetry();
      if (!isHost && _receiverSpeechBeforeMic && mounted) {
        setState(() => _receiverSpeech = true);
        if (_lastIncomingCaptionText.isNotEmpty) {
          _incomingSpeech.reset();
          _incomingSpeech.addSnapshot(_lastIncomingCaptionText);
          _scheduleIncomingCaptionSpeech();
        }
      }
      if (mounted)
        setState(
          () => _error =
              'Could not start translation. '
              'Check your gateway and microphone permission.',
        );
    }
  }

  Future<void> _stopTranslation() async {
    _wantsTranslation = false;
    _translationRetryAttempt = 0;
    _translationRetry?.cancel();
    _phraseIdle?.cancel();
    final translator = _translator;
    if (translator == null) return;
    for (final phrase in _assembler.flushIdle()) {
      _queueBroadcast(phrase);
    }
    await translator.stop();
    if (!isHost && _receiverSpeechBeforeMic && mounted) {
      setState(() => _receiverSpeech = true);
      if (_lastIncomingCaptionText.isNotEmpty) {
        _incomingSpeech.reset();
        _incomingSpeech.addSnapshot(_lastIncomingCaptionText);
        _scheduleIncomingCaptionSpeech();
      }
    }
  }

  void _scheduleTranslationRetry() {
    final translator = _translator;
    if (!_wantsTranslation ||
        !canSpeak ||
        _closing ||
        translator == null ||
        translator.active ||
        _translationRetry?.isActive == true) {
      return;
    }
    final delays = <int>[2, 4, 8, 15, 30];
    final delay = delays[_translationRetryAttempt.clamp(0, delays.length - 1)];
    _translationRetryAttempt++;
    _translationRetry = Timer(Duration(seconds: delay), () async {
      if (!mounted || !_wantsTranslation || !canSpeak || _closing) return;
      try {
        translator.setCloudConsentGiven(true);
        await translator.retry();
        _translationRetryAttempt = 0;
        await _chatViewModel?.reconnect();
        if (mounted) setState(() => _error = null);
      } on Object {
        if (mounted) {
          setState(() => _error = 'Network unstable. Waiting and retrying…');
        }
        _scheduleTranslationRetry();
      }
    });
  }

  Future<void> _leave() async {
    if (_closing) return;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        title: Text(
          isHost ? 'End translation room?' : 'Leave translation room?',
        ),
        content: const Text(
          'This will stop the existing WAVE local connection '
          'and end this translation chat.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(c, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(c, true),
            child: const Text('End session'),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;
    setState(() => _closing = true);
    try {
      await _stopTranslation();
      await _broadcastTail;
      await _receiverTts.stop();
      await WaveNative.instance.stop();
      if (!mounted) return;
      WaveScope.of(context).endSession(widget.roomId);
      setState(() => _allowPop = true);
      Navigator.of(context).pop();
    } catch (_) {
      if (mounted)
        setState(() {
          _closing = false;
          _error = 'Could not end room safely. Check network service.';
        });
    }
  }

  @override
  Widget build(BuildContext context) {
    final live = connected;
    final translator = _translator;
    return PopScope(
      canPop: _allowPop,
      onPopInvokedWithResult: (didPop, result) {
        if (!didPop && !_closing) unawaited(_leave());
      },
      child: Scaffold(
        appBar: AppBar(
          backgroundColor: const Color(0xFFE8FAFD),
          leading: IconButton(
            onPressed: _leave,
            icon: const Icon(Icons.arrow_back_rounded),
          ),
          title: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'Translation Chat · ${isHost ? 'Host' : 'Receiver'}',
                style: const TextStyle(
                  fontSize: 17,
                  fontWeight: FontWeight.w800,
                ),
              ),
              Text(
                widget.roomId,
                style: const TextStyle(fontSize: 12, color: WaveColors.muted),
              ),
            ],
          ),
          actions: [
            Padding(
              padding: const EdgeInsets.only(right: 16),
              child: Chip(
                avatar: Icon(
                  live ? Icons.circle : Icons.sync_problem,
                  size: 12,
                  color: live ? WaveColors.success : WaveColors.warning,
                ),
                label: Text(
                  live
                      ? 'Peer connected'
                      : roomActive
                      ? 'Waiting for peer'
                      : 'Room stopped',
                  style: const TextStyle(fontSize: 11),
                ),
              ),
            ),
          ],
        ),
        body: SafeArea(
          child: Column(
            children: [
              _roomSummary(),
              if (!live)
                _notice(
                  !roomActive
                      ? 'Room stopped. Return and create or join a new room.'
                      : isHost
                      ? 'Host room ready. Waiting for an authenticated receiver.'
                      : 'Waiting for authenticated Host connection. '
                            'Pairing alone does not verify a WAVE room.',
                ),
              if (!live &&
                  roomActive &&
                  !isHost &&
                  widget.method != TransferMethod.bluetooth)
                Align(
                  alignment: Alignment.centerRight,
                  child: TextButton.icon(
                    onPressed: _retryReceiverJoin,
                    icon: const Icon(Icons.refresh_rounded),
                    label: const Text('Retry Wi-Fi join'),
                  ),
                ),
              if (isHost && WaveNative.instance.pending.isNotEmpty)
                ...WaveNative.instance.pending.map(
                  (request) => Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 16,
                      vertical: 5,
                    ),
                    child: WaveGlassCard(
                      child: Row(
                        children: [
                          const Icon(
                            Icons.person_add_alt_1_rounded,
                            color: WaveColors.deepTeal,
                          ),
                          const SizedBox(width: 8),
                          Expanded(
                            child: Text(
                              (request['name'] ?? 'Receiver').toString(),
                            ),
                          ),
                          TextButton(
                            onPressed: () => WaveNative.instance.approve(
                              request['id'].toString(),
                              false,
                            ),
                            child: const Text('Reject'),
                          ),
                          FilledButton(
                            onPressed: () => WaveNative.instance.approve(
                              request['id'].toString(),
                              true,
                            ),
                            child: const Text('Approve'),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              if (!WaveTranslationConfiguration.configured)
                _notice('AI translation gateway is not configured in this build.'),
              if (!isHost && !_cloudReplyAuthorized)
                _notice('Two-way Receiver replies require Supabase sign-in, '
                    'the deployed translation-room-access function and '
                    'room authorization. Host captions still use the local link.'),
              if (_error != null) _notice(_error!, error: true),
              Expanded(child: _chatHistory()),
              _speakerComposer(translator),
            ],
          ),
        ),
      ),
    );
  }

  Future<void> _retryReceiverJoin() async {
    if (isHost ||
        !roomActive ||
        _closing ||
        widget.method == TransferMethod.bluetooth) {
      return;
    }
    try {
      await WaveNative.instance.join(hostIp: widget.hostIp);
      await WaveNative.instance.refresh();
    } catch (_) {
      if (mounted)
        setState(
          () => _error =
              'Could not retry LAN join. Check Wi-Fi and the Host room.',
        );
    }
  }

  Widget _roomSummary() => Container(
    padding: const EdgeInsets.fromLTRB(18, 12, 18, 12),
    decoration: const BoxDecoration(
      color: Color(0xFFE4F9F6),
      border: Border(bottom: BorderSide(color: Color(0xFFC8E8E3))),
    ),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            const Icon(Icons.lan_rounded, size: 19, color: WaveColors.deepTeal),
            const SizedBox(width: 8),
            Expanded(
              child: Text(
                '${widget.method.label} · '
                '$localSource → $localTarget',
                style: const TextStyle(
                  fontSize: 13,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ),
            if (isHost)
              Text(
                '${link.verifiedPeers} verified receiver(s)',
                style: const TextStyle(color: WaveColors.muted, fontSize: 11),
              ),
          ],
        ),
        if (isHost && widget.inviteCode != null) ...[
          const SizedBox(height: 8),
          Row(
            children: [
              const Expanded(
                child: Text(
                  'Invite available for verified receiver',
                  style: TextStyle(color: WaveColors.muted, fontSize: 11),
                ),
              ),
              TextButton.icon(
                onPressed: () async {
                  await Clipboard.setData(
                    ClipboardData(text: widget.inviteCode!),
                  );
                  if (mounted)
                    ScaffoldMessenger.of(context).showSnackBar(
                      const SnackBar(content: Text('Secure invite copied')),
                    );
                },
                icon: const Icon(Icons.copy, size: 16),
                label: const Text('Copy invite'),
              ),
            ],
          ),
        ],
      ],
    ),
  );

  Widget _notice(String text, {bool error = false}) => Container(
    width: double.infinity,
    margin: const EdgeInsets.fromLTRB(15, 8, 15, 0),
    padding: const EdgeInsets.all(11),
    decoration: BoxDecoration(
      color: error ? const Color(0xFFFFF0EE) : const Color(0xFFFFF7E5),
      borderRadius: BorderRadius.circular(12),
    ),
    child: Text(
      text,
      style: TextStyle(
        fontSize: 12,
        color: error ? WaveColors.danger : WaveColors.ink,
      ),
    ),
  );

  Widget _chatHistory() => ListView.builder(
    controller: _scroll,
    padding: const EdgeInsets.fromLTRB(16, 18, 16, 18),
    itemCount: _messages.length + 1,
    itemBuilder: (context, index) {
      if (index == 0) {
        return const Padding(
          padding: EdgeInsets.only(bottom: 24),
          child: Column(
            children: [
              Icon(
                Icons.lock_outline_rounded,
                color: WaveColors.deepTeal,
                size: 18,
              ),
              SizedBox(height: 8),
              Text(
                'WAVE secure room · translated chat is saved for offline viewing',
                textAlign: TextAlign.center,
                style: TextStyle(fontSize: 12, color: WaveColors.muted),
              ),
            ],
          ),
        );
      }
      final messageIndex = index - 1;
      final message = _messages[messageIndex];
      final showDay =
          messageIndex == 0 ||
          !_sameDay(_messages[messageIndex - 1].timestamp, message.timestamp);
      return Column(
        children: [
          if (showDay) _daySeparator(message.timestamp),
          _messageBubble(message),
        ],
      );
    },
  );

  bool _sameDay(DateTime first, DateTime second) =>
      first.year == second.year &&
      first.month == second.month &&
      first.day == second.day;

  Widget _daySeparator(DateTime timestamp) {
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    final day = DateTime(timestamp.year, timestamp.month, timestamp.day);
    final label = day == today
        ? 'Today'
        : day == today.subtract(const Duration(days: 1))
        ? 'Yesterday'
        : '${timestamp.day.toString().padLeft(2, '0')}/'
              '${timestamp.month.toString().padLeft(2, '0')}/${timestamp.year}';
    return Padding(
      padding: const EdgeInsets.only(bottom: 18),
      child: Row(
        children: [
          const Expanded(child: Divider(color: Color(0xFFD2E2DF))),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 10),
            child: Text(
              label,
              style: const TextStyle(fontSize: 11, color: WaveColors.muted),
            ),
          ),
          const Expanded(child: Divider(color: Color(0xFFD2E2DF))),
        ],
      ),
    );
  }

  Widget _messageBubble(_Message message) {
    final avatar = Container(
      width: 30,
      height: 30,
      decoration: BoxDecoration(
        color: message.incoming ? const Color(0xFFE7F1EF) : WaveColors.deepTeal,
        shape: BoxShape.circle,
        border: Border.all(color: const Color(0xFFD2EAE7)),
      ),
      child: Icon(
        message.incoming ? Icons.person_outline_rounded : Icons.person_rounded,
        size: 18,
        color: message.incoming ? WaveColors.deepTeal : Colors.white,
      ),
    );
    final bubble = Flexible(
      child: Container(
        constraints: const BoxConstraints(maxWidth: 360),
        padding: const EdgeInsets.fromLTRB(13, 10, 11, 7),
        decoration: BoxDecoration(
          color: message.incoming ? Colors.white : const Color(0xFFDDF8F4),
          borderRadius: BorderRadius.only(
            topLeft: const Radius.circular(15),
            topRight: const Radius.circular(15),
            bottomLeft: Radius.circular(message.incoming ? 3 : 15),
            bottomRight: Radius.circular(message.incoming ? 15 : 3),
          ),
          border: Border.all(color: const Color(0xFFD2EAE7)),
          boxShadow: const [
            BoxShadow(
              color: Color(0x0D004D45),
              blurRadius: 6,
              offset: Offset(0, 2),
            ),
          ],
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              message.incoming
                  ? '${isHost ? 'Receiver' : 'Host'} · ${message.language}'
                  : 'You · ${message.language}',
              style: const TextStyle(
                fontSize: 10,
                fontWeight: FontWeight.w700,
                color: WaveColors.deepTeal,
              ),
            ),
            const SizedBox(height: 4),
            Text(
              message.text,
              style: const TextStyle(
                fontSize: 15,
                color: WaveColors.ink,
                height: 1.3,
              ),
            ),
            const SizedBox(height: 3),
            Align(
              alignment: Alignment.centerRight,
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    TimeOfDay.fromDateTime(message.timestamp).format(context),
                    style: const TextStyle(
                      fontSize: 9,
                      color: WaveColors.muted,
                    ),
                  ),
                  if (!message.incoming) ...[
                    const SizedBox(width: 3),
                    Icon(
                      message.delivery == ChatDeliveryState.delivered
                          ? Icons.done_all_rounded
                          : Icons.schedule_rounded,
                      size: 13,
                      color: message.delivery == ChatDeliveryState.delivered
                          ? WaveColors.deepTeal
                          : WaveColors.muted,
                    ),
                  ],
                ],
              ),
            ),
          ],
        ),
      ),
    );
    return Padding(
      padding: const EdgeInsets.only(bottom: 14),
      child: Row(
        mainAxisAlignment: message.incoming
            ? MainAxisAlignment.start
            : MainAxisAlignment.end,
        crossAxisAlignment: CrossAxisAlignment.end,
        children: message.incoming
            ? [avatar, const SizedBox(width: 7), bubble]
            : [bubble, const SizedBox(width: 7), avatar],
      ),
    );
  }

  Widget _speakerComposer(TranslationSessionViewModel? translator) => Container(
    padding: const EdgeInsets.fromLTRB(16, 10, 16, 18),
    decoration: const BoxDecoration(
      color: Colors.white,
      border: Border(top: BorderSide(color: Color(0xFFE1EEEB))),
    ),
    child: Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        CheckboxListTile(
          dense: true,
          contentPadding: EdgeInsets.zero,
          value: _consent,
          onChanged: translator?.active == true
              ? null
              : (yes) {
                  setState(() => _consent = yes == true);
                  translator?.setCloudConsentGiven(yes == true);
                },
          title: const Text(
            'I consent to cloud microphone translation',
            style: TextStyle(fontSize: 12),
          ),
          subtitle: Text(
            WaveTranslationConfiguration.provider == 'gateway'
                ? 'Your $localSource speech uses the configured WAVE AI gateway. '
                  'Host captions travel on the WAVE local connection; '
                  'cloud chat sync needs a signed-in Supabase room.'
                : 'Your $localSource speech uses the configured realtime cloud '
                  'translation service. Secure room authorization is required.',
            style: const TextStyle(fontSize: 11),
          ),
        ),
        Row(
          children: [
            Expanded(
              child: FilledButton.icon(
                onPressed: _closing
                    ? null
                    : translator?.active == true
                    ? () => unawaited(_stopTranslation())
                    : _consent &&
                          canSpeak &&
                          WaveTranslationConfiguration.configured
                    ? () => unawaited(_startTranslation())
                    : null,
                icon: Icon(
                  translator?.active == true
                      ? Icons.stop_circle_outlined
                      : Icons.mic_rounded,
                ),
                label: Text(
                  translator?.active == true
                      ? 'Stop speaking'
                      : 'Start speaking ($localSource)',
                ),
              ),
            ),
            const SizedBox(width: 12),
            const Icon(Icons.translate_rounded, color: WaveColors.deepTeal),
          ],
        ),
        if (translator?.errorMessage != null)
          Padding(
            padding: const EdgeInsets.only(top: 8),
            child: Text(
              translator!.errorMessage!,
              style: const TextStyle(color: WaveColors.danger, fontSize: 12),
            ),
          ),
        SwitchListTile(
          contentPadding: EdgeInsets.zero,
          secondary: const Icon(
            Icons.record_voice_over_rounded,
            color: WaveColors.deepTeal,
          ),
          title: Text('Speak incoming $incomingLanguage captions'),
          subtitle: const Text(
            'Android device TTS (not AI voice). '
            'Disabled while your microphone is on.',
            style: TextStyle(fontSize: 11),
          ),
          value: _receiverSpeech,
          onChanged: translator?.active == true || _closing
              ? null
              : _setReceiverVoice,
        ),
        const Text(
          'Use headphones to reduce echo. The translating phone needs '
          'internet access to its configured AI gateway. Receiver microphone '
          'replies need authorized cloud chat; the frozen B native engine '
          'supports only Host-sent local captions.',
          style: TextStyle(fontSize: 11, color: WaveColors.muted),
        ),
      ],
    ),
  );
}
