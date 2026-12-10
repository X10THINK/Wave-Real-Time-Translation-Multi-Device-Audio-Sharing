import 'package:flutter/foundation.dart';
import 'package:wave_flutter/core/config/wave_public_auth_defaults.dart';
import '../../domain/repositories/translation_provider.dart';
import '../providers/gateway_translation_provider.dart';
import '../providers/supabase_realtime_translation_provider.dart';

/// Gemini credentials stay on the Python gateway. A debug session token is NOT
/// a production login/entitlement and must never be a permanent API secret.
abstract final class WaveTranslationConfiguration {
  static const endpoint = String.fromEnvironment('WAVE_AI_GATEWAY_URL');
  static const devToken = String.fromEnvironment('WAVE_AI_DEV_SESSION_TOKEN');
  static const allowPrivateDevWs = bool.fromEnvironment(
    'WAVE_AI_ALLOW_PRIVATE_DEV_WS',
    defaultValue: false,
  );
  static const provider = String.fromEnvironment(
    'WAVE_AI_PROVIDER',
    defaultValue: 'supabase',
  );
  static const supabaseUrl = String.fromEnvironment(
    'WAVE_SUPABASE_URL', defaultValue: WavePublicAuthDefaults.url);
  static const supabasePublishableKey = String.fromEnvironment(
    'WAVE_SUPABASE_PUBLISHABLE_KEY',
    defaultValue: WavePublicAuthDefaults.publishableKey,
  );

  static bool get supabaseConfigured =>
      Uri.tryParse(supabaseUrl)?.scheme == 'https' &&
      supabasePublishableKey.startsWith('sb_publishable_');

  static bool get isDevelopmentMock => kDebugMode && provider == 'mock';
  static bool get configured =>
      isDevelopmentMock ||
      (provider == 'supabase' &&
          supabaseConfigured) ||
      (provider == 'gateway' &&
          endpoint.isNotEmpty &&
          Uri.tryParse(endpoint)?.hasAuthority == true);

  static TranslationProvider create() {
    if (isDevelopmentMock) return MockTranslationProvider();
    if (provider == 'supabase') {
      if (!configured) {
        throw const TranslationProviderFailure(
          'Supabase translation is not configured in this build.',
        );
      }
      return SupabaseRealtimeTranslationProvider(
        supabaseUrl: supabaseUrl,
        publishableKey: supabasePublishableKey,
      );
    }
    if (provider != 'gateway' || !configured) {
      throw const TranslationProviderFailure(
        'Translation gateway unavailable. Configure WAVE_AI_GATEWAY_URL.',
      );
    }
    return GatewayTranslationProvider(
      endpoint: Uri.parse(endpoint),
      ephemeralSessionToken: kDebugMode ? devToken : '',
      allowInsecureDevLan: kDebugMode && allowPrivateDevWs,
    );
  }
}
