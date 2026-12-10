import 'dart:math';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:mobile_scanner/mobile_scanner.dart';

import 'package:wave_flutter/core/native/wave_native.dart';
import 'package:wave_flutter/core/config/wave_supabase.dart';
import 'package:wave_flutter/features/auth/data/repositories/supabase_auth_repository.dart';
import 'package:wave_flutter/features/auth/presentation/viewmodels/auth_view_model.dart';
import 'package:wave_flutter/features/auth/presentation/views/login_screen.dart' as cloud_login;
import 'package:wave_flutter/core/theme/wave_theme.dart';
import 'package:wave_flutter/core/ui/wave_background.dart';
import 'package:wave_flutter/core/ui/wave_widgets.dart';
import 'package:wave_flutter/domain/models/wave_session.dart';
import 'package:wave_flutter/state/wave_scope.dart';

import 'package:wave_flutter/features/translation_broadcast/group_media_controller.dart';
import 'package:wave_flutter/features/translation_broadcast/translation_group_room_screen.dart';

/// WAVE Live Translate entry point, reusing the app theme/assets and the
/// unmodified native Bluetooth Classic / Wi-Fi / Hotspot implementation.
class TranslationChatHome extends StatefulWidget {
  const TranslationChatHome({
    super.key,
    this.initialMethod,
    this.initialRole,
    this.selectionLocked = false,
  });

  final TransferMethod? initialMethod;
  final SessionRole? initialRole;
  final bool selectionLocked;

  @override
  State<TranslationChatHome> createState() => _TranslationChatHomeState();
}

class _TranslationChatHomeState extends State<TranslationChatHome> {
  final TextEditingController _roomName = TextEditingController(
    text: 'Live Translation',
  );
  final TextEditingController _displayName = TextEditingController(
    text: 'WAVE User',
  );
  final TextEditingController _invite = TextEditingController();
  TransferMethod _method = TransferMethod.bluetooth;
  SessionRole _role = SessionRole.host;
  String _source = 'Tamil';
  String _target = 'English';
  String _mode = 'conversation';
  bool _joinApproval = false;
  int get _roomCapacity => _mode == 'conversation' ? 2 :
      _method == TransferMethod.bluetooth ? 4 :
      _method == TransferMethod.hotspot ? 8 : 10;
  bool _busy = false;
  bool _loadingBluetooth = false;
  List<Map<String, String>> _pairedHosts = const [];
  String? _selectedBluetoothHost;
  String? _bluetoothMessage;
  bool _nativeSessionActive = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    _method = widget.initialMethod ?? _method;
    _role = widget.initialRole ?? _role;
    WaveNative.instance.addListener(_refreshSessionPresence);
    _refreshNativeStatus();
    if (_role == SessionRole.receiver && _method == TransferMethod.bluetooth) {
      _loadPairedHosts();
    }
  }

  bool get _isCloudSignedIn {
    if (!WaveSupabase.configured) return false;
    try {
      final user = SupabaseAuthRepository().currentUser;
      return user != null && !user.isGuest;
    } catch (_) {
      return false;
    }
  }

  Future<void> _signInForCloudChat() async {
    if (!WaveSupabase.configured || _busy) return;
    final login = AuthViewModel(SupabaseAuthRepository());
    try {
      await Navigator.of(context).push<void>(
        MaterialPageRoute<void>(
          builder: (screenContext) => cloud_login.WaveLoginScreen(
            viewModel: login,
            onAuthenticated: () {
              if (screenContext.mounted) Navigator.of(screenContext).pop();
            },
          ),
        ),
      );
    } finally {
      login.dispose();
      if (mounted) setState(() {});
    }
  }

  Future<void> _refreshNativeStatus() async {
    try {
      await WaveNative.instance.refresh();
    } catch (_) {
      /* show on create */
    }
    if (mounted) _refreshSessionPresence();
  }

  void _refreshSessionPresence() {
    if (!mounted) return;
    setState(() => _nativeSessionActive = WaveNative.instance.running);
  }

  Future<void> _loadPairedHosts() async {
    if (_loadingBluetooth || _busy) return;
    setState(() {
      _loadingBluetooth = true;
      _bluetoothMessage = null;
    });
    try {
      final native = WaveNative.instance;
      final granted = await native.permissions(
        method: TransferMethod.bluetooth,
        host: false,
      );
      if (!granted) {
        throw StateError('Bluetooth permission is required');
      }
      if (!await native.bluetoothReady()) {
        throw StateError('Bluetooth must be enabled');
      }
      final pairs = await native.pairedBluetoothDevices();
      if (!mounted) return;
      setState(() {
        _pairedHosts = pairs
            .where((p) => (p['address'] ?? '').trim().isNotEmpty)
            .toList();
        if (!_pairedHosts.any((p) => p['address'] == _selectedBluetoothHost)) {
          _selectedBluetoothHost = null;
        }
        if (_pairedHosts.isEmpty) {
          _bluetoothMessage =
              'No paired devices found. Pair both phones in '
              'Android Bluetooth Settings, then refresh.';
        }
      });
    } catch (error) {
      if (mounted)
        setState(
          () => _bluetoothMessage = describeRoomSetupError(
            error,
            'Loading paired Bluetooth hosts',
          ),
        );
    } finally {
      if (mounted) setState(() => _loadingBluetooth = false);
    }
  }

  void _changeMethod(TransferMethod method) {
    setState(() {
      _method = method;
      _selectedBluetoothHost = null;
      _bluetoothMessage = null;
    });
    if (method == TransferMethod.bluetooth && _role == SessionRole.receiver) {
      _loadPairedHosts();
    }
  }

  void _changeRole(SessionRole role) {
    setState(() {
      _role = role;
      _selectedBluetoothHost = null;
      _bluetoothMessage = null;
    });
    if (role == SessionRole.receiver && _method == TransferMethod.bluetooth) {
      _loadPairedHosts();
    }
  }

  Future<void> _scanTranslationInvite() async {
    if (_busy) return;
    final invite = await Navigator.of(context).push<String>(
      MaterialPageRoute<String>(
        builder: (_) => const _TranslationInviteScannerScreen(),
      ),
    );
    if (!mounted || invite == null) return;
    try {
      // Structural validation only. Native SecureEnvelope still performs the
      // room proof/authentication check when Join Translation Room is tapped.
      parseSecureWaveInvite(invite);
      setState(() {
        _invite.text = invite;
        _error = null;
      });
    } on FormatException catch (error) {
      setState(() => _error = error.message);
    }
  }

  Future<void> _resumeTranslationRoom() async {
    if (_busy) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final native = WaveNative.instance;
      await native.refresh();
      if (!native.running || native.currentFeature != 'translation') {
        throw StateError('No active translation session to resume');
      }
      final retained = TranslationGroupRoomScreen.active;
      if (retained != null && retained.roomId == native.currentRoom && mounted) {
        await TranslationGroupRoomScreen.show(context, retained);
        return;
      }
      final method = TransferMethod.values.firstWhere(
        (m) => m.name == native.currentMode,
        orElse: () => TransferMethod.wifi,
      );
      final isHost = native.hosting;
      final room = native.currentRoom;
      if (room.isEmpty) throw StateError('Room ID is unavailable');
      final session = WaveScope.of(context).getSession(room);
      final target = session?.targetLanguage ?? 'English';
      final source = session?.sourceLanguage ?? (target == 'English' ? 'Tamil' : 'English');
      if (!isHost) {
        throw StateError('Receiver must re-enter the complete secure invitation to resume translation.');
      }
      final resumedMode = (session?.maxParticipants ?? 2) > 2 ? 'broadcast' : 'conversation';
      if (!GroupMediaConfiguration.configured) {
        throw StateError('Secure Live Translation needs WAVE_ROOM_MEDIA_URL.');
      }
      String? inviteCode;
      if (isHost) {
        final nativeInvite = await native.invite(
          room: room,
          ip: method == TransferMethod.bluetooth ? null : native.localIp,
        );
        inviteCode = translationInviteWithHostLanguage(nativeInvite, source,mode:resumedMode);
      }
      if (!mounted) return;
      await TranslationGroupRoomScreen.show(context, TranslationGroupRoomScreen(
              roomId:room,method:method,
              role:SessionRole.host,mode:resumedMode,
              source:source == 'Tamil' ? 'ta' : source == 'Sinhala' ? 'si' : 'en',
              target:target == 'Tamil' ? 'ta' : target == 'Sinhala' ? 'si' : 'en',
              roomProof:parseSecureWaveInvite(inviteCode!).secret,
              capacity:session?.maxParticipants ?? 2,
              joinApproval:session?.joinApproval ?? false,inviteCode:inviteCode));
    } catch (error) {
      if (mounted)
        setState(
          () => _error = describeRoomSetupError(
            error,
            'Resuming translation room',
          ),
        );
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _leaveCurrentSessionForRejoin() async {
    if (_busy) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final native = WaveNative.instance;
      await native.refresh();
      if (!native.running || native.currentFeature != 'translation') {
        throw StateError('There is no active Translation connection to leave.');
      }
      final room = native.currentRoom;
      await native.stop();
      if (!mounted) return;
      if (room.isNotEmpty) WaveScope.of(context).endSession(room);
      setState(() {
        _nativeSessionActive = false;
        _error = 'Enter or scan the complete Host invitation, then join again.';
      });
    } catch (error) {
      if (mounted) setState(() => _error = describeRoomSetupError(
        error,
        'Leaving the existing receiver connection',
      ));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  void dispose() {
    _roomName.dispose();
    _displayName.dispose();
    _invite.dispose();
    WaveNative.instance.removeListener(_refreshSessionPresence);
    super.dispose();
  }

  Future<void> _enterRoom() async {
    if (_busy) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    bool roomStarted = false;
    var stage = 'Checking existing WAVE session';
    try {
      final native = WaveNative.instance;
      await native.refresh();
      if (native.running) {
        throw StateError(
          'A WAVE session is already active. End it in the '
          'original WAVE app before creating another session.',
        );
      }
      if (!_isCloudSignedIn) {
        throw StateError('Live Translation requires a signed-in account.');
      }
      stage = 'Checking Bluetooth readiness';
      if (_method == TransferMethod.bluetooth &&
          !await native.bluetoothReady()) {
        throw StateError('Turn on Bluetooth, pair the devices and retry.');
      }
      if (_method == TransferMethod.bluetooth &&
          _role == SessionRole.receiver &&
          _selectedBluetoothHost == null) {
        throw StateError('Select the paired Host device before joining.');
      }
      if (!mounted) return;
      stage = 'Preparing Translation Chat session';
      final wave = WaveScope.of(context);
      final draft = wave.draft(WaveFeature.translation)
        ..method = _method
        ..role = _role
        ..displayName = _displayName.text.trim().isEmpty
            ? 'WAVE User'
            : _displayName.text.trim()
        ..sourceLanguage = _source
        ..targetLanguage = _target
        ..roomName = _roomName.text.trim().isEmpty
            ? 'Live Translation'
            : _roomName.text.trim()
        ..maxParticipants = _roomCapacity
        ..joinApproval = _joinApproval
        ..translatedVoice = true
        ..liveCaptions = true;
      String? inviteCode;
      String roomId;
      String resolvedMode = _mode;
      if (_role == SessionRole.host) {
        stage = 'Checking secure Translation gateway';
        if (!GroupMediaConfiguration.configured) {
          throw StateError(
            'Secure Live Translation needs WAVE_LIVE_ROOM_MEDIA_URL.');
        }
        roomId = 'WAVE${1000 + Random.secure().nextInt(9000)}';
        stage = 'Starting Host ${native.modeName(_method)} room';
        await native.start(draft: draft, code: roomId);
        roomStarted = true;
        stage = 'Generating Host invitation';
        // The explicit private LAN address avoids relying on discovery alone.
        final nativeInvite = await native.invite(
          room: roomId,
          ip: _method == TransferMethod.bluetooth ? null : native.localIp,
        );
        inviteCode = translationInviteWithHostLanguage(nativeInvite, _source,mode:_mode);
        stage = 'Registering Host room';
        wave.createSession(draft, roomCode: roomId);
        wave.changeStatus(roomId, SessionStatus.live);
      } else {
        stage = 'Validating Receiver invitation';
        final join = parseSecureWaveInvite(_invite.text);
        roomId = join.room;
        final hostSource = join.hostSourceLanguage ?? _source;
        resolvedMode = join.roomMode;
        stage = 'Checking secure Translation gateway';
        if (!GroupMediaConfiguration.configured) {
          throw StateError(
            'Secure Live Translation needs WAVE_LIVE_ROOM_MEDIA_URL.');
        }
        draft
          ..sourceLanguage = hostSource
          ..targetLanguage = _target
          ..maxParticipants = resolvedMode == 'conversation' ? 2 :
              _method == TransferMethod.bluetooth ? 4 :
              _method == TransferMethod.hotspot ? 8 : 10;
        draft.roomCode = roomId;
        draft.inviteSecret = join.secret;
        stage = 'Starting Receiver ${native.modeName(_method)} session';
        await native.start(draft: draft, code: roomId);
        roomStarted = true;
        stage = 'Joining Host session';
        if (_method == TransferMethod.bluetooth) {
          // The native RFComm connect is asynchronous; the room screen waits
          // for the authenticated joined event before reporting Connected.
          await native.connectBluetooth(_selectedBluetoothHost!);
        } else {
          await native.join(hostIp: join.hostIp);
        }
        stage = 'Registering Receiver session';
        wave.joinSession(draft);
      }
      if (!mounted) return;
      stage = 'Opening Translation Chat room';
      final activeMode=resolvedMode;
      final secureProof=_role == SessionRole.host
          ? parseSecureWaveInvite(inviteCode!).secret : draft.inviteSecret;
      await TranslationGroupRoomScreen.show(context, TranslationGroupRoomScreen(
                  roomId:roomId, method:_method,role:_role,mode:activeMode,
                  source:draft.sourceLanguage == 'Tamil' ? 'ta' :
                     draft.sourceLanguage == 'Sinhala' ? 'si' : 'en',
                  target:draft.targetLanguage == 'Tamil' ? 'ta' :
                     draft.targetLanguage == 'Sinhala' ? 'si' : 'en',
                  roomProof:secureProof, capacity:draft.maxParticipants,
                  joinApproval:draft.joinApproval,
                  inviteCode:inviteCode ?? _invite.text.trim(),
                ));
    } catch (error) {
      final safeError = describeRoomSetupError(error, stage);
      // Never log raw invitations, room secrets, token values or transcripts.
      debugPrint('WAVE_CHAT_ROOM: $safeError');
      // A failed receiver join must not leave an orphan native room.
      if (roomStarted) {
        try {
          await WaveNative.instance.stop();
        } catch (_) {
          /* ignore */
        }
      }
      if (mounted) {
        setState(() => _error = safeError);
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(
      title: const Text(
        'WAVE · Translation Chat',
        style: TextStyle(fontWeight: FontWeight.w800),
      ),
      backgroundColor: Colors.transparent,
      centerTitle: false,
    ),
    body: WaveBackground(
      child: SafeArea(
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 640),
            child: ListView(
              padding: const EdgeInsets.all(20),
              children: [
                Container(
                  padding: const EdgeInsets.all(24),
                  decoration: BoxDecoration(
                    borderRadius: BorderRadius.circular(28),
                    gradient: const LinearGradient(
                      colors: [Color(0xFFE4FBF6), Color(0xFFC4F8F4)],
                    ),
                  ),
                  child: const Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Icon(
                        Icons.forum_rounded,
                        color: WaveColors.deepTeal,
                        size: 38,
                      ),
                      SizedBox(height: 14),
                      Text(
                        'Speak naturally. Read together.',
                        style: TextStyle(
                          fontWeight: FontWeight.w900,
                          fontSize: 25,
                          color: WaveColors.ink,
                        ),
                      ),
                      SizedBox(height: 5),
                      Text(
                        'Private room with live translated chat bubbles.',
                        style: TextStyle(color: WaveColors.muted),
                      ),
                    ],
                  ),
                ),
                if (WaveSupabase.configured) ...[
                  const SizedBox(height: 12),
                  WaveGlassCard(
                    child: Row(children: [
                      Icon(
                        _isCloudSignedIn ? Icons.verified_user_outlined : Icons.lock_outline,
                        color: WaveColors.deepTeal,
                      ),
                      const SizedBox(width: 10),
                      Expanded(child: Text(
                        _isCloudSignedIn
                            ? 'Cloud translation account connected'
                            : 'Sign in for two-way cloud chat replies',
                        style: const TextStyle(fontWeight: FontWeight.w600),
                      )),
                      if (!_isCloudSignedIn)
                        TextButton(
                          onPressed: _signInForCloudChat,
                          child: const Text('Sign in'),
                        ),
                    ]),
                  ),
                ],
                if (_nativeSessionActive) ...[
                  const SizedBox(height: 16),
                  WaveGlassCard(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        const Text(
                          'WAVE native room already active',
                          style: TextStyle(
                            fontWeight: FontWeight.w800,
                            color: WaveColors.ink,
                          ),
                        ),
                        const SizedBox(height: 6),
                        const Text(
                          'Only one native WAVE room may run at a time. '
                          'Resume the translation room, or end the existing session.',
                          style: TextStyle(color: WaveColors.muted),
                        ),
                        const SizedBox(height: 10),
                        if (_role == SessionRole.host)
                          OutlinedButton.icon(
                            onPressed:
                                _busy ||
                                    WaveNative.instance.currentFeature !=
                                        'translation'
                                ? null
                                : _resumeTranslationRoom,
                            icon: const Icon(Icons.play_arrow_rounded),
                            label: const Text('Resume Translation Room'),
                          )
                        else ...[
                          const Text(
                            'Receiver recovery requires the complete secure Host invitation. Enter or scan it below; then leave this local connection to rejoin safely.',
                            style: TextStyle(color: WaveColors.muted, fontSize: 12),
                          ),
                          const SizedBox(height: 8),
                          OutlinedButton.icon(
                            onPressed: _busy
                                ? null
                                : _leaveCurrentSessionForRejoin,
                            icon: const Icon(Icons.link_off_rounded),
                            label: const Text('Leave current connection to rejoin'),
                          ),
                        ],
                      ],
                    ),
                  ),
                ],
                if (!widget.selectionLocked) ...[
                  const SizedBox(height: 20),
                  const Text(
                    'YOUR ROLE',
                    style: TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w800,
                      color: WaveColors.muted,
                    ),
                  ),
                  const SizedBox(height: 8),
                  SegmentedButton<SessionRole>(
                    segments: const [
                      ButtonSegment(
                        value: SessionRole.host,
                        label: Text('Host'),
                        icon: Icon(Icons.mic_rounded),
                      ),
                      ButtonSegment(
                        value: SessionRole.receiver,
                        label: Text('Receiver'),
                        icon: Icon(Icons.headphones_rounded),
                      ),
                    ],
                    selected: {_role},
                    onSelectionChanged: _busy
                        ? null
                        : (value) {
                            _changeRole(value.first);
                          },
                  ),
                  const SizedBox(height: 20),
                  const Text(
                    'LOCAL CONNECTION',
                    style: TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w800,
                      color: WaveColors.muted,
                    ),
                  ),
                  const SizedBox(height: 8),
                  Wrap(
                    spacing: 8,
                    runSpacing: 6,
                    children: [
                      ChoiceChip(
                        label: const Text('Bluetooth'),
                        avatar: const Icon(Icons.bluetooth, size: 17),
                        selected: _method == TransferMethod.bluetooth,
                        onSelected: _busy
                            ? null
                            : (_) => _changeMethod(TransferMethod.bluetooth),
                      ),
                      ChoiceChip(
                        label: const Text('Wi-Fi'),
                        avatar: const Icon(Icons.wifi, size: 17),
                        selected: _method == TransferMethod.wifi,
                        onSelected: _busy
                            ? null
                            : (_) => _changeMethod(TransferMethod.wifi),
                      ),
                      ChoiceChip(
                        label: const Text('Hotspot'),
                        avatar: const Icon(Icons.wifi_tethering, size: 17),
                        selected: _method == TransferMethod.hotspot,
                        onSelected: _busy
                            ? null
                            : (_) => _changeMethod(TransferMethod.hotspot),
                      ),
                    ],
                  ),
                ],
                if (_role == SessionRole.receiver &&
                    _method == TransferMethod.bluetooth) ...[
                  const SizedBox(height: 12),
                  WaveGlassCard(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        const Text(
                          'PAIRED BLUETOOTH HOST',
                          style: TextStyle(
                            fontSize: 12,
                            fontWeight: FontWeight.w800,
                            color: WaveColors.muted,
                          ),
                        ),
                        const SizedBox(height: 8),
                        DropdownButtonFormField<String>(
                          key: ValueKey(
                            '${_pairedHosts.length}-$_selectedBluetoothHost',
                          ),
                          initialValue: _selectedBluetoothHost,
                          isExpanded: true,
                          decoration: const InputDecoration(
                            labelText: 'Select Host phone',
                          ),
                          items: _pairedHosts
                              .map(
                                (device) => DropdownMenuItem<String>(
                                  value: device['address']!,
                                  child: Text(
                                    '${device['name'] ?? 'Device'} · '
                                    '${device['address']}',
                                    overflow: TextOverflow.ellipsis,
                                  ),
                                ),
                              )
                              .toList(),
                          onChanged: _busy
                              ? null
                              : (value) => setState(
                                  () => _selectedBluetoothHost = value,
                                ),
                        ),
                        Align(
                          alignment: Alignment.centerRight,
                          child: TextButton.icon(
                            onPressed: _loadingBluetooth || _busy
                                ? null
                                : _loadPairedHosts,
                            icon: const Icon(Icons.refresh_rounded, size: 18),
                            label: Text(
                              _loadingBluetooth
                                  ? 'Scanning paired devices...'
                                  : 'Refresh paired devices',
                            ),
                          ),
                        ),
                        if (_bluetoothMessage != null)
                          Text(
                            _bluetoothMessage!,
                            style: const TextStyle(
                              color: WaveColors.muted,
                              fontSize: 12,
                            ),
                          ),
                      ],
                    ),
                  ),
                ],
                const SizedBox(height: 20),
                TextField(
                  controller: _displayName,
                  decoration: const InputDecoration(
                    labelText: 'Your display name',
                    prefixIcon: Icon(Icons.person_outline_rounded),
                  ),
                ),
                const SizedBox(height: 12),
                if (_role == SessionRole.host) ...[
                  DropdownButtonFormField<String>(
                    initialValue: _mode,
                    isExpanded: true,
                    decoration: const InputDecoration(
                      labelText: 'Translation mode',
                    ),
                    items: const [
                      DropdownMenuItem<String>(
                        value: 'conversation',
                        child: Text('One-to-One · Two-way conversation',
                          maxLines: 1, overflow: TextOverflow.ellipsis),
                      ),
                      DropdownMenuItem<String>(
                        value: 'broadcast',
                        child: Text('One-to-Many · Host broadcast',
                          maxLines: 1, overflow: TextOverflow.ellipsis),
                      ),
                    ],
                    onChanged:_busy?null:(value){if(value!=null)setState((){_mode=value;});},
                  ),
                  const SizedBox(height:12),
                  Text('Up to $_roomCapacity participants in this translation room',
                    style:const TextStyle(fontSize:12,color:WaveColors.muted)),
                  SwitchListTile(
                    value:_joinApproval,
                    title:const Text('Host join approval'),
                    subtitle:const Text('New receivers need separate Host authorization.'),
                    onChanged:_busy?null:(yes)=>setState((){_joinApproval=yes;}),
                  ),
                  const SizedBox(height:12),
                  TextField(
                    controller: _roomName,
                    decoration: const InputDecoration(
                      labelText: 'Room name',
                      prefixIcon: Icon(Icons.meeting_room_outlined),
                    ),
                  ),
                  const SizedBox(height: 12),
                  DropdownButtonFormField<String>(
                    initialValue: _source,
                    decoration: const InputDecoration(
                      labelText: 'Host speaking language',
                    ),
                    items: const [
                      DropdownMenuItem(
                        value: 'Tamil',
                        child: Text('Tamil'),
                      ),
                      DropdownMenuItem(
                        value: 'English',
                        child: Text('English'),
                      ),
                      DropdownMenuItem(
                        value: 'Sinhala',
                        child: Text('Sinhala · gateway mode'),
                      ),
                    ],
                    onChanged: _busy
                        ? null
                        : (v) {
                            if (v != null) setState(() { _source=v; _target=v=='Tamil'?'English':'Tamil'; });
                          },
                  ),
                ] else ...[
                  TextField(
                    controller: _invite,
                    maxLines: 2,
                    decoration: InputDecoration(
                      labelText: 'Secure invitation from Host',
                      hintText: 'W6:WAVE1234#... ',
                      prefixIcon: const Icon(Icons.vpn_key_outlined),
                      suffixIcon: IconButton(
                        tooltip: 'Scan Host QR invitation',
                        onPressed: _busy ? null : _scanTranslationInvite,
                        icon: const Icon(Icons.qr_code_scanner_rounded),
                      ),
                    ),
                  ),
                  const SizedBox(height: 6),
                  const Text(
                    'Scan the Host QR or enter the complete invitation manually. '
                    'Camera access is requested only when scanning.',
                    style: TextStyle(fontSize: 12, color: WaveColors.muted),
                  ),
                  const SizedBox(height: 12),
                  const Text(
                    'Choose the same local connection technology as Host. '
                    'A room code alone is not sufficient: use the complete invite.',
                    style: TextStyle(fontSize: 12, color: WaveColors.muted),
                  ),
                  const SizedBox(height: 12),
                  DropdownButtonFormField<String>(
                    initialValue:_target,
                    decoration:const InputDecoration(
                      labelText:'My listening language',
                      prefixIcon:Icon(Icons.translate_rounded),
                    ),
                    items:const [
                      DropdownMenuItem(value:'English',child:Text('English')),
                      DropdownMenuItem(value:'Tamil',child:Text('Tamil')),
                      DropdownMenuItem(value:'Sinhala',child:Text('Sinhala')),
                    ],
                    onChanged:_busy?null:(v){if(v!=null)setState((){_target=v;});},
                  ),
                  const SizedBox(height:6),
                  const Text('Receiver microphone is OFF in Broadcast Mode.',
                    style:TextStyle(fontSize:12,color:WaveColors.muted)),
                ],
                const SizedBox(height: 16),
                if (_error != null)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 12),
                    child: Text(
                      _error!,
                      style: const TextStyle(color: WaveColors.danger),
                    ),
                  ),
                SizedBox(
                  height: 54,
                  child: FilledButton.icon(
                    onPressed: _busy || _nativeSessionActive
                        ? null
                        : _enterRoom,
                    icon: _busy
                        ? const SizedBox(
                            width: 18,
                            height: 18,
                            child: CircularProgressIndicator(strokeWidth: 2),
                          )
                        : Icon(
                            _role == SessionRole.host
                                ? Icons.add_call
                                : Icons.login,
                          ),
                    label: Text(
                      _busy
                          ? 'Connecting...'
                          : _role == SessionRole.host
                          ? 'Create Translation Room'
                          : 'Join Translation Room',
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    ),
  );
}

/// Receiver-side Live Translation QR scanner. A scan only fills the existing
/// secure-invitation field; the normal Join flow still validates room proof,
/// permissions, expiry/availability and host authorization.
class _TranslationInviteScannerScreen extends StatefulWidget {
  const _TranslationInviteScannerScreen();

  @override
  State<_TranslationInviteScannerScreen> createState() =>
      _TranslationInviteScannerScreenState();
}

class _TranslationInviteScannerScreenState
    extends State<_TranslationInviteScannerScreen> {
  final MobileScannerController _scanner = MobileScannerController(
    formats: const [BarcodeFormat.qrCode],
    detectionSpeed: DetectionSpeed.noDuplicates,
  );
  bool _completed = false;
  String? _error;
  String? _lastRejected;

  void _onDetect(BarcodeCapture capture) {
    if (_completed) return;
    for (final barcode in capture.barcodes) {
      final raw = barcode.rawValue?.trim();
      if (raw == null || raw.isEmpty) continue;
      try {
        parseSecureWaveInvite(raw);
        _completed = true;
        Navigator.of(context).pop<String>(raw);
        return;
      } on FormatException {
        if (_lastRejected != raw && mounted) {
          _lastRejected = raw;
          setState(() => _error =
              'This QR is not a valid WAVE secure invitation. Keep scanning or enter it manually.');
        }
      }
    }
  }

  @override
  void dispose() {
    _scanner.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => WavePage(
    title: 'Scan Host QR',
    subtitle: 'Live Translation • Receiver invitation',
    children: [
      const SizedBox(height: 8),
      ClipRRect(
        borderRadius: BorderRadius.circular(24),
        child: SizedBox(
          height: 390,
          child: MobileScanner(
            controller: _scanner,
            onDetect: _onDetect,
          ),
        ),
      ),
      const SizedBox(height: 12),
      if (_error != null)
        Padding(
          padding: const EdgeInsets.only(bottom: 10),
          child: Text(
            _error!,
            textAlign: TextAlign.center,
            style: const TextStyle(
              color: WaveColors.danger,
              fontWeight: FontWeight.w600,
            ),
          ),
        ),
      const WaveNote(
        'Allow camera access to scan. If access was denied, open app Settings. You can always cancel and enter the complete secure invitation manually. Scanning never bypasses Host approval.',
      ),
      const SizedBox(height: 8),
      Wrap(
        alignment: WrapAlignment.center,
        spacing: 8,
        children: [
          TextButton.icon(
            onPressed: () => _scanner.toggleTorch(),
            icon: const Icon(Icons.flashlight_on_rounded),
            label: const Text('Toggle Flash'),
          ),
          TextButton.icon(
            onPressed: () => WaveNative.instance.openAppSettings(),
            icon: const Icon(Icons.settings_outlined),
            label: const Text('App Settings'),
          ),
        ],
      ),
    ],
  );
}

/// Safe, actionable failure classification for the NEW translation chat UI.
/// Protects secure invitations/tokens by not exposing arbitrary native text.
/// Locked WAVE Bluetooth/Wi-Fi native code is unchanged.
String describeRoomSetupError(Object error, String stage) {
  final detail = switch (error) {
    PlatformException e => e.message ?? '',
    StateError e => e.message.toString(),
    FormatException e => e.message,
    _ => '',
  };
  final lower = detail.toLowerCase();
  String advice;
  if (lower.contains('wave_live_room_media_url') ||
      lower.contains('wave_room_media_url') ||
      lower.contains('gateway url')) {
    advice =
        'Secure Translation gateway URL is missing or invalid. '
        'Configure WAVE_LIVE_ROOM_MEDIA_URL with a wss:// endpoint.';
  } else if (lower.contains('another') && lower.contains('session') ||
      lower.contains('session_active') ||
      lower.contains('already active') ||
      lower.contains('already running')) {
    advice = 'Another WAVE room is active. Stop the existing room first.';
  } else if (lower.contains('eaddrinuse') ||
      lower.contains('address already in use') ||
      lower.contains('bind failed')) {
    advice =
        'Local Wi-Fi UDP port is busy. End other WAVE sessions, '
        'then restart this app.';
  } else if (lower.contains('wifi') ||
      lower.contains('wi-fi') ||
      lower.contains('lan') ||
      lower.contains('hotspot')) {
    advice =
        'No usable local Wi-Fi / hotspot IPv4 connection. '
        'Connect to the same local network and retry.';
  } else if (lower.contains('permission') ||
      lower.contains('foreground service') ||
      lower.contains('securityexception')) {
    advice =
        'Android permission or foreground service was denied. '
        'Check WAVE app permissions and retry.';
  } else if (lower.contains('bluetooth') || lower.contains('paired')) {
    advice =
        'Bluetooth is unavailable. Turn Bluetooth on, '
        'pair the devices, and retry.';
  } else if (lower.contains('invite') ||
      lower.contains('secret') ||
      lower.contains('invalid wave') ||
      lower.contains('room identifier')) {
    advice =
        'Secure WAVE invitation is missing or invalid. '
        'Copy the complete invitation from the Host.';
  } else if (error is FormatException) {
    advice = 'Receiver invitation format is invalid.';
  } else if (error is PlatformException) {
    advice =
        'Android native room setup failed (code: ${error.code}). '
        'Inspect Android logs for the underlying cause.';
  } else {
    advice =
        'Room setup failed (${error.runtimeType}). '
        'Inspect Flutter and Android logs.';
  }
  return '$stage: $advice';
}

class SecureWaveInvite {
  const SecureWaveInvite(
    this.room,
    this.secret,
    this.hostIp,
    this.hostSourceLanguage, [
    this.roomMode = 'conversation',
  ]);
  final String room;
  final String secret;
  final String? hostIp;
  final String? hostSourceLanguage;
  final String roomMode;
}

String translationInviteWithHostLanguage(String nativeInvite, String source,
    {String mode='conversation'}) =>
    '$nativeInvite~${source == 'Tamil' ? 'ta' : source == 'Sinhala' ? 'si' : 'en'}-${mode == 'broadcast' ? 'b' : 'c'}';

/// Mirrors the strict WAVE V6 invite format, not a new pairing mechanism.
SecureWaveInvite parseSecureWaveInvite(String rawInput) {
  final decorated = rawInput.trim();
  final marker = decorated.lastIndexOf('~');
  final suffix = marker < 0
      ? ''
      : decorated.substring(marker + 1).toLowerCase();
  final raw = marker < 0 ? decorated : decorated.substring(0, marker);
  final hostSourceLanguage = switch (suffix) {
    'ta' || 'ta-c' || 'ta-b' => 'Tamil',
    'en' || 'en-c' || 'en-b' => 'English',
    'si' || 'si-c' || 'si-b' => 'Sinhala',
    '' => null,
    _ => throw const FormatException('Invalid Host language in invitation.'),
  };
  final roomMode=suffix.endsWith('-b')?'broadcast':'conversation';
  final compact = raw.toUpperCase().startsWith('W6:');
  final legacy = raw.toUpperCase().startsWith('WAVE4:');
  if (!compact && !legacy) {
    throw const FormatException(
      'A secure W6: or WAVE4: invitation is required.',
    );
  }
  final body = raw.substring(compact ? 3 : 6);
  final pieces = body.split('#');
  if (pieces.length != 2 || pieces.last.length < 16) {
    throw const FormatException('Secure Host invite is incomplete.');
  }
  final fields = pieces.first.split('@');
  final room = fields.first.toUpperCase();
  if (fields.length > 2 || !RegExp(r'^[A-Z0-9-]{4,12}$').hasMatch(room)) {
    throw const FormatException('Invalid WAVE room identifier.');
  }
  final ip = fields.length == 2 ? fields.last.trim() : null;
  return SecureWaveInvite(
    room,
    pieces.last,
    ip == null || ip.isEmpty ? null : ip,
    hostSourceLanguage,
    roomMode,
  );
}
