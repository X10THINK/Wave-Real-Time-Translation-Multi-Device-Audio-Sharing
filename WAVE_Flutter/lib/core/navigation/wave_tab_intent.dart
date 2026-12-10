import 'package:flutter/material.dart';

/// UI-only navigation bridge for secondary top-level screens. Session engines
/// and route creation logic remain unchanged. Main Shell owns the same tabs.
abstract final class WaveTabIntent {
  static ValueChanged<int>? onSelect;

  static void open(BuildContext context, int index) {
    final switchToTab = onSelect;
    if (switchToTab == null) {
      Navigator.maybePop(context);
      return;
    }
    switchToTab(index);
    Navigator.of(context).popUntil((route) => route.isFirst);
  }
}
