// The browser vault's save failure, in words the member can act on. It is a
// persistent strip rather than a snackbar: closing or crashing the tab is the
// risk, so the warning stays until a write actually succeeds.

import 'package:dutiva_design/dutiva_design.dart';
import 'package:dutiva_l10n/dutiva_l10n.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:material_ui/material_ui.dart';

import 'web_vault_common.dart';

/// Wraps an app with the browser-vault save warning when it is needed.
class VaultSaveWarning extends StatelessWidget {
  const VaultSaveWarning({required this.child, super.key});

  final Widget child;

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<bool>(
      valueListenable: webVaultSaveFailed,
      builder: (context, failed, child) {
        // A route's ModalBarrier blocks semantics painted before it. Without
        // this boundary that escape reaches the browser strips above the
        // navigator on Flutter web, leaving these warnings visible but absent
        // from the accessibility tree.
        final boundedChild = Semantics(container: true, child: child!);
        if (!failed) return boundedChild;
        final scheme = Theme.of(context).colorScheme;
        return Column(
          children: [
            Material(
              color: scheme.errorContainer,
              child: SafeArea(
                bottom: false,
                child: Container(
                  width: double.infinity,
                  padding: const EdgeInsets.symmetric(horizontal: Space.lg, vertical: Space.md),
                  decoration: BoxDecoration(
                    border: Border(bottom: BorderSide(color: scheme.outline)),
                  ),
                  child: Semantics(
                    container: true,
                    liveRegion: true,
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        ExcludeSemantics(child: Icon(LucideIcons.circleAlert, color: scheme.error)),
                        const SizedBox(width: Space.md),
                        Expanded(
                          child: Text(
                            context.t(FrameText.browserCopyNotSaved),
                            style: Theme.of(context).textTheme.bodyMedium
                                ?.copyWith(color: scheme.onErrorContainer),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
            Expanded(child: boundedChild),
          ],
        );
      },
      child: child,
    );
  }
}
