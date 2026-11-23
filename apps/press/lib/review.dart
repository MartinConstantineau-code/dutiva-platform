// The Desk's review inbox and the sweep's heartbeat (SURFACES.md, Desk).
// Paige proposes; nothing in the inbox happens until a person accepts it,
// and a release for the newsroom only opens for the person's own publish.
// The sweep runs on its own schedule; a person can ask it to run now.

import 'package:dutiva_design/dutiva_design.dart';
import 'package:dutiva_l10n/dutiva_l10n.dart';
import 'package:dutiva_l10n/press.dart';
import 'package:material_ui/material_ui.dart';

import 'core_port.dart';
import 'studio.dart' show ReleaseForm;
import 'ui.dart';
import 'workspace.dart';

class ReviewCard extends StatelessWidget {
  const ReviewCard({super.key, required this.workspace});
  final Workspace workspace;

  Future<void> _resolve(BuildContext context, PressSuggestion s, {required bool accept}) async {
    final messenger = ScaffoldMessenger.of(context);
    final words = context.t;
    final navigator = Navigator.of(context);
    try {
      final release = await workspace.core.resolveSuggestion(s.id, accept);
      Feel.commit();
      await workspace.changed();
      if (release == null) return;
      // The publish stays the person's own act.
      final r = workspace.releases.where((x) => x.id == release).firstOrNull;
      messenger.showSnackBar(SnackBar(content: Text(words(PressReview.publishYourself))));
      if (r != null) {
        await navigator.push(
          MaterialPageRoute<void>(
            builder: (_) => ReleaseForm(workspace: workspace, release: r),
          ),
        );
      }
    } on Failure {
      messenger.showSnackBar(SnackBar(content: Text(words(PressReview.failed))));
    }
  }

  @override
  Widget build(BuildContext context) {
    final w = workspace;
    if (w.suggestions.isEmpty) return const SizedBox.shrink();
    return PressCard(
      key: const ValueKey('review-inbox'),
      title: context.t(PressReview.title),
      children: [
        Quiet(context.t(PressReview.intro)),
        for (final s in w.suggestions)
          Padding(
            key: ValueKey('suggestion-${s.id}'),
            padding: const EdgeInsets.only(top: Space.md),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Quiet(context.t(PressReview.kinds[s.kind] ?? PressReview.other)),
                Text(inLang(context, s.titleEn, s.titleFr)),
                const SizedBox(height: Space.xs),
                Wrap(
                  spacing: Space.sm,
                  children: [
                    FilledButton.tonal(
                      key: ValueKey('accept-${s.id}'),
                      onPressed: () => _resolve(context, s, accept: true),
                      child: Text(context.t(PressReview.accept)),
                    ),
                    TextButton(
                      key: ValueKey('dismiss-${s.id}'),
                      onPressed: () => _resolve(context, s, accept: false),
                      child: Text(context.t(PressReview.dismiss)),
                    ),
                  ],
                ),
              ],
            ),
          ),
      ],
    );
  }
}

class SweepCard extends StatelessWidget {
  const SweepCard({super.key, required this.workspace});
  final Workspace workspace;

  Future<void> _run(BuildContext context, String what) async {
    final messenger = ScaffoldMessenger.of(context);
    final words = context.t;
    try {
      await workspace.core.runSweep(what);
      Feel.commit();
      messenger.showSnackBar(SnackBar(content: Text(words(PressReview.asked))));
      await workspace.sync();
    } on Failure catch (f) {
      final msg = switch ((f.kind, f.code)) {
        (_, 'too_soon') => PressReview.tooSoon,
        (FailureKind.offline, _) => PressCommon.offline,
        _ => PressReview.failed,
      };
      messenger.showSnackBar(SnackBar(content: Text(words(msg))));
    }
  }

  @override
  Widget build(BuildContext context) {
    final w = workspace;
    final last = w.deskRuns.firstOrNull;
    return PressCard(
      key: const ValueKey('sweep'),
      title: context.t(PressReview.sweep),
      children: [
        if (last == null)
          Quiet(context.t(PressReview.neverSwept))
        else
          Quiet(
            context.tf(PressReview.lastSweep, {
              'when': formatDay(last.createdAt, french: context.isFrench),
              'feeds': '${last.feedsPolled}',
              'items': '${last.itemsAdded}',
              'prompts': '${last.promptsChecked}',
            }),
          ),
        const SizedBox(height: Space.sm),
        Wrap(
          spacing: Space.sm,
          runSpacing: Space.sm,
          children: [
            OutlinedButton(
              key: const ValueKey('sweep-feeds'),
              onPressed: w.feeds.isEmpty ? null : () => _run(context, 'sync-feeds'),
              child: Text(context.t(PressReview.readFeeds)),
            ),
            OutlinedButton(
              key: const ValueKey('sweep-prompts'),
              onPressed: w.geoPrompts.isEmpty ? null : () => _run(context, 'check-prompts'),
              child: Text(context.t(PressReview.checkPrompts)),
            ),
          ],
        ),
      ],
    );
  }
}
