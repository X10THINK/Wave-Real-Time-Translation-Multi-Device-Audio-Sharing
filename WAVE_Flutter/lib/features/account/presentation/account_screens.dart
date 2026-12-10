import 'package:flutter/material.dart';

import '../../../core/theme/wave_theme.dart';
import '../../../core/ui/wave_commerce_widgets.dart';
import '../../../core/ui/wave_widgets.dart';

// Presentation-only account flows. No tokens, passwords or OTPs are stored.
// Authentication requires a real identity provider before release.

String? _requiredName(String? value) {
  final name = value?.trim() ?? '';
  if (name.isEmpty) return 'Enter your name.';
  if (name.length > 40) return 'Use 40 characters or fewer.';
  return null;
}

String? _emailCheck(String? value) {
  final email = value?.trim() ?? '';
  if (email.isEmpty) return 'Enter your email.';
  if (!RegExp(r'^[^@\s]+@[^@\s]+\.[^@\s]+$').hasMatch(email)) {
    return 'Enter a valid email address.';
  }
  return null;
}

String? _passwordCheck(String? value) {
  if ((value ?? '').isEmpty) return 'Enter your password.';
  if (value!.length < 8) return 'Use at least 8 characters.';
  return null;
}

const _authUnavailable =
    'This is a UI preview. A secure authentication provider has not been '
    'connected to this build. No account was created and no credentials '
    'were sent or saved.';

class WaveAccountScreen extends StatelessWidget {
  const WaveAccountScreen({super.key});

  @override
  Widget build(BuildContext context) => WavePage(
    title: 'My Account',
    children: [
      const WaveCommerceHero(
        eyebrow: 'Wave identity',
        title: 'Your WAVE account',
        description: 'One place for account access and translation billing.',
        icon: Icons.person_outline_rounded,
        status: 'Not signed in',
      ),
      const SizedBox(height: 18),
      WavePrimaryButton(
        title: 'Log in',
        icon: Icons.login_rounded,
        onPressed: () => waveCommerceOpen<void>(
          context, const WaveLoginScreen()),
      ),
      const SizedBox(height: 11),
      WavePrimaryButton(
        title: 'Create an account',
        outlined: true,
        icon: Icons.person_add_alt_1_rounded,
        onPressed: () => waveCommerceOpen<void>(
          context, const WaveSignUpScreen()),
      ),
      const SizedBox(height: 15),
      const WaveCommerceHeading(
        title: 'Account experience',
        explanation: 'This section demonstrates the intended account screens. '
          'A real account status, profile and secure sign-in will appear '
          'once authentication is configured.',
      ),
      WaveOptionTile(
        title: 'Profile preview',
        subtitle: 'View account details layout',
        icon: Icons.badge_outlined,
        onTap: () => waveCommerceOpen<void>(
          context, const WaveAccountProfilePreviewScreen()),
      ),
      WaveOptionTile(
        title: 'Verification preview',
        subtitle: 'View the six-digit verification layout',
        icon: Icons.verified_user_outlined,
        onTap: () => waveCommerceOpen<void>(
          context, const WaveVerifyEmailScreen()),
      ),
      const SizedBox(height: 7),
      const Row(children: [
        Expanded(child: Text('Authentication: not connected',
          style: TextStyle(fontSize: 12, color: WaveColors.muted))),
        WaveCommerceInfo(
          title: 'About account access',
          message: 'These pages do not authenticate a user, send an email, '
            'or persist passwords. The existing Audio Share and Live '
            'Translation session flows remain unchanged.',
        ),
      ]),
    ],
  );
}

class WaveLoginScreen extends StatefulWidget {
  const WaveLoginScreen({super.key});
  @override
  State<WaveLoginScreen> createState() => _WaveLoginScreenState();
}

class _WaveLoginScreenState extends State<WaveLoginScreen> {
  final form = GlobalKey<FormState>();
  final email = TextEditingController();
  final password = TextEditingController();
  bool showPassword = false;

  @override
  void dispose() {
    email.dispose();
    password.dispose();
    super.dispose();
  }

  void _submit() {
    if (form.currentState?.validate() != true) return;
    wavePreviewNotice(context,
      title: 'Sign-in not connected',
      message: 'The email and password fields were checked locally. '
        'No sign-in request was sent. Connect an authentication backend '
        'before enabling real login.',
    );
  }

  @override
  Widget build(BuildContext context) => WavePage(
    title: 'Log In',
    children: [
      const WaveCommerceHero(
        eyebrow: 'Welcome back',
        title: 'Good to see you.',
        description: 'Sign in to manage your WAVE identity and translation credits.',
        icon: Icons.lock_open_rounded,
      ),
      const SizedBox(height: 18),
      WaveCapsulePanel(child: Form(
        key: form,
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          const WaveCommerceHeading(title: 'Account credentials'),
          WaveCommerceField(
            controller: email,
            label: 'Email address',
            icon: Icons.alternate_email_rounded,
            keyboardType: TextInputType.emailAddress,
            autofillHints: const [AutofillHints.email],
            validator: _emailCheck,
          ),
          WaveCommerceField(
            controller: password,
            label: 'Password',
            icon: Icons.lock_outline_rounded,
            obscure: !showPassword,
            autofillHints: const [AutofillHints.password],
            textInputAction: TextInputAction.done,
            validator: (s) => (s ?? '').isEmpty ? 'Enter your password.' : null,
            suffix: IconButton(
              tooltip: showPassword ? 'Hide password' : 'Show password',
              onPressed: () => setState(() => showPassword = !showPassword),
              icon: Icon(showPassword
                ? Icons.visibility_off_outlined : Icons.visibility_outlined),
            ),
            onFieldSubmitted: (_) => _submit(),
          ),
          Align(alignment: Alignment.centerRight, child: TextButton(
            onPressed: () => waveCommerceOpen<void>(
              context, const WaveForgotPasswordScreen()),
            child: const Text('Forgot password?'),
          )),
          const SizedBox(height: 4),
          WavePrimaryButton(
            title: 'Continue to WAVE',
            icon: Icons.login_rounded,
            onPressed: _submit,
          ),
        ]),
      )),
      const SizedBox(height: 17),
      Center(child: Wrap(
        crossAxisAlignment: WrapCrossAlignment.center,
        alignment: WrapAlignment.center,
        children: [
          const Text('New to WAVE?', style: TextStyle(color: WaveColors.muted)),
          TextButton(
            onPressed: () => waveCommerceOpen<void>(
              context, const WaveSignUpScreen()),
            child: const Text('Create account'),
          ),
        ],
      )),
      const WaveCommerceInfo(
        title: 'UI preview',
        message: _authUnavailable,
      ),
    ],
  );
}

class WaveSignUpScreen extends StatefulWidget {
  const WaveSignUpScreen({super.key});
  @override
  State<WaveSignUpScreen> createState() => _WaveSignUpScreenState();
}

class _WaveSignUpScreenState extends State<WaveSignUpScreen> {
  final form = GlobalKey<FormState>();
  final name = TextEditingController();
  final email = TextEditingController();
  final password = TextEditingController();
  final confirm = TextEditingController();
  bool showPassword = false;

  @override
  void dispose() {
    name.dispose();
    email.dispose();
    password.dispose();
    confirm.dispose();
    super.dispose();
  }

  void _submit() {
    if (form.currentState?.validate() != true) return;
    wavePreviewNotice(context, title: 'Account creation preview',
      message: _authUnavailable);
  }

  @override
  Widget build(BuildContext context) => WavePage(
    title: 'Create Account',
    children: [
      const WaveCommerceHero(
        eyebrow: 'Join the wave',
        title: 'Make it yours.',
        description: 'Your account for paid translation features.',
        icon: Icons.person_add_alt_1_rounded,
      ),
      const SizedBox(height: 17),
      WaveCapsulePanel(child: Form(
        key: form,
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          WaveCommerceField(controller: name, label: 'Full name',
            icon: Icons.person_outline_rounded,
            autofillHints: const [AutofillHints.name], validator: _requiredName),
          WaveCommerceField(controller: email, label: 'Email address',
            icon: Icons.alternate_email_rounded,
            keyboardType: TextInputType.emailAddress,
            autofillHints: const [AutofillHints.email], validator: _emailCheck),
          WaveCommerceField(controller: password, label: 'Create password',
            icon: Icons.lock_outline_rounded,
            obscure: !showPassword,
            autofillHints: const [AutofillHints.newPassword],
            validator: _passwordCheck,
            suffix: IconButton(
              tooltip: showPassword ? 'Hide password' : 'Show password',
              onPressed: () => setState(() => showPassword = !showPassword),
              icon: Icon(showPassword
                ? Icons.visibility_off_outlined : Icons.visibility_outlined),
            )),
          WaveCommerceField(controller: confirm, label: 'Confirm password',
            icon: Icons.verified_user_outlined,
            obscure: !showPassword,
            textInputAction: TextInputAction.done,
            validator: (s) => s != password.text
              ? 'Passwords do not match.' : _passwordCheck(s),
            onFieldSubmitted: (_) => _submit()),
          WavePrimaryButton(
            title: 'Create account',
            icon: Icons.person_add_alt_1_rounded,
            onPressed: _submit,
          ),
        ]),
      )),
      const SizedBox(height: 10),
      Center(child: TextButton(
        onPressed: () => Navigator.maybePop(context),
        child: const Text('Already have an account? Go back'),
      )),
    ],
  );
}

class WaveForgotPasswordScreen extends StatefulWidget {
  const WaveForgotPasswordScreen({super.key});
  @override
  State<WaveForgotPasswordScreen> createState() => _WaveForgotPasswordState();
}

class _WaveForgotPasswordState extends State<WaveForgotPasswordScreen> {
  final form = GlobalKey<FormState>();
  final email = TextEditingController();

  @override
  void dispose() {
    email.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => WavePage(
    title: 'Reset Password',
    children: [
      const WaveCommerceHero(
        eyebrow: 'Account recovery',
        title: 'Reset access.',
        description: 'Use your email to recover your account.',
        icon: Icons.mark_email_read_outlined,
      ),
      const SizedBox(height: 18),
      WaveCapsulePanel(child: Form(
        key: form,
        child: Column(children: [
          WaveCommerceField(controller: email, label: 'Email address',
            icon: Icons.alternate_email_rounded,
            keyboardType: TextInputType.emailAddress,
            validator: _emailCheck,
            textInputAction: TextInputAction.done),
          WavePrimaryButton(
            title: 'Send reset link',
            icon: Icons.email_outlined,
            onPressed: () {
              if (form.currentState?.validate() != true) return;
              wavePreviewNotice(context,
                title: 'Email service not connected',
                message: 'No reset email was sent. Connect the identity '
                  'provider to enable password recovery.',
              );
            },
          ),
        ]),
      )),
      const SizedBox(height: 14),
      WaveOptionTile(
        title: 'Preview verification screen',
        subtitle: 'Design demo only — no code has been sent',
        icon: Icons.pin_outlined,
        onTap: () => waveCommerceOpen<void>(
          context, const WaveVerifyEmailScreen()),
      ),
    ],
  );
}

class WaveVerifyEmailScreen extends StatefulWidget {
  const WaveVerifyEmailScreen({super.key});
  @override
  State<WaveVerifyEmailScreen> createState() => _WaveVerifyEmailState();
}

class _WaveVerifyEmailState extends State<WaveVerifyEmailScreen> {
  final form = GlobalKey<FormState>();
  final code = TextEditingController();

  @override
  void dispose() {
    code.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => WavePage(
    title: 'Verify Email',
    children: [
      const WaveCommerceHero(
        eyebrow: 'Security check',
        title: 'Verify your email.',
        description: 'Six-digit verification screen preview.',
        icon: Icons.verified_user_outlined,
        status: 'Preview only',
      ),
      const SizedBox(height: 18),
      WaveCapsulePanel(child: Form(
        key: form,
        child: Column(children: [
          WaveCommerceField(controller: code, label: '6-digit code',
            hint: '000000', icon: Icons.pin_outlined,
            keyboardType: TextInputType.number,
            textInputAction: TextInputAction.done,
            maxLength: 6,
            validator: (s) => RegExp(r'^\d{6}$').hasMatch(s ?? '')
              ? null : 'Enter six digits.',
          ),
          WavePrimaryButton(
            title: 'Verify code',
            icon: Icons.verified_outlined,
            onPressed: () {
              if (form.currentState?.validate() != true) return;
              wavePreviewNotice(context, title: 'Verification not enabled',
                message: 'No OTP was issued or verified. '
                  'Connect a secure verification provider first.');
            },
          ),
          TextButton(onPressed: () => wavePreviewNotice(context,
            title: 'Resend unavailable',
            message: 'No verification message was sent. '
              'Email or SMS delivery is not configured.'),
            child: const Text('Resend code')),
        ]),
      )),
    ],
  );
}

class WaveAccountProfilePreviewScreen extends StatelessWidget {
  const WaveAccountProfilePreviewScreen({super.key});

  @override
  Widget build(BuildContext context) => WavePage(
    title: 'Profile Preview',
    children: [
      const WaveCommerceHero(
        eyebrow: 'Account layout preview',
        title: 'Your profile',
        description: 'Account details will appear here after secure sign-in.',
        icon: Icons.account_circle_outlined,
        status: 'Sample screen',
      ),
      const SizedBox(height: 17),
      const WaveCapsulePanel(child: Column(children: [
        WaveCommerceValueRow(label: 'Display name', value: '—'),
        Divider(),
        WaveCommerceValueRow(label: 'Email', value: '—'),
        Divider(),
        WaveCommerceValueRow(label: 'Email verified', value: '—'),
        Divider(),
        WaveCommerceValueRow(label: 'Account status', value: 'Not connected'),
      ])),
      const SizedBox(height: 15),
      WavePrimaryButton(title: 'Log in', onPressed: () =>
        waveCommerceOpen<void>(context, const WaveLoginScreen())),
    ],
  );
}
