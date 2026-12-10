import 'package:flutter/material.dart';

import '../theme/wave_design.dart';
import '../theme/wave_theme.dart';
import 'wave_widgets.dart';

/// Shared visual building blocks for the Account and Translation Billing UI.
/// Reuses the same WAVE pearl surfaces, wave background and pill components.
class WaveCommerceHero extends StatelessWidget {
  final String eyebrow;
  final String title;
  final String description;
  final IconData icon;
  final String? status;

  const WaveCommerceHero({
    super.key,
    required this.eyebrow,
    required this.title,
    required this.description,
    required this.icon,
    this.status,
  });

  @override
  Widget build(BuildContext context) => WaveGlassCard(
    padding: const EdgeInsets.all(21),
    child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      Row(children: [
        WavePearlIcon(icon: icon, size: 56),
        const SizedBox(width: 12),
        Expanded(child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(eyebrow.toUpperCase(), style: const TextStyle(
              fontSize: 10, letterSpacing: 1.65, fontWeight: FontWeight.w900,
              color: WaveColors.deepTeal,
            )),
            if (status != null) ...[
              const SizedBox(height: 6),
              WaveStatusBadge(status!, color: WaveColors.warning),
            ],
          ],
        )),
      ]),
      const SizedBox(height: 17),
      Text(title, style: const TextStyle(fontSize: 26, height: 1.16,
        fontWeight: FontWeight.w900, color: WaveColors.ink)),
      const SizedBox(height: 7),
      Text(description, style: const TextStyle(fontSize: 13,
        color: WaveColors.muted, height: 1.42)),
    ]),
  );
}

class WaveCommerceField extends StatelessWidget {
  final TextEditingController controller;
  final String label;
  final IconData icon;
  final String? hint;
  final bool obscure;
  final Widget? suffix;
  final String? Function(String?)? validator;
  final TextInputType keyboardType;
  final TextInputAction textInputAction;
  final Iterable<String>? autofillHints;
  final ValueChanged<String>? onFieldSubmitted;
  final int? maxLength;

  const WaveCommerceField({
    super.key,
    required this.controller,
    required this.label,
    required this.icon,
    this.hint,
    this.obscure = false,
    this.suffix,
    this.validator,
    this.keyboardType = TextInputType.text,
    this.textInputAction = TextInputAction.next,
    this.autofillHints,
    this.onFieldSubmitted,
    this.maxLength,
  });

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(bottom: 16),
    child: TextFormField(
      controller: controller,
      obscureText: obscure,
      validator: validator,
      keyboardType: keyboardType,
      textInputAction: textInputAction,
      autofillHints: autofillHints,
      onFieldSubmitted: onFieldSubmitted,
      maxLength: maxLength,
      decoration: InputDecoration(
        labelText: label, hintText: hint,
        prefixIcon: Padding(
          padding: const EdgeInsets.only(left: 6, right: 7),
          child: WavePearlIcon(icon: icon, size: 38),
        ),
        prefixIconConstraints: const BoxConstraints(minWidth: 57, minHeight: 48),
        suffixIcon: suffix,
      ),
    ),
  );
}

class WaveCommerceInfo extends StatelessWidget {
  final String title;
  final String message;
  const WaveCommerceInfo({super.key, required this.title, required this.message});

  @override
  Widget build(BuildContext context) => IconButton(
    tooltip: title,
    onPressed: () => showDialog<void>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text(title),
        content: Text(message),
        actions: [TextButton(
          onPressed: () => Navigator.pop(dialogContext),
          child: const Text('Close'),
        )],
      ),
    ),
    icon: const Icon(Icons.info_outline_rounded, color: WaveColors.deepTeal),
  );
}

class WaveCommerceHeading extends StatelessWidget {
  final String title;
  final String? explanation;
  const WaveCommerceHeading({super.key, required this.title, this.explanation});

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.fromLTRB(2, 10, 2, 10),
    child: Row(children: [
      Expanded(child: Text(title, style: const TextStyle(fontSize: 17,
        fontWeight: FontWeight.w900, color: WaveColors.ink))),
      if (explanation != null)
        WaveCommerceInfo(title: title, message: explanation!),
    ]),
  );
}

class WaveCommerceValueRow extends StatelessWidget {
  final String label;
  final String value;
  final bool emphasized;
  const WaveCommerceValueRow({super.key, required this.label,
    required this.value, this.emphasized = false});

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 8),
    child: Row(children: [
      Expanded(child: Text(label, style: TextStyle(
        fontSize: emphasized ? 15 : 13,
        color: emphasized ? WaveColors.ink : WaveColors.muted,
        fontWeight: emphasized ? FontWeight.w800 : FontWeight.w500,
      ))),
      Flexible(child: Text(value, textAlign: TextAlign.right,
        style: TextStyle(fontSize: emphasized ? 16 : 13,
          fontWeight: FontWeight.w800,
          color: emphasized ? WaveColors.deepTeal : WaveColors.ink))),
    ]),
  );
}

class WaveCommerceStepLabel extends StatelessWidget {
  final int current;
  final int total;
  const WaveCommerceStepLabel({super.key, required this.current,
    required this.total});

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.fromLTRB(6, 0, 6, 10),
    child: Row(children: [
      Text('STEP $current OF $total', style: const TextStyle(
        fontSize: 11, fontWeight: FontWeight.w800, letterSpacing: 1.2,
        color: WaveColors.deepTeal)),
      const SizedBox(width: 12),
      Expanded(child: ClipRRect(
        borderRadius: BorderRadius.circular(WaveDesign.pill),
        child: LinearProgressIndicator(value: current / total, minHeight: 5),
      )),
    ]),
  );
}

void wavePreviewNotice(BuildContext context, {
  required String title,
  required String message,
}) {
  showDialog<void>(
    context: context,
    builder: (dialogContext) => AlertDialog(
      title: Row(children: [
        const Icon(Icons.info_outline_rounded, color: WaveColors.deepTeal),
        const SizedBox(width: 9),
        Expanded(child: Text(title)),
      ]),
      content: Text(message),
      actions: [TextButton(
        onPressed: () => Navigator.pop(dialogContext),
        child: const Text('Got it'),
      )],
    ),
  );
}

Future<T?> waveCommerceOpen<T>(BuildContext context, Widget screen) =>
  Navigator.of(context).push<T>(
    MaterialPageRoute<T>(builder: (_) => screen),
  );
