// Activity's Wave R1 scaffolding destination. It is intentionally honest:
// the exact ledger is connected, while its transaction-management surfaces
// arrive in the next implementation slices.

import 'package:dutiva_design/economie.dart';
import 'package:dutiva_l10n/dutiva_l10n.dart';
import 'package:dutiva_l10n/economie.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:material_ui/material_ui.dart';

import 'ui.dart';
import 'workspace.dart';

class ActivityScreen extends StatelessWidget {
  const ActivityScreen({super.key, required this.workspace});

  final Workspace workspace;

  @override
  Widget build(BuildContext context) => EconomiePage(
    title: EconomieCommon.activity,
    children: [
      const SizedBox(height: Space.xxl),
      Icon(LucideIcons.list, size: 42, color: EconomieTokens.of(context).text2),
      const SizedBox(height: Space.lg),
      Text(
        context.t(EconomieCommon.activityIntro),
        textAlign: TextAlign.center,
        style: TextStyle(
          fontSize: TypeScale.title,
          fontWeight: FontWeight.w600,
          color: EconomieTokens.of(context).text1,
        ),
      ),
      const SizedBox(height: Space.md),
      Quiet(context.t(EconomieCommon.activityShellBody), align: TextAlign.center),
    ],
  );
}
