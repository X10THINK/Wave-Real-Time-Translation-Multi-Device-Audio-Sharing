import 'package:flutter/material.dart';

import '../../../core/theme/wave_appearance.dart';
import '../../../core/theme/wave_design.dart';
import '../../../core/theme/wave_theme.dart';
import '../../../core/ui/wave_background.dart';
import '../../../core/ui/wave_widgets.dart';

class DisplayCustomizationScreen extends StatelessWidget {
  const DisplayCustomizationScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final store = WaveAppearanceScope.of(context);
    final appearance = WaveAppearance.of(context);
    const header = WaveTopBar(title: 'Display Customization', back: true);
    const description = Text('Adjust how WAVE looks on this device.');
    const palettePicker = _ThemePalettePicker();
    const preview = _LivePreview();
    final controls = [
      for (final setting in WaveDisplaySetting.values)
        Padding(
          padding: const EdgeInsets.only(bottom: 10),
          child: WaveGlassCard(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Wrap(
                  spacing: 12,
                  runSpacing: 4,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    Text(
                      setting.label,
                      style: Theme.of(context).textTheme.titleMedium,
                    ),
                    Text(
                      setting.describe(appearance[setting]),
                      style: TextStyle(
                        color: appearance.color(WaveColors.deepTeal),
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ],
                ),
                SizedBox(
                  height: 48,
                  child: Semantics(
                    label: setting.label,
                    child: Slider(
                      key: ValueKey(setting),
                      min: setting.min,
                      max: setting.max,
                      divisions: (setting.max - setting.min).round(),
                      value: appearance[setting],
                      semanticFormatterCallback: setting.describe,
                      onChanged: (value) => store.update(setting, value),
                      onChangeEnd: (_) => store.flush(),
                    ),
                  ),
                ),
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Text(
                      setting == WaveDisplaySetting.temperature
                          ? 'Cool'
                          : setting.describe(setting.min),
                    ),
                    Text(
                      setting == WaveDisplaySetting.temperature
                          ? 'Warm'
                          : setting.describe(setting.max),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
      if (store.saveFailed)
        const WaveNote('Display preferences could not be saved. Try again.'),
      WavePrimaryButton(
        title: 'Reset to Default',
        icon: Icons.restart_alt_rounded,
        outlined: true,
        onPressed: store.reset,
      ),
    ];
    return Scaffold(
      body: WaveBackground(
        child: SafeArea(
          child: LayoutBuilder(
            builder: (context, constraints) {
              final pad = EdgeInsets.fromLTRB(
                18 * appearance.componentScale,
                10,
                18 * appearance.componentScale,
                0,
              );
              final previewHeight = constraints.maxHeight < 620 ? 116.0 : 148.0;
              return Padding(
                padding: pad,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    header,
                    const SizedBox(height: 8),
                    SizedBox(
                      height: previewHeight,
                      child: FittedBox(
                        fit: BoxFit.scaleDown,
                        alignment: Alignment.topCenter,
                        child: SizedBox(
                          width: constraints.maxWidth - pad.horizontal,
                          child: preview,
                        ),
                      ),
                    ),
                    const SizedBox(height: 8),
                    Expanded(
                      child: ListView(
                        padding: EdgeInsets.only(bottom: 20 * appearance.componentScale),
                        children: [
                          description,
                          const SizedBox(height: 10),
                          palettePicker,
                          const SizedBox(height: 10),
                          ...controls,
                        ],
                      ),
                    ),
                  ],
                ),
              );
            },
          ),
        ),
      ),
    );
  }
}

class _ThemePalettePicker extends StatelessWidget {
  const _ThemePalettePicker();

  @override
  Widget build(BuildContext context) {
    final store = WaveAppearanceScope.of(context);
    final appearance = WaveAppearance.of(context);
    return WaveGlassCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text('Theme Color', style: Theme.of(context).textTheme.titleMedium),
          const SizedBox(height: 4),
          const Text(
            'Change WAVE accent colors without switching light or dark mode.',
          ),
          const SizedBox(height: 12),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              for (final palette in WaveBrandPalette.values)
                Semantics(
                  button: true,
                  selected: appearance.palette == palette,
                  label: '${palette.label} theme',
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(minHeight: 48),
                    child: ChoiceChip(
                      key: ValueKey(palette),
                      avatar: DecoratedBox(
                        decoration: BoxDecoration(
                          color: palette.previewColor,
                          shape: BoxShape.circle,
                          border: Border.all(color: Colors.white, width: 1.5),
                        ),
                        child: const SizedBox(width: 18, height: 18),
                      ),
                      label: Text(palette.label),
                      selected: appearance.palette == palette,
                      onSelected: (_) => store.updatePalette(palette),
                    ),
                  ),
                ),
            ],
          ),
        ],
      ),
    );
  }
}

class _LivePreview extends StatelessWidget {
  const _LivePreview();

  @override
  Widget build(BuildContext context) {
    final appearance = WaveAppearance.of(context);
    return WaveGlassCard(
      padding: const EdgeInsets.all(10),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text('Live Preview', style: Theme.of(context).textTheme.titleMedium),
          const SizedBox(height: 6),
          DecoratedBox(
            decoration: BoxDecoration(
              gradient: appearance.gradient(WaveDesign.haloSurface),
              border: Border.all(color: appearance.color(WaveDesign.border)),
              borderRadius: BorderRadius.circular(20),
            ),
            child: Padding(
              padding: EdgeInsets.all(7 * appearance.componentScale),
              child: Row(
                children: [
                  const WavePearlIcon(icon: Icons.headphones_rounded),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'Audio Share',
                          style: Theme.of(context).textTheme.titleMedium,
                        ),
                        const Text('Share audio with nearby listeners.'),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 6),
          Container(
            constraints: BoxConstraints(
              minHeight: 34 * appearance.componentScale,
            ),
            alignment: Alignment.center,
            decoration: ShapeDecoration(
              gradient: appearance.gradient(WaveDesign.actionSurface),
              shape: const StadiumBorder(),
            ),
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
            child: const Text(
              'Connect',
              textAlign: TextAlign.center,
              style: TextStyle(
                color: Colors.white,
                fontWeight: FontWeight.w700,
              ),
            ),
          ),
        ],
      ),
    );
  }
}
