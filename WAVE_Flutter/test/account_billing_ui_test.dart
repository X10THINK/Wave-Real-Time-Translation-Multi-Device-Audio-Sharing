import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:wave_flutter/core/theme/wave_theme.dart';
import 'package:wave_flutter/features/account/presentation/account_screens.dart';
import 'package:wave_flutter/features/billing/presentation/billing_screens.dart';

void main() {
  testWidgets('Account hub opens the existing-theme login form', (tester) async {
    await tester.pumpWidget(MaterialApp(
      theme: waveTheme(),
      home: const WaveAccountScreen(),
    ));
    expect(find.text('Your WAVE account'), findsOneWidget);
    await tester.tap(find.text('Log in'));
    await tester.pumpAndSettle();
    expect(find.text('Account credentials'), findsOneWidget);
    expect(find.text('Email address'), findsOneWidget);
    expect(find.text('Password'), findsOneWidget);
  });

  testWidgets('Login form never falsely completes sign-in', (tester) async {
    await tester.pumpWidget(MaterialApp(
      theme: waveTheme(),
      home: const WaveLoginScreen(),
    ));
    await tester.ensureVisible(find.text('Continue to WAVE'));
    await tester.tap(find.text('Continue to WAVE'));
    await tester.pumpAndSettle();
    expect(find.text('Enter your email.'), findsOneWidget);
    expect(find.text('Enter your password.'), findsOneWidget);
  });

  testWidgets('Billing shows unconfigured balances, not fake credits',
      (tester) async {
    await tester.pumpWidget(MaterialApp(
      theme: waveTheme(),
      home: const WaveBillingHomeScreen(),
    ));
    expect(find.text('Translation credits'), findsOneWidget);
    expect(find.text('Billing not connected'), findsOneWidget);
    expect(find.text('— min'), findsOneWidget);
  });

  testWidgets('Checkout cannot charge money without gateway', (tester) async {
    await tester.pumpWidget(MaterialApp(
      theme: waveTheme(),
      home: const WaveCheckoutScreen(product: WaveBillingProduct.credits),
    ));
    await tester.scrollUntilVisible(find.text('LKR —'), 150);
    expect(find.text('LKR —'), findsOneWidget);
    await tester.scrollUntilVisible(find.text('Pay now • Unavailable'), 150);
    expect(find.text('Pay now • Unavailable'), findsOneWidget);
    final button = find.ancestor(
      of: find.text('Pay now • Unavailable'),
      matching: find.byType(InkWell),
    );
    expect(button, findsWidgets);
    expect(tester.widget<InkWell>(button.first).onTap, isNull);
  });

  testWidgets('Payment result screen is explicitly a preview', (tester) async {
    await tester.pumpWidget(MaterialApp(
      theme: waveTheme(),
      home: const WavePaymentResultScreen(success: true),
    ));
    expect(find.text('Preview only'), findsOneWidget);
    expect(find.text('Credits added'), findsOneWidget);
    expect(find.text('None'), findsOneWidget);
  });
}
