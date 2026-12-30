// Honest richer previews for places whose real features belong to later
// waves. They explain the plan without fake controls, dates or claims.

import 'package:dutiva_design/economie.dart';
import 'package:dutiva_l10n/dutiva_l10n.dart';
import 'package:dutiva_l10n/economie.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:material_ui/material_ui.dart';

import 'ui.dart';

class PreviewScreen extends StatelessWidget {
  const PreviewScreen({super.key, required this.kind});

  final PreviewKind kind;

  @override
  Widget build(BuildContext context) {
    final title = kind == PreviewKind.goals ? EconomieCommon.goals : EconomieCommon.coach;
    final heading = kind == PreviewKind.goals
        ? EconomieCommon.goalsPreviewTitle
        : EconomieCommon.coachPreviewTitle;
    final body = kind == PreviewKind.goals
        ? EconomieCommon.goalsPreviewBody
        : EconomieCommon.coachPreviewBody;
    final icon = kind == PreviewKind.goals ? LucideIcons.target : LucideIcons.messageCircle;
    return EconomiePage(
      title: title,
      children: [
        const SizedBox(height: Space.xxl),
        Icon(icon, size: 46, color: EconomieTokens.of(context).text2),
        const SizedBox(height: Space.lg),
        Center(
          child: FilledButton.tonal(
            onPressed: null,
            child: Text(context.t(EconomieCommon.plannedNotAvailable)),
          ),
        ),
        const SizedBox(height: Space.lg),
        Text(
          context.t(heading),
          textAlign: TextAlign.center,
          style: TextStyle(
            fontSize: TypeScale.title,
            fontWeight: FontWeight.w600,
            color: EconomieTokens.of(context).text1,
          ),
        ),
        const SizedBox(height: Space.md),
        Quiet(context.t(body), align: TextAlign.center),
      ],
    );
  }
}

enum PreviewKind { goals, coach }
