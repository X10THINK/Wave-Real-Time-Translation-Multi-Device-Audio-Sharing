import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:wave_flutter/core/config/wave_supabase.dart';

/// WAVE Calls is an opt-in, independent cloud calling feature.
/// It does not use/modify the existing WAVE native Audio Share transport.
class WaveCallApi {
  Future<SupabaseClient> _client() async {
    final client = await WaveSupabase.client();
    final user = client.auth.currentUser;
    if (user == null || user.isAnonymous) {
      throw StateError('Sign in with Google or Email to use WAVE Calls.');
    }
    return client;
  }

  Future<String> myNumber() async {
    final client = await _client();
    final value = await client.rpc('wave_call_get_number');
    final number = value?.toString() ?? '';
    if (!isValidWaveNumber(number)) {
      throw StateError('Unable to assign a secure WAVE number.');
    }
    return number;
  }

  Future<String> placeCall(String dialed) async {
    final number = dialed.replaceAll(RegExp(r'[\s-]'), '');
    if (!isValidWaveNumber(number)) {
      throw ArgumentError('Enter a valid 12-digit WAVE number.');
    }
    final client = await _client();
    final callId = await client.rpc(
      'wave_call_start', params: {'target_number': number});
    if (callId == null || callId.toString().isEmpty) {
      throw StateError('The call could not be started.');
    }
    return callId.toString();
  }

  /// Caller balance in seconds, shown as minutes in the dial and call UI.
  Future<int> remainingSeconds() async {
    final client = await _client();
    final value = await client.rpc('wave_call_get_time');
    return (value as num).toInt();
  }

  Future<String> placeTranslatedCall(
    String dialed, {
    required String myLanguage,
  }) async {
    if (!isValidWaveNumber(dialed)) {
      throw ArgumentError('Enter the full 12-digit WAVE number.');
    }
    if (!const {'ta', 'en', 'si'}.contains(myLanguage)) {
      throw ArgumentError('Unsupported caller language.');
    }
    final client = await _client();
    final value = await client.rpc('wave_call_start_translated', params: {
      'target_number': dialed,
      'source_language': myLanguage,
      // The receiver chooses their own listening language when answering.
      // This is only a safe initial DB value, not a caller-selected preference.
      'receiver_language': 'en',
    });
    if (value == null) throw StateError('Translated call failed.');
    return value.toString();
  }

  Future<void> setListeningLanguage(String callId, String language) async {
    final client = await _client();
    await client.rpc('wave_call_set_listening_language', params: {
      'call_uuid': callId,
      'target_language': language,
    });
  }

  /// Real, user-scoped recent calls. No sample history and no extra RPC.
  /// RLS on wave_call_sessions remains the final authorization boundary.
  Future<List<Map<String, dynamic>>> recentCalls() async {
    final client = await _client();
    final userId = client.auth.currentUser!.id;
    final rows = await client.from('wave_call_sessions')
        .select('id,caller_id,callee_id,state,created_at')
        .or('caller_id.eq.$userId,callee_id.eq.$userId')
        .order('created_at', ascending: false)
        .limit(30);
    final history = <Map<String, dynamic>>[];
    for (final row in rows) {
      final item = Map<String, dynamic>.from(row);
      try {
        item['peer_number'] = await peerNumber(item['id'].toString());
      } catch (_) {
        item['peer_number'] = 'Unknown WAVE Number';
      }
      history.add(item);
    }
    return history;
  }

  Future<Map<String, dynamic>?> incoming() async {
    final client = await _client();
    final userId = client.auth.currentUser!.id;
    final values = await client.from('wave_call_sessions')
        .select('id,caller_id,callee_id,state,created_at,expires_at,'
            'caller_language,callee_language,translated_mode')
        .eq('callee_id', userId)
        .eq('state', 'ringing')
        .order('created_at', ascending: false)
        .limit(1);
    if (values.isEmpty) return null;
    final row = Map<String, dynamic>.from(values.first);
    final expires = DateTime.tryParse(row['expires_at']?.toString() ?? '');
    if (expires != null && expires.isBefore(DateTime.now().toUtc())) {
      return null;
    }
    return row;
  }

  Future<Map<String, dynamic>> call(String id) async {
    final client = await _client();
    final row = await client.from('wave_call_sessions')
        .select('id,caller_id,callee_id,state,created_at,expires_at,'
            'caller_language,callee_language,translated_mode')
        .eq('id', id).single();
    return Map<String, dynamic>.from(row);
  }

  Future<String> peerNumber(String id) async {
    final client = await _client();
    final response = await client.rpc(
      'wave_call_peer_number', params: {'call_uuid': id});
    return response?.toString() ?? 'Unknown WAVE Number';
  }

  Future<String> action(String callId, String operation) async {
    final client = await _client();
    final result = await client.rpc('wave_call_action', params: {
      'call_uuid': callId, 'action_name': operation,
    });
    return result?.toString() ?? '';
  }

  Future<void> signal(
      String callId, String kind, Map<String, dynamic> payload) async {
    final client = await _client();
    await client.rpc('wave_call_signal', params: {
      'call_uuid': callId,
      'signal_kind': kind,
      'signal_payload': payload,
    });
  }

  Future<List<Map<String, dynamic>>> signals(String callId, int after) async {
    final client = await _client();
    final me = client.auth.currentUser!.id;
    final rows = await client.from('wave_call_signals')
        .select('id,kind,payload')
        .eq('call_id', callId)
        .eq('receiver_id', me)
        .gt('id', after)
        .order('id', ascending: true)
        .limit(100);
    return rows.map((e) => Map<String, dynamic>.from(e)).toList();
  }
}

/// The 12 digits are a public address, never an authentication secret.
bool isValidWaveNumber(String input) =>
    RegExp(r'^[1-9][0-9]{11}$').hasMatch(input);

