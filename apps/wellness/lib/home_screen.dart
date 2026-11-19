// Home (ADR-0007; docs/specs/wellness-four-places.md): today, then people.
// The welcome and Mira's line, the day's check-in and small kindnesses
// (every part skippable), what waits on the member said softly, then the
// member's rooms and the square, and a clear end: "You're caught up", with
// one way on. Nothing here counts at the member.

import 'package:dutiva_bridge/dutiva_bridge.dart';
import 'package:dutiva_design/wellness.dart';
import 'package:dutiva_l10n/dutiva_l10n.dart';
import 'package:dutiva_mira/dutiva_mira.dart' show MiraView;
import 'package:flutter/material.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import 'adaptive.dart';
import 'checkin_card.dart';
import 'community_stream.dart';
import 'habits_card.dart';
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
              child: ListView(
                padding: const EdgeInsets.fromLTRB(
                  WellnessSpace.lg,
                  WellnessSpace.xl,
                  WellnessSpace.lg,
                  WellnessSpace.xl,
                ),
                children: [
                  _Brand(onYou: onYou),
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

/// The header (ADR-0010): the leaf mark, the product's name and its line
/// in gold, then the light-or-dark switch and the way to You.
class _Brand extends StatelessWidget {
  const _Brand({required this.onYou});
  final VoidCallback? onYou;

  @override
  Widget build(BuildContext context) {
    final t = WellnessTokens.of(context);
    final prefs = PrefsScope.maybeOf(context);
    final dark = Theme.of(context).brightness == Brightness.dark;
    return Row(
      key: const ValueKey('home-brand'),
      children: [
        ExcludeSemantics(
          child: Container(
            width: 40,
            height: 40,
            alignment: Alignment.center,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              border: Border.all(color: t.gold, width: 1.5),
            ),
            child: Icon(LucideIcons.sprout, size: 20, color: t.accentStrong),
          ),
        ),
        const SizedBox(width: WellnessSpace.md),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                context.t(S.brand),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: wellnessDisplay(color: t.text),
              ),
              Text(
                context.t(S.tagline).toUpperCase(),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  color: t.gold,
                  fontSize: 11,
                  fontWeight: FontWeight.w600,
                  letterSpacing: 1.6,
                ),
              ),
            ],
          ),
        ),
        if (prefs != null)
          IconButton.outlined(
            key: const ValueKey('home-theme'),
            tooltip: context.t(S.themeSwitch),
            onPressed: () {
              Feel.selection();
              prefs.setTheme(dark ? ThemeMode.light : ThemeMode.dark);
            },
            icon: Icon(dark ? LucideIcons.sun : LucideIcons.moon, size: 18),
          ),
        if (onYou != null) ...[
          const SizedBox(width: WellnessSpace.xs),
          IconButton.filled(
            key: const ValueKey('home-you'),
            tooltip: context.t(WellnessCommon.you),
            onPressed: onYou,
            icon: const Icon(LucideIcons.userRound, size: 18),
          ),
        ],
      ],
    );
  }
}

/// The welcome (ADR-0010): the date, "Welcome back" with the member's
/// name, "Go gently today." in gold, and Home's line, over a dusk
/// landscape painted from the hero tokens, the same in both themes. The
/// type's colours are the hero's own, so its contrast never depends on
/// the theme. Low stimulation leaves the painting out and keeps the dusk.
class _Welcome extends StatefulWidget {
  const _Welcome({required this.vault, required this.today});
  final Vault vault;
  final DateTime today;

  @override
  State<_Welcome> createState() => _WelcomeState();
}

class _WelcomeState extends State<_Welcome> {
  String? _name;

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
    final t = WellnessTokens.of(context);
    final quiet = PrefsScope.maybeOf(context)?.lowStimulation ?? false;
    final date = MaterialLocalizations.of(context).formatFullDate(widget.today);
    final hello = switch (_name) {
      final name? => context.tf(S.welcomeBack, {'name': name}),
      null => context.t(S.welcomeBackPlain),
    };
    return Container(
      key: const ValueKey('home-welcome'),
      clipBehavior: Clip.antiAlias,
      decoration: BoxDecoration(
        color: t.heroTop,
        borderRadius: BorderRadius.circular(WellnessRadii.panel),
      ),
      child: CustomPaint(
        painter: quiet ? null : _Dusk(t),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(
            WellnessSpace.xl,
            WellnessSpace.xl,
            WellnessSpace.xl,
            WellnessSpace.xxl,
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                date.toUpperCase(),
                key: const ValueKey('home-date'),
                style: TextStyle(
                  color: t.heroGold,
                  fontSize: WellnessTypeScale.label,
                  fontWeight: FontWeight.w600,
                  letterSpacing: 1.6,
                ),
              ),
              const SizedBox(height: WellnessSpace.lg),
              Semantics(
                header: true,
                child: Text.rich(
                  key: const ValueKey('home-hello'),
                  TextSpan(
                    style: wellnessDisplay(size: WellnessTypeScale.heading, color: t.heroText),
                    children: [
                      TextSpan(text: '$hello '),
                      TextSpan(
                        text: context.t(S.goGently),
                        style: TextStyle(color: t.heroGold, fontStyle: FontStyle.italic),
                      ),
                    ],
                  ),
                ),
              ),
              const SizedBox(height: WellnessSpace.md),
              Text(
                context.t(S.welcomeLine),
                style: TextStyle(
                  color: t.heroText2,
                  fontSize: WellnessTypeScale.body,
                  height: 1.55,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Dusk over rolling hills: a low glow on the horizon, a far ridge, two
/// hills with a path winding between them, a sapling, and the ground
/// darkening under the words. Still, and drawn, so it weighs nothing and
/// scales to any card.
class _Dusk extends CustomPainter {
  const _Dusk(this.t);
  final WellnessTokens t;

  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width;
    final h = size.height;
    final all = Offset.zero & size;

    // The sky, with the glow low on the horizon.
    canvas.drawRect(
      all,
      Paint()
        ..shader = LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [t.heroTop, t.heroGlow, t.heroRidge],
          stops: const [0, 0.4, 0.5],
        ).createShader(all),
    );
    final sun = Offset(w * 0.74, h * 0.4);
    canvas.drawCircle(
      sun,
      w * 0.34,
      Paint()
        ..shader = RadialGradient(
          colors: [t.heroGold.withValues(alpha: 0.3), t.heroGold.withValues(alpha: 0)],
        ).createShader(Rect.fromCircle(center: sun, radius: w * 0.34)),
    );

    Path land(double y, List<(double, double, double, double)> curves) {
      final p = Path()..moveTo(0, h * y);
      for (final (cx, cy, x, yy) in curves) {
        p.quadraticBezierTo(w * cx, h * cy, w * x, h * yy);
      }
      return p
        ..lineTo(w, h)
        ..lineTo(0, h)
        ..close();
    }

    // The far ridge, then the hills, each nearer and darker.
    canvas.drawPath(
      land(0.42, [(0.2, 0.36, 0.42, 0.42), (0.62, 0.47, 0.8, 0.4), (0.92, 0.36, 1, 0.41)]),
      Paint()..color = t.heroRidge,
    );
    canvas.drawPath(
      land(0.52, [(0.25, 0.44, 0.5, 0.52), (0.75, 0.6, 1, 0.48)]),
      Paint()..color = t.heroHill,
    );

    // The path, wide near and thin far, winding to the glow.
    final path = Path()
      ..moveTo(w * 0.5, h)
      ..cubicTo(w * 0.42, h * 0.84, w * 0.72, h * 0.76, w * 0.6, h * 0.66)
      ..cubicTo(w * 0.52, h * 0.59, w * 0.68, h * 0.55, w * 0.66, h * 0.52)
      ..cubicTo(w * 0.7, h * 0.56, w * 0.6, h * 0.6, w * 0.67, h * 0.66)
      ..cubicTo(w * 0.82, h * 0.78, w * 0.58, h * 0.86, w * 0.68, h)
      ..close();
    canvas.drawPath(path, Paint()..color = t.heroGlow.withValues(alpha: 0.55));

    canvas.drawPath(
      land(0.7, [(0.22, 0.6, 0.46, 0.7), (0.5, 0.72, 0.5, 1)]),
      Paint()..color = t.heroHillNear,
    );
    canvas.drawPath(
      Path()
        ..moveTo(w, h * 0.66)
        ..quadraticBezierTo(w * 0.82, h * 0.7, w * 0.68, h)
        ..lineTo(w, h)
        ..close(),
      Paint()..color = t.heroHillNear,
    );

    // A sapling on the near hill.
    final stem = Paint()
      ..color = t.heroHill
      ..strokeWidth = 1.5
      ..strokeCap = StrokeCap.round;
    final foot = Offset(w * 0.09, h * 0.7);
    final tip = Offset(w * 0.11, h * 0.36);
    canvas.drawLine(foot, tip, stem);
    for (var i = 0; i < 7; i++) {
      final at = Offset.lerp(foot, tip, 0.3 + i * 0.1)!;
      final out = (i.isEven ? -1.0 : 1.0) * (16 - i * 1.5);
      canvas.drawOval(
        Rect.fromCenter(center: at.translate(out * 0.6, -4), width: out.abs(), height: 6),
        Paint()..color = t.heroHill.withValues(alpha: 0.9),
      );
    }

    // The ground darkens under the words.
    canvas.drawRect(
      all,
      Paint()
        ..shader = LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [
            t.heroGround.withValues(alpha: 0),
            t.heroGround.withValues(alpha: 0.55),
            t.heroGround.withValues(alpha: 0.9),
          ],
          stops: const [0.25, 0.62, 1],
        ).createShader(all),
    );
  }

  @override
  bool shouldRepaint(_Dusk old) => old.t != t;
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
