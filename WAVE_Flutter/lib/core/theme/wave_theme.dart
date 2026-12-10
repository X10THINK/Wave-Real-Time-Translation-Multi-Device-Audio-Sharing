import 'package:flutter/cupertino.dart' show CupertinoPageTransitionsBuilder;
import 'package:flutter/material.dart';
import 'wave_design.dart';
import 'wave_appearance.dart';

abstract final class WaveColors {
  static const ink = Color(0xFF101732);
  static const muted = Color(0xFF55647B);
  static const deepTeal = Color(0xFF00686C);
  static const teal = Color(0xFF00A8A3);
  static const turquoise = Color(0xFF03D9D2);
  static const icy = Color(0xFFE8FAFD);
  static const lightAqua = Color(0xFFAFF8F4);
  static const blue = Color(0xFFB9E9FF);
  static const lavender = Color(0xFFE9E7FF);
  static const purple = Color(0xFF6252D7);
  static const success = Color(0xFF11A972);
  static const danger = Color(0xFFE84C55);
  static const warning = Color(0xFFCC8731);
}

ThemeData waveTheme([WaveAppearance appearance = WaveAppearance.defaults]) {
  final scheme = ColorScheme.fromSeed(
    seedColor: WaveColors.teal,
    brightness: Brightness.light,
    primary: WaveColors.deepTeal,
    onPrimary: Colors.white,
    surface: Colors.white,
  );
  final pill = RoundedRectangleBorder(borderRadius: BorderRadius.circular(99));
  final inputBorder = OutlineInputBorder(
    borderRadius: BorderRadius.circular(99),
    borderSide: const BorderSide(color: WaveDesign.border, width: 1.5),
  );
  final theme = ThemeData(
    useMaterial3: true,
    colorScheme: scheme,
    pageTransitionsTheme: const PageTransitionsTheme(
      builders: {
        TargetPlatform.android: WavePageTransitionsBuilder(),
        TargetPlatform.iOS: CupertinoPageTransitionsBuilder(),
      },
    ),
    scaffoldBackgroundColor: WaveColors.icy,
    fontFamily: 'Roboto',
    textTheme: const TextTheme(
      headlineLarge: TextStyle(
        fontSize: 31,
        color: WaveColors.ink,
        fontWeight: FontWeight.w800,
        height: 1.12,
      ),
      headlineMedium: TextStyle(
        fontSize: 27,
        color: WaveColors.ink,
        fontWeight: FontWeight.w800,
      ),
      titleLarge: TextStyle(
        fontSize: 22,
        color: WaveColors.ink,
        fontWeight: FontWeight.w800,
      ),
      titleMedium: TextStyle(
        fontSize: 17,
        color: WaveColors.ink,
        fontWeight: FontWeight.w700,
      ),
      bodyLarge: TextStyle(fontSize: 15, color: WaveColors.ink),
      bodyMedium: TextStyle(fontSize: 13, color: WaveColors.muted, height: 1.4),
    ),
    inputDecorationTheme: InputDecorationTheme(
      filled: true,
      fillColor: Colors.white,
      contentPadding: const EdgeInsets.symmetric(horizontal: 20, vertical: 17),
      border: inputBorder,
      enabledBorder: inputBorder,
      focusedBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(99),
        borderSide: const BorderSide(color: WaveColors.deepTeal, width: 2),
      ),
      labelStyle: const TextStyle(color: WaveColors.muted),
      hintStyle: const TextStyle(color: WaveColors.muted),
    ),
    filledButtonTheme: FilledButtonThemeData(
      style: FilledButton.styleFrom(
        foregroundColor: Colors.white,
        backgroundColor: WaveColors.deepTeal,
        minimumSize: const Size(48, 48),
        shape: pill,
      ),
    ),
    outlinedButtonTheme: OutlinedButtonThemeData(
      style: OutlinedButton.styleFrom(
        foregroundColor: WaveColors.deepTeal,
        side: const BorderSide(color: WaveDesign.border),
        minimumSize: const Size(48, 48),
        shape: pill,
      ),
    ),
    textButtonTheme: TextButtonThemeData(
      style: TextButton.styleFrom(
        foregroundColor: WaveColors.deepTeal,
        minimumSize: const Size(48, 48),
        shape: pill,
      ),
    ),
    cardTheme: CardThemeData(
      color: Colors.white,
      surfaceTintColor: Colors.transparent,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(28),
        side: const BorderSide(color: Colors.white, width: 1.5),
      ),
    ),
    dialogTheme: DialogThemeData(
      backgroundColor: const Color(0xFFF7FFFD),
      surfaceTintColor: Colors.transparent,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(28),
        side: const BorderSide(color: Colors.white, width: 1.5),
      ),
    ),
    bottomSheetTheme: const BottomSheetThemeData(
      backgroundColor: Color(0xFFF7FFFD),
      surfaceTintColor: Colors.transparent,
      showDragHandle: true,
    ),
    snackBarTheme: const SnackBarThemeData(
      backgroundColor: WaveColors.deepTeal,
      contentTextStyle: TextStyle(color: Colors.white),
      behavior: SnackBarBehavior.floating,
      shape: StadiumBorder(),
    ),
    chipTheme: const ChipThemeData(
      backgroundColor: Colors.white,
      selectedColor: Color(0xFFD5F8F2),
      labelStyle: TextStyle(
        color: WaveColors.deepTeal,
        fontWeight: FontWeight.w700,
      ),
      checkmarkColor: WaveColors.deepTeal,
      side: BorderSide(color: WaveDesign.border),
      shape: StadiumBorder(),
      padding: EdgeInsets.symmetric(horizontal: 10, vertical: 7),
    ),
    sliderTheme: SliderThemeData(
      activeTrackColor: WaveColors.deepTeal,
      inactiveTrackColor: const Color(0xFFD7F0EB),
      thumbColor: Colors.white,
      trackHeight: 8,
      overlayColor: WaveColors.teal.withValues(alpha: .13),
    ),
    switchTheme: SwitchThemeData(
      thumbColor: const WidgetStatePropertyAll(Colors.white),
      trackColor: WidgetStateProperty.resolveWith(
        (states) => states.contains(WidgetState.selected)
            ? WaveColors.deepTeal
            : const Color(0xFFD4EBE7),
      ),
      trackOutlineColor: const WidgetStatePropertyAll(WaveDesign.border),
    ),
    progressIndicatorTheme: const ProgressIndicatorThemeData(
      color: WaveColors.deepTeal,
      linearTrackColor: Color(0xFFD7F0EB),
    ),
    iconTheme: const IconThemeData(color: WaveColors.deepTeal),
  );
  final withAppearance = theme.copyWith(extensions: [appearance]);
  if (appearance.hasDefaultColors && appearance.componentScale == 1) {
    return withAppearance;
  }
  final color = appearance.color;
  final component = appearance.componentScale;
  TextStyle? recolor(TextStyle? style) {
    final original = style?.color;
    return original == null ? style : style?.copyWith(color: color(original));
  }

  final text = theme.textTheme;
  return withAppearance.copyWith(
    colorScheme: scheme.copyWith(
      primary: color(scheme.primary),
      secondary: color(scheme.secondary),
      tertiary: color(scheme.tertiary),
      surface: color(scheme.surface),
      onSurface: color(scheme.onSurface),
      onSurfaceVariant: color(scheme.onSurfaceVariant),
      primaryContainer: color(scheme.primaryContainer),
      secondaryContainer: color(scheme.secondaryContainer),
      outline: color(scheme.outline),
    ),
    scaffoldBackgroundColor: color(WaveColors.icy),
    textTheme: text.copyWith(
      headlineLarge: recolor(text.headlineLarge),
      headlineMedium: recolor(text.headlineMedium),
      titleLarge: recolor(text.titleLarge),
      titleMedium: recolor(text.titleMedium),
      bodyLarge: recolor(text.bodyLarge),
      bodyMedium: recolor(text.bodyMedium),
    ),
    iconTheme: IconThemeData(
      color: color(WaveColors.deepTeal),
      size: 24 * component,
    ),
    inputDecorationTheme: theme.inputDecorationTheme.copyWith(
      fillColor: color(Colors.white),
      contentPadding:
          const EdgeInsets.symmetric(horizontal: 20, vertical: 17) * component,
      focusedBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(99),
        borderSide: BorderSide(color: color(WaveColors.deepTeal), width: 2),
      ),
      labelStyle: recolor(theme.inputDecorationTheme.labelStyle),
      hintStyle: recolor(theme.inputDecorationTheme.hintStyle),
    ),
    sliderTheme: theme.sliderTheme.copyWith(
      activeTrackColor: color(WaveColors.deepTeal),
      inactiveTrackColor: color(const Color(0xFFD7F0EB)),
      thumbColor: color(Colors.white),
      trackHeight: 8 * component,
    ),
    filledButtonTheme: FilledButtonThemeData(
      style: theme.filledButtonTheme.style?.copyWith(
        backgroundColor: WidgetStateProperty.resolveWith(
          (states) => states.contains(WidgetState.disabled)
              ? null
              : color(WaveColors.deepTeal),
        ),
      ),
    ),
    outlinedButtonTheme: OutlinedButtonThemeData(
      style: theme.outlinedButtonTheme.style?.copyWith(
        foregroundColor: WidgetStatePropertyAll(color(WaveColors.deepTeal)),
        side: WidgetStatePropertyAll(
          BorderSide(color: color(WaveDesign.border)),
        ),
      ),
    ),
    textButtonTheme: TextButtonThemeData(
      style: theme.textButtonTheme.style?.copyWith(
        foregroundColor: WidgetStatePropertyAll(color(WaveColors.deepTeal)),
      ),
    ),
    snackBarTheme: theme.snackBarTheme.copyWith(
      backgroundColor: color(WaveColors.deepTeal),
    ),
    chipTheme: theme.chipTheme.copyWith(
      backgroundColor: color(Colors.white),
      selectedColor: color(const Color(0xFFD5F8F2)),
      labelStyle:
          theme.chipTheme.labelStyle?.copyWith(
            color: color(WaveColors.deepTeal),
          ) ??
          TextStyle(color: color(WaveColors.deepTeal)),
      checkmarkColor: color(WaveColors.deepTeal),
      side: BorderSide(color: color(WaveDesign.border)),
    ),
    switchTheme: theme.switchTheme.copyWith(
      trackColor: WidgetStateProperty.resolveWith(
        (states) => states.contains(WidgetState.selected)
            ? color(WaveColors.deepTeal)
            : color(const Color(0xFFD4EBE7)),
      ),
      trackOutlineColor: WidgetStatePropertyAll(color(WaveDesign.border)),
    ),
    progressIndicatorTheme: theme.progressIndicatorTheme.copyWith(
      color: color(WaveColors.deepTeal),
      linearTrackColor: color(const Color(0xFFD7F0EB)),
    ),
  );
}


/// Subtle, reduced-motion-aware transitions shared by WAVE pushed screens.
class WavePageTransitionsBuilder extends PageTransitionsBuilder {
  const WavePageTransitionsBuilder();

  @override
  Widget buildTransitions<T>(
    PageRoute<T> route,
    BuildContext context,
    Animation<double> animation,
    Animation<double> secondaryAnimation,
    Widget child,
  ) {
    if (MediaQuery.disableAnimationsOf(context)) return child;
    final incoming = Tween<Offset>(
      begin: const Offset(.045, 0),
      end: Offset.zero,
    ).chain(CurveTween(curve: Curves.easeOutCubic)).animate(animation);
    final outgoing = Tween<Offset>(
      begin: Offset.zero,
      end: const Offset(-.018, 0),
    ).chain(CurveTween(curve: Curves.easeInOutCubic)).animate(secondaryAnimation);
    return SlideTransition(
      position: outgoing,
      child: FadeTransition(
        opacity: animation,
        child: SlideTransition(position: incoming, child: child),
      ),
    );
  }
}
