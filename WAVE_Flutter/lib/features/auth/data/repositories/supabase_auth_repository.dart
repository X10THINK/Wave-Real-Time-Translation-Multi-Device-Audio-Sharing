import 'package:supabase_flutter/supabase_flutter.dart';

import '../../../../core/config/wave_supabase.dart';
import '../../domain/entities/wave_auth_user.dart';
import '../../domain/repositories/auth_repository.dart';

class SupabaseAuthRepository implements AuthRepository {
  static const redirectUrl = 'com.x10think.wave://login-callback/';

  SupabaseClient get _client => Supabase.instance.client;

  @override
  WaveAuthUser? get currentUser => _map(_client.auth.currentUser);

  @override
  Stream<WaveAuthUser?> get authStateChanges =>
      _client.auth.onAuthStateChange.map((state) => _map(state.session?.user));

  @override
  Future<WaveAuthUser> signInAsGuest() async {
    await WaveSupabase.client();
    final response = await _client.auth.signInAnonymously();
    final user = _map(response.user);
    if (user == null) {
      throw const AuthException('Guest session could not be created.');
    }
    return user;
  }

  @override
  Future<void> sendEmailOtp(String email) async {
    await WaveSupabase.client();
    await _client.auth.signInWithOtp(
      email: email,
      shouldCreateUser: true,
      emailRedirectTo: redirectUrl,
    );
  }

  @override
  Future<WaveAuthUser> verifyEmailOtp({
    required String email,
    required String otp,
  }) async {
    await WaveSupabase.client();
    final response = await _client.auth.verifyOTP(
      email: email,
      token: otp,
      type: OtpType.email,
    );
    final user = _map(response.user);
    if (user == null) throw const AuthException('OTP verification failed.');
    return user;
  }

  @override
  Future<void> signInWithGoogle() async {
    await WaveSupabase.client();
    final launched = await _client.auth.signInWithOAuth(
      OAuthProvider.google,
      redirectTo: redirectUrl,
      authScreenLaunchMode: LaunchMode.externalApplication,
    );
    if (!launched) {
      throw const AuthException('Could not open Google Sign-In.');
    }
  }

  @override
  Future<void> signOut() => _client.auth.signOut();

  WaveAuthUser? _map(User? user) {
    if (user == null) return null;
    return WaveAuthUser(
      id: user.id,
      email: user.email,
      isGuest: user.isAnonymous,
    );
  }
}
