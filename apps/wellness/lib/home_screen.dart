// Home (ADR-0009; docs/specs/wellness-social-feed.md, replacing
// wellness-four-places.md section 3): the social feed — For you and
// Following, the composer card, post cards with the private moments
// woven in, and a clear end. Today's check-in and the small kindnesses
// are here as private moments, never mistaken for posts. Nothing here
// counts at the member.

import 'package:dutiva_bridge/dutiva_bridge.dart';
import 'package:dutiva_design/wellness.dart';
import 'package:dutiva_l10n/dutiva_l10n.dart';
import 'package:material_ui/material_ui.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import 'assistant.dart';
import 'brand_header.dart';
import 'failures.dart';
import 'feed_screen.dart';
import 'memories_screen.dart';
import 'settings.dart';
import 'strings.dart';
import 'vault.dart';

class HomeScreen extends StatelessWidget {
  const HomeScreen({super.key, required this.vault, this.now, this.onYou, this.onOpenStory});
  final Vault vault;

  /// Opens You, from the mark with the member's initial in the header.
  final VoidCallback? onYou;

  /// Opens Story (Journey), for a moment's "Open the day".
  final VoidCallback? onOpenStory;

  /// The clock, for tests; the device's otherwise.
  final DateTime Function()? now;

  @override
  Widget build(BuildContext context) {
    final t = WellnessTokens.of(context);
    final hideCounts = PrefsScope.maybeOf(context)?.hideCounts ?? false;
    final focusMode = PrefsScope.maybeOf(context)?.focusMode ?? false;
    return ListenableBuilder(
      listenable: vault,
      builder: (context, _) => Scaffold(
        backgroundColor: Colors.transparent,
        body: SafeArea(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(
                  WellnessSpace.lg,
                  WellnessSpace.xl,
                  WellnessSpace.lg,
                  0,
                ),
                child: BrandHeader(onYou: onYou),
              ),
              if (vault.preview)
                Padding(
                  padding: const EdgeInsets.fromLTRB(
                    WellnessSpace.lg,
                    WellnessSpace.sm,
                    WellnessSpace.lg,
                    0,
                  ),
                  child: Text(context.t(S.preview), style: TextStyle(color: t.text3)),
                ),
              if (vault.syncFailure case final f?)
                Padding(
                  padding: const EdgeInsets.fromLTRB(
                    WellnessSpace.lg,
                    WellnessSpace.sm,
                    WellnessSpace.lg,
                    0,
                  ),
                  child: SyncChip(failure: f),
                ),
              // What waits on the member: a quiet line, never a badge.
              if (vault.waiting > 0 && !focusMode)
                Padding(
                  padding: const EdgeInsets.fromLTRB(
                    WellnessSpace.lg,
                    WellnessSpace.sm,
                    WellnessSpace.lg,
                    0,
                  ),
                  child: QuietLine(
                    key: const ValueKey('home-waiting'),
                    icon: LucideIcons.leaf,
                    text: hideCounts
                        ? context.t(S.waitingWords)
                        : context.tf(S.waiting, {'n': '${vault.waiting}'}),
                    onTap: () => Navigator.of(
                      context,
                    ).push(MaterialPageRoute<void>(builder: (_) => MemoriesScreen(vault: vault))),
                  ),
                ),
              const SizedBox(height: WellnessSpace.md),
              Expanded(
                child: WellnessFeed(
                  vault: vault,
                  now: now,
                  onOpenStory: onOpenStory ?? () {},
                  leading: AssistantOffers(vault: vault),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Mira's offers (ADR-0034): first in the feed when there is one, but never
/// a fixed block above it — on a phone a fixed offer can take the screen
/// away from the check-in and posts. Each offer is still the member's to
/// take or leave.
class AssistantOffers extends StatelessWidget {
  const AssistantOffers({super.key, required this.vault});
  final Vault vault;

  @override
  Widget build(BuildContext context) {
    if (vault.preview) return const SizedBox.shrink();
    final ask =
        (vault.habits.isNotEmpty || vault.history.isNotEmpty) && vault.agent?.chosen == false;
    final suggestions = vault.proposals.isNotEmpty;
    if (!ask && !suggestions) return const SizedBox.shrink();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (ask) AgentQuestion(host: MiraHost(vault), look: wellnessLook(vault)),
        if (ask && suggestions) const SizedBox(height: WellnessSpace.sm),
        if (suggestions) AgentSuggestions(host: MiraHost(vault), look: wellnessLook(vault)),
      ],
    );
  }
}

/// One quiet line (the spec's component 4.7): what waits, said softly; the
/// whole line is the target.
class QuietLine extends StatelessWidget {
  const QuietLine({super.key, required this.icon, required this.text, required this.onTap});
  final IconData icon;
  final String text;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final t = WellnessTokens.of(context);
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(WellnessRadii.control),
      child: ConstrainedBox(
        constraints: const BoxConstraints(minHeight: wellnessMinTarget),
        child: Row(
          children: [
            Icon(icon, size: 16, color: t.accentStrong),
            const SizedBox(width: WellnessSpace.sm),
            Expanded(
              child: Text(
                text,
                style: TextStyle(color: t.accentStrong, fontWeight: FontWeight.w600),
              ),
            ),
            Icon(LucideIcons.chevronRight, size: 16, color: t.text3),
          ],
        ),
      ),
    );
  }
}

/// A sync that did not go through: a quiet chip, not a banner. Offline is
/// outlined; anything else is tinted clay.
class SyncChip extends StatelessWidget {
  const SyncChip({super.key, required this.failure});
  final Failure failure;

  @override
  Widget build(BuildContext context) {
    final t = WellnessTokens.of(context);
    final offline = failure.kind == FailureKind.offline;
    final tone = offline ? t.text2 : t.clay;
    return Align(
      alignment: AlignmentDirectional.centerStart,
      child: Container(
        key: const ValueKey('sync-chip'),
        padding: const EdgeInsets.symmetric(
          horizontal: WellnessSpace.md,
          vertical: WellnessSpace.xs + 2,
        ),
        decoration: BoxDecoration(
          color: offline ? null : t.claySoft,
          borderRadius: BorderRadius.circular(WellnessRadii.pill),
          border: Border.all(color: offline ? t.borderStrong : tone),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(offline ? LucideIcons.cloudOff : LucideIcons.circleAlert, size: 14, color: tone),
            const SizedBox(width: WellnessSpace.sm),
            Flexible(
              child: Text(
                context.t(failureMessage(failure)),
                style: TextStyle(color: tone, fontSize: WellnessTypeScale.bodySmall),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
