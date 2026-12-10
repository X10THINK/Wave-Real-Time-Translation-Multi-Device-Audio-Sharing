import 'dart:async';
import 'dart:convert';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';

enum WaveBrandPalette {
  aqua('WAVE Aqua', 178, Color(0xFF00A8A3)),
  ocean('Ocean Blue', 214, Color(0xFF2563EB)),
  violet('Violet', 274, Color(0xFF7C3AED)),
  rose('Rose', 338, Color(0xFFD91F68)),
  amber('Amber', 32, Color(0xFFB65C00));

  const WaveBrandPalette(this.label, this.hue, this.previewColor);

  final String label;
  final double hue;
  final Color previewColor;

  static WaveBrandPalette fromName(Object? name) =>
      values.firstWhere((palette) => palette.name == name, orElse: () => aqua);
}

enum WaveDisplaySetting {
  saturation('Color Saturation', 0, 200, 100),
  brightness('Brightness', 50, 150, 100),
  contrast('Contrast', 50, 150, 100),
  temperature('Color Temperature', -100, 100, 0),
  text('Text Size', 80, 140, 100),
  component('Component Size', 85, 125, 100);

  const WaveDisplaySetting(this.label, this.min, this.max, this.initial);

  final String label;
  final double min;
  final double max;
  final double initial;

  String describe(double value) {
    if (this != temperature) return '${value.round()}%';
    if (value == 0) return 'Neutral';
    return '${value < 0 ? 'Cool' : 'Warm'} ${value.abs().round()}%';
  }

  double normalized(num value) =>
      value.isFinite ? value.toDouble().clamp(min, max) : initial;
}

class WaveAppearance extends ThemeExtension<WaveAppearance> {
  const WaveAppearance._(this._values, this.palette);

  static const defaults = WaveAppearance._([
    100,
    100,
    100,
    0,
    100,
    100,
  ], WaveBrandPalette.aqua);

  final List<double> _values;
  final WaveBrandPalette palette;

  factory WaveAppearance.fromPreferences(String? encoded) {
    if (encoded == null) return defaults;
    try {
      final decoded = jsonDecode(encoded);
      final Object? rawValues;
      final WaveBrandPalette palette;
      if (decoded is Map<String, dynamic>) {
        rawValues = decoded['values'];
        palette = WaveBrandPalette.fromName(decoded['palette']);
      } else {
        // Version 1 stored only the six sliders as a JSON list.
        rawValues = decoded;
        palette = WaveBrandPalette.aqua;
      }
      if (rawValues is! List ||
          rawValues.length != WaveDisplaySetting.values.length) {
        return defaults;
      }
      return WaveAppearance._([
        for (final setting in WaveDisplaySetting.values)
          if (rawValues[setting.index] case final num value)
            setting.normalized(value)
          else
            setting.initial,
      ], palette);
    } on Object {
      return defaults;
    }
  }

  static WaveAppearance of(BuildContext context) =>
      Theme.of(context).extension<WaveAppearance>() ?? defaults;

  double operator [](WaveDisplaySetting setting) => _values[setting.index];

  double get componentScale => this[WaveDisplaySetting.component] / 100;

  bool get hasDefaultColors =>
      palette == WaveBrandPalette.aqua &&
      WaveDisplaySetting.values
          .take(4)
          .every((setting) => this[setting] == setting.initial);

  WaveAppearance withValue(WaveDisplaySetting setting, double value) {
    final next = setting.normalized(value);
    if (this[setting] == next) return this;
    final values = _values.toList()..[setting.index] = next;
    return WaveAppearance._(values, palette);
  }

  WaveAppearance withPalette(WaveBrandPalette next) => next == palette
      ? this
      : WaveAppearance._(_values.toList(growable: false), next);

  @override
  WaveAppearance copyWith() => this;

  @override
  WaveAppearance lerp(covariant WaveAppearance? other, double t) {
    if (other == null || identical(this, other)) return this;
    return WaveAppearance._([
      for (final setting in WaveDisplaySetting.values)
        setting.normalized(
          this[setting] + (other[setting] - this[setting]) * t,
        ),
    ], t < .5 ? palette : other.palette);
  }

  TextScaler textScaler(TextScaler system) {
    final factor = this[WaveDisplaySetting.text] / 100;
    return factor == 1 ? system : _WaveTextScaler(system, factor);
  }

  /// Adjust UI colors. The limits keep dark foregrounds and light surfaces
  /// separated even when both Brightness and Contrast are at their extremes.
  Color color(Color base) {
    if (hasDefaultColors || base.a == 0) return base;
    var hsl = HSLColor.fromColor(base);
    final lightness = hsl.lightness;
    if (palette != WaveBrandPalette.aqua &&
        hsl.saturation >= .08 &&
        hsl.hue >= 155 &&
        hsl.hue <= 210) {
      final shifted = (hsl.hue + palette.hue - WaveBrandPalette.aqua.hue) % 360;
      hsl = hsl.withHue(shifted);
    }
    final brightness = (this[WaveDisplaySetting.brightness] - 100) / 50;
    final contrast = (this[WaveDisplaySetting.contrast] - 100) / 50;
    final adjusted =
        lightness + brightness * .09 + (lightness - .5) * contrast * .24;
    final safe = lightness < .42
        ? adjusted.clamp(.03, .36)
        : lightness > .85
        ? adjusted.clamp(.84, 1.0)
        : adjusted.clamp(.43, .85);
    final saturation = this[WaveDisplaySetting.saturation] / 100;
    var colored = hsl
        .withLightness(safe)
        .withSaturation((hsl.saturation * saturation).clamp(0, 1))
        .toColor();
    final warmth = this[WaveDisplaySetting.temperature] / 100;
    if (warmth != 0) {
      final tint = HSLColor.fromAHSL(
        base.a,
        warmth > 0 ? 38 : 204,
        (.26 * saturation).clamp(0, .52),
        lightness > .85 ? math.min(safe, .92) : safe,
      ).toColor();
      colored = Color.lerp(colored, tint, warmth.abs() * .48)!;
    }
    final luminance = colored.computeLuminance();
    if (lightness < .42 && luminance > .115) {
      return _adjustLuminance(colored, .115, lighten: false);
    }
    if (lightness > .85 && luminance < .70) {
      return _adjustLuminance(colored, .70, lighten: true);
    }
    return colored;
  }

  Color _adjustLuminance(Color color, double goal, {required bool lighten}) {
    final endpoint = (lighten ? Colors.white : Colors.black).withValues(
      alpha: color.a,
    );
    var low = 0.0;
    var high = 1.0;
    for (var step = 0; step < 8; step++) {
      final blend = (low + high) / 2;
      final tested = Color.lerp(color, endpoint, blend)!.computeLuminance();
      if (lighten ? tested < goal : tested > goal) {
        low = blend;
      } else {
        high = blend;
      }
    }
    return Color.lerp(color, endpoint, high)!;
  }

  LinearGradient gradient(LinearGradient base) => hasDefaultColors
      ? base
      : LinearGradient(
          colors: base.colors.map(color).toList(growable: false),
          begin: base.begin,
          end: base.end,
          stops: base.stops,
          tileMode: base.tileMode,
          transform: base.transform,
        );
}

class _WaveTextScaler extends TextScaler {
  const _WaveTextScaler(this.system, this.factor);

  final TextScaler system;
  final double factor;

  @override
  double scale(double fontSize) {
    final accessible = system.scale(fontSize);
    if (factor < 1 && accessible > fontSize) return accessible;
    return system.scale(fontSize * factor);
  }

  @override
  double get textScaleFactor => scale(14) / 14;

  @override
  bool operator ==(Object other) =>
      other is _WaveTextScaler &&
      other.system == system &&
      other.factor == factor;

  @override
  int get hashCode => Object.hash(system, factor);
}

class WaveAppearanceStore extends ChangeNotifier {
  WaveAppearanceStore({SharedPreferencesAsync? preferences})
    : _preferences = preferences ?? SharedPreferencesAsync();

  static const preferenceKey = 'wave.ui.appearance.v1';

  final SharedPreferencesAsync _preferences;
  WaveAppearance value = WaveAppearance.defaults;
  Timer? _debounce;
  Future<void> _pendingSave = Future.value();
  bool _disposed = false;
  bool saveFailed = false;

  Future<void> restore() async {
    try {
      final stored = await _preferences.getString(preferenceKey);
      if (_disposed) return;
      value = WaveAppearance.fromPreferences(stored);
      notifyListeners();
    } on Exception {
      // A preference read failure should not block startup.
    }
  }

  void update(WaveDisplaySetting setting, double next) {
    final updated = value.withValue(setting, next);
    if (identical(updated, value)) return;
    value = updated;
    _debounce?.cancel();
    _debounce = Timer(const Duration(milliseconds: 140), flush);
    notifyListeners();
  }

  void updatePalette(WaveBrandPalette palette) {
    final updated = value.withPalette(palette);
    if (identical(updated, value)) return;
    value = updated;
    flush();
    notifyListeners();
  }

  void reset() {
    value = WaveAppearance.defaults;
    flush();
    notifyListeners();
  }

  Future<void> flush() {
    _debounce?.cancel();
    _debounce = null;
    final snapshot = jsonEncode({
      'version': 2,
      'values': value._values,
      'palette': value.palette.name,
    });
    _pendingSave = _pendingSave.then((_) async {
      var failed = false;
      try {
        await _preferences.setString(preferenceKey, snapshot);
      } on Exception {
        failed = true;
      }
      if (!_disposed && saveFailed != failed) {
        saveFailed = failed;
        notifyListeners();
      }
    });
    return _pendingSave;
  }

  @override
  void dispose() {
    _disposed = true;
    if (_debounce?.isActive == true) unawaited(flush());
    super.dispose();
  }
}

class WaveAppearanceScope extends InheritedNotifier<WaveAppearanceStore> {
  const WaveAppearanceScope({
    super.key,
    required WaveAppearanceStore store,
    required super.child,
  }) : super(notifier: store);

  static WaveAppearanceStore of(BuildContext context) => context
      .dependOnInheritedWidgetOfExactType<WaveAppearanceScope>()!
      .notifier!;
}
