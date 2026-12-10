import 'dart:ui' show ImageFilter;
import 'package:flutter/material.dart';
import '../theme/wave_theme.dart';
import '../theme/wave_appearance.dart';
import '../theme/wave_design.dart';
import '../navigation/wave_tab_intent.dart';
import 'wave_background.dart';
import 'wave_startup_brand.dart';

/// Approved Pearl Glide: subtle entry, disabled for reduced-motion users.
class WavePearlGlide extends StatelessWidget {
  final Widget child;
  const WavePearlGlide({super.key, required this.child});
  @override
  Widget build(BuildContext context) {
    if (MediaQuery.maybeOf(context)?.disableAnimations == true) return child;
    return TweenAnimationBuilder<double>(
      tween: Tween<double>(begin: .97, end: 1.0),
      duration: const Duration(milliseconds: 210),
      curve: Curves.easeOutCubic,
      builder: (context, value, rendered) => Opacity(
        opacity: ((value - .97) / .03).clamp(0.0, 1.0).toDouble(),
        child: Transform.translate(
          offset: Offset(0, (1.0 - value) * 150),
          child: rendered,
        ),
      ),
      child: child,
    );
  }
}

/// Shared Pearl Raised icon. The surrounding action owns the 48dp touch target.
class WavePearlIcon extends StatelessWidget {
  final IconData icon;
  final double size;
  final Color? color;
  const WavePearlIcon({
    super.key,
    required this.icon,
    this.size = 45,
    this.color,
  });
  @override
  Widget build(BuildContext context) {
    final appearance = WaveAppearance.of(context);
    final diameter = size * appearance.componentScale;
    return Container(
      height: diameter,
      width: diameter,
      alignment: Alignment.center,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        gradient: appearance.gradient(WaveDesign.pearlSurface),
        border: Border.all(color: Colors.white, width: 1.5),
        boxShadow: WaveDesign.pearlShadows,
      ),
      child: Icon(
        icon,
        color: appearance.color(color ?? WaveColors.deepTeal),
        size: diameter * .50,
      ),
    );
  }
}

/// Universal Halo Card. The previous 'colors' parameter is retained for
/// source compatibility; decorative color variants are mapped into the
/// single locked White + Icy Turquoise visual family.
class WaveGlassCard extends StatelessWidget {
  final Widget child;
  final EdgeInsets padding;
  final List<Color>? colors;
  final double radius;
  final VoidCallback? onTap;
  final double? height;
  const WaveGlassCard({
    super.key,
    required this.child,
    this.padding = const EdgeInsets.all(18),
    this.colors,
    this.radius = WaveDesign.radius,
    this.onTap,
    this.height,
  });
  @override
  Widget build(BuildContext context) {
    final appearance = WaveAppearance.of(context);
    final r = BorderRadius.circular(radius);
    final inset = height == null
        ? padding * appearance.componentScale
        : padding;
    return WavePearlGlide(
      child: SizedBox(
        height: height,
        child: Material(
          color: Colors.transparent,
          child: Ink(
            decoration: BoxDecoration(
              gradient: appearance.gradient(
                colors == null
                    ? WaveDesign.pearlSurface
                    : WaveDesign.haloSurface,
              ),
              border: Border.all(color: Colors.white, width: 1.6),
              borderRadius: r,
              boxShadow: WaveDesign.haloShadows,
            ),
            child: _WaveTapScale(
              onTap: onTap,
              borderRadius: r,
              child: Padding(padding: inset, child: child),
            ),
          ),
        ),
      ),
    );
  }
}

class _WaveTapScale extends StatefulWidget {
  const _WaveTapScale({
    required this.child,
    required this.onTap,
    required this.borderRadius,
  });
  final Widget child;
  final VoidCallback? onTap;
  final BorderRadius borderRadius;

  @override
  State<_WaveTapScale> createState() => _WaveTapScaleState();
}

class _WaveTapScaleState extends State<_WaveTapScale> {
  bool _pressed = false;

  void _setPressed(bool value) {
    if (mounted && _pressed != value) setState(() => _pressed = value);
  }

  @override
  Widget build(BuildContext context) => AnimatedScale(
    scale: _pressed ? .985 : 1,
    duration: const Duration(milliseconds: 135),
    curve: Curves.easeOutCubic,
    child: InkWell(
      borderRadius: widget.borderRadius,
      onTap: widget.onTap,
      onTapDown: widget.onTap == null ? null : (_) => _setPressed(true),
      onTapUp: widget.onTap == null ? null : (_) => _setPressed(false),
      onTapCancel: widget.onTap == null ? null : () => _setPressed(false),
      child: widget.child,
    ),
  );
}

/// Original single-arrow button behavior is intentionally preserved:
/// forward icon => exactly one trailing arrow, other icons => leading only,
/// no icon => text only. Visual treatment is locked Pearl Neumorphic Pill.
class WavePrimaryButton extends StatelessWidget {
  final String title;
  final VoidCallback? onPressed;
  final IconData? icon;
  final bool outlined;
  final bool destructive;
  const WavePrimaryButton({
    super.key,
    required this.title,
    required this.onPressed,
    this.icon,
    this.outlined = false,
    this.destructive = false,
  });

  @override
  Widget build(BuildContext context) {
    final appearance = WaveAppearance.of(context);
    final buttonHeight = (56 * appearance.componentScale).clamp(48.0, 70.0);
    final forward = icon == Icons.arrow_forward_rounded;
    final label = forward
        ? title.replaceFirst(RegExp(r'\s*(?:→|➜|➔|›|»)\s*$'), '')
        : title;
    if (outlined) {
      return SizedBox(
        width: double.infinity,
        child: OutlinedButton(
          onPressed: onPressed,
          style: OutlinedButton.styleFrom(
            minimumSize: Size(48, buttonHeight),
            padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 12),
            shape: const StadiumBorder(),
            foregroundColor: appearance.color(WaveColors.deepTeal),
            side: BorderSide(
              color: appearance.color(WaveDesign.border),
              width: 1.5,
            ),
          ),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.center,
            mainAxisSize: MainAxisSize.min,
            children: [
              if (icon != null && !forward) ...[
                Icon(icon, size: 19),
                const SizedBox(width: 8),
              ],
              Flexible(child: Text(label, textAlign: TextAlign.center)),
            ],
          ),
        ),
      );
    }
    final enabled = onPressed != null;
    return SizedBox(
      width: double.infinity,
      child: Material(
        color: Colors.transparent,
        child: Ink(
          decoration: BoxDecoration(
            gradient: !enabled
                ? const LinearGradient(
                    colors: [Color(0xFFE0EAE9), Color(0xFFD4E0DF)],
                  )
                : destructive
                ? const LinearGradient(
                    colors: [Color(0xFFB22C3D), Color(0xFF912634)],
                  )
                : appearance.gradient(WaveDesign.actionSurface),
            border: Border.all(color: Colors.white, width: 1.5),
            borderRadius: BorderRadius.circular(WaveDesign.pill),
            boxShadow: enabled ? WaveDesign.pearlShadows : null,
          ),
          child: InkWell(
            onTap: onPressed,
            borderRadius: BorderRadius.circular(WaveDesign.pill),
            child: ConstrainedBox(
              constraints: BoxConstraints(minHeight: buttonHeight),
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 8),
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    if (icon != null && !forward) ...[
                      WavePearlIcon(icon: icon!, size: 37),
                      const SizedBox(width: 9),
                    ],
                    Flexible(
                      child: Text(
                        label,
                        textAlign: TextAlign.center,
                        style: TextStyle(
                          fontSize: 14,
                          fontWeight: FontWeight.w800,
                          color: enabled ? Colors.white : WaveDesign.mutedText,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Capsule Signal state indicator, readable status text in all conditions.
class WaveStatusBadge extends StatelessWidget {
  final String text;
  final Color color;
  const WaveStatusBadge(
    this.text, {
    super.key,
    this.color = WaveColors.success,
  });
  @override
  Widget build(BuildContext context) {
    final appearance = WaveAppearance.of(context);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 8),
      decoration: BoxDecoration(
        gradient: appearance.gradient(WaveDesign.pearlSurface),
        borderRadius: BorderRadius.circular(WaveDesign.pill),
        border: Border.all(color: Colors.white, width: 1.5),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(
            width: 7,
            height: 7,
            decoration: BoxDecoration(shape: BoxShape.circle, color: color),
          ),
          const SizedBox(width: 7),
          Text(
            text,
            style: TextStyle(
              fontSize: 11,
              fontWeight: FontWeight.w800,
              color: appearance.color(WaveColors.deepTeal),
            ),
          ),
        ],
      ),
    );
  }
}

/// Locked 16 Capsule Command Bar; same back/profile callbacks and brand art.
class WaveTopBar extends StatelessWidget {
  final String? title;
  final bool showProfile;
  final bool back;
  final bool splashArrival;
  final bool centerTitle;
  final IconData backIcon;
  final VoidCallback? onBack;
  final VoidCallback? onProfile;
  const WaveTopBar({
    super.key,
    this.title,
    this.showProfile = false,
    this.splashArrival = false,
    this.centerTitle = false,
    this.backIcon = Icons.arrow_back_ios_new_rounded,
    this.back = false,
    this.onBack,
    this.onProfile,
  });
  @override
  Widget build(BuildContext context) => Container(
    constraints: const BoxConstraints(minHeight: 58),
    padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 5),
    decoration: BoxDecoration(
      gradient: WaveAppearance.of(context).gradient(WaveDesign.pearlSurface),
      borderRadius: BorderRadius.circular(WaveDesign.pill),
      border: Border.all(color: Colors.white, width: 1.5),
      boxShadow: WaveDesign.pearlShadows,
    ),
    child: Row(
      children: [
        if (back) ...[
          _WavePearlAction(
            label: 'Back',
            icon: backIcon,
            onTap: onBack ?? () => Navigator.maybePop(context),
          ),
          const SizedBox(width: 7),
        ],
        if (title == null) ...[
          Expanded(
            child: Align(
              alignment: Alignment.centerLeft,
              child: WaveStartupBrand(
                inHeader: true,
                animateArrival: splashArrival,
              ),
            ),
          ),
        ] else
          Expanded(
            child: Text(
              title!,
              textAlign: centerTitle ? TextAlign.center : TextAlign.start,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(
                color: WaveColors.ink,
                fontSize: 17,
                fontWeight: FontWeight.w800,
              ),
            ),
          ),
        if (centerTitle && back) const SizedBox(width: 55),
        if (showProfile)
          _WavePearlAction(
            label: 'Settings',
            icon: Icons.person_rounded,
            onTap: onProfile,
          ),
      ],
    ),
  );
}

class _WavePearlAction extends StatelessWidget {
  final String label;
  final IconData icon;
  final VoidCallback? onTap;
  const _WavePearlAction({required this.label, required this.icon, this.onTap});
  @override
  Widget build(BuildContext context) => IconButton(
    tooltip: label,
    onPressed: onTap,
    padding: EdgeInsets.zero,
    constraints: const BoxConstraints(minHeight: 48, minWidth: 48),
    icon: WavePearlIcon(icon: icon, size: 39),
  );
}

/// Existing page routes retained. Bottom Glass Nav appears only on secondary
/// top-level destinations (Settings / History) that may safely switch tabs.
/// Guided Host/Receiver flows and live session controls stay unobstructed.
class WavePage extends StatelessWidget {
  final String title;
  final String? subtitle;
  final List<Widget> children;
  final Widget? footer;
  final bool back;
  final Widget? trailing;
  final bool showMainTabs;
  final int mainTabIndex;
  final VoidCallback? onBack;
  final bool backToHome;
  const WavePage({
    super.key,
    required this.title,
    this.subtitle,
    this.children = const [],
    this.footer,
    this.back = true,
    this.trailing,
    this.showMainTabs = false,
    this.mainTabIndex = 1,
    this.onBack,
    this.backToHome = false,
  });
  @override
  Widget build(BuildContext context) => PopScope<Object?>(
    canPop: !backToHome,
    onPopInvokedWithResult: (didPop, result) {
      if (!didPop && backToHome) onBack?.call();
    },
    child: Scaffold(
    body: WaveBackground(
      child: SafeArea(
        child: Column(
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(18, 12, 18, 0),
              child: Row(
                children: [
                  Expanded(
                    child: WaveTopBar(title: title, back: back, onBack: onBack),
                  ),
                  if (trailing != null) ...[
                    const SizedBox(width: 8),
                    trailing!,
                  ],
                ],
              ),
            ),
            if (subtitle != null)
              Padding(
                padding: const EdgeInsets.fromLTRB(22, 12, 22, 0),
                child: Align(
                  alignment: Alignment.centerLeft,
                  child: Text(
                    subtitle!,
                    style: const TextStyle(
                      color: WaveColors.muted,
                      fontSize: 13,
                    ),
                  ),
                ),
              ),
            Expanded(
              child: ListView(
                padding: const EdgeInsets.fromLTRB(20, 20, 20, 22),
                children: children,
              ),
            ),
            if (footer != null)
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 5, 20, 18),
                child: footer!,
              ),
            if (showMainTabs)
              Padding(
                padding: const EdgeInsets.only(bottom: 11, top: 2),
                child: Center(
                  child: WaveGlassBottomNav(
                    selectedIndex: mainTabIndex,
                    onSelected: (i) => WaveTabIntent.open(context, i),
                  ),
                ),
              ),
          ],
        ),
      ),
    ),
    ),
  );
}

/// Locked 13 Pearl Capsule Rows and 21 Source Dock use same selection style.
class WaveOptionTile extends StatelessWidget {
  final String title;
  final String subtitle;
  final IconData icon;
  final VoidCallback? onTap;
  final bool selected;
  final Widget? trailing;
  const WaveOptionTile({
    super.key,
    required this.title,
    required this.subtitle,
    required this.icon,
    this.onTap,
    this.selected = false,
    this.trailing,
  });
  @override
  Widget build(BuildContext context) {
    final appearance = WaveAppearance.of(context);
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: WaveGlassCard(
        radius: WaveDesign.pill,
        onTap: onTap,
        colors: selected ? const [Color(0xFFD7FCF5), Color(0xFFB8F2E9)] : null,
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 48),
          child: Row(
            children: [
              WaveIconTile(icon: icon, active: selected),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      title,
                      style: TextStyle(
                        color: appearance.color(WaveColors.deepTeal),
                        fontSize: 15,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                    const SizedBox(height: 3),
                    Text(
                      subtitle,
                      style: const TextStyle(
                        color: WaveColors.muted,
                        fontSize: 12,
                        height: 1.4,
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 4),
              // No redundant forward arrows on option cards. Preserve custom
              // trailing widgets supplied by the calling screen.
              if (trailing != null) trailing!,
            ],
          ),
        ),
      ),
    );
  }
}

class WaveIconTile extends StatelessWidget {
  final IconData icon;
  final bool active;
  final Color? color;
  const WaveIconTile({
    super.key,
    required this.icon,
    this.active = false,
    this.color,
  });
  @override
  Widget build(BuildContext context) =>
      WavePearlIcon(icon: icon, color: color, size: 49);
}

class WaveLabel extends StatelessWidget {
  final String text;
  const WaveLabel(this.text, {super.key});
  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(bottom: 10, top: 6),
    child: Text(
      text,
      style: const TextStyle(
        fontSize: 17,
        fontWeight: FontWeight.w800,
        color: WaveColors.ink,
      ),
    ),
  );
}

class WaveNote extends StatelessWidget {
  final String text;
  const WaveNote(this.text, {super.key});
  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.all(13),
    decoration: BoxDecoration(
      gradient: WaveDesign.pearlSurface,
      borderRadius: BorderRadius.circular(22),
      border: Border.all(color: Colors.white, width: 1.5),
      boxShadow: WaveDesign.haloShadows,
    ),
    child: Row(
      children: [
        const WavePearlIcon(icon: Icons.info_outline_rounded, size: 38),
        const SizedBox(width: 10),
        Expanded(
          child: Text(
            text,
            style: const TextStyle(
              color: WaveColors.muted,
              fontSize: 12,
              height: 1.45,
            ),
          ),
        ),
      ],
    ),
  );
}

class WaveField extends StatelessWidget {
  final TextEditingController controller;
  final String label;
  final String? hint;
  final TextInputType? keyboardType;
  const WaveField({
    super.key,
    required this.controller,
    required this.label,
    this.hint,
    this.keyboardType,
  });
  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(bottom: 16),
    child: TextField(
      controller: controller,
      keyboardType: keyboardType,
      decoration: InputDecoration(
        labelText: label,
        hintText: hint,
        prefixIcon: const Padding(
          padding: EdgeInsets.only(left: 5, right: 6),
          child: WavePearlIcon(icon: Icons.edit_outlined, size: 39),
        ),
        prefixIconConstraints: const BoxConstraints(
          minWidth: 56,
          minHeight: 48,
        ),
      ),
    ),
  );
}

class WaveMetric extends StatelessWidget {
  final String label;
  final String value;
  final IconData icon;
  const WaveMetric({
    super.key,
    required this.label,
    required this.value,
    required this.icon,
  });
  @override
  Widget build(BuildContext context) => Expanded(
    child: Column(
      children: [
        WavePearlIcon(icon: icon, size: 38),
        const SizedBox(height: 7),
        Text(
          value,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: const TextStyle(
            color: WaveColors.ink,
            fontWeight: FontWeight.w800,
            fontSize: 13,
          ),
        ),
        Text(
          label,
          textAlign: TextAlign.center,
          style: const TextStyle(color: WaveColors.muted, fontSize: 12),
        ),
      ],
    ),
  );
}

/// 15 Pearl Center empty states used for no devices, no sessions, no search.
class WaveEmptyState extends StatelessWidget {
  final IconData icon;
  final String title;
  final String subtitle;
  const WaveEmptyState({
    super.key,
    required this.icon,
    required this.title,
    required this.subtitle,
  });
  @override
  Widget build(BuildContext context) => WaveGlassCard(
    child: Padding(
      padding: const EdgeInsets.symmetric(vertical: 20),
      child: Column(
        children: [
          Container(
            padding: const EdgeInsets.all(15),
            decoration: const BoxDecoration(
              color: Color(0xFFDDF8F2),
              shape: BoxShape.circle,
            ),
            child: WavePearlIcon(icon: icon, size: 65),
          ),
          const SizedBox(height: 17),
          Text(
            title,
            textAlign: TextAlign.center,
            style: const TextStyle(
              color: WaveColors.ink,
              fontWeight: FontWeight.w800,
              fontSize: 19,
            ),
          ),
          const SizedBox(height: 7),
          Text(
            subtitle,
            textAlign: TextAlign.center,
            style: const TextStyle(
              color: WaveColors.muted,
              fontSize: 13,
              height: 1.45,
            ),
          ),
        ],
      ),
    ),
  );
}

/// 08 Liquid Signal used with existing connection/buffer state; no timers.
class WaveLiquidSignal extends StatelessWidget {
  final String label;
  final double? progress;
  const WaveLiquidSignal({super.key, required this.label, this.progress});
  @override
  Widget build(BuildContext context) {
    final appearance = WaveAppearance.of(context);
    return WaveGlassCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const WavePearlIcon(icon: Icons.graphic_eq_rounded, size: 38),
              const SizedBox(width: 10),
              Expanded(
                child: Text(
                  label,
                  style: TextStyle(
                    color: appearance.color(WaveColors.deepTeal),
                    fontWeight: FontWeight.w800,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 13),
          ClipRRect(
            borderRadius: BorderRadius.circular(WaveDesign.pill),
            child: LinearProgressIndicator(value: progress, minHeight: 7),
          ),
        ],
      ),
    );
  }
}

/// 07/14/18/19/23/24: one capsule panel shell, no business logic added.
class WaveCapsulePanel extends StatelessWidget {
  final Widget child;
  final EdgeInsets padding;
  const WaveCapsulePanel({
    super.key,
    required this.child,
    this.padding = const EdgeInsets.all(14),
  });
  @override
  Widget build(BuildContext context) =>
      WaveGlassCard(radius: 29, padding: padding, child: child);
}

/// 14 Capsule Ticket invitation: QR data and copying supplied externally.
class WaveCapsuleTicket extends StatelessWidget {
  final Widget qr;
  final String code;
  final VoidCallback? onCopy;
  const WaveCapsuleTicket({
    super.key,
    required this.qr,
    required this.code,
    this.onCopy,
  });
  @override
  Widget build(BuildContext context) {
    final appearance = WaveAppearance.of(context);
    return WaveCapsulePanel(
      child: Column(
        children: [
          Container(
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              color: Colors.white,
              borderRadius: BorderRadius.circular(21),
              border: Border.all(color: WaveDesign.border),
            ),
            child: qr,
          ),
          const SizedBox(height: 12),
          SizedBox(
            width: double.infinity,
            height: 2,
            child: CustomPaint(painter: _WaveTicketDashedLine()),
          ),
          const SizedBox(height: 12),
          Text(
            'ROOM CODE',
            style: TextStyle(
              fontWeight: FontWeight.w800,
              fontSize: 11,
              color: appearance.color(WaveColors.deepTeal),
            ),
          ),
          const SizedBox(height: 6),
          Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Flexible(
                child: SelectableText(
                  code,
                  textAlign: TextAlign.center,
                  style: const TextStyle(
                    color: WaveColors.ink,
                    fontWeight: FontWeight.w900,
                    fontSize: 17,
                    letterSpacing: 1.1,
                  ),
                ),
              ),
              const SizedBox(width: 7),
              if (onCopy != null)
                IconButton(
                  tooltip: 'Copy room code',
                  onPressed: onCopy,
                  constraints: const BoxConstraints(
                    minWidth: 48,
                    minHeight: 48,
                  ),
                  icon: const WavePearlIcon(icon: Icons.copy_rounded, size: 37),
                ),
            ],
          ),
        ],
      ),
    );
  }
}

/// Rounded Capsule Ticket perforation; decorative only.
class _WaveTicketDashedLine extends CustomPainter {
  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..color = WaveDesign.border
      ..strokeWidth = 1.7;
    for (double x = 0; x < size.width; x += 12) {
      canvas.drawLine(
        Offset(x, 1),
        Offset((x + 7).clamp(0.0, size.width).toDouble(), 1),
        paint,
      );
    }
  }

  @override
  bool shouldRepaint(covariant _WaveTicketDashedLine oldDelegate) => false;
}

class WaveGlassBottomNav extends StatelessWidget {
  final int selectedIndex;
  final ValueChanged<int> onSelected;
  const WaveGlassBottomNav({
    super.key,
    required this.selectedIndex,
    required this.onSelected,
  });

  @override
  Widget build(BuildContext context) {
    final appearance = WaveAppearance.of(context);
    return ClipRRect(
      borderRadius: BorderRadius.circular(70),
      child: BackdropFilter(
        filter: ImageFilter.blur(sigmaX: 18, sigmaY: 18),
        child: Container(
          width: 235,
          height: 66,
          padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 6),
          decoration: BoxDecoration(
            color: appearance
                .color(const Color(0xFF8EEDEA))
                .withValues(alpha: .56),
            borderRadius: BorderRadius.circular(70),
            border: Border.all(
              color: Colors.white.withValues(alpha: .95),
              width: 1.6,
            ),
            boxShadow: [
              BoxShadow(
                color: appearance
                    .color(WaveColors.deepTeal)
                    .withValues(alpha: .13),
                blurRadius: 22,
                offset: const Offset(0, 10),
              ),
            ],
          ),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.spaceAround,
            children: [
              _navItem(context, 0, Icons.phone_in_talk_rounded, 'WAVE Calls'),
              _navItem(context, 1, Icons.home_rounded, 'Home'),
              _navItem(context, 2, Icons.sensors_rounded, 'Sessions'),
            ],
          ),
        ),
      ),
    );
  }

  Widget _navItem(
    BuildContext context,
    int index,
    IconData icon,
    String label,
  ) {
    final appearance = WaveAppearance.of(context);
    final selected = index == selectedIndex;
    return Semantics(
      label: label,
      button: true,
      selected: selected,
      child: InkWell(
        onTap: () => onSelected(index),
        borderRadius: BorderRadius.circular(35),
        child: AnimatedContainer(
          duration: MediaQuery.disableAnimationsOf(context)
              ? Duration.zero
              : const Duration(milliseconds: 180),
          width: 52,
          height: 52,
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            color: selected
                ? appearance.color(Colors.white).withValues(alpha: .94)
                : appearance.color(Colors.white).withValues(alpha: .45),
            border: Border.all(
              color: Colors.white.withValues(alpha: selected ? 1 : .67),
              width: 1,
            ),
            boxShadow: selected
                ? [
                    BoxShadow(
                      color: appearance
                          .color(WaveColors.deepTeal)
                          .withValues(alpha: .10),
                      blurRadius: 12,
                    ),
                  ]
                : null,
          ),
          child: Icon(
            icon,
            color: appearance.color(WaveColors.ink),
            size: 28 * appearance.componentScale.clamp(.9, 1.15),
          ),
        ),
      ),
    );
  }
}

void waveToast(BuildContext context, String text) {
  ScaffoldMessenger.of(context).clearSnackBars();
  ScaffoldMessenger.of(context).showSnackBar(
    SnackBar(
      content: Text(text),
      behavior: SnackBarBehavior.floating,
      shape: const StadiumBorder(),
    ),
  );
}

Future<bool> confirmWaveAction(
  BuildContext context, {
  required String title,
  required String message,
  required String confirmLabel,
}) async {
  final result = await showDialog<bool>(
    context: context,
    builder: (ctx) => AlertDialog(
      title: Text(title),
      content: Text(message),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(ctx, false),
          child: const Text('Cancel'),
        ),
        FilledButton(
          onPressed: () => Navigator.pop(ctx, true),
          child: Text(confirmLabel),
        ),
      ],
    ),
  );
  return result ?? false;
}
