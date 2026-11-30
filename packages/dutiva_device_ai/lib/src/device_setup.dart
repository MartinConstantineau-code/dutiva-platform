// Getting a model on this device, the same card for every assistant
// (ADR-0018, amended 2026-11-28: Dutiva's cloud AI is off for now, so
// every assistant answers on the device). Shown where the assistant
// talks, only while it thinks on this device and no model there can
// answer: the platform's own model to turn on, Gemma to download, or
// plainly why neither can run. Once one can, the card steps aside and
// readies the model (on opening, and again on coming back to the app),
// so the first answer doesn't wait on a cold start.

import 'dart:async';

import 'package:dutiva_design/dutiva_design.dart' show Space;
import 'package:dutiva_l10n/dutiva_l10n.dart';
import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:material_ui/material_ui.dart';

import 'device_ai.dart';
import 'device_ai_types.dart';

/// What the card asks of a device's models. An app's own models (the
/// products' `DeviceModels`) already answer each of these.
abstract interface class DeviceSetupPort {
  Future<DeviceAiStatus> status();
  Future<bool> gemmaReady();
  Future<void> prepareBuiltIn();

  /// Starts Gemma's download; its progress from 0 to 1.
  Stream<double> downloadGemma();
  GemmaModel get gemma;
}

/// A [DeviceAi] as the card asks it (Mira's, Tally's).
class DeviceAiSetup implements DeviceSetupPort {
  const DeviceAiSetup(this.ai);
  final DeviceAi ai;

  @override
  Future<DeviceAiStatus> status() => ai.status();
  @override
  Future<bool> gemmaReady() async => (await ai.gemmaState()).ready;
  @override
  Future<void> prepareBuiltIn() => ai.prepareBuiltIn();
  @override
  GemmaModel get gemma => GemmaModel.gemma4E2B;

  @override
  Stream<double> downloadGemma() async* {
    var s = await ai.downloadGemma();
    if (s.moving) {
      await for (final next in ai.gemmaUpdates) {
        s = next;
        if (s.total > 0) yield s.done / s.total;
        if (!s.moving) break;
      }
    }
    if (!s.ready) throw StateError(s.why ?? s.state);
    yield 1;
  }
}

/// The card, shown only while [brain] says the assistant thinks on this
/// device. [assistant] names it as a sentence starts ("Mira", "The
/// Advisor"). [warmUp] readies the model once one can answer.
class DeviceSetupGate extends StatefulWidget {
  const DeviceSetupGate({
    super.key,
    required this.brain,
    required this.port,
    required this.assistant,
    this.warmUp,
    this.folded = false,
  });

  final Future<String> Function() brain;
  final DeviceSetupPort port;
  final Msg assistant;
  final Future<void> Function()? warmUp;

  /// One line, opened on request: above a conversation already under way,
  /// where the whole card would push it out of a laptop's window.
  final bool folded;

  @override
  State<DeviceSetupGate> createState() => _DeviceSetupGateState();
}

class _DeviceSetupGateState extends State<DeviceSetupGate> {
  bool _here = false;
  late final AppLifecycleListener _life;

  @override
  void initState() {
    super.initState();
    _read();
    _life = AppLifecycleListener(onResume: _read);
  }

  @override
  void dispose() {
    _life.dispose();
    super.dispose();
  }

  Future<void> _read() async {
    try {
      final here = await widget.brain() == 'device';
      if (mounted && here != _here) setState(() => _here = here);
    } on Object {
      // Where it thinks can't be read: no card.
    }
  }

  @override
  Widget build(BuildContext context) => _here
      ? DeviceSetupCard(
          port: widget.port,
          assistant: widget.assistant,
          warmUp: widget.warmUp,
          folded: widget.folded,
        )
      : const SizedBox.shrink();
}

/// The card itself: nothing while a model here can answer.
class DeviceSetupCard extends StatefulWidget {
  const DeviceSetupCard({
    super.key,
    required this.port,
    required this.assistant,
    this.warmUp,
    this.folded = false,
  });

  final DeviceSetupPort port;
  final Msg assistant;
  final Future<void> Function()? warmUp;

  /// Starts as one line with a way to open it.
  final bool folded;

  @override
  State<DeviceSetupCard> createState() => _DeviceSetupCardState();
}

class _DeviceSetupCardState extends State<DeviceSetupCard> {
  DeviceAiStatus? _status;
  bool _gemmaReady = false;
  double? _progress;
  bool _busy = false;
  bool _failed = false;
  StreamSubscription<double>? _download;
  late final AppLifecycleListener _life;

  bool get _ready => _status?.builtIn == 'available' || _gemmaReady;

  /// Opened from its folded line.
  bool _open = false;

  @override
  void initState() {
    super.initState();
    _check();
    // Coming back: the model may have been freed, or finished arriving.
    _life = AppLifecycleListener(onResume: _check);
  }

  @override
  void dispose() {
    _life.dispose();
    _download?.cancel();
    super.dispose();
  }

  Future<void> _check() async {
    try {
      final s = await widget.port.status();
      final g = s.gemma && await widget.port.gemmaReady();
      if (!mounted) return;
      setState(() {
        _status = s;
        _gemmaReady = g;
      });
      if (_ready) unawaited(widget.warmUp?.call().catchError((Object _) {}));
    } on Object {
      if (mounted) setState(() => _status = DeviceAiStatus.none);
    }
  }

  Future<void> _turnOn() async {
    setState(() {
      _busy = true;
      _failed = false;
    });
    try {
      await widget.port.prepareBuiltIn();
    } on Object {
      if (mounted) setState(() => _failed = true);
    }
    if (mounted) setState(() => _busy = false);
    await _check();
  }

  void _getGemma() {
    setState(() {
      _failed = false;
      _progress = 0;
    });
    _download = widget.port.downloadGemma().listen(
      (p) {
        if (mounted) setState(() => _progress = p);
      },
      onError: (Object _) {
        if (mounted) {
          setState(() {
            _progress = null;
            _failed = true;
          });
        }
      },
      onDone: () {
        if (mounted) setState(() => _progress = null);
        unawaited(_check());
      },
    );
  }

  String _size(BuildContext context, GemmaModel m) {
    final gb = (kIsWeb ? m.webBytes : m.deviceBytes) / 1e9;
    final n = gb.toStringAsFixed(1);
    return context.tf(DeviceSetupText.sizeGb, {'n': context.isFrench ? n.replaceAll('.', ',') : n});
  }

  String _gemmaLabel(BuildContext context, GemmaModel gemma) =>
      context.tf(DeviceSetupText.gemmaGet, {'name': gemma.name, 'size': _size(context, gemma)});

  @override
  Widget build(BuildContext context) {
    final s = _status;
    if (s == null || _ready) return const SizedBox.shrink();
    final theme = Theme.of(context);
    final gemma = widget.port.gemma;
    final quiet = theme.textTheme.bodyMedium?.copyWith(color: theme.colorScheme.onSurfaceVariant);
    final offerBuiltIn = s.builtIn == 'downloadable';
    final title = context.tf(DeviceSetupText.title, {'assistant': context.t(widget.assistant)});
    if (widget.folded && !_open && _progress == null) {
      return Card(
        key: const ValueKey('device-setup'),
        margin: const EdgeInsets.only(bottom: Space.md),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: Space.lg, vertical: Space.sm),
          child: Row(
            children: [
              Expanded(child: Text(title, style: theme.textTheme.titleSmall)),
              TextButton(
                key: const ValueKey('device-setup-open'),
                onPressed: () => setState(() => _open = true),
                child: Text(context.t(DeviceSetupText.show)),
              ),
            ],
          ),
        ),
      );
    }
    return Card(
      key: const ValueKey('device-setup'),
      margin: const EdgeInsets.only(bottom: Space.md),
      child: Padding(
        padding: const EdgeInsets.all(Space.lg),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Expanded(child: Text(title, style: theme.textTheme.titleMedium)),
                if (widget.folded)
                  TextButton(
                    onPressed: () => setState(() => _open = false),
                    child: Text(context.t(DeviceSetupText.hide)),
                  ),
              ],
            ),
            const SizedBox(height: Space.sm),
            Text(context.t(DeviceSetupText.body), style: quiet),
            const SizedBox(height: Space.md),
            if (offerBuiltIn)
              FilledButton(
                key: const ValueKey('device-setup-builtin'),
                onPressed: _busy || _progress != null ? null : _turnOn,
                child: Text(context.tf(DeviceSetupText.builtInGet, {'name': s.builtInName})),
              ),
            if (s.builtIn == 'downloading') ...[
              Text(context.t(DeviceSetupText.builtInGetting), style: quiet),
              TextButton(
                key: const ValueKey('device-setup-check'),
                onPressed: _check,
                child: Text(context.t(DeviceSetupText.checkAgain)),
              ),
            ],
            if (s.gemma) ...[
              if (offerBuiltIn) const SizedBox(height: Space.sm),
              if (_progress case final p?) ...[
                Text(
                  context.tf(DeviceSetupText.gemmaGetting, {
                    'name': gemma.name,
                    'percent': '${(p * 100).round()}',
                  }),
                ),
                const SizedBox(height: Space.sm),
                LinearProgressIndicator(key: const ValueKey('device-setup-progress'), value: p),
              ] else ...[
                if (offerBuiltIn)
                  OutlinedButton(
                    key: const ValueKey('device-setup-gemma'),
                    onPressed: _busy ? null : _getGemma,
                    child: Text(_gemmaLabel(context, gemma)),
                  )
                else
                  FilledButton(
                    key: const ValueKey('device-setup-gemma'),
                    onPressed: _busy ? null : _getGemma,
                    child: Text(_gemmaLabel(context, gemma)),
                  ),
                const SizedBox(height: Space.xs),
                Text(context.t(DeviceSetupText.gemmaNote), style: quiet),
              ],
            ],
            if (!s.offers) Text(context.t(DeviceSetupText.none), style: quiet),
            if (_failed) ...[
              const SizedBox(height: Space.sm),
              Text(
                context.t(DeviceSetupText.failed),
                style: TextStyle(color: theme.colorScheme.error),
              ),
            ],
          ],
        ),
      ),
    );
  }
}
