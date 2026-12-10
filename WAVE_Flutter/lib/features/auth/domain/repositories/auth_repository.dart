import '../entities/wave_auth_user.dart';

abstract interface class AuthRepository {
  WaveAuthUser? get currentUser;
  Stream<WaveAuthUser?> get authStateChanges;

  Future<WaveAuthUser> signInAsGuest();
  Future<void> sendEmailOtp(String email);
  Future<WaveAuthUser> verifyEmailOtp({
    required String email,
    required String otp,
  });
  Future<void> signInWithGoogle();
  Future<void> signOut();
}
