/// Copyable read-only text with browser-accessible semantics.
///
/// Flutter web exposes a read-only editable-text control as an empty editable
/// semantics node, so `SelectableText` is not the shared shape for text a
/// person only reads and copies. This component uses static text for correct
/// exposure and supplies selection through the nearest selection surface,
/// adding a local one only where a dialog, sheet or other overlay is outside
/// the page's surface.
library;

import 'package:material_ui/material_ui.dart';

/// [text] the person can select and copy, without making it editable.
class CopyableText extends StatelessWidget {
  const CopyableText(this.text, {super.key, this.textKey, this.style});

  final String text;

  /// The key of the rendered static text, so scrolling, measurement and tests
  /// address the same visible object they did with `SelectableText`.
  final Key? textKey;

  final TextStyle? style;

  @override
  Widget build(BuildContext context) {
    final child = Text(text, key: textKey, style: style);
    return SelectionContainer.maybeOf(context) == null ? SelectionArea(child: child) : child;
  }
}
