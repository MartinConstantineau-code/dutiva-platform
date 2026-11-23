// Mira & your data (ADR-0012), on You: two calm choices, each a set of
// large cards. Where Mira thinks: one card, opening the shared "Where
// Mira thinks" screen (ADR-0018: Dutiva's cloud, invite-only by ADR-0011;
// a model on this device; or the member's own). Where the words are kept:
// synced with Dutiva, this device only, or a server of the member's own.
// Nothing technical shows on this screen: addresses, tokens and keys are
// folded under "Advanced" there and on the own-server sheet. The rules are the core's;
// switching servers opens the app again, against that server's own vault.

import 'dart:async';

import 'package:dutiva_bridge/dutiva_bridge.dart';
import 'package:dutiva_design/wellness.dart';
import 'package:dutiva_l10n/dutiva_l10n.dart';
import 'package:dutiva_l10n/wellness.dart';
import 'package:dutiva_voice/dutiva_voice.dart' show JunePacks;
import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:url_launcher/url_launcher.dart';

import 'adaptive.dart';
import 'failures.dart';
import 'june_setup.dart';
import 'own_server_sheet.dart';

import 'own_voice_setup.dart';
import 'mira_thinks.dart';
import 'restart.dart';
import 'settings.dart';
import 'vault.dart';
import 'voice.dart' show speechDevice;
import 'your_data.dart';

/// Opens a page outside the app (the model apps' sites).
typedef OpenLink = Future<void> Function(Uri uri);

Future<void> openOutside(Uri uri) async {
  await launchUrl(uri, mode: LaunchMode.externalApplication);
}

class MiraDataScreen extends StatefulWidget {
  const MiraDataScreen({super.key, required this.vault, this.openLink = openOutside, this.web});
  final Vault vault;
  final OpenLink openLink;

  /// Whether the browser's own help shows on the setup page (the web app;
  /// a test may say).
  final bool? web;

  @override
  State<MiraDataScreen> createState() => _MiraDataScreenState();
}

class _MiraDataScreenState extends State<MiraDataScreen> {
  String _brain = 'dutiva';
  OwnModel? _model;
  String _storage = 'synced';
  OwnVoice? _voice;

  /// Whether the server lets this member use the cloud AI: null while
  /// unknown (offline, or still asking), so nothing is guessed.
  bool? _access;
  bool _read = false;
  String? _busy;

  @override
  void initState() {
    super.initState();
    unawaited(_load());
    unawaited(_loadJune());
  }

  Future<void> _load() async {
    final core = widget.vault.core;
    try {
      final brain = await core.assistantBrain();
      final model = await core.ownModel();
      final storage = await core.storageMode();
      final voice = await core.ownVoice();
      if (!mounted) return;
      setState(() {
        _brain = brain;
        _model = model;
        _storage = storage;
        _voice = voice;
        _read = true;
      });
    } on Failure catch (f) {
      if (mounted) showFailure(context, f);
    }
    if (widget.vault.preview) return;
    try {
      final access = await core.cloudAiAccess();
      if (mounted) setState(() => _access = access);
    } on Failure catch (f) {
      // Offline or signed out: the chip waits rather than say no.
      debugPrint('wellness: cloud access unread: ${f.kind}');
    }
  }

  Future<void> _run(String what, Future<void> Function() action) async {
    if (_busy != null) return;
    setState(() => _busy = what);
    try {
      await action();
    } on Failure catch (f) {
      if (mounted) showFailure(context, f);
    } finally {
      if (mounted) setState(() => _busy = null);
    }
    await _load();
  }

  void _said(Msg m) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(context.t(m))));
  }

  /// Where Mira thinks: the shared screen.
  Future<void> _thinks() async {
    final before = _brain;
    await Navigator.of(context).push<void>(
      MaterialPageRoute(
        builder: (_) =>
            MiraThinksScreen(vault: widget.vault, onChanged: widget.vault.mira.brainChanged),
      ),
    );
    await _load();
    if (_brain != before && mounted) {
      unawaited(widget.vault.loadGreeting(context.isFrench ? 'fr' : 'en'));
      _said(_brain == 'dutiva' ? WellnessMind.switchedCloud : WellnessMind.switchedLocal);
    }
  }

  /// June's packs, where Play can deliver them or she is installed.
  JunePacks? _june;
  bool _juneHere = false;

  Future<void> _loadJune() async {
    final packs = await speechDevice.junePacks();
    final here = packs.ready || await speechDevice.juneOnDevice();
    if (!mounted) return;
    setState(() {
      _june = packs;
      _juneHere = here;
    });
  }

  Future<void> _juneVoice() async {
    await Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => JuneScreen(vault: widget.vault, web: widget.web),
      ),
    );
    await _loadJune();
  }

  Future<void> _ownVoice() async {
    await Navigator.of(context)
        .push(MaterialPageRoute<void>(builder: (_) => OwnVoiceScreen(vault: widget.vault)));
    await _load();
  }

  Future<void> _keepSynced(Prefs? prefs) async {
    if (prefs?.ownServer != null) return _backToDutiva(prefs!);
    if (_storage == 'synced') return;
    await _run('storage', () async {
      await widget.vault.core.setStorageMode('synced');
      Feel.commit();
      _said(WellnessMind.syncedOn);
      unawaited(widget.vault.sync());
    });
  }

  Future<void> _keepOnDevice() async {
    if (_storage == 'device') return;
    final ok = await confirm(
      context,
      title: context.t(WellnessMind.deviceConfirmTitle),
      body: context.t(WellnessMind.deviceConfirmBody),
      confirmLabel: context.t(WellnessMind.deviceConfirmYes),
      cancelLabel: context.t(WellnessCommon.cancel),
    );
    if (!ok || !mounted) return;
    await _run('storage', () async {
      await widget.vault.core.setStorageMode('device');
      Feel.commit();
      _said(WellnessMind.deviceOn);
    });
  }

  Future<void> _ownServer(Prefs? prefs) async {
    if (prefs == null) return;
    final restart = AppRestart.maybeOf(context);
    final server = await showOwnServerSheet(context, current: prefs.ownServer);
    if (server == null || server == prefs.ownServer) return;
    Feel.commit();
    await prefs.setOwnServer(server);
    restart?.call();
  }

  Future<void> _backToDutiva(Prefs prefs) async {
    final restart = AppRestart.maybeOf(context);
    final ok = await confirm(
      context,
      title: context.t(WellnessMind.ownBackTitle),
      body: context.t(WellnessMind.ownBackBody),
      confirmLabel: context.t(WellnessMind.ownBack),
      cancelLabel: context.t(WellnessCommon.cancel),
    );
    if (!ok) return;
    Feel.commit();
    await prefs.setOwnServer(null);
    restart?.call();
  }

  @override
  Widget build(BuildContext context) {
    final t = WellnessTokens.of(context);
    final prefs = PrefsScope.maybeOf(context);
    final own = prefs?.ownServer;
    final busy = _busy != null || !_read;
    final onWeb = widget.web ?? kIsWeb;
    final where = ChoiceCard(
      key: const ValueKey('mind-where'),
      icon: switch (_brain) {
        'device' => onWeb ? LucideIcons.monitorSmartphone : LucideIcons.smartphone,
        'own' => LucideIcons.laptop,
        _ => LucideIcons.cloud,
      },
      title: context.t(switch (_brain) {
        'device' => WellnessThinks.onDevice,
        'own' => WellnessThinks.own,
        _ => WellnessMind.cloudTitle,
      }),
      line: switch (_brain) {
        'device' => context.t(WellnessThinks.deviceHint),
        'own' => context.tf(WellnessMind.localModelLine, {'model': _model?.model ?? ''}),
        _ => context.t(WellnessMind.cloudLine),
      },
      selected: true,
      chip: _brain == 'dutiva' && _access == false
          ? context.t(WellnessMind.chipInviteOnly)
          : context.t(WellnessMind.chipOn),
      onTap: busy ? null : _thinks,
    );
    final storage = _storage == 'device'
        ? 'device'
        : own != null
        ? 'own'
        : 'synced';
    return Scaffold(
      appBar: AppBar(title: Text(context.t(WellnessMind.title))),
      body: SafeArea(
        child: Align(
          alignment: Alignment.topCenter,
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: wellnessReadingColumn),
            child: ListView(
              padding: const EdgeInsets.all(WellnessSpace.lg),
              children: [
                Text(context.t(WellnessMind.intro), style: TextStyle(color: t.text2, height: 1.6)),
                const SizedBox(height: WellnessSpace.xl),
                SectionHeading(
                  icon: LucideIcons.sparkles,
                  title: context.t(WellnessMind.thinksTitle),
                  line: context.t(WellnessMind.thinksIntro),
                ),
                const SizedBox(height: WellnessSpace.md),
                where,
                if (_access == false) ...[
                  const SizedBox(height: WellnessSpace.md),
                  QuietNote(
                    key: const ValueKey('mind-not-invited'),
                    icon: LucideIcons.info,
                    text: context.t(WellnessMind.cloudNotInvited),
                  ),
                ],
                const SizedBox(height: WellnessSpace.xxl),
                SectionHeading(
                  icon: LucideIcons.audioLines,
                  title: context.t(WellnessOwnVoice.sectionTitle),
                  line: context.t(WellnessOwnVoice.sectionIntro),
                ),
                const SizedBox(height: WellnessSpace.md),
                // Mira's own voice on this phone, where a store delivers
                // it (or it is installed for testing).
                if (_juneHere || (_june != null && _june!.state != 'unavailable')) ...[
                  ChoiceCard(
                    key: const ValueKey('voice-june'),
                    icon: LucideIcons.audioWaveform,
                    title: context.t(WellnessJune.title),
                    line: context.t(onWeb ? WellnessJune.cardLineWeb : WellnessJune.cardLine),
                    selected: _juneHere,
                    chip: _juneHere
                        ? context.t(onWeb ? WellnessJune.chipOnWeb : WellnessJune.chipOn)
                        : null,
                    onTap: busy ? null : _juneVoice,
                  ),
                  const SizedBox(height: WellnessSpace.md),
                ],
                ChoiceCard(
                  key: const ValueKey('voice-own'),
                  icon: LucideIcons.audioLines,
                  title: context.t(WellnessOwnVoice.cardTitle),
                  line: _voice == null
                      ? context.t(WellnessOwnVoice.cardLine)
                      : context.tf(WellnessOwnVoice.cardOn, {'host': _voice!.host}),
                  selected: _voice?.speak == true || _voice?.listen == true,
                  chip: _voice?.speak == true || _voice?.listen == true
                      ? context.t(WellnessMind.chipOn)
                      : _voice != null
                      ? context.t(WellnessMind.chipReady)
                      : null,
                  onTap: busy ? null : _ownVoice,
                ),
                const SizedBox(height: WellnessSpace.xxl),
                SectionHeading(
                  icon: LucideIcons.hardDrive,
                  title: context.t(WellnessMind.keptTitle),
                  line: context.t(WellnessMind.keptIntro),
                ),
                const SizedBox(height: WellnessSpace.md),
                ChoiceCard(
                  key: const ValueKey('kept-synced'),
                  icon: LucideIcons.refreshCw,
                  title: context.t(WellnessMind.syncedTitle),
                  line: context.t(WellnessMind.syncedLine),
                  selected: storage == 'synced',
                  chip: storage == 'synced' ? context.t(WellnessMind.chipOn) : null,
                  onTap: busy || storage == 'synced' ? null : () => _keepSynced(prefs),
                ),
                const SizedBox(height: WellnessSpace.md),
                ChoiceCard(
                  key: const ValueKey('kept-device'),
                  icon: LucideIcons.smartphone,
                  title: context.t(WellnessMind.deviceTitle),
                  line: context.t(WellnessMind.deviceLine),
                  selected: storage == 'device',
                  chip: storage == 'device' ? context.t(WellnessMind.chipOn) : null,
                  onTap: busy || storage == 'device' ? null : _keepOnDevice,
                  extra: widget.vault.preview
                      ? null
                      : Align(
                          alignment: AlignmentDirectional.centerStart,
                          child: TextButton.icon(
                            key: const ValueKey('kept-download'),
                            onPressed: () => Navigator.of(context).push(
                              MaterialPageRoute<void>(
                                builder: (_) => YourDataScreen(vault: widget.vault),
                              ),
                            ),
                            icon: const Icon(LucideIcons.download, size: 16),
                            label: Text(context.t(WellnessMind.downloadCopy)),
                          ),
                        ),
                ),
                const SizedBox(height: WellnessSpace.md),
                ChoiceCard(
                  key: const ValueKey('kept-own'),
                  icon: LucideIcons.server,
                  title: context.t(WellnessMind.ownTitle),
                  line: own == null
                      ? context.t(WellnessMind.ownLine)
                      : context.tf(WellnessMind.ownOn, {'host': own.host}),
                  selected: storage == 'own',
                  chip: storage == 'own' ? context.t(WellnessMind.chipOn) : null,
                  onTap: busy || prefs == null ? null : () => _ownServer(prefs),
                  extra: own == null
                      ? null
                      : Align(
                          alignment: AlignmentDirectional.centerStart,
                          child: OutlinedButton.icon(
                            key: const ValueKey('kept-own-back'),
                            onPressed: busy ? null : () => _backToDutiva(prefs!),
                            icon: const Icon(LucideIcons.house, size: 16),
                            label: Text(context.t(WellnessMind.ownBack)),
                          ),
                        ),
                ),
                const SizedBox(height: WellnessSpace.xl),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// Asks whether to forget the member's model, and its conversations with
/// it: null when they keep it, else whether the conversations go too.
Future<bool?> askForgetModel(BuildContext context) => showAdaptiveDialog<bool>(
  context: context,
  animationStyle: motionStyle(context),
  builder: (c) => AlertDialog.adaptive(
    key: const ValueKey('mind-forget-dialog'),
    title: Text(c.t(WellnessMind.forgetTitle)),
    content: Text(c.t(WellnessMind.forgetBody)),
    actions: [
      adaptiveAction(
        c,
        key: const ValueKey('mind-forget-cancel'),
        onPressed: () => Navigator.pop(c),
        child: Text(c.t(WellnessCommon.cancel)),
      ),
      adaptiveAction(
        c,
        key: const ValueKey('mind-forget-keep'),
        onPressed: () => Navigator.pop(c, false),
        child: Text(c.t(WellnessMind.forgetKeepTalks)),
      ),
      adaptiveAction(
        c,
        key: const ValueKey('mind-forget-all'),
        primary: true,
        destructive: true,
        onPressed: () => Navigator.pop(c, true),
        child: Text(c.t(WellnessMind.forgetAll)),
      ),
    ],
  ),
);

/// A section's heading: a small icon, its title and one plain line.
class SectionHeading extends StatelessWidget {
  const SectionHeading({super.key, required this.icon, required this.title, required this.line});
  final IconData icon;
  final String title;
  final String line;

  @override
  Widget build(BuildContext context) {
    final t = WellnessTokens.of(context);
    return Semantics(
      header: true,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(icon, size: 18, color: t.accentStrong),
              const SizedBox(width: WellnessSpace.sm),
              Expanded(
                child: Text(
                  title,
                  style: wellnessDisplay(size: WellnessTypeScale.title, color: t.text),
                ),
              ),
            ],
          ),
          const SizedBox(height: WellnessSpace.xs),
          Text(
            line,
            style: TextStyle(color: t.text2, fontSize: WellnessTypeScale.bodySmall, height: 1.5),
          ),
        ],
      ),
    );
  }
}

/// One choice of several, as a large card: its icon, title, one plain
/// line, and a state chip. The chosen one is drawn in the accent, with a
/// check as well as the colour; a card with no [onTap] is not a button
/// (the chosen one, or while something runs).
class ChoiceCard extends StatelessWidget {
  const ChoiceCard({
    super.key,
    required this.icon,
    required this.title,
    required this.line,
    required this.selected,
    this.chip,
    this.onTap,
    this.extra,
  });
  final IconData icon;
  final String title;
  final String line;
  final bool selected;
  final String? chip;
  final VoidCallback? onTap;

  /// Below the line: a link or a button that belongs to this choice.
  final Widget? extra;

  @override
  Widget build(BuildContext context) {
    final t = WellnessTokens.of(context);
    final shape = RoundedRectangleBorder(
      borderRadius: BorderRadius.circular(WellnessRadii.control),
      side: BorderSide(color: selected ? t.accentStrong : t.borderStrong, width: selected ? 2 : 1),
    );
    return Semantics(
      selected: selected,
      inMutuallyExclusiveGroup: true,
      child: Material(
        color: selected ? t.accentSoft : t.surface,
        shape: shape,
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onTap == null
              ? null
              : () {
                  Feel.selection();
                  onTap!();
                },
          customBorder: shape,
          child: Padding(
            padding: const EdgeInsets.all(WellnessSpace.lg),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Row(
                  children: [
                    DecoratedBox(
                      decoration: BoxDecoration(
                        color: selected ? t.surface : t.accentSoft,
                        shape: BoxShape.circle,
                      ),
                      child: Padding(
                        padding: const EdgeInsets.all(WellnessSpace.sm + 2),
                        child: Icon(icon, size: 22, color: t.accentStrong),
                      ),
                    ),
                    const Spacer(),
                    if (chip case final chip?) StateChip(label: chip, on: selected),
                  ],
                ),
                const SizedBox(height: WellnessSpace.md),
                Row(
                  children: [
                    Expanded(child: Text(title, style: Theme.of(context).textTheme.titleMedium)),
                    if (selected) Icon(LucideIcons.circleCheck, size: 20, color: t.accentStrong),
                  ],
                ),
                const SizedBox(height: WellnessSpace.xs),
                Text(
                  line,
                  style: TextStyle(
                    color: t.text2,
                    fontSize: WellnessTypeScale.bodySmall,
                    height: 1.5,
                  ),
                ),
                if (extra case final extra?) ...[const SizedBox(height: WellnessSpace.sm), extra],
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// A choice's state, as a small pill: accent when it is on, quiet
/// otherwise (and then always outlined, so it reads without colour).
class StateChip extends StatelessWidget {
  const StateChip({super.key, required this.label, required this.on});
  final String label;
  final bool on;

  @override
  Widget build(BuildContext context) {
    final t = WellnessTokens.of(context);
    return DecoratedBox(
      decoration: ShapeDecoration(
        color: t.surface,
        shape: StadiumBorder(side: BorderSide(color: on ? t.accentStrong : t.borderStrong)),
      ),
      child: Padding(
        padding: const EdgeInsets.symmetric(
          horizontal: WellnessSpace.md,
          vertical: WellnessSpace.xs,
        ),
        child: Text(
          label,
          style: TextStyle(
            color: on ? t.accentStrong : t.text2,
            fontSize: WellnessTypeScale.label,
            fontWeight: FontWeight.w600,
          ),
        ),
      ),
    );
  }
}

/// A gentle line in a soft box: something worth knowing, never an error.
class QuietNote extends StatelessWidget {
  const QuietNote({super.key, required this.icon, required this.text});
  final IconData icon;
  final String text;

  @override
  Widget build(BuildContext context) {
    final t = WellnessTokens.of(context);
    return DecoratedBox(
      decoration: BoxDecoration(
        color: t.surface2,
        borderRadius: BorderRadius.circular(WellnessRadii.control),
      ),
      child: Padding(
        padding: const EdgeInsets.all(WellnessSpace.md),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Icon(icon, size: 18, color: t.text2),
            const SizedBox(width: WellnessSpace.sm),
            Expanded(
              child: Text(
                text,
                style: TextStyle(
                  color: t.text2,
                  fontSize: WellnessTypeScale.bodySmall,
                  height: 1.5,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
