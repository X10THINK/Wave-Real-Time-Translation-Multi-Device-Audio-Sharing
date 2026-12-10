import 'dart:async';
import 'dart:convert';
import 'dart:math';

import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../../translation/data/config/translation_configuration.dart';
import '../../../translation/data/providers/supabase_realtime_translation_provider.dart';
import '../../domain/entities/chat_message.dart';
import '../../domain/repositories/chat_message_repository.dart';

Map<String, dynamic> _toCacheJson(ChatMessage message) => {
  'client_message_id': message.clientMessageId,
  'room_id': message.roomId,
  'sender_role': message.senderRole,
  'language': message.language,
  'translated_text': message.text,
  'created_at': message.createdAt.toUtc().toIso8601String(),
  'delivery': message.delivery.name,
};

Map<String, dynamic> _toInsertJson(ChatMessage message) => {
  'client_message_id': message.clientMessageId,
  'room_id': message.roomId,
  'sender_role': message.senderRole,
  'language': message.language,
  'translated_text': message.text,
  'client_created_at': message.createdAt.toUtc().toIso8601String(),
};

ChatMessage? _fromJson(Map<String, dynamic> json, {bool serverRecord = false}) {
  final id = json['client_message_id']?.toString() ?? '';
  final roomId = json['room_id']?.toString() ?? '';
  final role = json['sender_role']?.toString() ?? '';
  final language = json['language']?.toString() ?? '';
  final text = json['translated_text']?.toString() ?? '';
  final rawTime = serverRecord
      ? json['client_created_at'] ?? json['created_at']
      : json['created_at'];
  final time = DateTime.tryParse(rawTime?.toString() ?? '');
  if (id.isEmpty ||
      roomId.isEmpty ||
      (role != 'host' && role != 'receiver') ||
      (language != 'ta' && language != 'en') ||
      text.trim().isEmpty ||
      time == null) {
    return null;
  }
  return ChatMessage(
    clientMessageId: id,
    roomId: roomId,
    senderRole: role,
    language: language,
    text: text,
    createdAt: time.toLocal(),
    delivery: serverRecord || json['delivery'] == 'delivered'
        ? ChatDeliveryState.delivered
        : ChatDeliveryState.pending,
  );
}

/// Durable, ordered chat outbox. It renders locally first, persists offline,
/// and retries idempotent Supabase inserts when connectivity returns.
class SupabaseChatMessageRepository implements ChatMessageRepository {
  SupabaseChatMessageRepository({
    required this.roomId,
    required this.localRole,
    required this.roomProof,
    Future<SupabaseClient> Function()? connectClient,
  }) : _connectClient = connectClient;

  final String roomId;
  final String localRole;
  final String roomProof;
  final Future<SupabaseClient> Function()? _connectClient;
  bool _authorizedForRoom = false;
  bool get authorizedForRoom => _authorizedForRoom;
  final StreamController<List<ChatMessage>> _changes =
      StreamController<List<ChatMessage>>.broadcast();
  final List<ChatMessage> _messages = [];
  final Random _random = Random.secure();
  SupabaseClient? _client;
  RealtimeChannel? _channel;
  Timer? _retryTimer;
  bool _closed = false;
  bool _syncing = false;
  bool _flushing = false;
  int _retryAttempt = 0;

  @override
  Stream<List<ChatMessage>> get changes => _changes.stream;
  @override
  List<ChatMessage> get messages => List.unmodifiable(_messages);
  String get _cacheKey => 'wave.chat.v2.$roomId';

  @override
  Future<void> initialize() async {
    await _loadCache();
    _emit();
    await _connectAndSync();
  }

  @override
  Future<void> enqueue({required String language, required String text}) async {
    final clean = text.trim();
    if (_closed || clean.isEmpty) return;
    final now = DateTime.now();
    final id =
        '${now.microsecondsSinceEpoch.toRadixString(36)}-'
        '${_random.nextInt(1 << 32).toRadixString(36)}';
    _merge(
      ChatMessage(
        clientMessageId: id,
        roomId: roomId,
        senderRole: localRole,
        language: language,
        text: clean,
        createdAt: now,
        delivery: ChatDeliveryState.pending,
      ),
    );
    await _persistAndEmit();
    unawaited(_flush());
  }

  @override
  Future<void> nudge() => _connectAndSync();

  Future<void> _loadCache() async {
    final prefs = await SharedPreferences.getInstance();
    if (_closed) return;
    final raw = prefs.getString(_cacheKey);
    if (raw == null || raw.isEmpty) return;
    try {
      final decoded = jsonDecode(raw);
      if (decoded is! List) return;
      for (final item in decoded.whereType<Map>()) {
        final message = _fromJson(Map<String, dynamic>.from(item));
        if (message != null && message.roomId == roomId) _merge(message);
      }
    } on Object {
      // A corrupt local cache must not block a live room.
    }
  }

  Future<void> _connectAndSync() async {
    if (_closed ||
        _syncing ||
        (_connectClient == null &&
            !WaveTranslationConfiguration.supabaseConfigured)) {
      return;
    }
    _syncing = true;
    try {
      final client =
          await (_connectClient?.call() ??
              SupabaseRealtimeTranslationProvider.ensureClient(
                supabaseUrl: WaveTranslationConfiguration.supabaseUrl,
                publishableKey:
                    WaveTranslationConfiguration.supabasePublishableKey,
              ));
      if (_closed) return;
      // Cloud chat is optional. The native audio/transport engine stays intact.
      // Gateway-mode participants need room membership without issuing AI tokens.
      final access = await client.functions.invoke(
        'translation-room-access',
        body: <String, String>{
          'room_id': roomId,
          'role': localRole,
          'room_proof': roomProof,
        },
      );
      if (_closed) return;
      if (access.status != 200) {
        throw StateError('Cloud room access not available (${access.status}).');
      }
      _authorizedForRoom = true;
      _client = client;
      _subscribe(client);
      final rows = await client
          .from('translation_messages')
          .select()
          .eq('room_id', roomId)
          .order('client_created_at')
          .limit(200);
      if (_closed) return;
      for (final row in rows) {
        final message = _fromJson(
          Map<String, dynamic>.from(row),
          serverRecord: true,
        );
        if (message != null) _merge(message);
      }
      _retryAttempt = 0;
      await _persistAndEmit();
    } on Object {
      _scheduleRetry();
      return;
    } finally {
      _syncing = false;
    }
    await _flush();
  }

  void _subscribe(SupabaseClient client) {
    if (_channel != null) return;
    final channel = client.channel('wave-chat-$roomId-$localRole');
    channel.onPostgresChanges(
      event: PostgresChangeEvent.insert,
      schema: 'public',
      table: 'translation_messages',
      filter: PostgresChangeFilter(
        type: PostgresChangeFilterType.eq,
        column: 'room_id',
        value: roomId,
      ),
      callback: (payload) {
        if (_closed) return;
        final message = _fromJson(payload.newRecord, serverRecord: true);
        if (message == null || message.roomId != roomId) return;
        _merge(message);
        unawaited(_persistAndEmit());
      },
    );
    channel.subscribe((status, [error]) {
      if (_closed) return;
      if (status == RealtimeSubscribeStatus.subscribed) {
        _retryAttempt = 0;
        unawaited(_flush());
      } else if (status == RealtimeSubscribeStatus.channelError ||
          status == RealtimeSubscribeStatus.timedOut) {
        _scheduleRetry();
      }
    });
    _channel = channel;
  }

  Future<void> _flush() async {
    final client = _client;
    if (_closed || _syncing || _flushing || client == null) return;
    _flushing = true;
    try {
      while (!_closed) {
        final pendingIndex = _messages.indexWhere(
          (message) =>
              message.senderRole == localRole &&
              message.delivery == ChatDeliveryState.pending,
        );
        if (pendingIndex < 0) return;
        final message = _messages[pendingIndex];
        try {
          await client
              .from('translation_messages')
              .insert(_toInsertJson(message));
        } on PostgrestException catch (error) {
          // PostgreSQL 23505 means a prior INSERT already committed.
          if (error.code != '23505') rethrow;
        }
        _merge(message.copyWith(delivery: ChatDeliveryState.delivered));
        _retryAttempt = 0;
        await _persistAndEmit();
      }
    } on Object {
      _scheduleRetry();
    } finally {
      _flushing = false;
    }
  }

  void _merge(ChatMessage message) {
    final index = _messages.indexWhere(
      (item) => item.clientMessageId == message.clientMessageId,
    );
    if (index < 0) {
      _messages.add(message);
    } else if (message.delivery == ChatDeliveryState.delivered ||
        _messages[index].delivery != ChatDeliveryState.delivered) {
      _messages[index] = message;
    }
    _messages.sort((a, b) => a.createdAt.compareTo(b.createdAt));
    if (_messages.length > 200) {
      _messages.removeRange(0, _messages.length - 200);
    }
  }

  void _scheduleRetry() {
    if (_closed || _retryTimer?.isActive == true) return;
    final seconds = min(30, 1 << min(_retryAttempt++, 5));
    _retryTimer = Timer(Duration(seconds: seconds), _connectAndSync);
  }

  Future<void> _persistAndEmit() async {
    if (_closed) return;
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(
      _cacheKey,
      jsonEncode(_messages.map(_toCacheJson).toList()),
    );
    _emit();
  }

  void _emit() {
    if (!_closed) _changes.add(List.unmodifiable(_messages));
  }

  @override
  Future<void> close() async {
    if (_closed) return;
    _closed = true;
    _retryTimer?.cancel();
    final channel = _channel;
    if (channel != null && _client != null) {
      await _client!.removeChannel(channel);
    }
    await _changes.close();
  }
}
