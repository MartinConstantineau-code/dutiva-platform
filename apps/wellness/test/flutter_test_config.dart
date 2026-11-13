import 'dart:async';

import 'package:dutiva_mira/dutiva_mira.dart';

/// Every test in this folder: Mira's figures paint one still frame at her
/// targets instead of breathing and blinking forever, so `pumpAndSettle`
/// settles wherever she appears.
Future<void> testExecutable(FutureOr<void> Function() testMain) async {
  miraAnimates = false;
  await testMain();
}
