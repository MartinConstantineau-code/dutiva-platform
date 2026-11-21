// Check-ups: why the holder owns each holding. Until phase 2 of the plan
// (docs/plans/invest-native.md) the app says what comes and where it
// lives today, with no dead buttons.

import 'package:dutiva_design/dutiva_design.dart';
import 'package:dutiva_l10n/dutiva_l10n.dart';
import 'package:material_ui/material_ui.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import 'strings.dart';

class CheckupsScreen extends StatelessWidget {
  const CheckupsScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final t = DutivaTokens.of(context);
    return Scaffold(
      appBar: AppBar(title: Text(context.t(S.checkupsTab))),
      body: SafeArea(
        child: Align(
          alignment: Alignment.topCenter,
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 720),
            child: ListView(
              padding: const EdgeInsets.all(Space.lg),
              children: [
                Card(
                  child: Padding(
                    padding: const EdgeInsets.all(Space.lg),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Icon(LucideIcons.clipboardCheck, color: t.signal),
                        const SizedBox(height: Space.md),
                        Text(
                          context.t(S.checkupsTitle),
                          style: const TextStyle(
                            fontSize: TypeScale.title,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                        const SizedBox(height: Space.sm),
                        Text(context.t(S.checkupsComing), style: TextStyle(color: t.text2)),
                      ],
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
