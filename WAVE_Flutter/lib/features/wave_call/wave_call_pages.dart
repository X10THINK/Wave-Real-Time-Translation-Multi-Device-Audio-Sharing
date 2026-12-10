import 'dart:async';
import 'dart:convert';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:wave_flutter/core/native/wave_native.dart';
import 'package:wave_flutter/core/theme/wave_theme.dart';
import 'package:wave_flutter/core/ui/wave_background.dart';
import 'package:wave_flutter/core/ui/wave_widgets.dart';
import 'package:wave_flutter/domain/models/wave_session.dart';
import 'package:wave_flutter/features/auth/presentation/state/auth_scope.dart';
import 'package:wave_flutter/features/auth/presentation/views/login_screen.dart';
import 'package:wave_flutter/features/settings/presentation/settings_screen.dart';

import 'wave_call_api.dart';
import 'wave_call_translated_media.dart';
import 'call_room_conflict.dart';
import 'wave_call_ui.dart';

enum _CallView { dialer, history, contacts }

/// Calls is the left Home-shell tab. The three sketches are one retained
/// tab surface; session pages are pushed fullscreen as before.
class WaveCallDialPage extends StatefulWidget {
  const WaveCallDialPage({super.key, this.embedded = false, this.onBack});
  final bool embedded;
  final VoidCallback? onBack;

  @override
  State<WaveCallDialPage> createState() => _WaveCallDialPageState();
}

class _WaveCallDialPageState extends State<WaveCallDialPage> {
  static const _contactKey = 'wave_call_saved_contacts_v1';
  final WaveCallApi api = WaveCallApi();
  final TextEditingController number = TextEditingController();
  bool busy = false;
  String? ownNumber, error, historyError;
  int remainingSeconds = 0;
  String myLanguage = 'ta';
  _CallView view = _CallView.history;
  int? expandedContactIndex;
  bool loadingHistory = false;
  List<Map<String, dynamic>> recent = [];
  List<Map<String, String>> contacts = [];

  @override
  void initState() {
    super.initState();
    unawaited(_getNumber());
    unawaited(_loadContacts());
    // Calls opens on the reference's Call History dashboard.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted &&
          AuthScope.maybeOf(context)?.notifier?.hasFullAccount == true) {
        unawaited(_loadHistory());
      }
    });
  }

  Future<void> _getNumber() async {
    try {
      final assigned = await api.myNumber();
      final balance = await api.remainingSeconds();
      if (mounted) setState(() {
        ownNumber = assigned;
        remainingSeconds = balance;
        error = null;
      });
    } catch (_) {
      if (mounted) setState(() {
        ownNumber = null;
        remainingSeconds = 0;
      });
    }
  }

  Future<void> _dial() async {
    final dialed = number.text.replaceAll(RegExp(r'\D'), '');
    if (!isValidWaveNumber(dialed) || busy) {
      if (mounted) setState(() => error = 'Enter the full 12-digit WAVE number.');
      return;
    }
    setState(() { busy = true; error = null; });
    Object? lease;
    try {
      if (!WaveCallTranslatedMedia.configured) {
        throw StateError('FastAPI translated-call gateway is not deployed / '
            'WAVE_CALL_TRANSLATE_URL is missing from this APK.');
      }
      if (remainingSeconds <= 0) {
        throw StateError('No calling minutes. Add minutes to your WAVE Wallet.');
      }
      if (!mounted) return;
      lease = await CallRoomConflict.instance.prepare(context);
      if (lease == null || !mounted) return;
      final callId = await api.placeTranslatedCall(
        dialed,
        myLanguage: myLanguage,
      );
      if (!mounted) return;
      await Navigator.of(context).push<void>(MaterialPageRoute(
        builder: (_) => WaveCallSessionPage(
          callId: callId, isCaller: true, knownNumber: dialed,
          audioLease: lease,
        ),
      ));
      if (mounted) {
        await _getNumber();
        if (view == _CallView.history) await _loadHistory();
      }
    } catch (e) {
      if (mounted) setState(() => error = 'Could not start call: $e');
    } finally {
      if (lease != null) await CallRoomConflict.instance.finish(lease);
      if (mounted) setState(() => busy = false);
    }
  }

  Future<void> _ensureSignIn() async {
    final auth = AuthScope.maybeOf(context)?.notifier;
    if (auth == null) return;
    if (auth.hasFullAccount) {
      await _getNumber();
      return;
    }
    await Navigator.of(context).push<void>(MaterialPageRoute(
      builder: (ctx) => WaveLoginScreen(
        viewModel: auth,
        onAuthenticated: () {
          if (ctx.mounted) Navigator.of(ctx).pop();
        },
      ),
    ));
    if (mounted) {
      await _getNumber();
      if (view == _CallView.history) await _loadHistory();
    }
  }

  void _editDigits(String insert) {
    final value = number.value;
    final selection = value.selection;
    var start = selection.isValid ? selection.start : value.text.length;
    final end = selection.isValid ? selection.end : value.text.length;
    if (insert.isEmpty && start == end && start > 0) start--;
    final text = value.text.replaceRange(start, end, insert);
    if (text.length > 12) return;
    number.value = TextEditingValue(text: text,
        selection: TextSelection.collapsed(offset: start + insert.length));
    setState(() => error = null);
  }
  void _addDigit(String digit) => _editDigits(digit);
  void _deleteDigit() => _editDigits('');

  void _dialContact(String contactNumber) {
    if (!isValidWaveNumber(contactNumber)) {
      setState(() => error = 'Saved contact is not a 12-digit WAVE number.');
      return;
    }
    setState(() {
      number.text = contactNumber;
      view = _CallView.dialer;
      error = null;
    });
  }

  void _switch(_CallView next) {
    setState(() => view = next);
    if (next == _CallView.history) unawaited(_loadHistory());
  }

  Future<void> _loadHistory() async {
    if (loadingHistory) return;
    setState(() { loadingHistory = true; historyError = null; });
    try {
      final rows = await api.recentCalls();
      if (mounted) setState(() => recent = rows);
    } catch (e) {
      if (mounted) setState(() => historyError = 'Call history unavailable: $e');
    } finally {
      if (mounted) setState(() => loadingHistory = false);
    }
  }

  Future<void> _loadContacts() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final raw = prefs.getString(_contactKey);
      if (raw == null) return;
      final list = jsonDecode(raw);
      if (list is! List) return;
      if (!mounted) return;
      setState(() => contacts = list.whereType<Map>().map((entry) => {
        'name': entry['name']?.toString() ?? '',
        'number': entry['number']?.toString() ?? '',
      }).where((entry) => isValidWaveNumber(entry['number'] ?? '')).toList());
    } catch (_) {
      // Corrupt local preference must not affect calling or the rest of WAVE.
    }
  }

  Future<void> _saveContacts() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_contactKey, jsonEncode(contacts));
  }

  Future<void> _editContact([Map<String, String>? contact]) async {
    final name = TextEditingController(text: contact?['name'] ?? '');
    final value = TextEditingController(text: contact?['number'] ?? '');
    try {
      final updated = await showDialog<Map<String, String>>(
        context: context,
        builder: (dialogContext) => AlertDialog(
          title: Text(contact == null ? 'New WAVE Contact' : 'Edit Contact'),
          content: Column(mainAxisSize: MainAxisSize.min, children: [
            TextField(controller: name,
              textCapitalization: TextCapitalization.words,
              decoration: const InputDecoration(labelText: 'Name')),
            TextField(controller: value, maxLength: 12,
              inputFormatters: [FilteringTextInputFormatter.digitsOnly],
              keyboardType: TextInputType.number,
              decoration: const InputDecoration(
                labelText: '12-digit WAVE number', counterText: '')),
          ]),
          actions: [
            TextButton(onPressed: () => Navigator.pop(dialogContext),
              child: const Text('Cancel')),
            FilledButton(onPressed: () {
              final phone = value.text.trim();
              if (name.text.trim().isEmpty || !isValidWaveNumber(phone)) {
                ScaffoldMessenger.of(dialogContext).showSnackBar(const SnackBar(
                  content: Text('Enter a name and valid 12-digit WAVE number.')));
                return;
              }
              Navigator.pop(dialogContext,
                {'name': name.text.trim(), 'number': phone});
            }, child: const Text('Save')),
          ],
        ),
      );
      if (updated == null || !mounted) return;
      setState(() {
        if (contact != null) contacts.remove(contact);
        contacts.add(updated);
        contacts.sort((a, b) => (a['name'] ?? '')
            .toLowerCase().compareTo((b['name'] ?? '').toLowerCase()));
      });
      await _saveContacts();
    } finally {
      name.dispose(); value.dispose();
    }
  }

  Future<void> _copyNumber(String phone) async {
    await Clipboard.setData(ClipboardData(text: phone));
    if (mounted) ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
      content: Text('WAVE number copied — paste it into your sharing app.')));
  }

  void _showLanguages() {
    showModalBottomSheet<void>(
      context: context, showDragHandle: true,
      builder: (sheet) => StatefulBuilder(
        builder: (sheetContext, rebuild) => SafeArea(child: Padding(
          padding: const EdgeInsets.fromLTRB(22, 12, 22, 22),
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            const Text('Call Languages', style: TextStyle(
              color: WaveColors.ink, fontSize: 20,
              fontWeight: FontWeight.w800)),
            const SizedBox(height: 16),
            DropdownButtonFormField<String>(
              key: ValueKey('speaking-$myLanguage'),
              initialValue: myLanguage,
              decoration: const InputDecoration(
                labelText: 'My speaking language'),
              items: waveCallLanguageMenu(),
              onChanged: (v) {
                if (v != null) {
                  setState(() => myLanguage = v);
                  rebuild(() {});
                }
              },
            ),
            const SizedBox(height: 10),
            WavePrimaryButton(title: 'Done',
              onPressed: () => Navigator.pop(sheet)),
          ]),
        )),
      ),
    );
  }

  @override
  void dispose() {
    number.dispose();
    super.dispose();
  }

  void _openProfile() {
    Navigator.of(context).push<void>(MaterialPageRoute(
      builder: (_) => const SettingsScreen(),
    ));
  }

  String _historyTime(DateTime? date) {
    if (date == null) return '';
    final local = date.toLocal();
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    final dateOnly = DateTime(local.year, local.month, local.day);
    final label = dateOnly == today ? 'Today'
      : dateOnly == today.subtract(const Duration(days: 1)) ? 'Yesterday'
      : '${local.day}/${local.month}/${local.year}';
    final hour = local.hour % 12 == 0 ? 12 : local.hour % 12;
    final minute = local.minute.toString().padLeft(2, '0');
    return '$label, $hour:$minute ${local.hour < 12 ? 'AM' : 'PM'}';
  }

  @override
  Widget build(BuildContext context) {
    final auth = AuthScope.maybeOf(context)?.notifier;
    final signedIn = auth?.hasFullAccount == true;
    final content = Center(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 500),
        child: Padding(
          padding: EdgeInsets.fromLTRB(10, widget.embedded ? 10 : 17, 10, 4),
          child: Column(children: [
            _header(signedIn),
            const SizedBox(height: 18),
            Expanded(child: switch (view) {
              _CallView.dialer => _dialer(signedIn),
              _CallView.history => _history(signedIn),
              _CallView.contacts => _contactList(),
            }),
          ]),
        ),
      ),
    );
    if (widget.embedded) return content;
    return Scaffold(body: WaveBackground(child: SafeArea(child: content)));
  }

  Widget _header(bool signedIn) => Row(children: [
    WaveCallRoundAction(
      icon: Icons.arrow_back_ios_new_rounded,
      size: 54, tooltip: 'Back',
      onTap: view == _CallView.history
          ? (widget.onBack ?? () => Navigator.maybePop(context))
          : () => _switch(_CallView.history),
    ),
    const SizedBox(width: 8),
    Expanded(child: WaveCallPill(
      text: switch (view) {
        _CallView.dialer => 'Language',
        _CallView.history => 'Call History',
        _CallView.contacts => 'Contact',
      },
      icon: switch (view) {
        _CallView.dialer => Icons.language_rounded,
        _CallView.history => Icons.phone_callback_rounded,
        _CallView.contacts => Icons.people_outline_rounded,
      },
      center: true,
      onTap: view == _CallView.dialer ? _showLanguages : null,
    )),
    const SizedBox(width: 8),
    if (view == _CallView.history)
      WaveCallPill(text: 'Profile', compact: true,
        icon: Icons.person_rounded,
        onTap: signedIn ? _openProfile : _ensureSignIn)
    else
      WaveCallPill(
        text: signedIn
            ? formatWaveCallTime(remainingSeconds).replaceAll(' min', '')
            : '--:--',
        compact: true,
        onTap: signedIn ? _getNumber : _ensureSignIn,
      ),
  ]);

  /// Dec 1 aqua mock: large white dial circles with intentional open space
  /// between the number and the keypad; no duplicate navigation inside.
  Widget _dialer(bool signedIn) => LayoutBuilder(
    builder: (context, limits) {
      final size = math.min(75.0, math.min(
        limits.maxWidth / 4.1,
        math.max(54.0, (limits.maxHeight - 140) / 5.3),
      ));
      return SingleChildScrollView(
        child: ConstrainedBox(
          constraints: BoxConstraints(minHeight: limits.maxHeight),
          child: Column(children: [
            SizedBox(height: limits.maxHeight * .21),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 12),
              child: TextField(
                controller: number, keyboardType: TextInputType.none,
                textAlign: TextAlign.center,
                decoration: const InputDecoration(hintText: 'Enter number'),
                inputFormatters: [FilteringTextInputFormatter.digitsOnly,
                  LengthLimitingTextInputFormatter(12)],
                onChanged: (_) => setState(() => error = null),
              ),
            ),
            SizedBox(height: math.max(25, limits.maxHeight * .09)),
            for (final digits in const [
              ['1','2','3'], ['4','5','6'],
              ['7','8','9'], ['call','0','delete'],
            ]) Padding(
              padding: const EdgeInsets.only(bottom: 10),
              child: Row(mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                children: [for (final digit in digits)
                  _DialKey(
                    label: digit, size: size,
                    onTap: busy ? null : () {
                      if (digit == 'delete') _deleteDigit();
                      else if (digit == 'call') {
                        if (!signedIn) unawaited(_ensureSignIn());
                        else unawaited(_dial());
                      } else _addDigit(digit);
                    },
                  ),
                ],
              ),
            ),
            if (busy) const Padding(
              padding: EdgeInsets.symmetric(vertical: 6),
              child: CircularProgressIndicator.adaptive(),
            ),
            if (error != null)
              Padding(padding: const EdgeInsets.symmetric(
                horizontal: 12, vertical: 8),
                child: Text(error!, textAlign: TextAlign.center,
                  style: const TextStyle(color: WaveColors.danger,
                    fontWeight: FontWeight.w600, fontSize: 12))),
            if (!signedIn)
              TextButton.icon(onPressed: _ensureSignIn,
                icon: const Icon(Icons.login_rounded),
                label: const Text('Sign in to make a call')),
            const SizedBox(height: 5),
          ]),
        ),
      );
    },
  );

  Widget _history(bool signedIn) => Stack(children: [
    Positioned.fill(child: Column(children: [
      if (!signedIn) Padding(
        padding: const EdgeInsets.fromLTRB(12, 30, 12, 0),
        child: WavePrimaryButton(title: 'Sign in to view call history',
          onPressed: _ensureSignIn),
      ),
      if (loadingHistory) const LinearProgressIndicator(),
      if (historyError != null && signedIn)
        Padding(padding: const EdgeInsets.all(12),
          child: Text(historyError!, textAlign: TextAlign.center,
            style: const TextStyle(color: WaveColors.danger))),
      if (signedIn && !loadingHistory && historyError == null && recent.isEmpty)
        const Expanded(child: Center(child: Text('No calls yet',
          style: TextStyle(color: WaveColors.muted, fontSize: 16)))),
      if (signedIn && recent.isNotEmpty) Expanded(child: RefreshIndicator(
        onRefresh: _loadHistory,
        child: ListView.builder(
          padding: const EdgeInsets.fromLTRB(4, 3, 4, 130),
          itemCount: recent.length,
          itemBuilder: (context, index) => _historyRow(
            recent[index]),
        ),
      )),
    ])),
    Positioned(right: 10, bottom: 10,
      child: Column(children: [
        WaveCallRoundAction(icon: Icons.dialpad_rounded,
          tooltip: 'Dial Pad', size: 62,
          onTap: () => _switch(_CallView.dialer)),
        const SizedBox(height: 15),
        WaveCallRoundAction(icon: Icons.person_rounded,
          tooltip: 'Contacts', size: 62,
          onTap: () => _switch(_CallView.contacts)),
      ]),
    ),
  ]);

  Widget _historyRow(Map<String, dynamic> row) {
    final peer = row['peer_number']?.toString() ?? '';
    final digits = peer.replaceAll(RegExp(r'[^0-9]'), '');
    final name = contacts.where((entry) => entry['number'] == digits)
        .firstOrNull?['name'] ?? '';
    final state = row['state']?.toString().toLowerCase() ?? '';
    final me = AuthScope.maybeOf(context)?.notifier?.userId;
    final outgoing = me != null && row['caller_id']?.toString() == me;
    final missed = !outgoing && (state == 'ringing' || state == 'declined');
    final label = missed ? 'Missed Call'
      : outgoing ? 'Outgoing Call' : 'Incoming Call';
    final color = missed ? WaveColors.danger
      : outgoing ? const Color(0xFF26B949) : const Color(0xFF05A8C2);
    final icon = missed ? Icons.phone_missed_rounded
      : outgoing ? Icons.call_made_rounded : Icons.call_received_rounded;
    final timestamp = DateTime.tryParse(row['created_at']?.toString() ?? '');
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: WaveGlassCard(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 15),
        radius: 36,
        onTap: isValidWaveNumber(digits) ? () => Navigator.of(context).push<void>(
          MaterialPageRoute(builder: (_) => Scaffold(
            appBar: AppBar(title: Text(name.isEmpty ? digits : name)),
            body: ListTile(title: Text(digits), subtitle: Text(label),
              trailing: IconButton(icon: const Icon(Icons.call), tooltip: 'Call',
                onPressed: () { Navigator.of(context).pop(); _dialContact(digits); })),
          ))) : null,
        child: Row(children: [
          Container(
            height: 49, width: 49,
            decoration: BoxDecoration(
              shape: BoxShape.circle, color: color.withValues(alpha: .11)),
            child: Icon(icon, size: 28, color: color),
          ),
          const SizedBox(width: 10),
          Container(height: 48, width: 1.5,
            color: WaveColors.deepTeal.withValues(alpha: .19)),
          const SizedBox(width: 12),
          Expanded(child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min, children: [
              Text(name.isEmpty ? peer : name, maxLines: 1, overflow: TextOverflow.ellipsis,
                style: const TextStyle(fontWeight: FontWeight.w800,
                  fontSize: 18, color: WaveColors.ink)),
              if (name.isNotEmpty) Text(peer),
              const SizedBox(height: 6),
              Wrap(spacing: 6, runSpacing: 3,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  Icon(icon, size: 15, color: color),
                  Text(label, style: const TextStyle(fontSize: 12,
                    color: WaveColors.muted)),
                  Text(_historyTime(timestamp),
                    style: const TextStyle(fontSize: 11,
                      color: WaveColors.muted)),
                ],
              ),
            ],
          )),
          PopupMenuButton<String>(
            tooltip: 'Call options', icon: const Icon(Icons.more_vert_rounded,
              color: WaveColors.deepTeal),
            onSelected: (action) {
              if (action == 'call' && isValidWaveNumber(peer)) {
                _dialContact(peer);
              } else if (action == 'copy') {
                unawaited(_copyNumber(peer));
              } else if (action == 'save' && isValidWaveNumber(peer)) {
                unawaited(_editContact({'name': '', 'number': peer}));
              }
            },
            itemBuilder: (ctx) => [
              if (isValidWaveNumber(peer))
                const PopupMenuItem(value: 'call', child: Text('Call')),
              const PopupMenuItem(value: 'copy', child: Text('Copy number')),
              if (isValidWaveNumber(peer))
                const PopupMenuItem(value: 'save', child: Text('Save contact')),
            ],
          ),
        ]),
      ),
    );
  }

  Widget _contactList() => Stack(children: [
    Positioned.fill(child: contacts.isEmpty
      ? const Center(child: Padding(
          padding: EdgeInsets.symmetric(horizontal: 30),
          child: Text('No contacts saved. Add a WAVE number to get started.',
            textAlign: TextAlign.center,
            style: TextStyle(fontSize: 15, color: WaveColors.muted)),
        ))
      : ListView.builder(
          padding: const EdgeInsets.fromLTRB(3, 8, 3, 100),
          itemCount: contacts.length,
          itemBuilder: (context, index) {
            final contact = contacts[index];
            final phone = contact['number'] ?? '';
            final open = expandedContactIndex == index;
            return Padding(
              padding: const EdgeInsets.only(bottom: 12),
              child: WaveGlassCard(
                radius: 34,
                padding: const EdgeInsets.fromLTRB(12, 11, 12, 11),
                onTap: () => setState(() =>
                  expandedContactIndex = open ? null : index),
                child: Column(children: [
                  Row(children: [
                    const WavePearlIcon(icon: Icons.person_rounded,
                      size: 52),
                    const SizedBox(width: 12),
                    Expanded(child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      mainAxisSize: MainAxisSize.min, children: [
                        if ((contact['name'] ?? '').isNotEmpty)
                          Text(contact['name']!, maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(color: WaveColors.deepTeal,
                              fontWeight: FontWeight.w700, fontSize: 14)),
                        Text(phone, maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(color: WaveColors.ink,
                            fontWeight: FontWeight.w700, fontSize: 18)),
                      ],
                    )),
                    PopupMenuButton<String>(
                      tooltip: 'More contact options',
                      icon: const Icon(Icons.more_vert_rounded,
                        color: WaveColors.ink),
                      onSelected: (action) async {
                        if (action == 'edit') await _editContact(contact);
                        else if (action == 'delete') {
                          setState(() {
                            contacts.remove(contact);
                            expandedContactIndex = null;
                          });
                          await _saveContacts();
                        }
                      },
                      itemBuilder: (ctx) => const [
                        PopupMenuItem(value: 'edit', child: Text('Edit')),
                        PopupMenuItem(value: 'delete', child: Text('Delete')),
                      ],
                    ),
                  ]),
                  if (open) ...[
                    const SizedBox(height: 12),
                    Divider(color: WaveColors.deepTeal.withValues(alpha: .13)),
                    const SizedBox(height: 4),
                    Row(mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                      children: [
                        WaveCallRoundAction(icon: Icons.call_rounded,
                          tooltip: 'Call contact',
                          kind: WaveCallActionKind.accept, size: 50,
                          onTap: () => _dialContact(phone)),
                        WaveCallRoundAction(icon: Icons.share_rounded,
                          tooltip: 'Copy number to share', size: 50,
                          onTap: () => _copyNumber(phone)),
                        WaveCallRoundAction(icon: Icons.info_rounded,
                          tooltip: 'Contact information', size: 50,
                          onTap: () => showDialog<void>(
                            context: context,
                            builder: (dialog) => AlertDialog(
                              title: Text(contact['name'] ?? 'Contact'),
                              content: Text('WAVE Number: $phone'),
                              actions: [TextButton(
                                onPressed: () => Navigator.pop(dialog),
                                child: const Text('Close'))],
                            ),
                          ),
                        ),
                      ],
                    ),
                  ],
                ]),
              ),
            );
          },
        ),
    ),
    Positioned(right: 12, bottom: 12,
      child: WaveCallRoundAction(
        icon: Icons.person_add_alt_1_rounded, tooltip: 'Add contact',
        size: 62, onTap: () => _editContact()),
    ),
  ]);
}

class _DialKey extends StatelessWidget {
  const _DialKey({required this.label, required this.size, this.onTap});
  final String label;
  final double size;
  final VoidCallback? onTap;
  @override
  Widget build(BuildContext context) {
    if (label == 'call' || label == 'delete') {
      return WaveCallRoundAction(
        tooltip: label == 'call' ? 'Start translated call' : 'Delete digit',
        icon: label == 'call' ? Icons.call_rounded : Icons.backspace_rounded,
        kind: label == 'call'
            ? WaveCallActionKind.accept : WaveCallActionKind.normal,
        onTap: onTap, size: size,
      );
    }
    return Material(
      color: Colors.transparent,
      child: Ink(
        decoration: BoxDecoration(shape: BoxShape.circle,
          color: Colors.white,
          boxShadow: [BoxShadow(
            color: WaveColors.teal.withValues(alpha: .22),
            blurRadius: 10, offset: const Offset(0, 5))]),
        child: InkWell(onTap: onTap, customBorder: const CircleBorder(),
          child: SizedBox(width: size, height: size,
            child: Center(child: Text(label,
              style: const TextStyle(fontSize: 26,
                fontWeight: FontWeight.w500, color: WaveColors.ink)))),
        ),
      ),
    );
  }
}

class WaveCallSessionPage extends StatefulWidget {
  const WaveCallSessionPage({
    super.key,
    required this.callId,
    required this.isCaller,
    this.knownNumber,
    this.autoAccept = false,
    this.audioLease,
  });

  final String callId;
  final bool isCaller;
  final String? knownNumber;
  final bool autoAccept;
  final Object? audioLease;

  @override
  State<WaveCallSessionPage> createState() => _WaveCallSessionPageState();
}

class _WaveCallSessionPageState extends State<WaveCallSessionPage>
    with WidgetsBindingObserver {
  static const _ringtone = MethodChannel('wave.call/ringtone');
  static const _callNotifications = MethodChannel('wave.call/notification');
  static const _activeCallActions = MethodChannel('wave.call/active_actions');
  final WaveCallApi api = WaveCallApi();
  WaveCallTranslatedMedia? media;
  Timer? timer;
  String peerNumber = 'WAVE User';
  String? peerName;
  String state = 'connecting';
  String description = 'Connecting to the network…';
  bool busy = false;
  bool finished = false;
  bool checking = false;
  bool accepted = false;
  int remainingSeconds = 0;
  String incomingLanguage = 'en';
  String caption = '';
  final List<String> captionMessages = [];
  final ScrollController _captionScroll = ScrollController();
  bool openingMedia = false;
  bool speaker = true;
  bool muted = false;
  bool ringing = false;
  DateTime? _connectedAt;
  bool _callNotificationStarted = false;
  bool _handlingActiveAction = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _activeCallActions.setMethodCallHandler(_handleActiveCallAction);
    unawaited(_consumePendingActiveCallAction());
    unawaited(_initialize());
  }

  Future<void> _consumePendingActiveCallAction() async {
    try {
      final payload = await _activeCallActions.invokeMapMethod<String, dynamic>('getPendingAction');
      if (payload != null && payload['callId']?.toString() == widget.callId) {
        await _activeCallActions.invokeMethod<void>('clearPendingAction');
        await _applyActiveCallAction(payload['action']?.toString() ?? '');
      }
    } catch (_) {}
  }

  Future<void> _handleActiveCallAction(MethodCall call) async {
    if (call.method != 'activeCallAction' || !mounted) return;
    final payload = call.arguments;
    if (payload is! Map || payload['callId']?.toString() != widget.callId) return;
    try { await _activeCallActions.invokeMethod<void>('clearPendingAction'); } catch (_) {}
    await _applyActiveCallAction(payload['action']?.toString() ?? '');
  }

  Future<void> _applyActiveCallAction(String action) async {
    if (_handlingActiveAction || finished || !mounted) return;
    _handlingActiveAction = true;
    try {
      if (action == 'toggleMute') {
        _toggleMic();
      } else if (action == 'toggleSpeaker') {
        _toggleSpeaker();
      } else if (action == 'end') {
        await _finish(notifyServer: true, pop: true);
      }
    } finally {
      _handlingActiveAction = false;
    }
  }

  Future<void> _syncCallNotification() async {
    if (finished || !(accepted || state == 'accepted')) return;
    final startedAt = (_connectedAt ?? DateTime.now()).millisecondsSinceEpoch;
    final args = <String, Object>{
      'callId': widget.callId,
      'caller': peerName?.isNotEmpty == true ? peerName! : peerNumber,
      'startedAt': startedAt,
      'muted': muted,
      'speaker': speaker,
    };
    try {
      if (!_callNotificationStarted) {
        final started = await _callNotifications.invokeMethod<bool>('startOngoing', args) ?? false;
        _callNotificationStarted = started;
      } else {
        await _callNotifications.invokeMethod<void>('updateOngoing', args);
      }
    } catch (_) {
      // The call remains usable in-app when notification permission is denied.
    }
  }

  Future<void> _stopCallNotification() async {
    if (!_callNotificationStarted) return;
    _callNotificationStarted = false;
    try { await _callNotifications.invokeMethod<void>('stopOngoing', {'callId': widget.callId}); }
    catch (_) {}
  }

  Future<void> _setRingtone(bool active) async {
    if (ringing == active) return;
    ringing = active;
    try {
      await _ringtone.invokeMethod<void>('setActive', active);
    } on PlatformException {
      // The call controls remain available if the system tone cannot play.
    } on MissingPluginException {
      // Platforms without the native ringtone channel can still accept calls.
    }
  }

  void _syncRingtone() {
    unawaited(_setRingtone(!widget.isCaller && !finished && !busy &&
        !accepted && state == 'ringing' &&
        WidgetsBinding.instance.lifecycleState == AppLifecycleState.resumed));
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      unawaited(_poll());
    } else {
      unawaited(_setRingtone(false));
    }
  }

  Future<void> _initialize() async {
    try {
      try {
        final notificationAllowed = await _callNotifications.invokeMethod<bool>('hasPermission') ?? true;
        if (!notificationAllowed) await _callNotifications.invokeMethod<void>('requestPermission');
      } catch (_) {}
      peerNumber = widget.knownNumber ?? await api.peerNumber(widget.callId);
      // Names are resolved only from locally saved WAVE contacts.
      try {
        final prefs = await SharedPreferences.getInstance();
        final raw = prefs.getString('wave_call_saved_contacts_v1');
        if (raw != null) {
          final list = jsonDecode(raw);
          if (list is List) {
            for (final entry in list.whereType<Map>()) {
              if (entry['number']?.toString() == peerNumber) {
                peerName = entry['name']?.toString();
                break;
              }
            }
          }
        }
      } catch (_) { /* Contact lookup must not block call setup. */ }
      final call = await api.call(widget.callId);
      if (call['translated_mode'] != true) {
        throw StateError('This call was not started in translated mode.');
      }
      incomingLanguage = call['callee_language']?.toString() ?? 'en';
      if (widget.isCaller) {
        remainingSeconds = await api.remainingSeconds();
      }
      if (!mounted) return;
      setState(() => description = widget.isCaller
          ? 'Ringing… Minutes start after both phones connect.'
          : 'Incoming translated voice call');
      timer = Timer.periodic(const Duration(milliseconds: 1250), (_) {
        unawaited(_poll());
      });
      await _poll();
      if (widget.autoAccept && !widget.isCaller && state == 'ringing' && mounted) {
        await _answer();
      }
    } catch (e) {
      if (mounted) setState(() => description = 'Call setup failed: $e');
      await _finish(notifyServer: true, pop: false);
    }
  }

  Future<void> _startMedia() async {
    if (media != null || openingMedia || finished) return;
    openingMedia = true;
    try {
      if (!WaveCallTranslatedMedia.configured) {
        throw StateError('WAVE Calls translation gateway not configured.');
      }
      final m = WaveCallTranslatedMedia(
        callId: widget.callId,
        onStatus: (text) {
          if (mounted && !finished) setState(() => description = text);
        },
        onMinutes: (seconds) {
          if (mounted && !finished) {
            setState(() => remainingSeconds = seconds);
          }
        },
        onCaption: (text) {
          if (mounted && !finished) {
            setState(() => caption = caption + text);
            WidgetsBinding.instance.addPostFrameCallback((_) {
              if (_captionScroll.hasClients) {
                _captionScroll.animateTo(_captionScroll.position.maxScrollExtent,
                    duration: const Duration(milliseconds: 180), curve: Curves.easeOut);
              }
            });
          }
        },
        onCaptionComplete: () {
          if (mounted && !finished && caption.trim().isNotEmpty) {
            setState(() {
              captionMessages.add(caption.trim());
              caption = '';
            });
            WidgetsBinding.instance.addPostFrameCallback((_) {
              if (_captionScroll.hasClients) {
                _captionScroll.jumpTo(_captionScroll.position.maxScrollExtent);
              }
            });
          }
        },
        onEnded: (reason) {
          if (!finished && mounted) {
            setState(() => description = reason);
            unawaited(_finish(notifyServer: true, pop: false));
          }
        },
      );
      media = m;
      await m.open();
    } finally {
      openingMedia = false;
    }
  }

  Object? _incomingAudioLease;

  Future<void> _answer() async {
    if (busy || finished) return;
    setState(() { busy = true; description = 'Accepting call…'; });
    await _setRingtone(false);
    try {
      if (!WaveCallTranslatedMedia.configured) {
        throw StateError('Translated calling service is unavailable.');
      }
      if (!mounted || finished) return;
      _incomingAudioLease = await CallRoomConflict.instance.prepare(context);
    } catch (e) {
      if (mounted && !finished) {
        setState(() { busy = false; description = 'Could not pause room: $e'; });
        await _setRingtone(true);
      }
      return;
    }
    if (_incomingAudioLease == null || !mounted || finished) {
      final lease = _incomingAudioLease;
      if (lease != null) await CallRoomConflict.instance.finish(lease);
      if (mounted && !finished) {
        setState(() { busy = false; description = 'Incoming translated voice call'; });
        await _setRingtone(true);
      }
      return;
    }
    try {
      await api.setListeningLanguage(widget.callId, incomingLanguage);
      await api.action(widget.callId, 'accept');
      accepted = true;
      state = 'accepted';
      _connectedAt ??= DateTime.now();
      await _startMedia();
      await _poll();
    } catch (e) {
      if (mounted) setState(() => description = 'Cannot accept call: $e');
      await _finish(notifyServer: true, pop: false);
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Future<void> _poll() async {
    if (checking || finished || !mounted) return;
    checking = true;
    try {
      final call = await api.call(widget.callId);
      if (finished || !mounted) return;
      final nextState = call['state']?.toString() ?? '';
      if (nextState == 'declined' || nextState == 'ended') {
        setState(() => description =
            nextState == 'declined' ? 'Call declined' : 'Call ended');
        await _finish(notifyServer: false, pop: false);
        return;
      }
      final expiry = DateTime.tryParse(call['expires_at']?.toString() ?? '');
      if (nextState == 'ringing' && expiry != null &&
          expiry.isBefore(DateTime.now().toUtc())) {
        setState(() => description = 'No answer · call timed out');
        await _finish(notifyServer: true, pop: false);
        return;
      }
      state = nextState;
      if (nextState == 'accepted') _connectedAt ??= DateTime.now();
      _syncRingtone();
      if (nextState == 'accepted' && widget.isCaller && media == null) {
        try {
          await _startMedia(); // No raw microphone audio while ringing.
        } catch (error) {
          if (mounted) {
            setState(() => description = 'Translated call failed: $error');
          }
          await _finish(notifyServer: true, pop: false);
          return;
        }
      }
      if (nextState == 'accepted' && !_callNotificationStarted) await _syncCallNotification();
      if (mounted) setState(() {});
    } catch (e) {
      if (mounted && !finished) {
        setState(() => description = 'Call status unavailable: $e');
      }
    } finally {
      checking = false;
    }
  }

  Future<void> _finish({
    required bool notifyServer,
    required bool pop,
  }) async {
    if (finished) {
      if (pop && mounted) Navigator.pop(context);
      return;
    }
    finished = true;
    timer?.cancel();
    await _setRingtone(false);
    await _stopCallNotification();
    if (notifyServer) {
      try { await api.action(widget.callId, 'end'); } catch (_) {}
    }
    try { await media?.close(); } catch (_) {}
    final lease = widget.audioLease ?? _incomingAudioLease;
    if (lease != null) await CallRoomConflict.instance.finish(lease);
    if (!mounted) return;
    setState(() { state = 'ended'; });
    if (pop) Navigator.pop(context);
  }

  Future<void> _decline() async {
    if (finished || busy) return;
    setState(() => busy = true);
    await _setRingtone(false);
    try { await api.action(widget.callId, 'decline'); } catch (_) {}
    await _finish(notifyServer: false, pop: true);
  }

  @override
  void dispose() {
    timer?.cancel();
    _captionScroll.dispose();
    WidgetsBinding.instance.removeObserver(this);
    _activeCallActions.setMethodCallHandler(null);
    unawaited(_setRingtone(false));
    if (!finished) {
      unawaited(_finish(notifyServer: true, pop: false));
    }
    super.dispose();
  }

  void _chooseIncomingLanguage() {
    if (busy || accepted) return;
    showModalBottomSheet<void>(
      context: context, showDragHandle: true,
      builder: (sheet) => SafeArea(child: Padding(
        padding: const EdgeInsets.fromLTRB(20, 12, 20, 22),
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          const Text('I want to hear in', style: TextStyle(
            fontSize: 17, fontWeight: FontWeight.w800, color: WaveColors.ink)),
          const SizedBox(height: 15),
          DropdownButtonFormField<String>(
            initialValue: incomingLanguage,
            items: waveCallLanguageMenu(),
            decoration: const InputDecoration(labelText: 'Incoming call language'),
            onChanged: (v) {
              if (v != null) {
                setState(() => incomingLanguage = v);
                Navigator.pop(sheet);
              }
            },
          ),
          const SizedBox(height: 12),
        ]),
      )),
    );
  }

  void _bluetoothSettings() async {
    try {
      // Android handles Bluetooth calling audio; WAVE does not fake a route.
      await WaveNative.instance.openNetworkSettings(TransferMethod.bluetooth);
    } catch (e) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Open Android Bluetooth settings: $e')));
    }
  }

  void _toggleSpeaker() async {
    if (media == null) return;
    try {
      await media!.setSpeaker(!speaker);
      if (mounted) setState(() => speaker = !speaker);
      unawaited(_syncCallNotification());
    } catch (e) {
      if (mounted) setState(() => description = 'Audio route unavailable: $e');
    }
  }

  void _toggleMic() {
    if (media == null) return;
    media!.setMuted(!muted);
    setState(() => muted = !muted);
    unawaited(_syncCallNotification());
  }

  /// Only genuine errors and real translated captions occupy additional UI.
  /// Routine background diagnostics are not added as permanent info cards.
  Widget _callFeedback() {
    final lowered = description.toLowerCase();
    final isProblem = finished || lowered.contains('failed') ||
        lowered.contains('cannot') || lowered.contains('unavailable') ||
        lowered.contains('timed out') || lowered.contains('no answer') ||
        lowered.contains('error');
    if (!isProblem && caption.isEmpty && captionMessages.isEmpty) return const SizedBox.shrink();
    return Column(mainAxisSize: MainAxisSize.min, children: [
      if (isProblem)
        Padding(padding: const EdgeInsets.fromLTRB(12, 12, 12, 0),
          child: Text(description, textAlign: TextAlign.center,
            style: const TextStyle(color: WaveColors.danger,
              fontWeight: FontWeight.w600, fontSize: 12))),
      if (caption.isNotEmpty || captionMessages.isNotEmpty)
        Padding(padding: const EdgeInsets.only(top: 12),
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxHeight: 150),
            child: ListView(
              controller: _captionScroll,
              shrinkWrap: true,
              children: [
                for (final item in captionMessages)
                  Align(alignment: Alignment.centerLeft, child: Container(
                    margin: const EdgeInsets.only(bottom: 7),
                    padding: const EdgeInsets.symmetric(horizontal: 13, vertical: 9),
                    decoration: BoxDecoration(color: const Color(0xFFE8F8F5),
                      borderRadius: BorderRadius.circular(15),
                      border: Border.all(color: const Color(0xFFD1EEE8))),
                    child: Text(item, style: const TextStyle(color: WaveColors.ink,
                      fontSize: 13, height: 1.3)),
                  )),
                if (caption.isNotEmpty)
                  Align(alignment: Alignment.centerLeft, child: Container(
                    margin: const EdgeInsets.only(bottom: 7),
                    padding: const EdgeInsets.symmetric(horizontal: 13, vertical: 9),
                    decoration: BoxDecoration(color: Colors.white,
                      borderRadius: BorderRadius.circular(15),
                      border: Border.all(color: const Color(0xFFD1EEE8))),
                    child: Text(caption, style: const TextStyle(color: WaveColors.ink,
                      fontSize: 13, height: 1.3)),
                  )),
              ],
            ),
          ),
        ),
    ]);
  }

  Widget _sessionTopBar({required bool incoming, required bool connected,
      required String durationText}) => Row(children: [
    Expanded(child: WaveCallPill(
      text: 'Language',
      icon: Icons.language_rounded,
      onTap: incoming ? _chooseIncomingLanguage : null,
    )),
    const SizedBox(width: 12),
    WaveCallPill(
      text: widget.isCaller && !connected
        ? formatWaveCallTime(remainingSeconds).replaceAll(' min', '')
        : durationText,
      compact: true,
    ),
  ]);

  Widget _incomingLayout({required String durationText,
      required double availableHeight}) {
    final avatarSize = math.min(124.0,
      math.max(88.0, availableHeight * .18));
    return Column(children: [
      const SizedBox(height: 15),
      const WaveCallBrand(),
      const SizedBox(height: 25),
      _sessionTopBar(incoming: true, connected: false,
        durationText: durationText),
      const Spacer(flex: 2),
      WavePearlIcon(icon: Icons.person_rounded, size: avatarSize),
      const SizedBox(height: 22),
      const Text('Incoming call…', textAlign: TextAlign.center,
        style: TextStyle(color: WaveColors.deepTeal,
          fontWeight: FontWeight.w700, fontSize: 23)),
      if (peerName != null && peerName!.isNotEmpty)
        Text(peerName!, maxLines: 1, overflow: TextOverflow.ellipsis,
          style: const TextStyle(color: WaveColors.ink,
            fontWeight: FontWeight.w800, fontSize: 30)),
      Text(peerNumber, maxLines: 1, overflow: TextOverflow.ellipsis,
        style: const TextStyle(color: WaveColors.deepTeal,
          fontWeight: FontWeight.w600, fontSize: 23)),
      const Spacer(),
      const WaveCallWaveform(),
      _callFeedback(),
      const Spacer(flex: 2),
      ConstrainedBox(constraints: const BoxConstraints(maxWidth: 215),
        child: WaveCallPill(
          text: waveCallLanguageLabel(incomingLanguage),
          icon: Icons.translate_rounded, center: true,
          onTap: busy ? null : _chooseIncomingLanguage,
        ),
      ),
      const SizedBox(height: 38),
      Row(mainAxisAlignment: MainAxisAlignment.spaceEvenly,
        children: [
          WaveCallRoundAction(
            icon: Icons.call_end_rounded, tooltip: 'Decline call',
            kind: WaveCallActionKind.decline,
            onTap: busy ? null : _decline, size: 79,
          ),
          WaveCallRoundAction(
            icon: Icons.call_rounded, tooltip: 'Accept call',
            kind: WaveCallActionKind.accept,
            onTap: busy ? null : _answer, size: 79,
          ),
        ],
      ),
      const Spacer(),
    ]);
  }

  Widget _outgoingOrOngoingLayout({
      required String durationText, required String status,
      required bool connected}) => Column(children: [
    const SizedBox(height: 15),
    const WaveCallBrand(),
    const SizedBox(height: 29),
    _sessionTopBar(incoming: false, connected: connected,
      durationText: durationText),
    const SizedBox(height: 39),
    WaveCallPeer(number: peerNumber, status: status,
      name: peerName, elapsed: connected ? durationText : null),
    if (connected && !finished)
      Align(alignment: Alignment.centerRight,
        child: WaveCallRoundAction(
          icon: muted ? Icons.mic_off_rounded : Icons.mic_rounded,
          tooltip: muted ? 'Unmute microphone' : 'Mute microphone',
          onTap: media == null ? null : _toggleMic, size: 52,
        ),
      ),
    _callFeedback(),
    const Spacer(),
    if (!finished) ...[
      WaveCallControlDock(
        onBluetooth: _bluetoothSettings,
        onEnd: () => unawaited(_finish(
          notifyServer: true, pop: true)),
        onSpeaker: _toggleSpeaker,
        speaker: speaker,
      ),
    ] else
      WaveCallPill(text: 'Back to WAVE Calls',
        onTap: () => Navigator.maybePop(context)),
    const SizedBox(height: 52),
  ]);

  @override
  Widget build(BuildContext context) {
    final incoming = !widget.isCaller && !accepted &&
        state != 'accepted' && !finished;
    final connected = (accepted || state == 'accepted') && !finished;
    final elapsed = _connectedAt == null ? Duration.zero
        : DateTime.now().difference(_connectedAt!);
    final durationText = '${elapsed.inMinutes.toString().padLeft(2, '0')}:'
        '${(elapsed.inSeconds % 60).toString().padLeft(2, '0')}';
    final status = finished ? 'Call ended'
        : connected ? 'On going…'
        : incoming ? 'Incoming'
        : state == 'ringing' ? 'Ringing…' : 'Connecting…';
    return PopScope(
      canPop: true,
      onPopInvokedWithResult: (didPop, _) {
        if (didPop && !finished) {
          unawaited(_finish(notifyServer: true, pop: false));
        }
      },
      child: Scaffold(
        body: WaveBackground(
          child: SafeArea(
            child: Center(child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 510),
              child: Padding(
                padding: const EdgeInsets.fromLTRB(10, 10, 10, 10),
                child: WaveCallSurface(child: LayoutBuilder(
                  builder: (context, limits) => Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 18),
                    child: incoming
                      ? _incomingLayout(
                          durationText: durationText,
                          availableHeight: limits.maxHeight,
                        )
                      : _outgoingOrOngoingLayout(
                          durationText: durationText,
                          status: status,
                          connected: connected,
                        ),
                  ),
                )),
              ),
            )),
          ),
        ),
      ),
    );
  }

}

String waveCallLanguageLabel(String code) => switch (code) {
  'ta' => 'Tamil', 'si' => 'Sinhala', _ => 'English',
};



String formatWaveCallTime(int seconds) {
  final valid = seconds < 0 ? 0 : seconds;
  final mins = valid ~/ 60;
  final rest = (valid % 60).toString().padLeft(2, '0');
  return mins.toString() + ':' + rest + ' min';
}

List<DropdownMenuItem<String>> waveCallLanguageMenu() => const [
  DropdownMenuItem(value: 'ta', child: Text('Tamil')),
  DropdownMenuItem(value: 'en', child: Text('English')),
  DropdownMenuItem(value: 'si', child: Text('Sinhala')),
];
