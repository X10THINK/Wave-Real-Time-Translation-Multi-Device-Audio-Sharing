import 'package:flutter/material.dart';
import '../../../../core/config/wave_supabase.dart';

import '../../../../core/theme/wave_theme.dart';
import '../../../../core/ui/wave_background.dart';
import '../../../../core/ui/wave_widgets.dart';
import '../viewmodels/auth_view_model.dart';

class WaveLoginScreen extends StatefulWidget {
  const WaveLoginScreen({
    super.key,
    required this.viewModel,
    required this.onAuthenticated,
    this.forTranslation = false,
  });

  final AuthViewModel viewModel;
  final VoidCallback onAuthenticated;
  /// Guest access is never accepted as a paid/registered Translation identity.
  final bool forTranslation;

  @override
  State<WaveLoginScreen> createState() => _WaveLoginScreenState();
}

class _WaveLoginScreenState extends State<WaveLoginScreen> {
  final _email = TextEditingController();
  bool _forwarded = false;

  @override
  void initState() {
    super.initState();
    widget.viewModel.addListener(_onAuthChanged);
    _onAuthChanged();
  }

  void _onAuthChanged() {
    // Anonymous / Guest sessions are not registered WAVE accounts.
    if (!widget.viewModel.hasFullAccount || _forwarded) return;
    _forwarded = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) widget.onAuthenticated();
    });
  }

  @override
  void dispose() {
    widget.viewModel.removeListener(_onAuthChanged);
    _email.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    body: WaveBackground(
      child: SafeArea(
        child: Stack(
          children: [
            AnimatedBuilder(
          animation: widget.viewModel,
          builder: (context, _) => Center(
            child: SingleChildScrollView(
              padding: const EdgeInsets.all(24),
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 430),
                child: Column(
                  children: [
                    const WavePearlIcon(icon: Icons.waves_rounded, size: 76),
                    const SizedBox(height: 18),
                    Text(
                      'Welcome to WAVE',
                      textAlign: TextAlign.center,
                      style: Theme.of(context).textTheme.headlineMedium,
                    ),
                    const SizedBox(height: 8),
                    Text(
                      widget.forTranslation
                          ? 'Create an account or sign in to use Live Translate.'
                          : 'Sign in to keep your secure translation identity and conversations connected.',
                      textAlign: TextAlign.center,
                      style: const TextStyle(color: WaveColors.muted, height: 1.4),
                    ),
                    const SizedBox(height: 20),
                    if (!WaveSupabase.ready)
                      const Padding(
                        padding: EdgeInsets.symmetric(vertical: 8),
                        child: WaveNote(
                          'Sign-in is not yet available in this build. '
                          'The public Supabase project settings must be '
                          'configured. Audio Share is still free to use.',
                        ),
                      ),
                    const SizedBox(height: 8),
                    WaveGlassCard(
                      padding: const EdgeInsets.all(20),
                      child: widget.viewModel.step == AuthStep.enterEmail
                          ? _emailStep()
                          : _checkEmailStep(),
                    ),
                  ],
                ),
              ),
            ),
          ),
            ),
            Positioned(
              top: 4,
              left: 8,
              child: IconButton(
                tooltip: 'Back',
                icon: const Icon(Icons.arrow_back_ios_new_rounded),
                onPressed: () => Navigator.maybePop(context),
              ),
            ),
          ],
        ),
      ),
    ),
  );

  Widget _emailStep() => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      const Text(
        'Sign in or create account',
        style: TextStyle(
          color: WaveColors.ink,
          fontSize: 18,
          fontWeight: FontWeight.w800,
        ),
      ),
      const SizedBox(height: 16),
      OutlinedButton.icon(
        onPressed: widget.viewModel.busy || !WaveSupabase.ready
            ? null
            : widget.viewModel.signInWithGoogle,
        icon: const Text(
          'G',
          style: TextStyle(fontSize: 18, fontWeight: FontWeight.w900),
        ),
        label: const Text('Continue with Google'),
      ),
      const Padding(
        padding: EdgeInsets.symmetric(vertical: 18),
        child: Row(
          children: [
            Expanded(child: Divider()),
            Padding(
              padding: EdgeInsets.symmetric(horizontal: 10),
              child: Text('OR', style: TextStyle(color: WaveColors.muted)),
            ),
            Expanded(child: Divider()),
          ],
        ),
      ),
      TextField(
        controller: _email,
        enabled: !widget.viewModel.busy && WaveSupabase.configured,
        keyboardType: TextInputType.emailAddress,
        autofillHints: const [AutofillHints.email],
        textInputAction: TextInputAction.done,
        autocorrect: false,
        decoration: const InputDecoration(
          labelText: 'Email address',
          prefixIcon: Icon(Icons.email_outlined),
        ),
        onSubmitted: (_) => _sendEmailLink(),
      ),
      const SizedBox(height: 14),
      WavePrimaryButton(
        title: widget.viewModel.busy
            ? 'Sending sign-in link…'
            : 'Send sign-in link',
        icon: Icons.mark_email_read_outlined,
        onPressed: widget.viewModel.busy || !WaveSupabase.ready ? null : _sendEmailLink,
      ),
      const SizedBox(height: 10),
      // Free Audio Share does not require entering the account screen.
      // Guest sessions do not satisfy Live Translate authentication.
      const Text(
        'Audio Share works without an account. Live Translate requires Google or Email sign-in.',
        textAlign: TextAlign.center,
        style: TextStyle(fontSize: 11, color: WaveColors.muted, height: 1.35),
      ),
      _feedback(),
    ],
  );

  Widget _checkEmailStep() => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      const Center(
        child: WavePearlIcon(icon: Icons.mark_email_read_outlined, size: 62),
      ),
      const SizedBox(height: 16),
      const Text(
        'Check your email',
        textAlign: TextAlign.center,
        style: TextStyle(
          color: WaveColors.ink,
          fontSize: 18,
          fontWeight: FontWeight.w800,
        ),
      ),
      const SizedBox(height: 7),
      Text(
        'We sent a secure sign-in link to\n${widget.viewModel.email}',
        textAlign: TextAlign.center,
        style: const TextStyle(color: WaveColors.muted, height: 1.5),
      ),
      const SizedBox(height: 12),
      const Text(
        'Open the email and tap “Sign in”. WAVE will reopen and finish login automatically.',
        textAlign: TextAlign.center,
        style: TextStyle(color: WaveColors.ink, height: 1.45),
      ),
      const SizedBox(height: 20),
      WavePrimaryButton(
        title: widget.viewModel.busy ? 'Sending again…' : 'Resend sign-in link',
        icon: Icons.refresh_rounded,
        onPressed: widget.viewModel.busy
            ? null
            : widget.viewModel.resendEmailLink,
      ),
      TextButton(
        onPressed: widget.viewModel.busy ? null : widget.viewModel.changeEmail,
        child: const Text('Use a different email'),
      ),
      _feedback(),
    ],
  );

  Widget _feedback() {
    final error = widget.viewModel.error;
    if (error == null) return const SizedBox.shrink();
    return Padding(
      padding: const EdgeInsets.only(top: 12),
      child: Text(
        error,
        textAlign: TextAlign.center,
        style: const TextStyle(color: WaveColors.danger, fontSize: 12),
      ),
    );
  }

  void _sendEmailLink() {
    FocusScope.of(context).unfocus();
    widget.viewModel.sendEmailLink(_email.text);
  }
}
