import 'dart:math' as math;
import 'package:flutter/material.dart';
import 'package:wave_flutter/core/theme/wave_design.dart';
import 'package:wave_flutter/core/theme/wave_theme.dart';
import 'package:wave_flutter/core/ui/wave_widgets.dart';

/// WAVE Calls pearl/aqua visual system (reference: Dec 1 approved aqua mocks).
/// Uses the same design tokens and pearl components as the rest of WAVE.
class WaveCallSurface extends StatelessWidget {
  const WaveCallSurface({super.key, required this.child});
  final Widget child;

  @override
  Widget build(BuildContext context) => Container(
    width: double.infinity,
    decoration: BoxDecoration(
      color: Colors.white.withValues(alpha: .09),
      borderRadius: BorderRadius.circular(30),
      border: Border.all(
        color: WaveColors.turquoise.withValues(alpha: .34), width: 1.1),
    ),
    child: child,
  );
}

/// White, soft-elevated header and language chip in the reference.
class WaveCallPill extends StatelessWidget {
  const WaveCallPill({
    super.key, required this.text, this.onTap, this.icon,
    this.compact = false, this.center = false,
  });
  final String text;
  final VoidCallback? onTap;
  final IconData? icon;
  final bool compact;
  final bool center;

  @override
  Widget build(BuildContext context) => Material(
    color: Colors.transparent,
    child: Ink(
      decoration: BoxDecoration(
        gradient: WaveDesign.pearlSurface,
        borderRadius: BorderRadius.circular(100),
        border: Border.all(color: Colors.white, width: 1.4),
        boxShadow: WaveDesign.pearlShadows,
      ),
      child: InkWell(
        customBorder: const StadiumBorder(),
        onTap: onTap,
        child: ConstrainedBox(
          constraints: BoxConstraints(minHeight: compact ? 49 : 56),
          child: Padding(
            padding: EdgeInsets.symmetric(horizontal: compact ? 13 : 18),
            child: Row(
              mainAxisSize: center ? MainAxisSize.max : MainAxisSize.min,
              mainAxisAlignment: center ? MainAxisAlignment.center
                  : MainAxisAlignment.start,
              children: [
                if (icon != null) ...[
                  Icon(icon, color: WaveColors.deepTeal,
                    size: compact ? 18 : 23),
                  const SizedBox(width: 9),
                ],
                Flexible(child: Text(text, maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  textAlign: center ? TextAlign.center : TextAlign.start,
                  style: TextStyle(color: WaveColors.ink,
                    fontWeight: FontWeight.w700,
                    fontSize: compact ? 14 : 17))),
                if (onTap != null && icon == Icons.language_rounded) ...[
                  const SizedBox(width: 6),
                  const Icon(Icons.keyboard_arrow_down_rounded,
                    color: WaveColors.teal, size: 21),
                ],
              ],
            ),
          ),
        ),
      ),
    ),
  );
}

enum WaveCallActionKind { normal, accept, decline }

class WaveCallRoundAction extends StatelessWidget {
  const WaveCallRoundAction({
    super.key, required this.icon, required this.tooltip, this.onTap,
    this.kind = WaveCallActionKind.normal, this.size = 56,
  });
  final IconData icon;
  final String tooltip;
  final VoidCallback? onTap;
  final WaveCallActionKind kind;
  final double size;

  @override
  Widget build(BuildContext context) => Semantics(
    label: tooltip, button: true, enabled: onTap != null,
    child: Tooltip(message: tooltip, child: InkWell(
      onTap: onTap,
      customBorder: const CircleBorder(),
      child: Opacity(
        opacity: onTap == null ? .55 : 1,
        child: kind == WaveCallActionKind.normal
          ? WavePearlIcon(icon: icon, size: size)
          : Container(
              height: size, width: size,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                gradient: kind == WaveCallActionKind.accept
                    ? const LinearGradient(
                        colors: [Color(0xFF85EB29), Color(0xFF12BC35)],
                        begin: Alignment.topLeft,
                        end: Alignment.bottomRight,
                      )
                    : const LinearGradient(
                        colors: [Color(0xFFFF4355), Color(0xFFE0001B)],
                        begin: Alignment.topLeft,
                        end: Alignment.bottomRight,
                      ),
                boxShadow: [BoxShadow(
                  color: (kind == WaveCallActionKind.accept
                    ? WaveColors.success : WaveColors.danger)
                      .withValues(alpha: .25),
                  blurRadius: 17, offset: const Offset(0, 8),
                )],
              ),
              child: Icon(icon, color: Colors.white, size: size * .48),
            ),
      ),
    )),
  );
}

/// WAVE's official icon + wordmark, rather than an image of a mockup.
class WaveCallBrand extends StatelessWidget {
  const WaveCallBrand({super.key});
  @override
  Widget build(BuildContext context) => Row(
    mainAxisAlignment: MainAxisAlignment.center,
    mainAxisSize: MainAxisSize.min,
    children: [
      Image.asset('assets/images/wave_icon.png', height: 39, width: 39),
      const SizedBox(width: 9),
      Image.asset('assets/images/wave_wordmark.png',
        height: 31, width: 116, fit: BoxFit.contain),
      const SizedBox(width: 5),
      const Text('Calls', style: TextStyle(fontSize: 24,
        color: WaveColors.teal, fontWeight: FontWeight.w400)),
    ],
  );
}

/// Contact/peer row is deliberately horizontal, as in the aqua call mocks.
class WaveCallPeer extends StatelessWidget {
  const WaveCallPeer({
    super.key, required this.number, required this.status,
    this.elapsed, this.name, this.large = false,
  });
  final String number, status;
  final String? elapsed, name;
  final bool large;
  @override
  Widget build(BuildContext context) {
    final avatarSize = large ? 104.0 : 76.0;
    return Row(children: [
      WavePearlIcon(icon: Icons.person_rounded, size: avatarSize),
      SizedBox(width: large ? 19 : 16),
      Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min, children: [
          Text(status, style: TextStyle(fontSize: large ? 19 : 15,
            color: WaveColors.muted, fontWeight: FontWeight.w600)),
          if (name != null && name!.isNotEmpty)
            Text(name!, maxLines: 1, overflow: TextOverflow.ellipsis,
              style: TextStyle(fontSize: large ? 25 : 19,
                fontWeight: FontWeight.w800, color: WaveColors.deepTeal)),
          Text(number, maxLines: 1, overflow: TextOverflow.ellipsis,
            style: TextStyle(fontSize: large ? 22 : 20,
              color: WaveColors.ink, fontWeight: FontWeight.w800)),
          if (elapsed != null)
            Text(elapsed!, style: const TextStyle(fontSize: 16,
              color: WaveColors.muted)),
        ],
      )),
    ]);
  }
}

class WaveCallControlDock extends StatelessWidget {
  const WaveCallControlDock({
    super.key, required this.onBluetooth, required this.onEnd,
    required this.onSpeaker, required this.speaker,
  });
  final VoidCallback onBluetooth, onEnd, onSpeaker;
  final bool speaker;

  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 8),
    decoration: BoxDecoration(
      color: const Color(0xFFADB6B8).withValues(alpha: .80),
      borderRadius: BorderRadius.circular(70),
    ),
    child: Row(mainAxisSize: MainAxisSize.min, children: [
      WaveCallRoundAction(icon: Icons.bluetooth_rounded,
        tooltip: 'Bluetooth settings', onTap: onBluetooth, size: 56),
      const SizedBox(width: 14),
      WaveCallRoundAction(icon: Icons.call_end_rounded,
        tooltip: 'End call', kind: WaveCallActionKind.decline,
        onTap: onEnd, size: 57),
      const SizedBox(width: 14),
      WaveCallRoundAction(icon: speaker
          ? Icons.volume_up_rounded : Icons.hearing_rounded,
        tooltip: speaker ? 'Switch to earpiece' : 'Switch to speaker',
        onTap: onSpeaker, size: 56),
    ]),
  );
}

/// Decorative waveform: real call activity is not inferred from this graphic.
class WaveCallWaveform extends StatelessWidget {
  const WaveCallWaveform({super.key, this.height = 53});
  final double height;
  @override
  Widget build(BuildContext context) => SizedBox(
    height: height, width: 238,
    child: const CustomPaint(painter: _CallWavePainter()),
  );
}

class _CallWavePainter extends CustomPainter {
  const _CallWavePainter();
  @override
  void paint(Canvas canvas, Size size) {
    const bars = <double>[9, 21, 36, 27, 15, 25, 51, 34, 20, 30, 12];
    final center = size.width / 2;
    final dx = size.width / (bars.length * 2 + 2);
    final paint = Paint()
      ..shader = const LinearGradient(
        begin: Alignment.topCenter, end: Alignment.bottomCenter,
        colors: [Color(0xFFB5FFFF), Color(0xFF22D9D4)],
      ).createShader(Offset.zero & size);
    for (var i = 0; i < bars.length; i++) {
      final offset = dx * (i + .8);
      final height = math.min(bars[i], size.height);
      for (final side in const [-1.0, 1.0]) {
        final x = center + side * offset;
        canvas.drawRRect(RRect.fromRectAndRadius(
          Rect.fromCenter(center: Offset(x, size.height / 2),
            width: 5.5, height: height),
          const Radius.circular(4)), paint);
      }
    }
  }
  @override
  bool shouldRepaint(covariant _CallWavePainter oldDelegate) => false;
}
