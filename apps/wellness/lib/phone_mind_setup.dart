// Mira on this phone (ADR-0016), from "Mira & your data": Gemma 4 E2B,
// downloaded once (Wi-Fi only unless the member says otherwise), checked,
// then used as the member's own model (ADR-0012) through the phone's own
// server on 127.0.0.1. Remove deletes it and, if Mira thought there, sends
// her back to Dutiva's cloud; conversations stay. In a browser the same
// model's web build runs in the web app on WebGPU, and the service worker
// answers for it at the same address.

import 'dart:async';

import 'package:dutiva_design/wellness.dart';
import 'package:dutiva_l10n/dutiva_l10n.dart';
import 'package:dutiva_l10n/wellness.dart';
import 'package:dutiva_mind/dutiva_mind.dart';
import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:material_ui/material_ui.dart';

import 'adaptive.dart';
import 'phone_mind.dart';
import 'vault.dart';

/// A size in gigabytes, one decimal, as the stores show it.
String gigabytes(BuildContext context, int bytes) {
  final n = (bytes / 1e9).toStringAsFixed(1);
  return context.tf(WellnessPhoneMind.gigabytes, {
    'n': context.isFrench ? n.replaceAll('.', ',') : n,
  });
}

class PhoneMindScreen extends StatefulWidget {
  const PhoneMindScreen({super.key, required this.vault, this.web});
  final Vault vault;

  /// In a browser: the model runs in the web app on WebGPU (`kIsWeb`
  /// unless a test says).
  final bool? web;

  @override
  State<PhoneMindScreen> createState() => _PhoneMindScreenState();
}

class _PhoneMindScreenState extends State<PhoneMindScreen> {
  PhoneMindState _state = PhoneMindState.unsupported;
  bool _inUse = false;
  bool _read = false;
  bool _busy = false;
  bool _wifiOnly = true;
  bool _cantStart = false;
  StreamSubscription<PhoneMindState>? _moves;

  bool get _web => widget.web ?? kIsWeb;

  /// The words for where it runs: this phone, or this device's browser.
  Msg _w(Msg phone, Msg web) => _web ? web : phone;

  @override
  void initState() {
    super.initState();
    _moves = phoneMind.updates.listen((s) {
      if (mounted) setState(() => _state = s);
    });
    unawaited(_load());
  }

  @override
  void dispose() {
    unawaited(_moves?.cancel());
    super.dispose();
  }

  Future<void> _load() async {
    final core = widget.vault.core;
    final state = await phoneMind.state();
    final inUse = await core.miraBrain() == 'local' && isPhoneModel(await core.localModel());
    if (!mounted) return;
    setState(() {
      _state = state;
      _inUse = inUse;
      _read = true;
    });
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
    final s = await phoneMind.download(wifiOnly: _wifiOnly);
    if (mounted) setState(() => _state = s);
  });

  Future<void> _use() => _run(() async {
    final ok = await usePhoneMind(widget.vault.core);
    if (!mounted) return;
    if (ok) {
      Feel.commit();
      await widget.vault.mira.brainChanged();
      if (mounted) Navigator.of(context).pop(true);
    } else {
      setState(() => _cantStart = true);
    }
  });

  Future<void> _remove() async {
    final ok = await confirm(
      context,
      title: context.t(WellnessPhoneMind.remove),
      body: context.t(_w(WellnessPhoneMind.removeAsk, WellnessPhoneMind.removeAskWeb)),
      confirmLabel: context.t(WellnessPhoneMind.remove),
      cancelLabel: context.t(WellnessCommon.cancel),
      destructive: true,
    );
    if (!ok || !mounted) return;
    await _run(() async {
      final core = widget.vault.core;
      if (_inUse) {
        await core.setMiraBrain('dutiva');
        await core.clearLocalModel(forgetTalks: false);
        await widget.vault.mira.brainChanged();
      }
      final s = await phoneMind.remove();
      Feel.warning();
      if (!mounted) return;
      setState(() {
        _state = s;
        _inUse = false;
      });
      ScaffoldMessenger.maybeOf(context)?.showSnackBar(
        SnackBar(
          content: Text(context.t(_w(WellnessPhoneMind.removed, WellnessPhoneMind.removedWeb))),
          persist: false,
        ),
      );
    });
  }

  @override
  Widget build(BuildContext context) {
    final t = WellnessTokens.of(context);
    final s = _state;
    Widget line(Msg msg, {Key? key, Color? color}) => Padding(
      padding: const EdgeInsets.only(bottom: WellnessSpace.md),
      child: Text(
        context.t(msg),
        key: key,
        style: TextStyle(color: color ?? t.text2, height: 1.6),
      ),
    );
    Widget button(Widget b) => Padding(
      padding: const EdgeInsets.only(bottom: WellnessSpace.sm),
      child: Align(alignment: AlignmentDirectional.centerStart, child: b),
    );
    final total = s.total > 0 ? s.total : PhoneMind.size;
    final status = <Widget>[
      if (s.state == 'unsupported')
        line(switch (s.why) {
          'room' => _w(WellnessPhoneMind.noRoom, WellnessPhoneMind.noRoomWeb),
          'webgpu' => WellnessPhoneMind.noWebGpu,
          _ => _w(WellnessPhoneMind.noMemory, WellnessPhoneMind.noMemoryWeb),
        }, key: const ValueKey('phone-mind-unsupported'))
      else if (s.ready) ...[
        line(
          _inUse
              ? _w(WellnessPhoneMind.inUse, WellnessPhoneMind.inUseWeb)
              : _w(WellnessPhoneMind.ready, WellnessPhoneMind.readyWeb),
          key: const ValueKey('phone-mind-ready'),
          color: t.text,
        ),
        if (_cantStart)
          line(_w(WellnessPhoneMind.cantStart, WellnessPhoneMind.cantStartWeb), color: t.clay),
        if (!_inUse)
          button(
            FilledButton(
              key: const ValueKey('phone-mind-use'),
              onPressed: _busy ? null : _use,
              child: Text(context.t(_w(WellnessPhoneMind.use, WellnessPhoneMind.useWeb))),
            ),
          ),
        button(
          OutlinedButton(
            key: const ValueKey('phone-mind-remove'),
            onPressed: _busy ? null : _remove,
            child: Text(context.t(WellnessPhoneMind.remove)),
          ),
        ),
      ] else if (s.state == 'downloading' || s.state == 'waiting' || s.state == 'checking') ...[
        LinearProgressIndicator(
          key: const ValueKey('phone-mind-progress'),
          value: s.state == 'checking' || total == 0 ? null : (s.done / total).clamp(0.0, 1.0),
        ),
        const SizedBox(height: WellnessSpace.sm),
        if (s.state == 'checking')
          line(WellnessPhoneMind.checking)
        else ...[
          Padding(
            padding: const EdgeInsets.only(bottom: WellnessSpace.sm),
            child: Text(
              context.tf(WellnessPhoneMind.downloading, {
                'done': gigabytes(context, s.done),
                'total': gigabytes(context, total),
              }),
              style: TextStyle(color: t.text2, fontFeatures: const [FontFeature.tabularFigures()]),
            ),
          ),
          if (s.state == 'waiting') line(WellnessPhoneMind.waiting),
          if (_web) line(WellnessPhoneMind.keepOpen),
        ],
        button(
          TextButton(
            key: const ValueKey('phone-mind-cancel'),
            onPressed: _busy
                ? null
                : () => _run(() async {
                    final next = await phoneMind.remove();
                    if (mounted) setState(() => _state = next);
                  }),
            child: Text(context.t(WellnessCommon.cancel)),
          ),
        ),
      ] else ...[
        if (s.state == 'failed') line(WellnessPhoneMind.failed, color: t.clay),
        if (_web)
          line(WellnessPhoneMind.keepOpen)
        else
          SwitchListTile.adaptive(
            key: const ValueKey('phone-mind-wifi'),
            contentPadding: EdgeInsets.zero,
            title: Text(context.t(WellnessPhoneMind.wifiOnly)),
            value: _wifiOnly,
            onChanged: _busy
                ? null
                : (v) {
                    Feel.selection();
                    setState(() => _wifiOnly = v);
                  },
          ),
        const SizedBox(height: WellnessSpace.sm),
        button(
          FilledButton(
            key: const ValueKey('phone-mind-download'),
            onPressed: _busy ? null : _download,
            child: Text(
              s.state == 'failed'
                  ? context.t(WellnessPhoneMind.retry)
                  : context.tf(WellnessPhoneMind.download, {'size': gigabytes(context, total)}),
            ),
          ),
        ),
      ],
    ];
    return Scaffold(
      appBar: AppBar(
        title: Text(context.t(_w(WellnessPhoneMind.title, WellnessPhoneMind.titleWeb))),
      ),
      body: SafeArea(
        child: Align(
          alignment: Alignment.topCenter,
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: wellnessReadingColumn),
            child: ListView(
              padding: const EdgeInsets.all(WellnessSpace.lg),
              children: [
                line(_w(WellnessPhoneMind.intro, WellnessPhoneMind.introWeb)),
                line(WellnessPhoneMind.source),
                line(WellnessPhoneMind.safety),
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
