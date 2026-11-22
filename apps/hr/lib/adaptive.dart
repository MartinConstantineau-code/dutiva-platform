// Native behaviour on each platform (AGENTS.md rule 8): Cupertino on Apple
// platforms, Material 3 everywhere else, and haptics on choices and commits.
// The same helpers as Invest's; they move to a shared package when a third
// app needs them unchanged.

import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';

/// True on Apple platforms, where Cupertino controls are the native ones.
bool isCupertino(BuildContext context) =>
    const {TargetPlatform.iOS, TargetPlatform.macOS}.contains(Theme.of(context).platform);

/// Haptics, the way native apps use them.
abstract final class Feel {
  static void selection() => HapticFeedback.selectionClick();
  static void commit() => HapticFeedback.mediumImpact();
}
