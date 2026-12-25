// "Who can see your journey" (S7): one switch per part of the journey
// over what Mira may read — the mood chart (check-ins), the milestones
// (record events), the journal, and Mira's patterns (pattern memories).
// The switches are the master switches over the per-entry choices that
// already exist (a check-in's "Mira may read", a journal page's, a
// record item's): closing a part withdraws its items from Mira with the
// next sync, while the per-entry choice stays as the member set it, so
// opening the part again shares those items again. Audiences beyond
// Mira are unavailable until Phases 2–3 — listeners and circles are
// not here yet, and no date is promised. The switches live in the core
// (`journey_privacy`); this card only renders them and collects input.

import 'package:dutiva_bridge/wellness.dart';
import 'package:dutiva_design/wellness.dart';
import 'package:dutiva_l10n/dutiva_l10n.dart';
import 'package:dutiva_l10n/wellness.dart';
import 'package:material_ui/material_ui.dart';

import 'adaptive.dart';
import 'failures.dart';
import 'sync_state_line.dart';
import 'vault.dart';

class JourneyPrivacyCard extends StatefulWidget {
  const JourneyPrivacyCard({super.key, required this.vault});
  final Vault vault;

  @override
  State<JourneyPrivacyCard> createState() => _JourneyPrivacyCardState();
}

class _JourneyPrivacyCardState extends State<JourneyPrivacyCard> {
  /// The part whose switch is mid-flight; its switch waits meanwhile.
  String? _busy;

  Future<void> _set(String part, bool on) async {
    if (_busy != null) return;
    setState(() => _busy = part);
    Feel.selection();
    try {
      await widget.vault.setJourneyPrivacy(part, on);
    } on Failure catch (f) {
      if (mounted) showFailure(context, f);
    } finally {
      if (mounted) setState(() => _busy = null);
    }
  }

  @override
  Widget build(BuildContext context) {
    final t = WellnessTokens.of(context);
    return ListenableBuilder(
      listenable: widget.vault,
      builder: (context, _) {
        final privacy = widget.vault.journeyPrivacy;
        Widget row({
          required String part,
          required Msg title,
          required Msg hint,
          required bool value,
        }) => SwitchListTile.adaptive(
          key: ValueKey('journey-privacy-$part'),
          contentPadding: EdgeInsets.zero,
          title: Text(context.t(title)),
          subtitle: Padding(
            padding: const EdgeInsets.only(top: WellnessSpace.xs),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(context.t(hint), style: TextStyle(color: t.text2, height: 1.5)),
                SyncStateLine(
                  stateKey: ValueKey('journey-privacy-sync-$part'),
                  pendingSync: false,
                  syncError: widget.vault.journeySyncErrors[part],
                  pendingMessage: WellnessData.journeySyncPending,
                  conflictMessage: WellnessData.journeySyncConflict,
                  refusedMessage: WellnessData.journeySyncRefused,
                ),
              ],
            ),
          ),
          value: value,
          onChanged: _busy == null ? (on) => _set(part, on) : null,
        );
        return Card(
          key: const ValueKey('journey-privacy'),
          child: Padding(
            padding: const EdgeInsets.all(WellnessSpace.lg),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  context.t(WellnessData.journeyTitle),
                  style: wellnessDisplay(size: 20, color: t.text1),
                ),
                const SizedBox(height: WellnessSpace.sm),
                Text(
                  context.t(WellnessData.journeyIntro),
                  style: TextStyle(color: t.text2, height: 1.6),
                ),
                const SizedBox(height: WellnessSpace.sm),
                row(
                  part: 'mood_chart',
                  title: WellnessData.journeyMoodChart,
                  hint: WellnessData.journeyMoodChartHint,
                  value: privacy.moodChart,
                ),
                row(
                  part: 'milestones',
                  title: WellnessData.journeyMilestones,
                  hint: WellnessData.journeyMilestonesHint,
                  value: privacy.milestones,
                ),
                row(
                  part: 'journal',
                  title: WellnessData.journeyJournal,
                  hint: WellnessData.journeyJournalHint,
                  value: privacy.journal,
                ),
                row(
                  part: 'patterns',
                  title: WellnessData.journeyPatterns,
                  hint: WellnessData.journeyPatternsHint,
                  value: privacy.patterns,
                ),
                const SizedBox(height: WellnessSpace.sm),
                Text(
                  context.t(WellnessData.journeyUnavailable),
                  style: TextStyle(color: t.text2, height: 1.5),
                ),
              ],
            ),
          ),
        );
      },
    );
  }
}
