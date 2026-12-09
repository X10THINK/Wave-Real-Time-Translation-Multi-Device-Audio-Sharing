import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:mobile_scanner/mobile_scanner.dart';
import '../../../core/native/wave_native.dart';
import '../../../core/theme/wave_theme.dart';
import '../../../core/ui/wave_widgets.dart';
import '../../../domain/models/wave_session.dart';
import 'live_network_widgets.dart';

bool validInvite(String value) => RegExp(
  r'^(W6:|WAVE4:)[A-Za-z0-9-]{4,12}(@(?:[0-9.]+|(?:[0-9A-Fa-f]{2}:){5}[0-9A-Fa-f]{2}))?#[A-Za-z0-9_-]{22,43}$',
).hasMatch(value);

/// Direct transfer-card navigation with lifecycle-aware connectivity checks.
/// Hotspot state remains UNKNOWN where Android does not expose a public,
/// third-party-readable Soft AP state API; the native room start validates the
/// actual LAN interface before creating/joining a room.
class TransferMethodScreen extends StatefulWidget {
  final WaveFeature feature;
  final ValueChanged<TransferMethod> onContinue;
  const TransferMethodScreen({
    super.key,
    required this.feature,
    required this.onContinue,
  });

  @override
  State<TransferMethodScreen> createState() => _TransferMethodScreenState();
}

class _TransferMethodScreenState extends State<TransferMethodScreen>
    with WidgetsBindingObserver {
  bool _choosing = false;
  TransferMethod? _pendingMethod;
  BuildContext? _permissionDialogContext;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _pendingMethod = null;
    _permissionDialogContext = null;
    super.dispose();
  }

  /// true = verified enabled, false = verified disabled, null = unknown.
  Future<bool?> _readiness(TransferMethod method) async {
    try {
      switch (method) {
        case TransferMethod.wifi:
          return await WaveNative.instance.wifiReady();
        case TransferMethod.bluetooth:
          return await WaveNative.instance.bluetoothReady();
        case TransferMethod.hotspot:
          // Tethered Soft AP state is a privileged/system API on Android.
          // Do not infer OFF from a missing interface or stale Wi-Fi state.
          return null;
      }
    } catch (_) {
      return method == TransferMethod.hotspot ? null : false;
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed && _pendingMethod != null) {
      unawaited(_revalidateAfterSettings());
    }
  }

  Future<void> _revalidateAfterSettings() async {
    // Allow Android's adapter/network state to settle before querying it.
    await Future<void>.delayed(const Duration(milliseconds: 250));
    final method = _pendingMethod;
    if (!mounted || method == null) return;
    final ready = await _readiness(method);
    if (!mounted || ready != true) return;
    final dialogContext = _permissionDialogContext;
    if (dialogContext != null && dialogContext.mounted) {
      Navigator.of(dialogContext).pop(true);
    }
  }

  Future<bool> choose(TransferMethod method) async {
    if (_choosing) return false;
    setState(() => _choosing = true);
    try {
      final ready = await _readiness(method);
      if (!mounted) return false;
      if (ready != true) {
        _pendingMethod = method;
        final isUnknown = ready == null;
        final proceed = await showDialog<bool>(
          context: context,
          builder: (dialogContext) {
            _permissionDialogContext = dialogContext;
            return AlertDialog(
              title: Text(
                isUnknown ? 'Check Mobile Hotspot' : 'Turn on ${method.label}',
              ),
              content: Text(
                isUnknown
                    ? 'Android does not provide a reliable hotspot status on '
                        'every phone. If you are Host, enable your hotspot; '
                        'if you are Receiver, connect to the Host hotspot. '
                        'Return and confirm. WAVE checks for a usable local '
                        'LAN address when the room starts.'
                    : 'This method is currently disabled. Enable it in '
                        'Android Settings and return to WAVE. The screen will '
                        'continue automatically once it is enabled.',
              ),
              actions: [
                TextButton(
                  onPressed: () => Navigator.pop(dialogContext, false),
                  child: const Text('Cancel'),
                ),
                TextButton(
                  onPressed: () async {
                    try {
                      await WaveNative.instance.openNetworkSettings(method);
                    } catch (error) {
                      if (mounted) {
                        waveToast(context, 'Could not open Settings: $error');
                      }
                    }
                  },
                  child: const Text('Open Settings'),
                ),
                if (isUnknown)
                  TextButton(
                    onPressed: () => Navigator.pop(dialogContext, true),
                    child: const Text('I enabled it'),
                  ),
              ],
            );
          },
        );
        _permissionDialogContext = null;
        _pendingMethod = null;
        if (!mounted || proceed != true) return false;
        // Only the unknown hotspot path has a manual confirmation action.
        // Wi-Fi and Bluetooth dialogs close only after verified resume state.
      }
      widget.onContinue(method);
      return true;
    } finally {
      _permissionDialogContext = null;
      _pendingMethod = null;
      if (mounted) setState(() => _choosing = false);
    }
  }

  @override
  Widget build(BuildContext context) => WavePage(
    title: 'Transfer Method',
    subtitle: '${widget.feature.label} • Choose local connectivity',
    children: [
      const SizedBox(height: 14),
      WaveOptionTile(
        title: 'Wi-Fi',
        subtitle: 'Up to 10 receivers in this room; shared audio remains synchronized as possible.',
        icon: Icons.wifi_rounded,
        onTap: _choosing ? null : () => unawaited(choose(TransferMethod.wifi)),
      ),
      WaveOptionTile(
        title: 'Bluetooth',
        subtitle: 'Up to 4 receivers connected directly to the Host.',
        icon: Icons.bluetooth_rounded,
        onTap: _choosing ? null : () => unawaited(choose(TransferMethod.bluetooth)),
      ),
      WaveOptionTile(
        title: 'Mobile Hotspot',
        subtitle: 'Up to 8 receivers, if the host phone hotspot supports them.',
        icon: Icons.settings_input_antenna_rounded,
        onTap: _choosing ? null : () => unawaited(choose(TransferMethod.hotspot)),
      ),
    ],
  );
}

class RoleSelectionScreen extends StatelessWidget {
  final TransferMethod method;
  final ValueChanged<SessionRole> onSelected;
  const RoleSelectionScreen({
    super.key,
    required this.method,
    required this.onSelected,
  });
  @override
  Widget build(BuildContext context) => WavePage(
    title: 'Select Your Role',
    subtitle: 'Selected: ${method.label}',
    children: [
      const SizedBox(height: 23),
      WaveOptionTile(
        title: 'Host',
        subtitle:
            'Create a session, invite listeners, then select the media source.',
        icon: Icons.cell_tower_rounded,
        onTap: () => onSelected(SessionRole.host),
      ),
      WaveOptionTile(
        title: 'Receiver',
        subtitle: 'Join an existing session directly through the selected Host.',
        icon: Icons.headphones_rounded,
        onTap: () => onSelected(SessionRole.receiver),
      ),
    ],
  );
}

class CreateSessionScreen extends StatefulWidget {
  final TransferMethod method;
  final Future<void> Function(String, int, bool) onContinue;
  const CreateSessionScreen({
    super.key,
    required this.method,
    required this.onContinue,
  });
  @override
  State<CreateSessionScreen> createState() => _CreateSessionScreenState();
}

class _CreateSessionScreenState extends State<CreateSessionScreen> {
  int get deviceLimit => widget.method == TransferMethod.bluetooth ? 4 :
      widget.method == TransferMethod.hotspot ? 8 : 10;
  @override
  void initState() {super.initState();maxUsers = deviceLimit;}

  final room = TextEditingController(text: 'My WAVE Room');
  int maxUsers = 10;
  bool approval = false;
  bool busy = false;
  String? error;
  Future<void> submit() async {
    if (busy) return;
    if (room.text.trim().isEmpty || room.text.trim().length > 70) {
      setState(() => error = 'Use a room name between 1 and 70 characters.');
      return;
    }
    setState(() {
      busy = true;
      error = null;
    });
    try {
      await widget.onContinue(room.text.trim(), maxUsers, approval);
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  @override
  void dispose() {
    room.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => WavePage(
    title: 'Create Session',
    subtitle: 'Host • ${widget.method.label}',
    children: [
      WaveGlassCard(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            WaveField(
              controller: room,
              label: 'Room Name',
              hint: 'Enter session name',
            ),
            if (error != null)
              Text(error!, style: const TextStyle(color: Colors.red)),
            WaveLabel('Maximum Participants (up to $deviceLimit)'),
            Row(
              children: [
                IconButton.filledTonal(
                  tooltip: 'Fewer participants',
                  onPressed:
                      () => setState(
                        () => maxUsers = (maxUsers - 1).clamp(1, deviceLimit).toInt(),
                      ),
                  icon: const Icon(Icons.remove_rounded),
                ),
                Expanded(
                  child: Text(
                    '$maxUsers',
                    textAlign: TextAlign.center,
                    style: const TextStyle(
                      color: WaveColors.ink,
                      fontWeight: FontWeight.w900,
                      fontSize: 19,
                    ),
                  ),
                ),
                IconButton.filledTonal(
                  tooltip: 'More participants',
                  onPressed:
                      () => setState(
                        () => maxUsers = (maxUsers + 1).clamp(1, deviceLimit).toInt(),
                      ),
                  icon: const Icon(Icons.add_rounded),
                ),
              ],
            ),
            SwitchListTile.adaptive(
              title: const Text('Join Approval'),
              subtitle: const Text(
                'Review join requests before allowing receivers.',
              ),
              value: approval,
              onChanged: (b) => setState(() => approval = b),
              activeThumbColor: WaveColors.teal,
              contentPadding: EdgeInsets.zero,
            ),
          ],
        ),
      ),
      const SizedBox(height: 15),
    ],
    footer: WavePrimaryButton(
      title: busy ? 'Creating room…' : 'Create Room',
      icon: Icons.arrow_forward_rounded,
      onPressed: busy ? null : submit,
    ),
  );
}

class JoinSessionScreen extends StatefulWidget {
  final TransferMethod method;
  final Future<void> Function(String) onContinue;
  final VoidCallback onQr;
  const JoinSessionScreen({
    super.key,
    required this.method,
    required this.onContinue,
    required this.onQr,
  });
  @override
  State<JoinSessionScreen> createState() => _JoinSessionScreenState();
}

class _JoinSessionScreenState extends State<JoinSessionScreen> {
  bool busy = false;
  String? error;
  Future<void> join() async {
    if (busy) return;
    if (!validInvite(code.text.trim())) {
      setState(
        () => error = 'Paste the complete secure invitation from the host.',
      );
      return;
    }
    setState(() {
      busy = true;
      error = null;
    });
    try {
      await widget.onContinue(code.text.trim());
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  final code = TextEditingController();
  @override
  void dispose() {
    code.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => WavePage(
    title: 'Join Session',
    subtitle: 'Receiver • ${widget.method.label}',
    children: [
      WaveGlassCard(
        child: Column(
          children: [
            WaveField(
              controller: code,
              label: 'Secure Join Code',
              hint: 'W6:ROOM#secure-code',
            ),
            const SizedBox(height: 10),
            if (error != null)
              Text(error!, style: const TextStyle(color: Colors.red)),
            WavePrimaryButton(
              title: busy ? 'Joining…' : 'Join Room',
              icon: Icons.login_rounded,
              onPressed: busy ? null : join,
            ),
          ],
        ),
      ),
      const SizedBox(height: 18),
      WaveOptionTile(
        title: 'Scan QR Code',
        subtitle: 'Scan Host invitation to get code and IP address.',
        icon: Icons.qr_code_scanner_rounded,
        onTap: widget.onQr,
      ),
      const WaveNote(
        'Enter the compact Secure Join Code shown on Host, or scan its QR. Room ID by itself is not a secure invitation; Bluetooth also needs pairing.',
      ),
    ],
  );
}

class QrScannerScreen extends StatefulWidget {
  final ValueChanged<String> onManualCode;
  const QrScannerScreen({super.key, required this.onManualCode});
  @override
  State<QrScannerScreen> createState() => _QrScannerScreenState();
}

class _QrScannerScreenState extends State<QrScannerScreen>
    with SingleTickerProviderStateMixin {
  final code = TextEditingController();
  final scanner=MobileScannerController(
    formats:[BarcodeFormat.qrCode],
    detectionSpeed:DetectionSpeed.noDuplicates,
  );
  late final AnimationController sweep;
  bool scanned = false;

  @override
  void initState() {
    super.initState();
    sweep=AnimationController(vsync:this,
      duration:const Duration(milliseconds:2200))..repeat(reverse:true);
  }

  @override
  void dispose() {
    scanner.dispose();
    sweep.dispose();
    code.dispose();
    super.dispose();
  }

  void found(String raw) {
    if (scanned) return;
    if (!validInvite(raw)) {
      waveToast(context, 'Scan a WAVE Host invitation QR.');
      return;
    }
    scanned = true;
    Navigator.pop(context);
    widget.onManualCode(raw);
  }

  @override
  Widget build(BuildContext context) => WavePage(
    title: 'Scan WAVE QR',
    subtitle: 'Join a WAVE Host session',
    children: [
      const SizedBox(height:12),
      ClipRRect(borderRadius:BorderRadius.circular(30),child:SizedBox(
        height:330,
        child:Stack(fit:StackFit.expand,children:[
          MobileScanner(controller:scanner,onDetect:(capture){
            for(final barcode in capture.barcodes){
              final value=barcode.rawValue;
              if(value!=null && validInvite(value)) {found(value);break;}
            }
          }),
          IgnorePointer(child:DecoratedBox(decoration:BoxDecoration(
            gradient:LinearGradient(begin:Alignment.topCenter,
              end:Alignment.bottomCenter,
              colors:[Colors.black.withValues(alpha:.35),Colors.transparent,
                Colors.black.withValues(alpha:.42)]),
          ))),
          const Align(alignment:Alignment(0,-.83),child:Text('Align QR inside the frame',
            style:TextStyle(color:Colors.white,fontWeight:FontWeight.w800,fontSize:14))),
          Center(child:SizedBox(width:236,height:236,child:Stack(children:[
            CustomPaint(size:const Size(236,236),painter:_WaveQrFramePainter()),
            AnimatedBuilder(animation:sweep,builder:(context,_)=>Positioned(
              left:13,right:13,top:23+180*sweep.value,
              child:Container(height:3,decoration:BoxDecoration(
                borderRadius:BorderRadius.circular(20),
                gradient:const LinearGradient(colors:[Colors.transparent,
                    Color(0xFF73FFF4),Colors.white,Color(0xFF73FFF4),Colors.transparent]),
                boxShadow:const [BoxShadow(color:Color(0xBB62E9DC),blurRadius:14)]),
              )),),
          ]))),
          Align(alignment:Alignment.bottomCenter,child:Padding(
            padding:const EdgeInsets.only(bottom:12),
            child:TextButton.icon(
              style:TextButton.styleFrom(backgroundColor:const Color(0xC922474B),
                foregroundColor:Colors.white),
              onPressed:()=>scanner.toggleTorch(),
              icon:const Icon(Icons.flashlight_on_rounded),
              label:const Text('Toggle Flash'),
            ),
          )),
        ]),
      )),
      const SizedBox(height:13),
      const SizedBox(height:15),
      WaveField(controller:code,label:'Secure Join Code / Invitation',hint:'W6:ROOM#secure-code'),
      const SizedBox(height:12),
      WavePrimaryButton(title:'Join With Code',icon:Icons.keyboard_rounded,
        onPressed:(){if(code.text.trim().isNotEmpty)found(code.text.trim());}),
    ],
  );
}

/// Pearl-aqua corner guides and animated laser inspired by modern QR scanners.
/// Pure Flutter overlay: actual camera scanning stays with mobile_scanner.
class _WaveQrFramePainter extends CustomPainter {
  @override
  void paint(Canvas canvas,Size size) {
    final paint=Paint()..color=const Color(0xFF73FFF4)..strokeWidth=5
      ..strokeCap=StrokeCap.round..style=PaintingStyle.stroke;
    final w=size.width,h=size.height,l=28.0,r=20.0;
    for(final pair in [
      [Offset(r,r+l),Offset(r,r),Offset(r+l,r)],
      [Offset(w-r-l,r),Offset(w-r,r),Offset(w-r,r+l)],
      [Offset(r,h-r-l),Offset(r,h-r),Offset(r+l,h-r)],
      [Offset(w-r-l,h-r),Offset(w-r,h-r),Offset(w-r,h-r-l)],
    ]) {
      canvas.drawPath(Path()..moveTo(pair[0].dx,pair[0].dy)
        ..lineTo(pair[1].dx,pair[1].dy)..lineTo(pair[2].dx,pair[2].dy),paint);
    }
  }
  @override
  bool shouldRepaint(covariant _WaveQrFramePainter oldDelegate)=>false;
}

class NetworkSetupScreen extends StatefulWidget {
  final TransferMethod method;
  final SessionRole role;
  final Future<void> Function() onContinue;
  const NetworkSetupScreen({
    super.key,
    required this.method,
    required this.role,
    required this.onContinue,
  });
  @override
  State<NetworkSetupScreen> createState() => _NetworkSetupScreenState();
}

class _NetworkSetupScreenState extends State<NetworkSetupScreen> {
  bool starting = false;
  Future<void> _startOnce() async {
    if (starting)
      return; // Rapid double taps must not start two native sessions.
    setState(() => starting = true);
    try {
      await widget.onContinue();
    } finally {
      if (mounted) setState(() => starting = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final method = widget.method;
    final role = widget.role;
    final icon =
        method == TransferMethod.wifi
            ? Icons.wifi_rounded
            : method == TransferMethod.hotspot
            ? Icons.settings_input_antenna_rounded
            : Icons.bluetooth_rounded;
    final instruction =
        method == TransferMethod.wifi
            ? 'Connect all phones to the same reachable Wi-Fi LAN.'
            : method == TransferMethod.hotspot
            ? (role == SessionRole.host
                ? 'Enable Hotspot in Android Settings first.'
                : 'Join the Host phone hotspot in Android Settings first.')
            : 'Turn Bluetooth on, pair phones in Android Settings and connect a peer.';
    return WavePage(
      title: 'Network Setup',
      subtitle: '${method.label} • ${role.label}',
      children: [
        const SizedBox(height: 20),
        WaveGlassCard(
          colors: const [Color(0xFFE1FFFF), Color(0xFFACF5EE)],
          child: Column(
            children: [
              WavePearlIcon(icon: icon, size: 76),
              const SizedBox(height: 12),
              Text(
                method.label,
                style: const TextStyle(
                  color: WaveColors.ink,
                  fontWeight: FontWeight.w900,
                  fontSize: 22,
                ),
              ),
              const SizedBox(height: 8),
              Text(
                instruction,
                textAlign: TextAlign.center,
                style: const TextStyle(color: WaveColors.muted),
              ),
            ],
          ),
        ),
        const SizedBox(height: 18),
        WaveOptionTile(
          title: 'Open Android Network Settings',
          subtitle: 'Enable your selected connection method.',
          icon: Icons.settings_rounded,
          onTap: () => WaveNative.instance.openNetworkSettings(method),
        ),
      ],
      footer: WavePrimaryButton(
        title: starting ? 'Starting Network…' : 'Start Network',
        icon:
            starting
                ? Icons.hourglass_top_rounded
                : Icons.arrow_forward_rounded,
        onPressed: starting ? null : _startOnce,
      ),
    );
  }
}

class ConnectingScreen extends StatelessWidget {
  final VoidCallback onContinue;
  const ConnectingScreen({super.key, required this.onContinue});
  @override
  Widget build(BuildContext context) => WavePage(
    title: 'Connecting',
    subtitle: 'Native session verification',
    children: [
      const LiveNetworkPanel(),
      const SizedBox(height: 12),
      WavePrimaryButton(
        title: 'Continue When Connected',
        onPressed: WaveNative.instance.joined ? onContinue : null,
      ),
    ],
  );
}

class HostLobbyScreen extends StatelessWidget {
  final WaveSession session;
  final VoidCallback onStart;
  const HostLobbyScreen({
    super.key,
    required this.session,
    required this.onStart,
  });
  @override
  Widget build(BuildContext context) => WavePage(
    title: 'Host Session Lobby',
    subtitle: '${session.name} • ${session.method.label}',
    children: [
      HostInviteCard(session: session),
      const SizedBox(height: 15),
      TextButton.icon(
        icon: const Icon(Icons.copy_rounded),
        label: const Text('Copy Secure Join Code'),
        onPressed: () async {
          try {
            final invite = await WaveNative.instance.invite(
              room: session.id,
              ip:
                  session.method == TransferMethod.bluetooth
                      ? null
                      : WaveNative.instance.localIp,
            );
            await Clipboard.setData(ClipboardData(text: invite));
            if (context.mounted) waveToast(context, 'Secure Join Code copied');
          } catch (e) {
            if (context.mounted) waveToast(context, 'Invite: $e');
          }
        },
      ),
      const SizedBox(height: 10),
      const LiveNetworkPanel(showApproval: true, showConnectedDevices: false),
    ],
    footer: WavePrimaryButton(
      title: 'Start Live Sharing',
      icon: Icons.play_arrow_rounded,
      onPressed: onStart,
    ),
  );
}
