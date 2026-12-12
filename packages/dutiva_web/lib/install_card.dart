// Installing the web app from inside it (ADR-0008; AGENTS.md, self-serve),
// the same card in every app's settings: the browser's own prompt where it
// has one; on iPhone or iPad, how to add it from Safari's Share menu; on
// Android, from Chrome's menu, and to open the page in Chrome first when
// another app opened it in its own browser tab, which can't install.
// Nothing once installed, on a computer without a prompt, or on a device.

import 'package:dutiva_design/dutiva_design.dart';
import 'package:dutiva_l10n/dutiva_l10n.dart';
import 'package:flutter/foundation.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:material_ui/material_ui.dart';

import 'install_offer.dart';

/// The browser's install offer, one for the app.
final appInstallOffer = InstallOffer();

/// The install offer for [appName] (the app's own name, in each language).
class InstallCard extends StatelessWidget {
  const InstallCard({
    super.key,
    required this.offer,
    required this.appName,
    this.cardKey = const ValueKey('install'),
    this.buttonKey = const ValueKey('install-button'),
    this.padding = EdgeInsets.zero,
  });

  final InstallOffer offer;
  final Msg appName;

  /// The card's and its button's keys, for each app's tests.
  final Key cardKey;
  final Key buttonKey;

  /// Around the card, when it shows.
  final EdgeInsetsGeometry padding;

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: offer,
      builder: (context, _) {
        if (offer.installed) return const SizedBox.shrink();
        final platform = defaultTargetPlatform;
        final ios = platform == TargetPlatform.iOS;
        final android = platform == TargetPlatform.android;
        final available = offer.available;
        if (!available && !ios && !android) return const SizedBox.shrink();
        final theme = Theme.of(context);
        final hint = available
            ? InstallText.hint
            : ios
            ? InstallText.ios
            : InstallText.android;
        return Padding(
          padding: padding,
          child: Card(
            key: cardKey,
            child: Padding(
              padding: const EdgeInsets.all(Space.lg),
              child: Row(
                children: [
                  Icon(LucideIcons.monitorDown, color: theme.colorScheme.primary),
                  const SizedBox(width: Space.md),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          context.tf(InstallText.title, {'app': context.t(appName)}),
                          style: theme.textTheme.titleSmall,
                        ),
                        const SizedBox(height: Space.xs),
                        Text(
                          context.t(hint),
                          style: TextStyle(color: theme.colorScheme.onSurfaceVariant, height: 1.4),
                        ),
                      ],
                    ),
                  ),
                  if (available) ...[
                    const SizedBox(width: Space.md),
                    FilledButton(
                      key: buttonKey,
                      onPressed: offer.prompt,
                      child: Text(context.t(InstallText.action)),
                    ),
                  ],
                ],
              ),
            ),
          ),
        );
      },
    );
  }
}
