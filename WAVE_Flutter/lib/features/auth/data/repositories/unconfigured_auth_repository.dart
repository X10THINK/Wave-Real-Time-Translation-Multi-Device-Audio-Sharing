import '../../domain/entities/wave_auth_user.dart';
import '../../domain/repositories/auth_repository.dart';

/// Maintains the login-screen route if a build deliberately has no
/// Supabase public configuration. It never pretends to authenticate.
class UnconfiguredAuthRepository implements AuthRepository {
  const UnconfiguredAuthRepository();

  StateError get _missing => StateError(
    'Supabase Auth not configured for this build. '
    'Add the public URL and publishable key before signing in.');

  @override
  WaveAuthUser? get currentUser => null;

  @override
  Stream<WaveAuthUser?> get authStateChanges =>
      const Stream<WaveAuthUser?>.empty();

  @override
  Future<WaveAuthUser> signInAsGuest() => Future.error(_missing);

  @override
  Future<void> sendEmailOtp(String email) => Future.error(_missing);

  @override
  Future<WaveAuthUser> verifyEmailOtp({
    required String email,
    required String otp,
  }) => Future.error(_missing);

  @override
  Future<void> signInWithGoogle() => Future.error(_missing);

  @override
  Future<void> signOut() async {}
}
