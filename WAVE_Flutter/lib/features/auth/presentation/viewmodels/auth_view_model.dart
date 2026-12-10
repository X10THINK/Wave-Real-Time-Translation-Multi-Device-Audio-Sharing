import 'dart:async';

import 'package:flutter/foundation.dart';

import '../../domain/entities/wave_auth_user.dart';
import '../../domain/repositories/auth_repository.dart';

enum AuthStep { enterEmail, checkEmail }

enum AuthStatus { initializing, unauthenticated, guest, authenticated, error }

class AuthViewModel extends ChangeNotifier {
  AuthViewModel(this._repository) {
    _user = _repository.currentUser;
    _status = _statusFor(_user);
    _subscription = _repository.authStateChanges.listen((user) {
      _user = user;
      _status = _statusFor(user);
      _busy = false;
      _error = null;
      notifyListeners();
    });
  }

  AuthRepository _repository;
  StreamSubscription<WaveAuthUser?>? _subscription;
  WaveAuthUser? _user;
  bool _busy = false;
  bool _disposed = false;
  String? _error;
  String _email = '';
  AuthStep _step = AuthStep.enterEmail;
  AuthStatus _status = AuthStatus.initializing;

  WaveAuthUser? get user => _user;
  String? get userId => _user?.id;
  bool get authenticated => _user != null;
  bool get isGuest => _user?.isGuest ?? false;
  bool get hasFullAccount => authenticated && !isGuest;
  bool get busy => _busy;
  String? get error => _error;
  String get email => _email;
  AuthStep get step => _step;
  AuthStatus get status => _status;

  /// Replace the temporary unconfigured adapter after the optional cloud SDK
  /// initializes. Existing login screens remain subscribed to this view model.
  Future<void> useRepository(AuthRepository repository) async {
    if (identical(_repository, repository)) return;
    await _subscription?.cancel();
    if (_disposed) return;
    _repository = repository;
    _user = _repository.currentUser;
    _status = _statusFor(_user);
    _busy = false;
    _error = null;
    _subscription = _repository.authStateChanges.listen((user) {
      _user = user;
      _status = _statusFor(user);
      _busy = false;
      _error = null;
      notifyListeners();
    });
    notifyListeners();
  }

  Future<void> sendEmailLink(String value) async {
    final email = value.trim().toLowerCase();
    if (!_validEmail(email)) {
      _error = 'Enter a valid email address.';
      notifyListeners();
      return;
    }
    await _run(() async {
      await _repository.sendEmailOtp(email);
      _email = email;
      _step = AuthStep.checkEmail;
    });
  }

  Future<void> resendEmailLink() =>
      _run(() => _repository.sendEmailOtp(_email));

  Future<void> signInWithGoogle() => _run(_repository.signInWithGoogle);

  Future<void> continueAsGuest() => _run(() async {
    _user = await _repository.signInAsGuest();
    _status = AuthStatus.guest;
  });

  Future<void> leaveGuestMode() => _run(() async {
    await _repository.signOut();
    _user = null;
    _status = AuthStatus.unauthenticated;
    _step = AuthStep.enterEmail;
  });

  Future<void> signOut() => leaveGuestMode();

  void changeEmail() {
    if (_busy) return;
    _step = AuthStep.enterEmail;
    _error = null;
    notifyListeners();
  }

  Future<void> _run(Future<void> Function() action) async {
    if (_busy) return;
    _busy = true;
    _error = null;
    notifyListeners();
    try {
      await action();
    } on Object catch (error) {
      _error = _friendlyMessage(error);
      _status = AuthStatus.error;
    } finally {
      _busy = false;
      notifyListeners();
    }
  }

  bool _validEmail(String email) =>
      RegExp(r'^[^\s@]+@[^\s@]+\.[^\s@]+$').hasMatch(email);

  AuthStatus _statusFor(WaveAuthUser? user) => user == null
      ? AuthStatus.unauthenticated
      : user.isGuest
      ? AuthStatus.guest
      : AuthStatus.authenticated;

  String _friendlyMessage(Object error) {
    final message = error.toString().toLowerCase();
    if (message.contains('supabase auth not configured')) {
      return 'Sign-in is not available until Supabase is configured.';
    }
    if (message.contains('expired')) {
      return 'Sign-in link expired. Request a new link.';
    }
    if (message.contains('invalid') || message.contains('token')) {
      return 'Invalid sign-in link. Request a new link.';
    }
    if (message.contains('network') || message.contains('socket')) {
      return 'Network unavailable. Check your connection and retry.';
    }
    return 'Sign-in failed. Please try again.';
  }

  @override
  void dispose() {
    _disposed = true;
    unawaited(_subscription?.cancel());
    super.dispose();
  }
}
