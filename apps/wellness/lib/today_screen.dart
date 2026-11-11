// Today: the member's space, organized around the day. It meets them where
// the day is and asks for nothing ("nothing here has to be done"): the
// welcome, the day's check-in (every part skippable), a pause, paths and
// a read, the community's pulse, and what Mira keeps.
// Mira's conversation comes with its own screen.

import 'package:dutiva_bridge/dutiva_bridge.dart';
import 'package:dutiva_design/wellness.dart';
import 'package:dutiva_l10n/dutiva_l10n.dart';
import 'package:flutter/material.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import 'atmosphere.dart';
import 'checkin_card.dart';
import 'days_cards.dart';
import 'paths_card.dart';
import 'pause_screen.dart';
import 'habits_card.dart';
import 'hard_day_screen.dart';
import 'failures.dart';
import 'memories_screen.dart';
import 'strings.dart';
import 'today_more.dart';
import 'vault.dart';

class TodayScreen extends StatelessWidget {
  const TodayScreen({super.key, required this.vault, this.now});
  final Vault vault;

  /// The clock, for tests; the device's otherwise.
  final DateTime Function()? now;

  @override
  Widget build(BuildContext context) {
    final t = WellnessTokens.of(context);
    final text = Theme.of(context).textTheme;
    final phase = dayPhase((now ?? DateTime.now)());
    return ListenableBuilder(
      listenable: vault,
      builder: (context, _) => Scaffold(
        backgroundColor: Colors.transparent,
        body: SafeArea(
          child: Align(
            alignment: Alignment.topCenter,
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: wellnessReadingColumn),
              child: ListView(
                padding: const EdgeInsets.fromLTRB(
                  WellnessSpace.xl,
                  WellnessSpace.xxl,
                  WellnessSpace.xl,
                  WellnessSpace.xl,
                ),
                children: [
                  Text(context.t(greeting(phase)), style: text.headlineLarge),
                  const SizedBox(height: WellnessSpace.md),
                  Text(
                    context.t(WellnessCommon.todaySubtitle),
                    style: text.bodyLarge?.copyWith(color: t.text2),
                  ),
                  const SizedBox(height: WellnessSpace.lg),
                  _Arrival(vault: vault),
                  if (vault.preview) ...[
                    const SizedBox(height: WellnessSpace.lg),
                    Text(context.t(S.preview), style: TextStyle(color: t.text3)),
                  ],
                  if (vault.syncFailure case final f?) ...[
                    const SizedBox(height: WellnessSpace.lg),
                    SyncChip(failure: f),
                  ],
                  const SizedBox(height: WellnessSpace.xl),
                  CheckinCard(vault: vault, now: now ?? DateTime.now),
                  // Quiet and in the same place every day, once the card has
                  // something on it (the web's guide_hardday_link).
                  if (vault.hasHardDayCard)
                    Align(
                      alignment: AlignmentDirectional.centerStart,
                      child: TextButton.icon(
                        key: const ValueKey('hard-day-link'),
                        onPressed: () => Navigator.of(context).push(
                          MaterialPageRoute<void>(builder: (_) => HardDayScreen(vault: vault)),
                        ),
                        icon: Icon(LucideIcons.heartHandshake, size: 16, color: t.text2),
                        label: Text(
                          context.t(WellnessGuide.hardDayLink),
                          style: TextStyle(color: t.text2),
                        ),
                      ),
                    ),
                  const SizedBox(height: WellnessSpace.lg),
                  HabitsCard(vault: vault),
                  const SizedBox(height: WellnessSpace.xl),
                  PauseTiles(vault: vault),
                  const SizedBox(height: WellnessSpace.lg),
                  GlanceCard(vault: vault),
                  if (!vault.preview) ...[
                    const SizedBox(height: WellnessSpace.lg),
                    PathsCard(vault: vault, now: now ?? DateTime.now),
                    LibraryFromCard(vault: vault),
                    const SizedBox(height: WellnessSpace.lg),
                    PulseCard(vault: vault),
                  ],
                  const SizedBox(height: WellnessSpace.xl),
                  YourDays(vault: vault),
                  const SizedBox(height: WellnessSpace.lg),
                  Card(
                    clipBehavior: Clip.antiAlias,
                    child: InkWell(
                      onTap: () => Navigator.of(
                        context,
                      ).push(MaterialPageRoute<void>(builder: (_) => MemoriesScreen(vault: vault))),
                      child: Padding(
                        padding: const EdgeInsets.all(WellnessSpace.xl),
                        child: Row(
                          children: [
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    context.t(WellnessMemoryText.whatMiraRemembers),
                                    style: text.titleLarge,
                                  ),
                                  const SizedBox(height: WellnessSpace.sm),
                                  Text(
                                    context.t(WellnessMemoryText.whatMiraRemembersHint),
                                    style: TextStyle(color: t.text2, height: 1.5),
                                  ),
                                  if (vault.waiting > 0) ...[
                                    const SizedBox(height: WellnessSpace.md),
                                    Text(
                                      context.tf(S.waiting, {'n': '${vault.waiting}'}),
                                      style: TextStyle(
                                        color: t.accentStrong,
                                        fontWeight: FontWeight.w600,
                                      ),
                                    ),
                                  ],
                                ],
                              ),
                            ),
                            const SizedBox(width: WellnessSpace.md),
                            Icon(LucideIcons.chevronRight, color: t.text3),
                          ],
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(height: WellnessSpace.xxl),
                  Text(
                    context.t(WellnessCommon.disclaimer),
                    style: TextStyle(
                      color: t.text3,
                      fontSize: WellnessTypeScale.label,
                      height: 1.6,
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Mira's greeting as the member arrives (asked for each time Today opens,
/// as on the web; nothing stored), or Today's own line while there is
/// none; then the way to her and the way into a pause.
class _Arrival extends StatefulWidget {
  const _Arrival({required this.vault});
  final Vault vault;

  @override
  State<_Arrival> createState() => _ArrivalState();
}

class _ArrivalState extends State<_Arrival> {
  String? _lang;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final lang = context.isFrench ? 'fr' : 'en';
    if (lang != _lang) {
      _lang = lang;
      widget.vault.loadGreeting(lang);
    }
  }

  @override
  Widget build(BuildContext context) {
    final t = WellnessTokens.of(context);
    final vault = widget.vault;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Padding(
              padding: const EdgeInsets.only(top: 4),
              child: Icon(LucideIcons.sparkles, size: 16, color: t.accentStrong),
            ),
            const SizedBox(width: WellnessSpace.sm),
            Expanded(
              child: Text(
                vault.greeting ?? context.t(WellnessArrival.fallback),
                key: const ValueKey('greeting'),
                style: Theme.of(context).textTheme.titleMedium?.copyWith(height: 1.45),
              ),
            ),
          ],
        ),
        const SizedBox(height: WellnessSpace.sm),
        Wrap(
          spacing: WellnessSpace.sm,
          children: [
            if (!vault.preview)
              TextButton(
                onPressed: () => vault.mira.open(),
                child: Text(context.t(WellnessArrival.talkWithMira)),
              ),
            TextButton.icon(
              onPressed: () => openPause(context, vault),
              icon: Icon(LucideIcons.wind, size: 14, color: t.accentStrong),
              label: Text(context.t(WellnessArrival.takePause)),
            ),
          ],
        ),
      ],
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
