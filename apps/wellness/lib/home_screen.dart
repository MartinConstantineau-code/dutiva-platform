// Home (ADR-0007; docs/specs/wellness-four-places.md): today, then people.
// The welcome and Mira's line, the day's check-in and small kindnesses
// (every part skippable), what waits on the member said softly, then the
// member's rooms and the square, and a clear end: "You're caught up", with
// one way on. Nothing here counts at the member.

import 'package:dutiva_bridge/dutiva_bridge.dart';
import 'package:dutiva_design/wellness.dart';
import 'package:dutiva_l10n/dutiva_l10n.dart';
import 'package:dutiva_mira/dutiva_mira.dart' show MiraView;
import 'package:material_ui/material_ui.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import 'assistant.dart';
import 'brand_header.dart';
import 'checkin_card.dart';
import 'community_stream.dart';
import 'habits_card.dart';
import 'hero_banner.dart';
import 'learn_links.dart';
import 'failures.dart';
import 'memories_screen.dart';
import 'mira_figure.dart';
import 'pause_screen.dart';
import 'settings.dart';
import 'strings.dart';
import 'today_more.dart';
import 'vault.dart';

class HomeScreen extends StatelessWidget {
  const HomeScreen({super.key, required this.vault, this.now, this.onYou});
  final Vault vault;

  /// Opens You, from the mark with the member's initial in the header.
  final VoidCallback? onYou;

  /// The clock, for tests; the device's otherwise.
  final DateTime Function()? now;

  @override
  Widget build(BuildContext context) {
    final t = WellnessTokens.of(context);
    // Focus mode (S5): today only — the check-in and the small
    // kindnesses. What waits, the rooms and the way on all wait until
    // the member leaves it. The disclaimer stays: it is safety
    // information, never hidden.
    final focus = PrefsScope.maybeOf(context)?.focusMode ?? false;
    final hideCounts = PrefsScope.maybeOf(context)?.hideCounts ?? false;
    return ListenableBuilder(
      listenable: vault,
      builder: (context, _) => Scaffold(
        backgroundColor: Colors.transparent,
        body: SafeArea(
          child: Align(
            alignment: Alignment.topCenter,
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: wellnessReadingColumn),
              // A lazy list, so the stateful cards below keep themselves
              // alive (AutomaticKeepAliveClientMixin): scrolling away never
              // drops a half-made check-in or asks the network again.
              child: ListView(
                padding: const EdgeInsets.fromLTRB(
                  WellnessSpace.lg,
                  WellnessSpace.xl,
                  WellnessSpace.lg,
                  WellnessSpace.xl,
                ),
                children: [
                  BrandHeader(onYou: onYou),
                  const SizedBox(height: WellnessSpace.lg),
                  _Welcome(vault: vault, today: (now ?? DateTime.now)()),
                  const SizedBox(height: WellnessSpace.md),
                  // Mira's corner: her line and the ways to her and to a
                  // pause, on the warm panel.
                  Container(
                    key: const ValueKey('home-mira'),
                    padding: const EdgeInsets.fromLTRB(
                      WellnessSpace.lg,
                      WellnessSpace.lg,
                      WellnessSpace.lg,
                      WellnessSpace.sm,
                    ),
                    decoration: BoxDecoration(
                      color: t.goldSoft.withValues(alpha: 0.5),
                      borderRadius: BorderRadius.circular(WellnessRadii.panel),
                      border: Border.all(color: t.border),
                    ),
                    child: _Arrival(vault: vault),
                  ),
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
                  const SizedBox(height: WellnessSpace.lg),
                  HabitsCard(vault: vault),
                  // Mira's offers (ADR-0034): asked once the member has a
                  // habit or a check-in, never in focus; then what she
                  // offers this week, each theirs to take or leave.
                  if (!vault.preview &&
                      !focus &&
                      (vault.habits.isNotEmpty || vault.history.isNotEmpty) &&
                      vault.agent?.chosen == false) ...[
                    const SizedBox(height: WellnessSpace.lg),
                    AgentQuestion(host: MiraHost(vault), look: wellnessLook(vault)),
                  ],
                  if (!focus && vault.proposals.isNotEmpty) ...[
                    const SizedBox(height: WellnessSpace.lg),
                    AgentSuggestions(host: MiraHost(vault), look: wellnessLook(vault)),
                  ],
                  // What waits on the member: a quiet line, never a badge.
                  // With counts hidden it says so in words, not numbers.
                  if (vault.waiting > 0 && !focus)
                    Padding(
                      padding: const EdgeInsets.only(top: WellnessSpace.md),
                      child: QuietLine(
                        key: const ValueKey('home-waiting'),
                        icon: LucideIcons.leaf,
                        text: hideCounts
                            ? context.t(S.waitingWords)
                            : context.tf(S.waiting, {'n': '${vault.waiting}'}),
                        onTap: () => Navigator.of(context).push(
                          MaterialPageRoute<void>(builder: (_) => MemoriesScreen(vault: vault)),
                        ),
                      ),
                    ),
                  if (!vault.preview && !focus) ...[
                    const SizedBox(height: WellnessSpace.xxl),
                    CommunityStream(vault: vault),
                  ],
                  if (!focus)
                    CaughtUp(
                      onward: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          PauseTiles(vault: vault),
                          if (!vault.preview) LibraryFromCard(vault: vault),
                          LearnLinks(vault: vault, id: 'home-learn'),
                        ],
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

/// The welcome: Home's banner (`HeroBanner`), with the member's first name
/// once the core has it.
class _Welcome extends StatefulWidget {
  const _Welcome({required this.vault, required this.today});
  final Vault vault;
  final DateTime today;

  @override
  State<_Welcome> createState() => _WelcomeState();
}

class _WelcomeState extends State<_Welcome> with AutomaticKeepAliveClientMixin {
  String? _name;

  // Kept while scrolled away, so the name is not asked for again.
  @override
  bool get wantKeepAlive => true;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      final name = (await widget.vault.core.memberName())?.trim();
      if (mounted && name != null && name.isNotEmpty) setState(() => _name = name);
    } on Failure {
      // No name to hand: the welcome is said without one.
    }
  }

  @override
  Widget build(BuildContext context) {
    super.build(context);
    return HeroBanner(name: _name?.split(RegExp(r'\s+')).first, today: widget.today);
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

/// Mira's greeting as the member arrives (asked for each time Today opens,
/// as on the web; nothing stored), or Today's own line while there is
/// none; then the way to her and the way into a pause.
class _Arrival extends StatefulWidget {
  const _Arrival({required this.vault});
  final Vault vault;

  @override
  State<_Arrival> createState() => _ArrivalState();
}

class _ArrivalState extends State<_Arrival> with AutomaticKeepAliveClientMixin {
  String? _lang;

  // Kept while scrolled away: a new state would ask Mira for her
  // greeting again each time the member scrolls back up.
  @override
  bool get wantKeepAlive => true;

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
    super.build(context);
    final t = WellnessTokens.of(context);
    final vault = widget.vault;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            // Her figure beside her line (S4): the greeting is hers.
            // The preview has no Mira, so it keeps the sparkles mark.
            if (!vault.preview)
              Padding(
                padding: const EdgeInsets.only(top: 4),
                child: ClipOval(
                  child: SizedBox.square(
                    dimension: 40,
                    child: TabFigure(
                      key: const ValueKey('mira-figure-arrival'),
                      mira: vault.mira,
                      view: MiraView.close,
                      room: true,
                      // An avatar: a still pose that follows her expression.
                      animate: false,
                    ),
                  ),
                ),
              )
            else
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
              TextButton.icon(
                onPressed: () => vault.mira.open(),
                icon: Icon(LucideIcons.sparkles, size: 14, color: t.accentStrong),
                label: Text(context.t(WellnessArrival.talkWithMira)),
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
