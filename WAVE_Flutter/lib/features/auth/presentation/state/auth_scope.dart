import 'package:flutter/widgets.dart';

import '../viewmodels/auth_view_model.dart';

class AuthScope extends InheritedNotifier<AuthViewModel> {
  const AuthScope({
    super.key,
    required AuthViewModel viewModel,
    required this.onGoogleSignInRequested,
    required this.onEmailSignInRequested,
    required this.onSignOutRequested,
    required super.child,
  }) : super(notifier: viewModel);

  final Future<void> Function() onGoogleSignInRequested;
  final Future<void> Function() onEmailSignInRequested;
  final Future<void> Function() onSignOutRequested;

  static AuthScope? maybeOf(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<AuthScope>();
}
