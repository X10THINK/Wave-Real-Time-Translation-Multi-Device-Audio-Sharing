import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:shared_preferences_platform_interface/in_memory_shared_preferences_async.dart';
import 'package:shared_preferences_platform_interface/shared_preferences_async_platform_interface.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:wave_flutter/app.dart';
import 'package:wave_flutter/core/config/wave_supabase.dart';
import 'package:wave_flutter/core/navigation/main_shell.dart';
import 'package:wave_flutter/core/navigation/wave_tab_intent.dart';
import 'package:wave_flutter/core/theme/wave_appearance.dart';
import 'package:wave_flutter/core/theme/wave_theme.dart';
import 'package:wave_flutter/core/ui/wave_widgets.dart';
import 'package:wave_flutter/data/repositories/in_memory_session_repository.dart';
import 'package:wave_flutter/features/intro/presentation/intro_screens.dart';
import 'package:wave_flutter/features/settings/presentation/display_customization_screen.dart';
import 'package:wave_flutter/features/settings/presentation/settings_screen.dart';
import 'package:wave_flutter/state/wave_controller.dart';
import 'package:wave_flutter/state/wave_scope.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() {
    SharedPreferencesAsyncPlatform.instance =
        InMemorySharedPreferencesAsync.empty();
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(
      const MethodChannel('wave.native/commands'),
      (_) async => <String, dynamic>{'running': false, 'connected': 0},
    );
    messenger.setMockMethodCallHandler(
      const MethodChannel('wave.native/events'),
      (_) async => null,
    );
  });

  testWidgets('splash preserves onboarding and skips it for returning users', (
    tester,
  ) async {
    await tester.pumpWidget(const WaveApp());
    await tester.pumpAndSettle();
    expect(find.byType(WaveOnboardingScreen), findsOneWidget);
    expect(find.byType(WaveMainShell), findsNothing);
    await tester.pumpWidget(const SizedBox.shrink());
    await SharedPreferencesAsync().setBool('onboarded', true);
    await tester.pumpWidget(const WaveApp());
    await tester.pumpAndSettle();
    expect(find.byType(WaveMainShell), findsOneWidget);
    expect(find.byType(WaveOnboardingScreen), findsNothing);
    expect(find.text('by ZAEROX'), findsNothing);
    expect(
      tester
          .widget<WaveGlassBottomNav>(find.byType(WaveGlassBottomNav))
          .selectedIndex,
      1,
    );
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox.shrink());
    if (WaveSupabase.configured) {
      Supabase.instance.client.auth.stopAutoRefresh();
    }
  });

  testWidgets('swipes, taps and tab intents share the three bounded pages', (
    tester,
  ) async {
    final controller = WaveController(InMemorySessionRepository());
    await tester.pumpWidget(
      WaveScope(
        controller: controller,
        child: MaterialApp(theme: waveTheme(), home: const WaveMainShell()),
      ),
    );
    final pager = find.byType(PageView);
    int selected() => tester
        .widget<WaveGlassBottomNav>(find.byType(WaveGlassBottomNav))
        .selectedIndex;
    Future<void> swipe(double direction) async {
      await tester.fling(pager, Offset(550 * direction, 0), 1350);
      await tester.pumpAndSettle();
    }

    expect(selected(), 1);
    await swipe(1);
    expect(selected(), 0);
    await swipe(1);
    expect(selected(), 0);
    await swipe(-1);
    expect(selected(), 1);
    await swipe(-1);
    expect(selected(), 2);
    await swipe(-1);
    expect(selected(), 2);
    await swipe(1);
    expect(selected(), 1);
    WaveTabIntent.onSelect!(2);
    await tester.pumpAndSettle();
    expect(selected(), 2);
    await tester.tap(find.byIcon(Icons.home_rounded));
    await tester.pumpAndSettle();
    expect(selected(), 1);
    await tester.pumpWidget(const SizedBox.shrink());
    controller.dispose();
  });

  testWidgets(
    'display name validates, cancels and persists through the existing store',
    (tester) async {
      final controller = WaveController(InMemorySessionRepository());
      await tester.pumpWidget(
        WaveScope(
          controller: controller,
          child: MaterialApp(theme: waveTheme(), home: const SettingsScreen()),
        ),
      );
      expect(find.text('WAVE User'), findsOneWidget);
      expect(find.text('Save'), findsNothing);
      await tester.tap(find.byTooltip('Edit display name'));
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextField), 'Draft');
      await tester.tap(find.text('Cancel'));
      await tester.pumpAndSettle();
      expect(controller.displayName, 'WAVE User');
      await tester.tap(find.byTooltip('Edit display name'));
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextField), 'x' * 41);
      await tester.tap(find.text('Save'));
      await tester.pumpAndSettle();
      expect(find.byType(TextField), findsOneWidget);
      expect(controller.displayName, 'WAVE User');
      await tester.enterText(find.byType(TextField), '  நிலா 🌊  ');
      await tester.tap(find.text('Save'));
      await tester.pumpAndSettle();
      expect(find.byType(TextField), findsNothing);
      expect(find.text('நிலா 🌊'), findsOneWidget);
      expect(
        await SharedPreferencesAsync().getString('displayName'),
        'நிலா 🌊',
      );
      await tester.pumpWidget(const SizedBox.shrink());
      controller.dispose();
    },
  );

  testWidgets(
    'appearance sliders persist and reset with compact accessible layout',
    (tester) async {
      tester.view.physicalSize = const Size(320, 640);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final store = WaveAppearanceStore();
      await tester.pumpWidget(
        WaveAppearanceScope(
          store: store,
          child: ListenableBuilder(
            listenable: store,
            builder: (_, _) => MaterialApp(
              theme: waveTheme(store.value),
              themeAnimationDuration: Duration.zero,
              builder: (context, child) => MediaQuery(
                data: MediaQuery.of(context).copyWith(
                  textScaler: store.value.textScaler(
                    const TextScaler.linear(1.2),
                  ),
                ),
                child: child!,
              ),
              home: const DisplayCustomizationScreen(),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('Live Preview'), findsOneWidget);
      await tester.drag(find.byType(ListView).first, const Offset(0, -300));
      await tester.pumpAndSettle();
      expect(find.text('Theme Color'), findsOneWidget);
      final violet = find.byKey(const ValueKey(WaveBrandPalette.violet));
      await tester.ensureVisible(violet);
      await tester.tap(violet);
      await tester.pumpAndSettle();
      expect(store.value.palette, WaveBrandPalette.violet);
      final saturation = find.byKey(
        const ValueKey(WaveDisplaySetting.saturation),
      );
      await tester.ensureVisible(saturation);
      tester.widget<Slider>(saturation).onChanged!(0);
      store.update(WaveDisplaySetting.brightness, 50);
      store.update(WaveDisplaySetting.contrast, 150);
      store.update(WaveDisplaySetting.temperature, -100);
      store.update(WaveDisplaySetting.text, 140);
      store.update(WaveDisplaySetting.component, 125);
      await tester.pump(const Duration(milliseconds: 180));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      final saved = WaveAppearanceStore();
      await saved.restore();
      expect(saved.value[WaveDisplaySetting.saturation], 0);
      expect(saved.value[WaveDisplaySetting.component], 125);
      await tester.scrollUntilVisible(find.text('Reset to Default'), 230);
      await tester.ensureVisible(find.text('Reset to Default'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Reset to Default'));
      await tester.pumpAndSettle();
      await saved.restore();
      for (final setting in WaveDisplaySetting.values) {
        expect(saved.value[setting], setting.initial);
      }
      expect(saved.value.palette, WaveBrandPalette.aqua);
      await tester.pumpWidget(const SizedBox.shrink());
      saved.dispose();
      store.dispose();
    },
  );

  test('extreme display tones keep transparent safe palettes', () {
    const foreground = Color(0xFF00686C);
    const surface = Color(0xFFE8FAFD);
    for (final saturation in [0.0, 200.0]) {
      for (final brightness in [50.0, 150.0]) {
        for (final contrast in [50.0, 150.0]) {
          for (final temperature in [-100.0, 100.0]) {
            final appearance = WaveAppearance.defaults
                .withValue(WaveDisplaySetting.saturation, saturation)
                .withValue(WaveDisplaySetting.brightness, brightness)
                .withValue(WaveDisplaySetting.contrast, contrast)
                .withValue(WaveDisplaySetting.temperature, temperature);
            final lightness = appearance.color(surface).computeLuminance();
            final darkness = appearance.color(foreground).computeLuminance();
            expect(
              (lightness + .05) / (darkness + .05),
              greaterThanOrEqualTo(4.5),
            );
            expect(appearance.color(Colors.transparent), Colors.transparent);
          }
        }
      }
    }
  });

  test(
    'brand palette migrates old preferences and persists new selections',
    () async {
      final legacy = WaveAppearance.fromPreferences('[120,100,100,0,110,100]');
      expect(legacy.palette, WaveBrandPalette.aqua);
      expect(legacy[WaveDisplaySetting.saturation], 120);

      final store = WaveAppearanceStore();
      store.updatePalette(WaveBrandPalette.violet);
      await store.flush();
      final restored = WaveAppearanceStore();
      await restored.restore();
      expect(restored.value.palette, WaveBrandPalette.violet);
      expect(
        restored.value.color(WaveColors.deepTeal),
        isNot(WaveColors.deepTeal),
      );
      restored.dispose();
      store.dispose();
    },
  );

  test(
    'appearance defaults preserve tokens and text scaling honors accessibility',
    () {
      const base = Color(0xFF00686C);
      expect(WaveAppearance.defaults.color(base), base);
      final customized = WaveAppearance.defaults
          .withValue(WaveDisplaySetting.temperature, 100)
          .withValue(WaveDisplaySetting.text, 80);
      expect(customized.color(base), isNot(base));
      expect(customized.textScaler(const TextScaler.linear(1.5)).scale(16), 24);
      expect(customized.textScaler(TextScaler.noScaling).scale(16), 12.8);
    },
  );

  test('every brand palette preserves foreground and surface contrast', () {
    for (final palette in WaveBrandPalette.values) {
      final appearance = WaveAppearance.defaults.withPalette(palette);
      final foreground = appearance.color(WaveColors.deepTeal);
      final surface = appearance.color(WaveColors.icy);
      final contrast =
          (surface.computeLuminance() + .05) /
          (foreground.computeLuminance() + .05);
      expect(contrast, greaterThanOrEqualTo(4.5), reason: palette.label);
      expect(waveTheme(appearance).colorScheme.primary, isNotNull);
    }
  });
}
