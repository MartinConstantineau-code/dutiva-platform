// Intel (ADR-0024, decision 3): the shared feed (NVD, CISA KEV, GitHub
// advisories), the items the estate's open findings cite first, with the
// assets they touch. The feed's own words are shown as published; a French
// title appears only where the feed has one.

import 'package:dutiva_design/dutiva_design.dart';
import 'package:dutiva_l10n/dutiva_l10n.dart';
import 'package:dutiva_l10n/sentinel.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:material_ui/material_ui.dart';
import 'package:url_launcher/url_launcher.dart';

import 'core_port.dart';
import 'ui.dart';
import 'vigil.dart';
import 'workspace.dart';

class IntelScreen extends StatelessWidget {
  const IntelScreen({super.key, required this.workspace});
  final Workspace workspace;

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: workspace,
    builder: (context, _) {
      final all = workspace.intel;
      final matched = [
        for (final i in all)
          if (i.matchedAssetIds.isNotEmpty) i,
      ];
      final feed = [
        for (final i in all)
          if (i.matchedAssetIds.isEmpty) i,
      ];
      return SentinelPage(
        actions: [VigilButton(workspace: workspace)],
        title: context.t(SentinelCommon.intel),
        children: [
          Quiet(context.t(SentinelFindings.intelIntro)),
          const SizedBox(height: Space.md),
          if (all.isEmpty)
            SentinelCard(
              key: const ValueKey('empty-intel'),
              children: [Quiet(context.t(SentinelFindings.intelEmpty))],
            )
          else ...[
            if (matched.isNotEmpty)
              SentinelCard(
                title: context.t(SentinelFindings.matched),
                children: [for (final i in matched) _Item(workspace: workspace, item: i)],
              ),
            if (feed.isNotEmpty)
              SentinelCard(
                title: context.t(SentinelFindings.feed),
                children: [for (final i in feed.take(100)) _Item(workspace: workspace, item: i)],
              ),
          ],
        ],
      );
    },
  );
}

class _Item extends StatelessWidget {
  const _Item({required this.workspace, required this.item});
  final Workspace workspace;
  final SentinelIntelItem item;

  @override
  Widget build(BuildContext context) {
    final i = item;
    final title = context.isFrench && i.titleFr.isNotEmpty ? i.titleFr : i.titleEn;
    final assets = [for (final id in i.matchedAssetIds) workspace.asset(id)?.identifier ?? id]
        .join(', ');
    return Padding(
      key: ValueKey('intel-${i.id}'),
      padding: const EdgeInsets.only(bottom: Space.md),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Wrap(
            spacing: Space.sm,
            runSpacing: Space.xs,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              StatusChip(
                i.severity,
                SentinelFindings.severities[i.severity] ?? SentinelCommon.none,
              ),
              if (i.exploited) StatusChip('critical', SentinelFindings.exploited),
              Text(i.externalId, style: Theme.of(context).textTheme.labelLarge),
            ],
          ),
          const SizedBox(height: Space.xs),
          Text(title.isEmpty ? i.externalId : title),
          if (context.isFrench && i.titleFr.isEmpty && title.isNotEmpty)
            Quiet(context.t(SentinelFindings.englishOnly)),
          Quiet(
            [
              context.t(SentinelFindings.sources[i.source] ?? SentinelCommon.none),
              if (i.cvss case final c?) context.tf(SentinelFindings.cvss, {'score': c}),
              if (i.publishedAt case final p?)
                context.tf(SentinelFindings.published, {'when': when(context, p)}),
            ].join(' · '),
          ),
          if (assets.isNotEmpty) Quiet(context.tf(SentinelFindings.affects, {'assets': assets})),
          if (Uri.tryParse(i.url) case final u? when u.scheme == 'https')
            Align(
              alignment: Alignment.centerLeft,
              child: TextButton.icon(
                onPressed: () => launchUrl(u, mode: LaunchMode.externalApplication),
                icon: const Icon(LucideIcons.externalLink, size: 16),
                label: Text(context.t(SentinelFindings.readMore)),
              ),
            ),
        ],
      ),
    );
  }
}
