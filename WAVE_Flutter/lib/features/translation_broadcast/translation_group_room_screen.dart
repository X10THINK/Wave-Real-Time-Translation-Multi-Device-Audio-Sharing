import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:qr_flutter/qr_flutter.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:wave_flutter/core/config/wave_supabase.dart';
import 'package:wave_flutter/core/native/wave_native.dart';
import 'package:wave_flutter/core/theme/wave_theme.dart';
import 'package:wave_flutter/core/theme/wave_design.dart';
import 'package:wave_flutter/core/ui/wave_background.dart';
import 'package:wave_flutter/core/ui/wave_widgets.dart';
import 'package:wave_flutter/domain/models/wave_session.dart';
import 'package:wave_flutter/state/wave_scope.dart';

import 'group_media_controller.dart';

/// Translation-only room UI. Existing translation transport and audio engines remain unchanged.
class TranslationGroupRoomScreen extends StatefulWidget {
  const TranslationGroupRoomScreen({super.key,required this.roomId,
    required this.method,required this.role,required this.mode,
    required this.source,required this.target,required this.roomProof,
    required this.capacity,this.joinApproval=false,this.inviteCode});
  final String roomId;
  final TransferMethod method;
  final SessionRole role;
  final String mode;
  final String source;
  final String target;
  final String roomProof;
  final int capacity;
  final bool joinApproval;
  final String? inviteCode;
  static OverlayEntry? _owner;
  static TranslationGroupRoomScreen? active;
  static _TranslationGroupRoomScreenState? _activeState;

  static Future<void> holdRoomAudio(String id) async {
    final state = _activeState;
    if (state == null || !state.mounted || state.widget.roomId != id) {
      throw StateError('Open the active Translation room before making a call.');
    }
    await state._holdRoomAudio();
    hide();
  }

  static void allowRoomAudio(String id) {
    final state = _activeState;
    if (state?.widget.roomId == id) state?.media.resumeAfterCall();
  }

  static bool get visible => _page != null;

  static Route<void>? _page;
  static final _roomNavigator = GlobalKey<NavigatorState>();

  static void _back() {
    final roomNavigator = _roomNavigator.currentState;
    if (roomNavigator != null && roomNavigator.canPop()) {
      unawaited(roomNavigator.maybePop());
    } else {
      hide();
    }
  }

  static Future<void> show(BuildContext context, TranslationGroupRoomScreen room) async {
    final navigator = Navigator.of(context, rootNavigator: true);
    if (active != null && active!.roomId != room.roomId) {
      throw StateError('End the current translation room first.');
    }
    if (_page != null) return;
    final route = MaterialPageRoute<void>(
      builder: (_) => PopScope<void>(
        canPop: false,
        onPopInvokedWithResult: (didPop, _) {
          if (!didPop) _back();
        },
        child: const SizedBox.expand(),
      ),
    );
    _page = route;
    final closed = navigator.push(route);
    if (_owner == null) {
      active = room;
      // Keep room dialogs inside the room overlay. Root Navigator dialogs
      // otherwise render underneath this retained OverlayEntry.
      _owner = OverlayEntry(
        maintainState: true,
        builder: (_) => Offstage(
          offstage: _page == null,
          child: Navigator(
            key: _roomNavigator,
            onGenerateRoute: (_) =>
                MaterialPageRoute<void>(builder: (_) => room),
          ),
        ),
      );
      navigator.overlay!.insert(_owner!);
    }
    _owner!.markNeedsBuild();
    try { await closed; } finally {
      if (identical(_page, route)) {
        _page = null;
        _owner?.markNeedsBuild();
      }
    }
  }

  static void hide() {
    final page = _page;
    if (page != null && page.isActive) page.navigator?.removeRoute(page);
  }
  static void finish() {
    hide();
    _owner?.remove();
    _owner?.dispose();
    _owner = null;
    _page = null;
    active = null;
  }
  @override
  State<TranslationGroupRoomScreen> createState() => _TranslationGroupRoomScreenState();
}

class _TranslationGroupRoomScreenState extends State<TranslationGroupRoomScreen> with WidgetsBindingObserver {
  late final GroupMediaController media;
  bool _consent=false;
  bool _joining=true;
  bool _leaving=false;
  bool _captions=true;
  String? _error;
  int? _creditMs;
  Timer? _pendingPoll;
  Timer? _renewTimer;
  Timer? _membershipHeartbeat;
  int _heartbeatFailures=0;
  bool _connectInFlight=false;
  StreamSubscription<AuthState>? _authEvents;
  List<String> _pendingCloud=[];
  static const MethodChannel _overlayControl = MethodChannel('wave.translation/overlay_control');
  static const MethodChannel _overlayActions = MethodChannel('wave.translation/overlay_actions');
  bool _overlayPrompted=false;
  bool _overlayVisible=false;

  String _selectedTarget='en';
  bool get host=>widget.role==SessionRole.host;
  bool get broadcast=>media.connected ? media.mode=='broadcast' : widget.mode=='broadcast';
  bool get micAllowed=>host || !broadcast;
  int get cloudCapacity => widget.mode=='conversation' ? 2 :
      widget.method==TransferMethod.bluetooth ? 20 : widget.capacity+1;

  static const codes=<String,String>{'ta':'Tamil','en':'English','si':'Sinhala'};

  @override
  void initState() {
    super.initState();
    TranslationGroupRoomScreen._activeState = this;
    WidgetsBinding.instance.addObserver(this);
    _overlayActions.setMethodCallHandler((call) async {
      if (call.method == 'overlayAction' && mounted) {
        await _applyOverlayAction(call.arguments?.toString() ?? '');
      }
    });
    unawaited(_consumePendingOverlayAction());
    _selectedTarget=widget.target;
    media = GroupMediaController(
      roomId: widget.roomId,
      role: host ? 'host' : 'receiver',
      allowLocalRelay: widget.method != TransferMethod.bluetooth,
    );
    media.addListener(_refresh);
    WaveNative.instance.addListener(_nativeStateChanged);
    WidgetsBinding.instance.addPostFrameCallback((_) {if(mounted)unawaited(_connect());});
  }

  void _nativeStateChanged() {
    if (mounted && !_leaving && !WaveNative.instance.running) unawaited(_leave());
  }

  void _refresh() {
    if (mounted) setState(() {});
    if (media.roomEnded && !_leaving) {
      _leaving = true;
      unawaited(_finishAfterServerEnd());
    }
    if (_overlayVisible) unawaited(_updateOverlay());
  }

  Future<void> _finishAfterServerEnd() async {
    _pendingPoll?.cancel();
    _renewTimer?.cancel();
    _membershipHeartbeat?.cancel();
    try { await media.close(); } catch (_) {}
    try { await WaveNative.instance.stop(); } catch (_) {}
    if (!mounted) return;
    WaveScope.of(context).endSession(widget.roomId);
    TranslationGroupRoomScreen.finish();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.paused || state == AppLifecycleState.hidden) {

      unawaited(_showOverlay());
    } else if (state == AppLifecycleState.resumed) {

      unawaited(_showOverlay());
    }
  }

  Future<void> _consumePendingOverlayAction() async {
    try {
      final action = await _overlayActions.invokeMethod<String>('getPendingAction');
      if (action != null && mounted) {
        await _overlayActions.invokeMethod<void>('clearPendingAction');
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted) unawaited(_applyOverlayAction(action));
        });
      }
    } catch (_) {}
  }

  Future<void> _applyOverlayAction(String action) async {
    try { await _overlayActions.invokeMethod<void>('clearPendingAction'); } catch (_) {}
    if (action == 'open' && mounted) {
      unawaited(TranslationGroupRoomScreen.show(context, widget));
    } else if (action == 'toggleMic') {
      await _toggleMicrophone();
    } else if (action == 'stop') {
      await _leave();
    }
  }

  Future<bool> _hasOverlayPermission() async {
    try { return await _overlayControl.invokeMethod<bool>('hasPermission') ?? false; }
    catch (_) { return false; }
  }

  Future<void> _offerOverlayPermission() async {
    if (_overlayPrompted || !mounted) return;
    _overlayPrompted = true;
    if (await _hasOverlayPermission() || !mounted) return;
    final allow = await showDialog<bool>(
      context: context,
      useRootNavigator: false,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Enable floating translation controls?'),
        content: const Text('WAVE can show a small control bubble while you use other apps. You can still use the ongoing notification if you do not enable this permission.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(dialogContext, false), child: const Text('Not now')),
          FilledButton(onPressed: () => Navigator.pop(dialogContext, true), child: const Text('Enable')),
        ],
      ),
    );
    if (allow == true && mounted) {
      try { await _overlayControl.invokeMethod<void>('requestPermission'); }
      catch (_) {}
    }
  }

  Future<void> _showOverlay() async {
    if (!mounted || _leaving || !media.connected) return;
    if (!await _hasOverlayPermission() || !mounted) return;
    try {
      _overlayVisible = await _overlayControl.invokeMethod<bool>('show', {
        'micEnabled': media.microphoneActive,
        'title': 'WAVE Translate · ${widget.roomId}',
      }) ?? false;
    } catch (_) { _overlayVisible = false; }
  }

  Future<void> _updateOverlay() async {
    if (!_overlayVisible) return;
    try {
      await _overlayControl.invokeMethod<void>('update', {
        'micEnabled': media.microphoneActive,
        'title': 'WAVE Translate · ${widget.roomId}',
      });
    } catch (_) {}
  }

  Future<void> _hideOverlay() async {
    if (!_overlayVisible) return;
    _overlayVisible = false;
    try { await _overlayControl.invokeMethod<void>('hide'); } catch (_) {}
  }

  String _safeRoomFailure(Object error) {
    if (error is FunctionException) {
      final details = error.details;
      final code = details is Map
          ? (details['error'] ?? details['err'])?.toString()
          : null;
      return code == null || code.isEmpty
          ? 'HTTP ${error.status}'
          : '$code (HTTP ${error.status})';
    }
    if (error is StateError) {
      final value = error.message.toString();
      // Error messages are authored locally; do not surface arbitrary provider
      // payloads, credentials, WebSocket URLs or request headers.
      if (value.length <= 180 &&
          !value.contains('Bearer ') &&
          !value.contains('access_token') &&
          !value.contains('wss://')) return value;
      return 'The secure room setup was rejected.';
    }
    if (error is TimeoutException) return 'Timed out while connecting.';
    return 'Unexpected ${error.runtimeType} failure.';
  }

  Future<void> _connect() async {
    if(_connectInFlight || _leaving || !mounted)return;
    _connectInFlight = true;
    var stage = 'account/session validation';
    if(mounted)setState(() {_joining=true;_error=null;});
    try {
      final client=await WaveSupabase.client();
      _authEvents ??= client.auth.onAuthStateChange.listen((state) {
        if(state.event==AuthChangeEvent.signedOut && mounted && !_leaving) {
          unawaited(_leave()); // A signed-out user must not keep a native room alive.
        }
      });
      if(client.auth.currentSession==null || client.auth.currentUser?.isAnonymous==true) {
        throw StateError('Sign in to use Live Translation.');
      }
      // Same secure WAVE invite proof used by Version A. The Edge Function
      // owns membership/approval. A WebSocket QR never grants access alone.
      stage = 'Supabase room authorization';
      var access=await client.functions.invoke('translation-room-access',body:{
        'room_id':widget.roomId,
        'room_proof':widget.roomProof,
        'role':host?'host':'receiver',
        'room_mode':widget.mode,
        'source_language':widget.source,
        'target_language':_selectedTarget,
        'transport':widget.method.name,
        'max_participants':cloudCapacity,
        'access_policy':widget.joinApproval?'approved_members':'invite_only',
      });
      // Host approval can be asynchronous; stay in the Lobby rather than
      // fabricating a successful room join or exposing an unapproved stream.
      for(var attempts=0; attempts<20 && mounted && !host &&
          access.status==202 && access.data is Map &&
          (access.data as Map)['error']=='approval_pending';attempts++) {
        setState(() {_error='Waiting for Host approval…';});
        await Future<void>.delayed(const Duration(seconds:3));
        if(!mounted)return;
        access=await client.functions.invoke('translation-room-access',body:{
          'room_id':widget.roomId,'room_proof':widget.roomProof,
          'role':'receiver','room_mode':widget.mode,
          'source_language':widget.source,'target_language':_selectedTarget,
          'transport':widget.method.name,'max_participants':cloudCapacity,
        });
      }
      if(access.status!=200 || access.data is! Map ||
          (access.data as Map)['authorized']!=true) {
        final payload = access.data is Map ? access.data as Map : const {};
        final code = payload['error']?.toString() ?? 'unexpected_response';
        throw StateError('Room authorization failed: $code (HTTP ${access.status}).');
      }
      if((access.data as Map)['room_mode'] != widget.mode) {
        throw StateError('Room mode mismatch. Rejoin with the correct Host invitation.');
      }
      stage = 'secure live-media gateway connection';
      await media.retryConnection();
      _membershipHeartbeat?.cancel();
      unawaited(_sendMembershipHeartbeat());
      _membershipHeartbeat = Timer.periodic(
        const Duration(seconds: 30), (_) => unawaited(_sendMembershipHeartbeat()),
      );
      await _refreshCredits();
      if (mounted) { await _offerOverlayPermission(); await _showOverlay(); }
      if(mounted)setState(() {_joining=false;_error=null;});
      if(host && widget.joinApproval) {
        _pendingPoll?.cancel();
        _pendingPoll=Timer.periodic(const Duration(seconds:5), (_)=>unawaited(_loadPending()));
        unawaited(_loadPending());
      }
      if (host) {
        _renewTimer?.cancel();
        _renewTimer = Timer.periodic(const Duration(minutes:10), (_) => unawaited(_renewRoom()));
      }
    } catch (error) {
      if(mounted)setState(() {
        _joining=false;
        _error='$stage failed: ${_safeRoomFailure(error)}';
      });
    } finally {
      _connectInFlight = false;
    }
  }

  Future<void> _sendMembershipHeartbeat() async {
    if (_leaving || !mounted) return;
    try {
      final client = await WaveSupabase.client();
      final response = await client.functions.invoke('translation-room-access', body: {
        'action': 'heartbeat',
        'room_id': widget.roomId,
        'room_proof': widget.roomProof,
        'role': host ? 'host' : 'receiver',
        'room_mode': widget.mode,
        'source_language': widget.source,
        'target_language': _selectedTarget,
        'transport': widget.method.name,
        'max_participants': cloudCapacity,
        'connection_state': media.connected ? 'online_direct' : 'reconnecting',
      });
      if (response.status != 200) throw StateError('membership heartbeat rejected');
      _heartbeatFailures = 0;
    } catch (_) {
      _heartbeatFailures++;
      // Do not interrupt audio for a transient heartbeat failure. Abandoned
      // slots expire after 90 seconds; a later heartbeat repairs membership.
      if (_heartbeatFailures >= 3 && mounted && !_leaving) {
        setState(() => _error = 'Room membership is reconnecting. Check the network; your room has not been ended.');
      }
    }
  }

  Future<void> _renewRoom() async {
    if (!host || _leaving || !mounted) return;
    try {
      final client=await WaveSupabase.client();
      final result=await client.functions.invoke('translation-room-access',body:{
        'action':'renew','room_id':widget.roomId,'room_proof':widget.roomProof,
        'role':'host','room_mode':widget.mode,'source_language':widget.source,
        'target_language':_selectedTarget,'max_participants':cloudCapacity,
        'transport':widget.method.name,
      });
      if(result.status != 200) throw StateError('Room renewal rejected');
    } catch (_) {
      if (mounted) setState(() {
        _error='Room renewal unavailable. Check the network; the session may expire.';
      });
    }
  }

  Future<void> _loadPending() async {
    if(!host || _leaving || !mounted)return;
    try {
      final client=await WaveSupabase.client();
      final response=await client.functions.invoke('translation-room-access',body:{
        'action':'pending','room_id':widget.roomId,
        'room_proof':widget.roomProof,'role':'host',
        'room_mode':widget.mode,'source_language':widget.source,
        'target_language':_selectedTarget,'max_participants':cloudCapacity,
        'transport':widget.method.name,
      });
      if(response.status==200 && response.data is Map) {
        final pending=(response.data as Map)['pending'];
        if(mounted && pending is List)setState(() {_pendingCloud=pending.whereType<String>().toList();});
      }
    } catch (_) {}
  }

  Future<void> _approveCloud(String userId, bool approved) async {
    try {
      final client=await WaveSupabase.client();
      final response=await client.functions.invoke('translation-room-access',body:{
        'action':'approve','room_id':widget.roomId,'room_proof':widget.roomProof,
        'role':'host','room_mode':widget.mode,'source_language':widget.source,
        'target_language':_selectedTarget,'max_participants':cloudCapacity,
        'transport':widget.method.name,'member_user_id':userId,'approved':approved,
      });
      if(response.status!=200)throw StateError('Failed approval');
      await _loadPending();
    } catch (_) {
      if(mounted)setState(() {_error='Could not update room membership approval.';});
    }
  }

  Future<void> _refreshCredits() async {
    if(!host)return;
    try {
      final client=await WaveSupabase.client();
      final id=client.auth.currentUser?.id;
      if(id==null)return;
      final row=await client.from('wave_translation_wallets')
          .select('remaining_ms').eq('user_id',id).maybeSingle();
      if(mounted)setState(() {_creditMs=(row?['remaining_ms'] as num?)?.toInt()??0;});
      if(_creditMs!=null && _creditMs! > 500)media.checkCreditResume();
    } catch (_) {
      if(mounted)setState(() {_creditMs=null;});
    }
  }

  Future<void> _switchLanguage(String language) async {
    if(host || _selectedTarget==language || !media.connected)return;
    final before=_selectedTarget;
    setState(() {_selectedTarget=language;});
    try {
      final client=await WaveSupabase.client();
      final reply=await client.functions.invoke('translation-room-access',body:{
        'room_id':widget.roomId,'room_proof':widget.roomProof,
        'role':'receiver','room_mode':widget.mode,
        'source_language':widget.source,'target_language':language,
        'transport':widget.method.name,'max_participants':widget.capacity,
      });
      if(reply.status!=200)throw StateError('Room language authorization failed');
      await media.refreshLanguage(language);
    }catch(_) {
      if(mounted)setState(() {_selectedTarget=before;
        _error='Language switch unavailable. Try again while connected.';});
    }
  }

  Future<void> _holdRoomAudio() async {
    await media.holdForCall();
    if (mounted) setState(() => _consent = false);
  }

  Future<void> _toggleMicrophone() async {
    try {
      if(media.microphoneActive)await media.stopMic();
      else if(_consent)await media.startMic();
    } catch (_) {
      if(mounted)setState(() {_error='Microphone unavailable. Check permission, credits and the room connection.';});
    }
  }

  Future<void> _leave() async {
    if (!host) {
      await _performLeave('leave');
      return;
    }
    final choice = await showDialog<String>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('End WAVE session?'),
        content: const Text('Choose whether to disconnect only this Host or close the room for every Receiver.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(dialogContext), child: const Text('Cancel')),
          TextButton(onPressed: () => Navigator.pop(dialogContext, 'host_offline'), child: const Text('Leave for me')),
          FilledButton(onPressed: () => Navigator.pop(dialogContext, 'close'), child: const Text('End for everyone')),
        ],
      ),
    );
    if (choice != null) await _performLeave(choice);
  }

  Future<void> _performLeave(String action) async {
    if(_leaving)return;
    _pendingPoll?.cancel();
    _renewTimer?.cancel();
    _membershipHeartbeat?.cancel();
    setState(() {_leaving=true;});
    try {
      // Leave-for-me keeps the cloud room active for a 30-second Host rejoin
      // window. End-for-everyone closes membership and broadcasts room_ended.
      try {
        final client = await WaveSupabase.client();
        await client.functions.invoke('translation-room-access',body:{
          'action': action,
          'room_id':widget.roomId,
          'room_proof':widget.roomProof,
          'role':host ? 'host' : 'receiver',
          'room_mode':widget.mode,
          'source_language':widget.source,
          'target_language':_selectedTarget,
          'transport':widget.method.name,
          'max_participants':cloudCapacity,
        });
      } catch (_) {
        // Local cleanup must still complete if the network is unavailable.
        // A stale receiver slot also expires after its heartbeat TTL.
      }
      await media.close();
      await WaveNative.instance.stop();
      if(!mounted)return;
      WaveScope.of(context).endSession(widget.roomId);
      TranslationGroupRoomScreen.finish();
    } catch (_) {
      if(mounted)setState(() {_leaving=false;_error='Could not safely leave the session.';});
    }
  }

  @override
  void dispose() {
    if (identical(TranslationGroupRoomScreen._activeState, this)) {
      TranslationGroupRoomScreen._activeState = null;
    }
    _pendingPoll?.cancel();
    _renewTimer?.cancel();
    unawaited(_authEvents?.cancel());
    WidgetsBinding.instance.removeObserver(this);
    _overlayActions.setMethodCallHandler(null);
    unawaited(_hideOverlay());
    WaveNative.instance.removeListener(_nativeStateChanged);
    media.removeListener(_refresh);
    unawaited(media.close());
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(
      title: const Text('Translate', style: TextStyle(fontWeight: FontWeight.w800)),
      backgroundColor: Colors.transparent,
      leading: const IconButton(
        tooltip: 'Back',
        icon: Icon(Icons.arrow_back_rounded),
        onPressed: TranslationGroupRoomScreen.hide,
      ),
      actions: [
        IconButton(tooltip: 'End session', icon: const Icon(Icons.stop_circle_outlined), onPressed: _leave),
        if (host && widget.inviteCode != null)
          IconButton(
            tooltip: 'Show room QR',
            icon: const Icon(Icons.qr_code_rounded),
            onPressed: () => showDialog<void>(
              context: context,
              useRootNavigator: false,
              builder: (dialogContext) => AlertDialog(
                title: const Text('Secure WAVE room QR'),
                scrollable: true,
                content: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    SizedBox.square(
                      dimension: 210,
                      child: QrImageView(data: widget.inviteCode!, version: QrVersions.auto),
                    ),
                    const SizedBox(height: 8),
                    const Text('Only signed-in authorized receivers may join.',
                      textAlign: TextAlign.center, style: TextStyle(fontSize: 12)),
                  ],
                ),
                actions: [
                  TextButton(onPressed: () => Navigator.pop(dialogContext), child: const Text('Close')),
                  TextButton(
                    onPressed: () {
                      Clipboard.setData(ClipboardData(text: widget.inviteCode!));
                      Navigator.pop(dialogContext);
                    },
                    child: const Text('Copy invite'),
                  ),
                ],
              ),
            ),
          ),
      ],
    ),
    body: WaveBackground(
      child: SafeArea(
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 640),
            child: Column(
              children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(12, 6, 12, 8),
                  child: WaveGlassCard(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            Expanded(
                              child: Text(
                                '${widget.roomId} · ${widget.method.label}',
                                style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 16),
                              ),
                            ),
                            WaveStatusBadge(
                              media.connected ? 'Connected' : _joining ? 'Connecting' : 'Reconnect',
                              color: media.connected ? WaveColors.success : WaveColors.warning,
                            ),
                          ],
                        ),
                        const SizedBox(height: 7),
                        Text(
                          broadcast
                              ? 'Host broadcast · ${codes[widget.source]} · Listening room'
                              : 'Two-way translation · ${codes[widget.source]} ↔ ${codes[_selectedTarget]}',
                          style: const TextStyle(fontSize: 13, color: WaveColors.muted),
                        ),
                        const SizedBox(height: 5),
                        Text(
                          media.connectionDiagnostic,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: 11,
                            fontWeight: FontWeight.w700,
                            color: media.connected ? WaveColors.deepTeal : WaveColors.warning,
                          ),
                        ),
                        if (host) ...[
                          const Divider(height: 18),
                          Row(
                            children: [
                              Expanded(
                                child: Text(
                                  _creditMs == null
                                      ? 'Processed minutes unavailable'
                                      : '${(_creditMs! / 60000).toStringAsFixed(2)} processed minutes left',
                                  style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w700),
                                ),
                              ),
                              IconButton(
                                tooltip: 'Refresh processed minutes',
                                visualDensity: VisualDensity.compact,
                                onPressed: _refreshCredits,
                                icon: const Icon(Icons.refresh_rounded),
                              ),
                            ],
                          ),
                        ] else
                          Padding(
                            padding: const EdgeInsets.only(top: 5),
                            child: DropdownButtonFormField<String>(
                              initialValue: _selectedTarget,
                              isExpanded: true,
                              decoration: const InputDecoration(
                                labelText: 'My listening language',
                                isDense: true,
                              ),
                              items: codes.entries.map((entry) => DropdownMenuItem(
                                value: entry.key,
                                child: Text(entry.value),
                              )).toList(),
                              onChanged: media.connected
                                  ? (value) { if (value != null) unawaited(_switchLanguage(value)); }
                                  : null,
                            ),
                          ),
                      ],
                    ),
                  ),
                ),
                if (host && _pendingCloud.isNotEmpty)
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 12),
                    child: WaveGlassCard(
                      child: Column(
                        children: [
                          const Text('Receiver approvals', style: TextStyle(fontWeight: FontWeight.w800)),
                          for (final id in _pendingCloud)
                            Row(
                              children: [
                                Expanded(child: Text('Account ${id.length > 8 ? id.substring(0, 8) : id}…', style: const TextStyle(fontSize: 12))),
                                TextButton(onPressed: () => _approveCloud(id, false), child: const Text('Reject')),
                                FilledButton(onPressed: () => _approveCloud(id, true), child: const Text('Approve')),
                              ],
                            ),
                        ],
                      ),
                    ),
                  ),
                if (host && WaveNative.instance.pending.isNotEmpty)
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 12),
                    child: WaveGlassCard(
                      child: Column(
                        children: [
                          const Text('Local join requests', style: TextStyle(fontWeight: FontWeight.w800)),
                          for (final request in WaveNative.instance.pending)
                            Row(
                              children: [
                                Expanded(child: Text((request['name'] ?? 'Receiver').toString())),
                                TextButton(onPressed: () => WaveNative.instance.approve(request['id'].toString(), false), child: const Text('Reject')),
                                FilledButton(onPressed: () => WaveNative.instance.approve(request['id'].toString(), true), child: const Text('Approve')),
                              ],
                            ),
                        ],
                      ),
                    ),
                  ),
                if (_error != null || media.message != null || !GroupMediaConfiguration.configured)
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
                    child: Row(
                      children: [
                        Expanded(
                          child: Text(
                            _error ?? media.message ?? 'Secure room media gateway is not configured.',
                            style: const TextStyle(color: WaveColors.danger, fontSize: 12),
                          ),
                        ),
                        if (!media.connected && !_joining)
                          IconButton(
                            tooltip: 'Retry connection',
                            onPressed: () => unawaited(_connect()),
                            icon: const Icon(Icons.refresh_rounded),
                          ),
                      ],
                    ),
                  ),
                if (media.liveCaption.isNotEmpty && _captions)
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
                    child: WaveGlassCard(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          const Text('Live caption', style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: WaveColors.deepTeal)),
                          ConstrainedBox(
                            constraints: const BoxConstraints(maxHeight: 130),
                            child: SingleChildScrollView(
                              child: Text(media.liveCaption, style: const TextStyle(fontSize: 15, height: 1.35)),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                Expanded(
                  child: ListView.builder(
                    padding: const EdgeInsets.fromLTRB(14, 8, 14, 12),
                    itemCount: media.history.length,
                    itemBuilder: (context, index) {
                      final segment = media.history[index];
                      final outgoing = segment.outgoing;
                      return Align(
                        alignment: outgoing ? Alignment.centerRight : Alignment.centerLeft,
                        child: ConstrainedBox(
                          constraints: BoxConstraints(maxWidth: MediaQuery.sizeOf(context).width * .82),
                          child: Container(
                            margin: const EdgeInsets.only(bottom: 9),
                            padding: const EdgeInsets.symmetric(horizontal: 15, vertical: 12),
                            decoration: BoxDecoration(
                              color: outgoing ? const Color(0xFFD9F7F1) : Colors.white.withValues(alpha: .94),
                              borderRadius: BorderRadius.only(
                                topLeft: const Radius.circular(20),
                                topRight: const Radius.circular(20),
                                bottomLeft: Radius.circular(outgoing ? 20 : 6),
                                bottomRight: Radius.circular(outgoing ? 6 : 20),
                              ),
                              border: Border.all(color: Colors.white, width: 1.3),
                              boxShadow: WaveDesign.pearlShadows,
                            ),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Row(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    Text(
                                      outgoing ? 'You' : (host ? 'Receiver' : 'Host'),
                                      style: const TextStyle(fontSize: 11, fontWeight: FontWeight.w800, color: WaveColors.deepTeal),
                                    ),
                                    const SizedBox(width: 6),
                                    Text(
                                      codes[segment.language] ?? segment.language,
                                      style: const TextStyle(fontSize: 10, color: WaveColors.muted),
                                    ),
                                  ],
                                ),
                                if (_captions) ...[
                                  const SizedBox(height: 4),
                                  Text(segment.caption, style: const TextStyle(fontSize: 16, color: WaveColors.ink, height: 1.3)),
                                ],
                              ],
                            ),
                          ),
                        ),
                      );
                    },
                  ),
                ),
                Container(
                  padding: const EdgeInsets.fromLTRB(14, 8, 14, 14),
                  decoration: BoxDecoration(
                    color: const Color(0xFFEAFEFC).withValues(alpha: .97),
                    border: const Border(top: BorderSide(color: Colors.white, width: 1.2)),
                  ),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      if (media.creditPaused)
                        const Padding(
                          padding: EdgeInsets.only(bottom: 5),
                          child: Text('Credits exhausted · Translation paused', style: TextStyle(color: WaveColors.danger, fontWeight: FontWeight.w700, fontSize: 12)),
                        ),
                      if (micAllowed)
                        Material(
                          type: MaterialType.transparency,
                          child: CheckboxListTile(
                            value: _consent,
                            dense: true,
                            contentPadding: EdgeInsets.zero,
                            controlAffinity: ListTileControlAffinity.trailing,
                            title: const Text('I consent to cloud microphone translation', style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600)),
                            onChanged: media.microphoneActive ? null : (value) => setState(() => _consent = value == true),
                          ),
                        ),
                      Row(
                        mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                        children: [
                          _TranslationRoundControl(
                            tooltip: media.voiceEnabled ? 'Mute translated voice' : 'Enable translated voice',
                            icon: media.voiceEnabled ? Icons.volume_up_rounded : Icons.volume_off_rounded,
                            onPressed: () => unawaited(media.setVoiceEnabled(!media.voiceEnabled)),
                          ),
                          _TranslationRoundControl(
                            tooltip: micAllowed
                                ? (media.microphoneActive ? 'Stop speaking' : 'Start speaking')
                                : 'Listening only',
                            icon: micAllowed
                                ? (media.microphoneActive ? Icons.mic_rounded : Icons.mic_off_rounded)
                                : Icons.headphones_rounded,
                            active: micAllowed && media.microphoneActive,
                            onPressed: micAllowed && media.connected && !media.creditPaused && (media.microphoneActive || _consent)
                                ? _toggleMicrophone : null,
                          ),
                          _TranslationRoundControl(
                            tooltip: _captions ? 'Hide captions' : 'Show captions',
                            icon: _captions ? Icons.closed_caption_rounded : Icons.closed_caption_disabled_rounded,
                            onPressed: () => setState(() => _captions = !_captions),
                          ),
                        ],
                      ),
                    ],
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

class _TranslationRoundControl extends StatelessWidget {
  const _TranslationRoundControl({
    required this.tooltip,
    required this.icon,
    required this.onPressed,
    this.active = false,
  });

  final String tooltip;
  final IconData icon;
  final VoidCallback? onPressed;
  final bool active;

  @override
  Widget build(BuildContext context) => Tooltip(
    message: tooltip,
    child: Material(
      color: active ? WaveColors.teal : Colors.white,
      shape: const CircleBorder(),
      elevation: 2,
      child: IconButton(
        onPressed: onPressed,
        icon: Icon(icon, color: active ? Colors.white : WaveColors.deepTeal),
        iconSize: 27,
        constraints: const BoxConstraints.tightFor(width: 60, height: 60),
      ),
    ),
  );
}
