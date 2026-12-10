import 'package:flutter/material.dart';

import '../../../core/theme/wave_design.dart';
import '../../../core/theme/wave_theme.dart';
import '../../../core/ui/wave_commerce_widgets.dart';
import '../../../core/ui/wave_widgets.dart';

/// UI-only billing presentation. Existing session/media services are untouched.
/// No prices, transaction IDs, credit balances or payment success are invented.

class WaveBillingHomeScreen extends StatelessWidget {
  const WaveBillingHomeScreen({super.key});

  @override
  Widget build(BuildContext context) => WavePage(
    title: 'Payments & Credits',
    children: [
      const WaveCommerceHero(
        eyebrow: 'Live translation',
        title: 'Translation credits',
        description: 'Flexible billing for sessions and multilingual groups.',
        icon: Icons.account_balance_wallet_outlined,
        status: 'Billing not connected',
      ),
      const SizedBox(height: 17),
      const WaveCapsulePanel(child: Column(children: [
        WaveCommerceValueRow(label: 'Available credit', value: '—',
          emphasized: true),
        Divider(color: WaveDesign.border),
        WaveCommerceValueRow(label: 'Currency', value: 'LKR'),
        WaveCommerceValueRow(label: 'Translation usage', value: '— min'),
      ])),
      const SizedBox(height: 18),
      WavePrimaryButton(
        title: 'Purchase translation access',
        icon: Icons.add_card_rounded,
        onPressed: () => waveCommerceOpen<void>(
          context, const WaveBillingPlansScreen()),
      ),
      const SizedBox(height: 17),
      const WaveCommerceHeading(
        title: 'Manage payments',
        explanation: 'Live Translation is intended to use prepaid credits '
          'or pay-per-session billing. Pricing, entitlements, invoicing '
          'and settlement must be supplied by the production backend.',
      ),
      WaveOptionTile(
        title: 'Who pays for the session?',
        subtitle: 'Host-paid or participant cost-sharing',
        icon: Icons.groups_2_outlined,
        onTap: () => waveCommerceOpen<void>(
          context, const WaveBillingSplitScreen()),
      ),
      WaveOptionTile(
        title: 'Payment history',
        subtitle: 'Receipts and completed purchases',
        icon: Icons.receipt_long_outlined,
        onTap: () => waveCommerceOpen<void>(
          context, const WavePaymentHistoryScreen()),
      ),
      WaveOptionTile(
        title: 'Payment status layouts',
        subtitle: 'Preview payment success and failure UI',
        icon: Icons.check_circle_outline_rounded,
        onTap: () => waveCommerceOpen<void>(
          context, const WavePaymentStatusGallery()),
      ),
      const Row(children: [
        Expanded(child: Text('UI preview • No transactions enabled',
          style: TextStyle(fontSize: 12, color: WaveColors.muted))),
        WaveCommerceInfo(
          title: 'Payment safety',
          message: 'No gateway or authenticated billing service is '
            'configured. These screens never collect card details, '
            'deduct money, create credits or mark payments as completed.',
        ),
      ]),
    ],
  );
}

enum WaveBillingProduct { credits, session }

extension on WaveBillingProduct {
  String get title => this == WaveBillingProduct.credits
      ? 'Prepaid translation credits' : 'Pay for one session';
  String get description => this == WaveBillingProduct.credits
      ? 'Top up once, use eligible translation minutes later.'
      : 'Pay for the actual translation used in one session.';
  IconData get icon => this == WaveBillingProduct.credits
      ? Icons.toll_rounded : Icons.timer_outlined;
}

class WaveBillingPlansScreen extends StatefulWidget {
  const WaveBillingPlansScreen({super.key});
  @override
  State<WaveBillingPlansScreen> createState() => _WaveBillingPlansState();
}

class _WaveBillingPlansState extends State<WaveBillingPlansScreen> {
  WaveBillingProduct selected = WaveBillingProduct.credits;

  @override
  Widget build(BuildContext context) => WavePage(
    title: 'Choose Billing',
    children: [
      const WaveCommerceStepLabel(current: 1, total: 3),
      const WaveCommerceHero(
        eyebrow: 'Flexible access',
        title: 'Choose your way.',
        description: 'Buy credits ahead of time or pay for an active session.',
        icon: Icons.layers_outlined,
      ),
      const SizedBox(height: 17),
      const WaveCommerceHeading(
        title: 'Billing option',
        explanation: 'Prepaid credits and session-based charging are '
          'proposed billing paths. The rates and actual processed minutes '
          'must come from the production billing service.',
      ),
      ...WaveBillingProduct.values.map((product) => WaveOptionTile(
        title: product.title,
        subtitle: product.description,
        icon: product.icon,
        selected: selected == product,
        trailing: Icon(selected == product
            ? Icons.radio_button_checked_rounded
            : Icons.radio_button_unchecked_rounded,
          color: WaveColors.deepTeal),
        onTap: () => setState(() => selected = product),
      )),
      const SizedBox(height: 10),
      const WaveCapsulePanel(child: Column(children: [
        WaveCommerceValueRow(label: 'Unit price', value: 'Not set'),
        WaveCommerceValueRow(label: 'Tax / fees', value: 'Not set'),
        Divider(color: WaveDesign.border),
        WaveCommerceValueRow(label: 'Estimated total', value: 'LKR —',
          emphasized: true),
      ])),
      const SizedBox(height: 19),
      WavePrimaryButton(
        title: 'Review checkout',
        icon: Icons.arrow_forward_rounded,
        onPressed: () => waveCommerceOpen<void>(
          context, WaveCheckoutScreen(product: selected)),
      ),
    ],
  );
}

class WaveBillingSplitScreen extends StatefulWidget {
  const WaveBillingSplitScreen({super.key});
  @override
  State<WaveBillingSplitScreen> createState() => _WaveBillingSplitState();
}

enum _SplitMode { host, equal, custom, usage }

class _WaveBillingSplitState extends State<WaveBillingSplitScreen> {
  _SplitMode selected = _SplitMode.host;
  final participants = TextEditingController(text: '2');
  final hostPercent = TextEditingController(text: '50');
  final form = GlobalKey<FormState>();

  @override
  void dispose() {
    participants.dispose();
    hostPercent.dispose();
    super.dispose();
  }

  void _showPreview() {
    if (form.currentState?.validate() != true) return;
    wavePreviewNotice(context,
      title: 'Cost-sharing preview',
      message: 'This configuration is not stored or charged. '
        'A verified group-billing API must calculate each actual share, '
        'obtain payer consent and handle unpaid participants.',
    );
  }

  @override
  Widget build(BuildContext context) => WavePage(
    title: 'Who Pays?',
    children: [
      const WaveCommerceHero(
        eyebrow: 'Session billing',
        title: 'Choose how to share.',
        description: 'Host-paid and participant contributions in one place.',
        icon: Icons.groups_2_outlined,
        status: 'Configuration preview',
      ),
      const SizedBox(height: 15),
      const WaveCommerceHeading(
        title: 'Select a payment model',
        explanation: 'These options illustrate a flexible billing design. '
          'The server must enforce real balances, payer authorization '
          'and spending limits before charging anyone.',
      ),
      WaveOptionTile(
        title: 'Host pays',
        subtitle: 'One organizer covers translation',
        icon: Icons.person_rounded,
        selected: selected == _SplitMode.host,
        onTap: () => setState(() => selected = _SplitMode.host),
      ),
      WaveOptionTile(
        title: 'Equal split',
        subtitle: 'Split eligible charges evenly',
        icon: Icons.balance_rounded,
        selected: selected == _SplitMode.equal,
        onTap: () => setState(() => selected = _SplitMode.equal),
      ),
      WaveOptionTile(
        title: 'Custom contribution',
        subtitle: 'Host and participants share the cost',
        icon: Icons.tune_rounded,
        selected: selected == _SplitMode.custom,
        onTap: () => setState(() => selected = _SplitMode.custom),
      ),
      WaveOptionTile(
        title: 'Usage-based split',
        subtitle: 'Allocate by actual processed usage',
        icon: Icons.av_timer_rounded,
        selected: selected == _SplitMode.usage,
        onTap: () => setState(() => selected = _SplitMode.usage),
      ),
      const SizedBox(height: 5),
      WaveCapsulePanel(child: Form(
        key: form,
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          WaveCommerceField(
            controller: participants,
            label: 'Total payers',
            icon: Icons.people_alt_outlined,
            keyboardType: TextInputType.number,
            validator: (s) {
              final n = int.tryParse(s?.trim() ?? '');
              if (n == null || n < 1 || n > 10000) {
                return 'Enter 1–10,000 payers.';
              }
              if (selected != _SplitMode.host && n < 2) {
                return 'At least 2 payers for a split.';
              }
              return null;
            },
          ),
          if (selected == _SplitMode.custom)
            WaveCommerceField(
              controller: hostPercent,
              label: 'Host share (%)',
              icon: Icons.percent_rounded,
              keyboardType: TextInputType.number,
              validator: (s) {
                final n = int.tryParse(s?.trim() ?? '');
                return n != null && n >= 0 && n <= 100
                  ? null : 'Enter a percentage from 0 to 100.';
              },
            ),
          WavePrimaryButton(
            title: 'Review split setup',
            icon: Icons.fact_check_outlined,
            onPressed: _showPreview,
          ),
        ]),
      )),
    ],
  );
}

class WaveCheckoutScreen extends StatefulWidget {
  final WaveBillingProduct product;
  const WaveCheckoutScreen({super.key, required this.product});

  @override
  State<WaveCheckoutScreen> createState() => _WaveCheckoutState();
}

class _WaveCheckoutState extends State<WaveCheckoutScreen> {
  String? method;

  Future<void> _chooseMethod() async {
    final selected = await waveCommerceOpen<String>(
      context, WavePaymentMethodsScreen(selected: method));
    if (!mounted || selected == null) return;
    setState(() => method = selected);
  }

  @override
  Widget build(BuildContext context) => WavePage(
    title: 'Checkout',
    children: [
      const WaveCommerceStepLabel(current: 2, total: 3),
      const WaveCommerceHero(
        eyebrow: 'Secure checkout layout',
        title: 'Review purchase.',
        description: 'Confirm your selection before a future payment.',
        icon: Icons.shopping_bag_outlined,
        status: 'Payments disabled',
      ),
      const SizedBox(height: 17),
      WaveCapsulePanel(child: Column(children: [
        WaveCommerceValueRow(
          label: 'Product', value: widget.product.title),
        const Divider(color: WaveDesign.border),
        const WaveCommerceValueRow(label: 'Price', value: 'Not configured'),
        const WaveCommerceValueRow(label: 'Tax', value: 'Not configured'),
        const Divider(color: WaveDesign.border),
        const WaveCommerceValueRow(label: 'Total', value: 'LKR —',
          emphasized: true),
      ])),
      const SizedBox(height: 17),
      const WaveCommerceHeading(
        title: 'Payment method',
        explanation: 'The payment methods are placeholders for design '
          'review, not live provider integrations. Do not enter payment '
          'card data into the app until a certified payment gateway is used.',
      ),
      WaveOptionTile(
        title: method ?? 'Select a method',
        subtitle: method == null
          ? 'See available method layouts'
          : 'Design selection • No gateway connected',
        icon: Icons.credit_card_rounded,
        onTap: _chooseMethod,
      ),
      const SizedBox(height: 11),
      const WavePrimaryButton(
        title: 'Pay now • Unavailable',
        icon: Icons.lock_outline_rounded,
        onPressed: null,
      ),
      const SizedBox(height: 5),
      const Row(children: [
        Expanded(child: Text('No real payment can be made in this build.',
          style: TextStyle(color: WaveColors.muted, fontSize: 12))),
        WaveCommerceInfo(
          title: 'Checkout is disabled',
          message: 'Real checkout requires verified pricing, a registered '
            'payment gateway, backend order IDs, payment verification '
            'and credit ledger posting. No amount is charged here.',
        ),
      ]),
      const SizedBox(height: 11),
      WavePrimaryButton(
        title: 'Preview payment result screens',
        outlined: true,
        icon: Icons.preview_outlined,
        onPressed: () => waveCommerceOpen<void>(
          context, const WavePaymentStatusGallery()),
      ),
    ],
  );
}

class WavePaymentMethodsScreen extends StatefulWidget {
  final String? selected;
  const WavePaymentMethodsScreen({super.key, this.selected});
  @override
  State<WavePaymentMethodsScreen> createState() => _WaveMethodsState();
}

class _WaveMethodsState extends State<WavePaymentMethodsScreen> {
  String? selected;
  @override
  void initState() {
    super.initState();
    selected = widget.selected;
  }

  @override
  Widget build(BuildContext context) => WavePage(
    title: 'Payment Methods',
    children: [
      const WaveCommerceStepLabel(current: 3, total: 3),
      const WaveCommerceHero(
        eyebrow: 'Checkout preview',
        title: 'Pick a method.',
        description: 'Illustrative payment choices. Availability is not confirmed.',
        icon: Icons.credit_card_rounded,
        status: 'Demo only',
      ),
      const SizedBox(height: 17),
      WaveOptionTile(
        title: 'Debit / Credit card',
        subtitle: 'Gateway-hosted card checkout concept',
        icon: Icons.credit_card_rounded,
        selected: selected == 'Debit / Credit card',
        onTap: () => setState(() => selected = 'Debit / Credit card'),
      ),
      WaveOptionTile(
        title: 'Bank transfer',
        subtitle: 'Bank payment concept',
        icon: Icons.account_balance_outlined,
        selected: selected == 'Bank transfer',
        onTap: () => setState(() => selected = 'Bank transfer'),
      ),
      WaveOptionTile(
        title: 'Mobile wallet',
        subtitle: 'Wallet checkout concept',
        icon: Icons.account_balance_wallet_outlined,
        selected: selected == 'Mobile wallet',
        onTap: () => setState(() => selected = 'Mobile wallet'),
      ),
      const SizedBox(height: 12),
      WavePrimaryButton(
        title: 'Use this layout',
        onPressed: selected == null ? null
          : () => Navigator.of(context).pop(selected),
      ),
      const Row(children: [
        Expanded(child: Text('No card numbers are collected.',
          style: TextStyle(color: WaveColors.muted, fontSize: 12))),
        WaveCommerceInfo(
          title: 'Gateway integration needed',
          message: 'These names are placeholders, not confirmed supported '
            'payment rails. A production provider must securely present '
            'its own checkout and verify the result on the backend.',
        ),
      ]),
    ],
  );
}

class WavePaymentHistoryScreen extends StatelessWidget {
  const WavePaymentHistoryScreen({super.key});
  @override
  Widget build(BuildContext context) => const WavePage(
    title: 'Payment History',
    children: [
      WaveCommerceHero(
        eyebrow: 'Billing activity',
        title: 'Your transactions.',
        description: 'Purchases and receipts will appear when billing is enabled.',
        icon: Icons.receipt_long_outlined,
      ),
      SizedBox(height: 19),
      WaveEmptyState(
        icon: Icons.receipt_long_outlined,
        title: 'No transactions to show',
        subtitle: 'The payment service is not connected. '
          'This is an empty-state preview, not an account statement.',
      ),
    ],
  );
}

class WavePaymentStatusGallery extends StatelessWidget {
  const WavePaymentStatusGallery({super.key});

  @override
  Widget build(BuildContext context) => WavePage(
    title: 'Payment States',
    children: [
      const WaveCommerceHero(
        eyebrow: 'UI review',
        title: 'Payment feedback.',
        description: 'Preview the screens that will follow real gateway results.',
        icon: Icons.preview_outlined,
        status: 'No real charge',
      ),
      const SizedBox(height: 17),
      WaveOptionTile(
        title: 'Success design',
        subtitle: 'View the completed-payment layout',
        icon: Icons.check_circle_outline_rounded,
        onTap: () => waveCommerceOpen<void>(context,
          const WavePaymentResultScreen(success: true)),
      ),
      WaveOptionTile(
        title: 'Failed design',
        subtitle: 'View the declined-payment layout',
        icon: Icons.error_outline_rounded,
        onTap: () => waveCommerceOpen<void>(context,
          const WavePaymentResultScreen(success: false)),
      ),
    ],
  );
}

class WavePaymentResultScreen extends StatelessWidget {
  final bool success;
  const WavePaymentResultScreen({super.key, required this.success});

  @override
  Widget build(BuildContext context) => WavePage(
    title: success ? 'Success Preview' : 'Failure Preview',
    children: [
      WaveCommerceHero(
        eyebrow: 'Sample state • Not an actual payment',
        title: success ? 'Payment complete.' : 'Payment not completed.',
        description: success
          ? 'This demonstrates the confirmation layout after a verified payment.'
          : 'This demonstrates the error layout when checkout cannot complete.',
        icon: success ? Icons.check_circle_outline_rounded
          : Icons.error_outline_rounded,
        status: 'Preview only',
      ),
      const SizedBox(height: 17),
      WaveCapsulePanel(child: Column(children: [
        WaveCommerceValueRow(
          label: 'Transaction status', value: success ? 'Sample success' : 'Sample failure'),
        const Divider(color: WaveDesign.border),
        const WaveCommerceValueRow(label: 'Transaction ID', value: '—'),
        const WaveCommerceValueRow(label: 'Amount', value: 'LKR —'),
        const WaveCommerceValueRow(label: 'Credits added', value: 'None'),
      ])),
      const SizedBox(height: 18),
      WavePrimaryButton(title: 'Back to previews',
        icon: Icons.arrow_back_rounded,
        onPressed: () => Navigator.maybePop(context)),
    ],
  );
}
