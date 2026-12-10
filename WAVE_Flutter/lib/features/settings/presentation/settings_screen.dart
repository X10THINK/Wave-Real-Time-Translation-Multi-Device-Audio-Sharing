import '../../../core/native/wave_native.dart';
import '../../auth/presentation/state/auth_scope.dart';
import '../../auth/presentation/views/login_screen.dart' as live_auth;
import '../../auth/presentation/viewmodels/auth_view_model.dart';
import '../../auth/data/repositories/unconfigured_auth_repository.dart';
import '../../billing/presentation/billing_screens.dart';
import 'package:flutter/material.dart';
import '../../../core/ui/wave_widgets.dart';
import '../../../state/wave_scope.dart';
import '../../wave_call/wave_call_api.dart';
import 'display_customization_screen.dart';

class SettingsScreen extends StatefulWidget {
  const SettingsScreen({super.key});
  @override
  State<SettingsScreen> createState() => _SettingsScreenState();
}

class _SettingsScreenState extends State<SettingsScreen> {
  final _name = TextEditingController();
  String? _numberUser;
  Future<String?>? _assignedNumber;
  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final auth = AuthScope.maybeOf(context)?.notifier;
    final user = auth?.hasFullAccount == true ? auth?.userId : null;
    if (_numberUser != user) {
      _numberUser = user;
      _assignedNumber = user == null ? null : WaveCallApi().myNumber();
    }
  }
  bool _editingName = false;

  void _saveName() {
    if (!_editingName) return;
    final next = _name.text.trim();
    if (next.isEmpty || next.characters.length > 40) {
      waveToast(context, 'Enter a name between 1 and 40 characters.');
      return;
    }
    setState(() => _editingName = false);
    WaveScope.of(context).setName(next);
    waveToast(context, 'Saved to this device.');
  }

  @override
  void dispose() {
    _name.dispose();
    super.dispose();
  }

  Future<void> _openAccount(BuildContext context) async {
    final scope = AuthScope.maybeOf(context);
    final auth = scope?.notifier;
    if (auth == null) {
      // Defensive fallback for hosts that omit AuthScope; show the real
      // login UI with disabled actions instead of the old toast.
      final fallback = AuthViewModel(const UnconfiguredAuthRepository());
      try {
        await Navigator.of(context).push<void>(MaterialPageRoute<void>(
          builder: (loginContext) => live_auth.WaveLoginScreen(
            viewModel: fallback,
            onAuthenticated: () {
              if (loginContext.mounted) Navigator.of(loginContext).pop();
            },
          ),
        ));
      } finally {
        fallback.dispose();
      }
      return;
    }
    if (auth.hasFullAccount) {
      await showModalBottomSheet<void>(
        context: context,
        showDragHandle: true,
        backgroundColor: const Color(0xFFEAFEFF),
        builder: (sheet) => SafeArea(
          child: Padding(
            padding: const EdgeInsets.all(20),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                const WavePearlIcon(
                  icon: Icons.verified_user_rounded,
                  size: 60,
                ),
                const SizedBox(height: 10),
                const Text(
                  'WAVE Account',
                  style: TextStyle(fontSize: 20, fontWeight: FontWeight.w800),
                ),
                const SizedBox(height: 8),
                Text(
                  auth.user?.email ?? 'Signed in',
                  textAlign: TextAlign.center,
                ),
                const SizedBox(height: 18),
                WavePrimaryButton(
                  title: 'Sign out',
                  icon: Icons.logout_rounded,
                  onPressed: () async {
                    await auth.signOut();
                    if (sheet.mounted) Navigator.of(sheet).pop();
                  },
                ),
              ],
            ),
          ),
        ),
      );
      if (mounted) setState(() {});
      return;
    }
    await Navigator.of(context).push<void>(
      MaterialPageRoute<void>(
        builder: (loginContext) => live_auth.WaveLoginScreen(
          viewModel: auth,
          onAuthenticated: () {
            if (loginContext.mounted) Navigator.of(loginContext).pop();
          },
        ),
      ),
    );
    if (mounted) setState(() {});
  }

  @override
  Widget build(BuildContext context) {
    final state = WaveScope.of(context);
    final auth = AuthScope.maybeOf(context)?.notifier;
    return WavePage(
      title: 'Settings',
      subtitle: 'Your WAVE preferences',
      showMainTabs: true,
      mainTabIndex: 1,
      children: [
        WaveCapsulePanel(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const WaveLabel('Display Name'),
              if (_editingName) ...[
                TextField(
                  controller: _name,
                  autofocus: true,
                  textInputAction: TextInputAction.done,
                  textCapitalization: TextCapitalization.words,
                  scrollPadding: const EdgeInsets.only(bottom: 112),
                  decoration: const InputDecoration(labelText: 'Your name'),
                  onSubmitted: (_) => _saveName(),
                ),
                const SizedBox(height: 10),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    OutlinedButton(
                      onPressed: () => setState(() => _editingName = false),
                      child: const Text('Cancel'),
                    ),
                    FilledButton(
                      onPressed: _saveName,
                      child: const Text('Save'),
                    ),
                  ],
                ),
              ] else
                Row(
                  children: [
                    Expanded(
                      child: Padding(
                        padding: const EdgeInsets.symmetric(vertical: 10),
                        child: Text(state.displayName),
                      ),
                    ),
                    IconButton(
                      tooltip: 'Edit display name',
                      onPressed: () {
                        _name.value = TextEditingValue(
                          text: state.displayName,
                          selection: TextSelection.collapsed(
                            offset: state.displayName.length,
                          ),
                        );
                        setState(() => _editingName = true);
                      },
                      icon: const Icon(Icons.edit_outlined),
                    ),
                  ],
                ),
              if (_numberUser != null)
                FutureBuilder<String?>(key: ValueKey(_numberUser), future: _assignedNumber,
                  builder: (_, result) => result.hasData && result.data!.isNotEmpty
                    ? SelectableText('WAVE Call Number  ${result.data}')
                    : const SizedBox.shrink()),
            ],
          ),
        ),
        const SizedBox(height: 16),
        WaveCapsulePanel(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const WaveLabel('Default Translation Language'),
              DropdownButtonFormField<String>(
                initialValue: state.defaultLanguage,
                items: ['English', 'Tamil']
                    .map((s) => DropdownMenuItem(value: s, child: Text(s)))
                    .toList(),
                onChanged: (v) {
                  if (v != null) state.setLanguage(v);
                },
              ),
            ],
          ),
        ),
        const SizedBox(height: 16),
        WaveCapsulePanel(child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const WaveLabel('Default Audio Volume'),
              Slider(
                value: state.defaultVolume,
                onChanged: state.setVolume,
                activeColor: Theme.of(context).colorScheme.primary,
              ),
            ],
          ),
        ),
        const SizedBox(height: 16),
        WaveOptionTile(
          title: 'Display Customization',
          subtitle: 'Adjust colors, text and component size',
          icon: Icons.tune_rounded,
          onTap: () => Navigator.of(context).push<void>(
            MaterialPageRoute<void>(
              builder: (_) => const DisplayCustomizationScreen(),
            ),
          ),
        ),
        WaveOptionTile(
          title: 'My Account',
          subtitle: auth?.hasFullAccount == true
              ? (auth!.user?.email ?? 'Signed in to WAVE')
              : 'Google or Email sign-in and account creation',
          icon: Icons.person_outline_rounded,
          onTap: () => _openAccount(context),
        ),
        WaveOptionTile(
          title: 'Payments & Credits',
          subtitle: 'Translation plans, checkout and billing history',
          icon: Icons.account_balance_wallet_outlined,
          onTap: () => Navigator.push(
            context,
            MaterialPageRoute<void>(
              builder: (_) => const WaveBillingHomeScreen(),
            ),
          ),
        ),
        const SizedBox(height: 16),
        WaveOptionTile(
          title: 'Permissions',
          subtitle: 'Manage WAVE permissions in Android Settings',
          icon: Icons.security_rounded,
          onTap: () async {
            await WaveNative.instance.openAppSettings();
          },
        ),
        WaveOptionTile(
          title: 'Floating Quick Controls',
          subtitle: 'Allow WAVE controls to appear over other apps',
          icon: Icons.picture_in_picture_alt_rounded,
          onTap: () async {
            final allowed = await WaveNative.instance.hasFloatingOverlayPermission();
            if (!context.mounted) return;
            if (allowed) {
              waveToast(context, 'Floating controls permission is enabled.');
              return;
            }
            final enable = await showDialog<bool>(
              context: context,
              builder: (dialogContext) => AlertDialog(
                title: const Text('Enable Floating Quick Controls'),
                content: const Text(
                  'Android will open its special “Display over other apps” setting. '
                  'Allow WAVE if you want the movable Audio Share and WAVE Calls controls '
                  'to appear while another app is open. You can continue using WAVE notifications without this permission.',
                ),
                actions: [
                  TextButton(onPressed: () => Navigator.pop(dialogContext, false), child: const Text('Not now')),
                  FilledButton(onPressed: () => Navigator.pop(dialogContext, true), child: const Text('Open Settings')),
                ],
              ),
            );
            if (enable == true) await WaveNative.instance.requestFloatingOverlayPermission();
          },
        ),
        WaveOptionTile(
          title: 'Notification Permission',
          subtitle: 'Allow WAVE Audio Share, Translation and Calls notifications',
          icon: Icons.notifications_active_outlined,
          onTap: () async {
            final allowed = await WaveNative.instance.hasNotificationPermission();
            if (!context.mounted) return;
            if (allowed) {
              waveToast(context, 'WAVE notifications are allowed.');
            } else {
              await WaveNative.instance.requestNotificationPermission();
            }
          },
        ),
        WaveOptionTile(
          title: 'Battery & Background Settings',
          subtitle: 'Review Android battery restrictions for active sessions',
          icon: Icons.battery_saver_rounded,
          onTap: () async {
            await WaveNative.instance.openBatteryOptimizationSettings();
          },
        ),
        const Padding(
          padding: EdgeInsets.fromLTRB(8, 0, 8, 12),
          child: Text(
            'WAVE uses Android foreground services for active sessions. Battery exemptions are never enabled automatically. Floating controls use Android overlay permission and do not require an Accessibility Service.',
            style: TextStyle(fontSize: 12, color: Color(0xFF55647B), height: 1.45),
          ),
        ),
        WaveOptionTile(
          title: 'About WAVE',
          subtitle: 'WAVE Android local audio • Version 6.3.7+26',
          icon: Icons.info_outline_rounded,
          onTap: () => showAboutDialog(
            context: context,
            applicationName: 'WAVE',
            applicationVersion: '6.3.7+26 Source Edition',
            children: [
              const Text(
                'Local Audio Share supports Android Bluetooth and LAN transports. Live Translation AI/API is not configured. Network security and multi-device timing require further engineering validation.',
              ),
            ],
          ),
        ),
      ],
    );
  }
}
