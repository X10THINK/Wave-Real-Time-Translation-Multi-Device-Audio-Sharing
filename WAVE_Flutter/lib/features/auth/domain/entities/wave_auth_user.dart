class WaveAuthUser {
  const WaveAuthUser({
    required this.id,
    required this.email,
    this.isGuest = false,
  });

  /// Supabase `auth.users.id`. This is the authenticated user's stable UUID.
  final String id;
  final String? email;
  final bool isGuest;
}
