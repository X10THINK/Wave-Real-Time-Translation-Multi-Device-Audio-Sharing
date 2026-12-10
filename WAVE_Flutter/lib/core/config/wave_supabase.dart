import 'package:supabase_flutter/supabase_flutter.dart';

import '../../features/translation/data/config/translation_configuration.dart';

abstract final class WaveSupabase {
  static Future<void>? _initialization;
  static bool _ready = false;
  /// True only after the SDK has initialized successfully.
  static bool get ready => _ready;

  static bool get configured =>
      Uri.tryParse(WaveTranslationConfiguration.supabaseUrl)?.scheme ==
          'https' &&
      WaveTranslationConfiguration.supabasePublishableKey.isNotEmpty;

  static Future<SupabaseClient> client() async {
    if (!configured) {
      throw StateError('Supabase is not configured for this build.');
    }
    _initialization ??= Supabase.initialize(
      url: WaveTranslationConfiguration.supabaseUrl,
      publishableKey: WaveTranslationConfiguration.supabasePublishableKey,
    );
    try {
      await _initialization;
      _ready = true;
      return Supabase.instance.client;
    } catch (_) {
      _ready = false;
      _initialization = null; // Allow retry after a transient startup failure.
      rethrow;
    }
  }
}
