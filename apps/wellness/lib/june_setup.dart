// Mira's own voice on this phone (ADR-0004, 2026-11-21), from "Mira &
// your data": June's files come from Google Play as on-demand packs, off
// until the member downloads them, Wi-Fi only unless they allow mobile
// data, with Remove. Whether she then speaks is the core's check
// (`speak_plan`, the device's facts measured at load): this screen says
// what it decided. Nothing about the choice leaves the phone.

import 'dart:async';

import 'package:dutiva_design/wellness.dart';
import 'package:dutiva_l10n/dutiva_l10n.dart';
import 'package:dutiva_l10n/wellness.dart';
import 'package:dutiva_voice/dutiva_voice.dart';
import 'package:material_ui/material_ui.dart';

import 'adaptive.dart';
import 'vault.dart';
import 'voice.dart';

/// A size as the stores show it: whole megabytes, at least 1.
String megabytes(BuildContext context, int bytes) =>
    context.tf(WellnessJune.megabytes, {'n': '${(bytes / 1000000).ceil().clamp(1, 1 << 30)}'});

class JuneScreen extends StatefulWidget {
  const JuneScreen({super.key, required this.vault});
  final Vault vault;

  @override
  State<JuneScreen> createState() => _JuneScreenState();
}

class _JuneScreenState extends State<JuneScreen> {
  JunePacks _packs = JunePacks.unavailable;
  bool _testing = false;
  bool _read = false;
  bool _busy = false;
  StreamSubscription<JunePacks>? _moves;

  Speech get _speech => widget.vault.speech;

  @override
  void initState() {
    super.initState();
    _moves = speechDevice.junePackUpdates.listen(_moved);
    _speech.addListener(_changed);
    unawaited(_load());
  }

  @override
  void dispose() {
    unawaited(_moves?.cancel());
    _speech.removeListener(_changed);
    super.dispose();
  }

  void _changed() {
    if (mounted) setState(() {});
  }

  Future<void> _load() async {
    final packs = await speechDevice.junePacks();
    final testing = !packs.ready && await speechDevice.juneOnDevice();
    if (!mounted) return;
    setState(() {
      _packs = packs;
      _testing = testing;
      _read = true;
    });
    // Her files are here: have her loaded, so the screen can say what the
    // core decides.
    if (packs.ready || testing) _speech.wantJune();
  }

  /// A pack moved: her files arriving load her for the next call.
  void _moved(JunePacks packs) {
    if (!mounted) return;
    final arrived = packs.ready && !_packs.ready;
    setState(() => _packs = packs);
    if (arrived) {
      Feel.commit();
      _speech.juneChanged();
    }
  }

  Future<void> _run(Future<void> Function() step) async {
    setState(() => _busy = true);
    try {
      await step();
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _download() => _run(() async {
    Feel.selection();
    _moved(await speechDevice.fetchJune());
  });

  Future<void> _allow() => _run(() async {
    Feel.selection();
    await speechDevice.confirmJune();
  });

  Future<void> _remove() async {
    final ok = await confirm(
      context,
      title: context.t(WellnessJune.remove),
      body: context.t(WellnessJune.removeAsk),
      confirmLabel: context.t(WellnessJune.remove),
      cancelLabel: context.t(WellnessCommon.cancel),
      destructive: true,
    );
    if (!ok || !mounted) return;
    await _run(() async {
      await speechDevice.removeJune();
      _speech.juneChanged();
      Feel.warning();
      final packs = await speechDevice.junePacks();
      if (!mounted) return;
      setState(() => _packs = packs);
      ScaffoldMessenger.maybeOf(context)
          ?.showSnackBar(SnackBar(content: Text(context.t(WellnessJune.removed)), persist: false));
    });
  }

  @override
  Widget build(BuildContext context) {
    final t = WellnessTokens.of(context);
    final p = _packs;
    final ready = p.ready || _testing;
    Widget line(Msg msg, {Key? key, Color? color}) => Padding(
      padding: const EdgeInsets.only(bottom: WellnessSpace.md),
      child: Text(
        context.t(msg),
        key: key,
        style: TextStyle(color: color ?? t.text2, height: 1.6),
      ),
    );
    final status = <Widget>[
      if (ready) ...[
        if (_speech.juneSpeaks('en'))
          line(WellnessJune.on, key: const ValueKey('june-on'), color: t.text)
        else if (!_speech.juneLoaded)
          line(WellnessJune.gettingReady, key: const ValueKey('june-loading'))
        else
          line(WellnessJune.cantRun, key: const ValueKey('june-cant')),
        line(WellnessJune.englishOnly),
        if (_testing) line(WellnessJune.testing, key: const ValueKey('june-testing')),
        if (p.ready)
          Align(
            alignment: AlignmentDirectional.centerStart,
            child: OutlinedButton(
              key: const ValueKey('june-remove'),
              onPressed: _busy ? null : _remove,
              child: Text(context.t(WellnessJune.remove)),
            ),
          ),
      ] else if (p.state == 'downloading') ...[
        LinearProgressIndicator(
          key: const ValueKey('june-progress'),
          value: p.total > 0 ? (p.done / p.total).clamp(0.0, 1.0) : null,
        ),
        const SizedBox(height: WellnessSpace.sm),
        if (p.total > 0)
          Text(
            context.tf(WellnessJune.downloading, {
              'done': megabytes(context, p.done),
              'total': megabytes(context, p.total),
            }),
            style: TextStyle(color: t.text2, fontFeatures: const [FontFeature.tabularFigures()]),
          ),
      ] else if (p.state == 'wifi' || p.state == 'confirm') ...[
        line(p.state == 'wifi' ? WellnessJune.waitingWifi : WellnessJune.confirm),
        Align(
          alignment: AlignmentDirectional.centerStart,
          child: FilledButton(
            key: const ValueKey('june-allow'),
            onPressed: _busy ? null : _allow,
            child: Text(
              context.t(p.state == 'wifi' ? WellnessJune.useData : WellnessJune.continueDownload),
            ),
          ),
        ),
      ] else ...[
        if (p.state == 'failed') line(WellnessJune.failed, color: t.clay),
        line(WellnessJune.wifiOnly),
        Align(
          alignment: AlignmentDirectional.centerStart,
          child: FilledButton(
            key: const ValueKey('june-download'),
            onPressed: _busy ? null : _download,
            child: Text(
              p.state == 'failed'
                  ? context.t(WellnessJune.retry)
                  : p.total > 0
                  ? context.tf(WellnessJune.download, {'size': megabytes(context, p.total)})
                  : context.t(WellnessJune.downloadNoSize),
            ),
          ),
        ),
      ],
    ];
    return Scaffold(
      appBar: AppBar(title: Text(context.t(WellnessJune.title))),
      body: SafeArea(
        child: Align(
          alignment: Alignment.topCenter,
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: wellnessReadingColumn),
            child: ListView(
              padding: const EdgeInsets.all(WellnessSpace.lg),
              children: [
                line(WellnessJune.intro),
                const SizedBox(height: WellnessSpace.sm),
                if (_read) ...status else const Center(child: CircularProgressIndicator.adaptive()),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
