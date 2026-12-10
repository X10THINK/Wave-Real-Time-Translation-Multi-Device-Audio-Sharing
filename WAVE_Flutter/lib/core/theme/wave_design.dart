import 'package:flutter/material.dart';

/// Approved final WAVE UI colors and shape system.
/// Existing WaveColors, Glass Bottom Nav and image assets are left unchanged.
abstract final class WaveDesign {
  static const Color pearl = Colors.white;
  static const Color pearlIce = Color(0xFFE5FAF7);
  static const Color paleTeal = Color(0xFFDDF9F5);
  static const Color darkText = Color(0xFF173D42);
  static const Color mutedText = Color(0xFF47676B);
  static const Color border = Color(0xFFC7E8E2);
  static const Color accessibleTeal = Color(0xFF007C78);
  static const Color deepTeal = Color(0xFF00686C);
  static const double radius = 28;
  static const double pill = 99;
  static const double minTouch = 48;
  static const LinearGradient pearlSurface = LinearGradient(
    begin: Alignment.topLeft, end: Alignment.bottomRight,
    colors: [Colors.white, Color(0xFFE5FAF7)],
  );
  static const LinearGradient haloSurface = LinearGradient(
    begin: Alignment.topLeft, end: Alignment.bottomRight,
    colors: [Colors.white, Color(0xFFDDF9F5)],
  );
  // Contrast-only correction approved: white on original bright turquoise
  // falls below WCAG AA; keep turquoise on decor and use dark teal CTA.
  static const LinearGradient actionSurface = LinearGradient(
    begin: Alignment.centerLeft, end: Alignment.centerRight,
    colors: [accessibleTeal, deepTeal],
  );
  static List<BoxShadow> get pearlShadows => [
    BoxShadow(color: deepTeal.withValues(alpha: .14), blurRadius: 13,
      offset: const Offset(4, 6)),
    const BoxShadow(color: Color(0xC8FFFFFF), blurRadius: 8,
      offset: Offset(-3, -3)),
  ];
  static List<BoxShadow> get haloShadows => [
    BoxShadow(color: deepTeal.withValues(alpha: .10), blurRadius: 22,
      offset: const Offset(0, 8)),
    const BoxShadow(color: Color(0xB3FFFFFF), blurRadius: 8,
      offset: Offset(-3, -3)),
  ];
}
