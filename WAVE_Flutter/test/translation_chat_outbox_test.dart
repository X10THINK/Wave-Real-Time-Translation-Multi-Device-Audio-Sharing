import 'dart:async';
import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:wave_flutter/features/translation_chat/data/repositories/supabase_chat_message_repository.dart';
import 'package:wave_flutter/features/translation_chat/domain/entities/chat_message.dart';
import 'package:web_socket_channel/web_socket_channel.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test(
    'room sync sends cached pending replies without a realtime event',
    () async {
      SharedPreferences.setMockInitialValues({
        'wave.chat.v2.TEST-ROOM': jsonEncode([
          {
            'client_message_id': 'queued-reply',
            'room_id': 'TEST-ROOM',
            'sender_role': 'receiver',
            'language': 'ta',
            'translated_text': 'வணக்கம்',
            'created_at': '2026-11-22T00:00:00Z',
            'delivery': 'pending',
          },
        ]),
      });
      final inserts = <String>[];
      final socket = _IdleSocket();
      final client = SupabaseClient(
        'https://wave.test',
        'test-key',
        realtimeClientOptions: RealtimeClientOptions(
          timeout: const Duration(milliseconds: 50),
          transport: (_, _) => socket,
        ),
        httpClient: MockClient((request) async {
          const headers = {'content-type': 'application/json'};
          if (request.url.path.endsWith('/translation-room-access')) {
            return http.Response('{}', 200, headers: headers, request: request);
          }
          if (request.url.path.endsWith('/translation_messages')) {
            if (request.method == 'POST') {
              final payload = jsonDecode(request.body) as Map<String, dynamic>;
              inserts.add(payload['client_message_id'] as String);
              return http.Response('', 201, request: request);
            }
            return http.Response('[]', 200, headers: headers, request: request);
          }
          fail('Unexpected request: ${request.method} ${request.url}');
        }),
      );
      final repository = SupabaseChatMessageRepository(
        roomId: 'TEST-ROOM',
        localRole: 'receiver',
        roomProof: 'test-proof',
        connectClient: () async => client,
      );
      addTearDown(() async {
        await repository.close();
        await client.dispose();
        unawaited(socket.incoming.close());
      });

      await repository.initialize();

      expect(inserts, ['queued-reply']);
      expect(repository.messages.single.delivery, ChatDeliveryState.delivered);
    },
  );
}

class _IdleSocket extends Fake implements WebSocketChannel {
  final _IdleSink _sink = _IdleSink();
  final incoming = StreamController<Object>();

  @override
  Future<void> get ready => Future.value();

  @override
  Stream<dynamic> get stream => incoming.stream;

  @override
  WebSocketSink get sink => _sink;
}

class _IdleSink extends Fake implements WebSocketSink {
  @override
  void add(dynamic data) {}

  @override
  Future<void> close([int? closeCode, String? closeReason]) async {}
}
