// "Where [assistant] thinks" (ADR-0018, decision 8): one screen shape for
// every product's assistant, built here and styled by the shared look
// (ADR-0017). The words are each product's ([ThinksWords]); what is
// allowed is the core's ([ThinksPort]); the model on this device is
// [DeviceAi]. Three choices:
// - `dutiva`: the product's server;
// - `device`: the platform's model (get it), or Gemma (download or
//   remove it, its size shown first);
// - `own`: the person's own model. "Find it for me" tries the usual local
//   addresses; the address, token or key, and model name fold under
//   "Advanced". Plain words say a cloud provider receives what they type.

import 'dart:async';

import 'package:cupertino_ui/cupertino_ui.dart' show CupertinoDialogAction;
import 'package:dutiva_design/dutiva_design.dart' show Space;
import 'package:dutiva_design/frame.dart' show MarginWheel;
import 'package:dutiva_l10n/dutiva_l10n.dart';
import 'package:flutter/services.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:material_ui/material_ui.dart';

import 'device_ai.dart';
import 'device_ai_types.dart';
import 'embedding_models.dart';

import 'package:dutiva_design/motion.dart';

/// The person's own model as the screen shows it (never its key).
class ThinksOwn {
  const ThinksOwn({required this.url, required this.model, required this.hasKey});
  final String url;
  final String model;
  final bool hasKey;
}

/// What the screen asks of the app (its core underneath).
abstract interface class ThinksPort {
  /// Where the assistant thinks now, and the person's own model if kept.
  Future<({String brain, ThinksOwn? own})> read();

  /// Chooses where it thinks (`dutiva`, `device`, `own`).
  Future<void> choose(String brain);

  /// The models an address serves.
  Future<List<String>> probe(String url, String? key);

  /// Keeps the person's own model and has the assistant use it.
  Future<void> saveOwn(String url, String model, String? key);

  /// Forgets it; the assistant goes back to the product's server. The
  /// conversations kept with it go too when [forgetTalks].
  Future<void> forgetOwn({bool forgetTalks = false});

  /// The usual local addresses, for "Find it for me".
  List<String> get suggestions;

  /// A cloud provider's address: what is typed goes to it.
  bool isCloud(String url);

  /// The model on this device.
  DeviceAi get device;

  /// Whether the core already has the embedding model in memory.
  bool embeddingsReady();

  /// Installs verified embedding bytes in the app's core. The bytes never
  /// leave the device; implementations normally hand them to Rust once.
  Future<void> installEmbeddings(EmbeddingModelBytes bytes);
}

/// The product's words for the screen, each an EN and FR pair. `{name}`
/// is the platform model's or Gemma's name; `{size}` Gemma's size;
/// `{apps}` the other Dutiva apps listing it; `{done}` and `{total}` a
/// download's progress.
class ThinksWords {
  const ThinksWords({
    required this.title,
    required this.intro,
    required this.dutiva,
    required this.dutivaHint,
    required this.device,
    required this.deviceHint,
    required this.deviceNone,
    required this.own,
    required this.ownHint,
    required this.keptHere,
    required this.deviceTitle,
    required this.builtInReady,
    required this.builtInGetting,
    required this.builtInGet,
    required this.gemmaIntro,
    required this.gemmaGet,
    required this.gemmaWifiOnly,
    required this.gemmaDownloading,
    required this.gemmaWaiting,
    required this.gemmaChecking,
    required this.gemmaStop,
    required this.gemmaReady,
    required this.gemmaRemove,
    required this.gemmaRemoveAsk,
    required this.gemmaFailed,
    required this.gemmaNeedsAccess,
    required this.gemmaNoMemory,
    required this.gemmaNoRoom,
    required this.gemmaToken,
    required this.gemmaTokenHint,
    required this.shareModels,
    required this.shareModelsHint,
    required this.gemmaShared,
    required this.gemmaKept,
    required this.ownTitle,
    required this.ownIntro,
    required this.ownFind,
    required this.ownFinding,
    required this.ownFound,
    required this.ownNoneFound,
    required this.advanced,
    required this.ownAddress,
    required this.ownAddressHint,
    required this.ownKey,
    required this.ownKeyKept,
    required this.ownModel,
    required this.ownLocalNote,
    required this.ownCloudNote,
    required this.ownSave,
    required this.ownSaved,
    required this.ownForget,
    required this.cancel,
    required this.gigabytes,
  });

  final Msg title;
  final Msg intro;
  final Msg dutiva;
  final Msg dutivaHint;
  final Msg device;
  final Msg deviceHint;
  final Msg deviceNone;
  final Msg own;
  final Msg ownHint;

  /// That `device` and `own` conversations stay on this device.
  final Msg keptHere;
  final Msg deviceTitle;
  final Msg builtInReady;
  final Msg builtInGetting;
  final Msg builtInGet;
  final Msg gemmaIntro;
  final Msg gemmaGet;
  final Msg gemmaWifiOnly;
  final Msg gemmaDownloading;
  final Msg gemmaWaiting;
  final Msg gemmaChecking;
  final Msg gemmaStop;
  final Msg gemmaReady;
  final Msg gemmaRemove;
  final Msg gemmaRemoveAsk;
  final Msg gemmaFailed;
  final Msg gemmaNeedsAccess;
  final Msg gemmaNoMemory;
  final Msg gemmaNoRoom;
  final Msg gemmaToken;
  final Msg gemmaTokenHint;

  /// The shared-store switch (ADR-0030) and its one-line explanation.
  final Msg shareModels;
  final Msg shareModelsHint;

  /// `{name}` (`{size}`) is here and `{apps}` (other Dutiva apps) list it
  /// too — the model is shown once, shared.
  final Msg gemmaShared;

  /// After removal: `{apps}` still list the file, so it stays on the
  /// device for them.
  final Msg gemmaKept;
  final Msg ownTitle;

  /// Whose model it is, that the product's server doesn't check it, and
  /// what it can see.
  final Msg ownIntro;
  final Msg ownFind;
  final Msg ownFinding;

  /// `{model}` found at `{address}`.
  final Msg ownFound;
  final Msg ownNoneFound;
  final Msg advanced;
  final Msg ownAddress;
  final Msg ownAddressHint;
  final Msg ownKey;
  final Msg ownKeyKept;
  final Msg ownModel;
  final Msg ownLocalNote;

  /// That a cloud provider receives what they type, under its terms.
  final Msg ownCloudNote;
  final Msg ownSave;
  final Msg ownSaved;
  final Msg ownForget;
  final Msg cancel;

  /// `{n}` gigabytes.
  final Msg gigabytes;
}

/// The screen.
class WhereItThinks extends StatefulWidget {
  const WhereItThinks({
    super.key,
    required this.port,
    required this.words,
    required this.errorWords,
    this.onChanged,
    this.askForget,
    this.cloudOn,
  });

  final ThinksPort port;
  final ThinksWords words;

  /// The product's words for a refusal or failure.
  final Msg Function(Object error) errorWords;

  /// After the choice or the own model changed (the app reloads).
  final Future<void> Function()? onChanged;

  /// Asks before forgetting the person's own model: null keeps it, else
  /// whether its conversations go too. None: forgotten at once, the
  /// conversations kept.
  final Future<bool?> Function(BuildContext context)? askForget;

  /// Whether Dutiva's cloud AI answers on this build (the core's
  /// `cloud_ai_on`): while it does not, Dutiva's choice shows off, in words
  /// (the Advisor audit, 2026-11-30). None, or a check that fails: offered.
  final Future<bool> Function()? cloudOn;

  @override
  State<WhereItThinks> createState() => _WhereItThinksState();
}

class _WhereItThinksState extends State<WhereItThinks> {
  final _url = TextEditingController();
  final _model = TextEditingController();
  final _key = TextEditingController();
  final _hfToken = TextEditingController();
  String _brain = 'dutiva';
  bool _cloud = true;
  ThinksOwn? _own;
  DeviceAiStatus _device = DeviceAiStatus.none;
  GemmaState _gemma = GemmaState.unsupported;
  EmbeddingModelState _embeddings = EmbeddingModelState.absent;
  bool _deviceReady = false;
  bool _wifiOnly = true;
  bool _embeddingWifiOnly = true;
  bool _sharing = true;
  bool _ownOpen = false;
  bool _deviceOpen = false;
  bool _busy = false;
  bool _finding = false;
  List<String> _found = const [];
  Msg? _note;
  Map<String, String> _noteArgs = const {};
  Msg? _error;
  StreamSubscription<GemmaState>? _moves;

  ThinksPort get port => widget.port;
  ThinksWords get w => widget.words;

  @override
  void initState() {
    super.initState();
    _url.addListener(() => setState(() {}));
    _moves = port.device.gemmaUpdates.listen((s) {
      if (!mounted) return;
      setState(() => _gemma = s);
      if (s.ready) unawaited(_refreshDevice(useIfReady: true));
    });
    unawaited(_load());
  }

  @override
  void dispose() {
    unawaited(_moves?.cancel());
    _url.dispose();
    _model.dispose();
    _key.dispose();
    _hfToken.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    final now = await port.read();
    final on = widget.cloudOn;
    final cloud = on == null ? true : await on().catchError((Object _) => true);
    if (!mounted) return;
    setState(() {
      _cloud = cloud;
      _brain = now.brain;
      _own = now.own;
      _ownOpen = now.brain == 'own';
      _deviceOpen = now.brain == 'device';
      if (now.own != null && _url.text.isEmpty) {
        _url.text = now.own!.url;
        _model.text = now.own!.model;
      }
    });
    await _refreshDevice();
  }

  Future<void> _refreshDevice({bool useIfReady = false}) async {
    final d = port.device;
    unawaited(
      d.embeddings
          .state()
          .then((state) async {
            if (!mounted) return;
            setState(() => _embeddings = state);
            if (state.ready && !port.embeddingsReady()) {
              final bytes = await d.embeddings.bytes();
              if (bytes != null) await port.installEmbeddings(bytes);
            }
          })
          .catchError((Object _) {}),
    );
    final status = await d.status();
    final gemma = status.gemma ? await d.gemmaState() : GemmaState.unsupported;
    final ready = await d.ready();
    final sharing = status.offers ? await d.modelsSharing() : true;
    if (!mounted) return;
    setState(() {
      _device = status;
      _gemma = gemma;
      _deviceReady = ready;
      _sharing = sharing;
    });
    if (useIfReady && ready && _brain != 'device' && _deviceOpen) await _choose('device');
  }

  Future<void> _run(Future<void> Function() action) async {
    setState(() {
      _busy = true;
      _error = null;
      _note = null;
    });
    try {
      await action();
    } on Object catch (e) {
      if (mounted) setState(() => _error = widget.errorWords(e));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _changed() async {
    await widget.onChanged?.call();
    final now = await port.read();
    if (mounted) {
      setState(() {
        _brain = now.brain;
        _own = now.own;
      });
    }
  }

  Future<void> _choose(String brain) => _run(() async {
    if (brain == 'own' && _own == null) {
      setState(() => _ownOpen = true);
      return;
    }
    if (brain == 'device' && !_deviceReady) {
      setState(() => _deviceOpen = true);
      return;
    }
    await port.choose(brain);
    HapticFeedback.selectionClick();
    await _changed();
  });

  Future<void> _prepareBuiltIn() => _run(() async {
    await port.device.prepareBuiltIn();
    await _refreshDevice(useIfReady: true);
  });

  Future<void> _downloadGemma() => _run(() async {
    final token = _hfToken.text.trim();
    final s = await port.device.downloadGemma(
      wifiOnly: _wifiOnly,
      token: token.isEmpty ? null : token,
    );
    _hfToken.clear();
    if (mounted) setState(() => _gemma = s);
    if (s.ready) await _refreshDevice(useIfReady: true);
  });

  Future<void> _removeGemma() async {
    final ok = await showAdaptiveDialog<bool>(
      context: context,
      animationStyle: motionStyle(context),
      builder: (c) => AlertDialog.adaptive(
        content: Text(c.tf(w.gemmaRemoveAsk, {'name': GemmaModel.gemma4E2B.name})),
        actions: [
          adaptiveAction(c, () => Navigator.pop(c, false), c.t(w.cancel)),
          adaptiveAction(
            c,
            () => Navigator.pop(c, true),
            c.tf(w.gemmaRemove, {'name': GemmaModel.gemma4E2B.name}),
          ),
        ],
      ),
    );
    if (ok != true) return;
    await _run(() async {
      final s = await port.device.removeGemma();
      if (mounted) {
        setState(() {
          _gemma = s;
          if (s.keptBy.isNotEmpty) {
            _note = w.gemmaKept;
            _noteArgs = {'apps': _appNames(s.keptBy)};
          }
        });
      }
      await _refreshDevice();
      if (!_deviceReady && _brain == 'device') {
        await port.choose('dutiva');
        await _changed();
      }
      HapticFeedback.mediumImpact();
    });
  }

  /// The shared-store switch (ADR-0030): this app stops offering and
  /// reading its peers' model files.
  Future<void> _setSharing(bool on) => _run(() async {
    final s = await port.device.setModelsSharing(on);
    if (mounted) {
      setState(() {
        _sharing = s.sharing;
        _gemma = s;
      });
    }
    HapticFeedback.selectionClick();
  });

  /// Other Dutiva apps listing the file, by name for the screen.
  String _appNames(List<String> apps) => apps.map(GemmaState.productName).join(', ');

  String? get _typedKey => _key.text.trim().isEmpty ? null : _key.text.trim();

  /// Tries the usual local addresses, then the one typed.
  Future<void> _find() async {
    setState(() {
      _finding = true;
      _error = null;
      _note = null;
      _found = const [];
    });
    final typed = _url.text.trim();
    final tries = [if (typed.isNotEmpty) typed, ...port.suggestions.where((s) => s != typed)];
    Object? refusal;
    for (final address in tries) {
      try {
        final names = await port.probe(address, _typedKey);
        if (names.isEmpty) continue;
        if (!mounted) return;
        setState(() {
          _url.text = address;
          _found = names;
          if (!names.contains(_model.text.trim())) _model.text = names.first;
          _note = w.ownFound;
          _noteArgs = {'model': names.first, 'address': address};
        });
        refusal = null;
        break;
      } on Object catch (e) {
        if (address == typed) refusal = e;
      }
    }
    if (!mounted) return;
    setState(() {
      _finding = false;
      if (_found.isEmpty) {
        if (refusal != null) {
          _error = widget.errorWords(refusal);
        } else {
          _note = w.ownNoneFound;
        }
      }
    });
  }

  Future<void> _save() => _run(() async {
    if (_url.text.trim().isEmpty || _model.text.trim().isEmpty) return;
    await port.saveOwn(_url.text, _model.text, _typedKey);
    _key.clear();
    HapticFeedback.mediumImpact();
    await _changed();
    setState(() => _note = w.ownSaved);
  });

  Future<void> _forget() async {
    var forgetTalks = false;
    if (widget.askForget case final ask?) {
      final answer = await ask(context);
      if (answer == null) return;
      forgetTalks = answer;
    }
    await _forgetNow(forgetTalks);
  }

  Future<void> _forgetNow(bool forgetTalks) => _run(() async {
    await port.forgetOwn(forgetTalks: forgetTalks);
    _url.clear();
    _model.clear();
    _key.clear();
    HapticFeedback.mediumImpact();
    setState(() => _found = const []);
    await _changed();
  });

  String _mb(int bytes) =>
      context.tf(MemoryModelText.megabytes, {'n': (bytes / 1e6).round().toString()});

  void _downloadEmbeddings() {
    final embeddings = port.device.embeddings;
    setState(() => _embeddings = const EmbeddingModelState(state: 'downloading'));
    embeddings
        .download(wifiOnly: _embeddingWifiOnly)
        .listen(
          (state) async {
            if (!mounted) return;
            setState(() => _embeddings = state);
            if (state.ready && !port.embeddingsReady()) {
              final bytes = await embeddings.bytes();
              if (bytes != null) await port.installEmbeddings(bytes);
            }
          },
          onError: (Object _) {
            if (mounted) {
              setState(
                () => _embeddings = EmbeddingModelState(
                  state: 'failed',
                  total: blinkEmbeddingBytesTotal,
                  why: 'download',
                ),
              );
            }
          },
        );
  }

  Future<void> _removeEmbeddings() => _run(() async {
    final state = await port.device.embeddings.remove();
    if (mounted) setState(() => _embeddings = state);
  });

  List<Widget> _embeddingSection(BuildContext context, TextStyle quiet) {
    final e = _embeddings;
    if (e.state == 'unsupported') return const [];
    final percent = e.total == 0 ? 0 : ((e.done / e.total) * 100).round();
    return [
      const SizedBox(height: Space.xl),
      Text(context.t(MemoryModelText.title), style: Theme.of(context).textTheme.titleMedium),
      const SizedBox(height: Space.sm),
      Text(context.t(MemoryModelText.body), style: quiet),
      const SizedBox(height: Space.md),
      if (e.ready)
        Text(context.t(MemoryModelText.ready), key: const ValueKey('memory-model-ready'))
      else if (e.moving) ...[
        Text(
          e.state == 'checking'
              ? context.t(MemoryModelText.checking)
              : context.tf(MemoryModelText.downloading, {'percent': '$percent'}),
          style: quiet,
        ),
        const SizedBox(height: Space.sm),
        LinearProgressIndicator(
          key: const ValueKey('memory-model-progress'),
          value: e.state == 'downloading' && e.total > 0 ? e.done / e.total : null,
        ),
      ] else ...[
        if (e.state == 'failed')
          Padding(
            padding: const EdgeInsets.only(bottom: Space.sm),
            child: Text(
              context.t(MemoryModelText.failed),
              key: const ValueKey('memory-model-failed'),
              style: TextStyle(color: Theme.of(context).colorScheme.error),
            ),
          ),
        if (port.device.wifiChoice)
          SwitchListTile.adaptive(
            key: const ValueKey('memory-model-wifi'),
            contentPadding: EdgeInsets.zero,
            value: _embeddingWifiOnly,
            onChanged: (v) {
              HapticFeedback.selectionClick();
              setState(() => _embeddingWifiOnly = v);
            },
            title: Text(context.t(w.gemmaWifiOnly)),
          ),
        FilledButton(
          key: const ValueKey('memory-model-download'),
          onPressed: _busy ? null : _downloadEmbeddings,
          child: Text(
            context.tf(MemoryModelText.download, {'size': _mb(blinkEmbeddingBytesTotal)}),
          ),
        ),
      ],
      if (e.ready)
        Align(
          alignment: AlignmentDirectional.centerStart,
          child: TextButton(
            key: const ValueKey('memory-model-remove'),
            onPressed: _busy ? null : _removeEmbeddings,
            child: Text(context.t(MemoryModelText.remove)),
          ),
        ),
    ];
  }

  String _gb(int bytes) => context.tf(w.gigabytes, {'n': _decimal(bytes / 1e9)});

  String _decimal(double v) {
    final s = v.toStringAsFixed(1);
    return context.isFrench ? s.replaceAll('.', ',') : s;
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final quiet = TextStyle(color: scheme.onSurfaceVariant, height: 1.4);
    final offers = _device.offers;
    Widget choice(String value, Msg title, Msg hint, IconData icon, {bool enabled = true}) =>
        ListTile(
          key: ValueKey('brain-$value'),
          minTileHeight: 72,
          enabled: enabled && !_busy,
          leading: Icon(icon, color: enabled ? scheme.primary : scheme.outline),
          title: Text(context.t(title)),
          subtitle: Text(context.t(hint), style: TextStyle(color: scheme.onSurfaceVariant)),
          trailing: _brain == value ? Icon(LucideIcons.check, color: scheme.primary) : null,
          selected: _brain == value,
          onTap: () => _choose(value),
        );
    return Scaffold(
      appBar: AppBar(title: Text(context.t(w.title))),
      body: SafeArea(
        // On a computer the wheel scrolls the page from its margins too.
        child: MarginWheel(
          child: Align(
            alignment: Alignment.topCenter,
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 640),
              child: ListView(
                padding: const EdgeInsets.all(Space.lg),
                children: [
                  Text(context.t(w.intro), style: quiet),
                  const SizedBox(height: Space.lg),
                  Card(
                    clipBehavior: Clip.antiAlias,
                    child: Column(
                      children: [
                        choice(
                          'dutiva',
                          w.dutiva,
                          _cloud ? w.dutivaHint : ConversationText.cloudOff,
                          LucideIcons.cloud,
                          enabled: _cloud,
                        ),
                        const Divider(height: 1),
                        choice(
                          'device',
                          w.device,
                          offers ? w.deviceHint : w.deviceNone,
                          LucideIcons.smartphone,
                          enabled: offers,
                        ),
                        const Divider(height: 1),
                        choice('own', w.own, w.ownHint, LucideIcons.server),
                      ],
                    ),
                  ),
                  const SizedBox(height: Space.md),
                  Text(context.t(w.keptHere), style: quiet),
                  if (offers)
                    SwitchListTile.adaptive(
                      key: const ValueKey('device-share-models'),
                      contentPadding: EdgeInsets.zero,
                      value: _sharing,
                      onChanged: _busy ? null : _setSharing,
                      title: Text(context.t(w.shareModels)),
                      subtitle: Text(context.t(w.shareModelsHint), style: quiet),
                    ),
                  ..._embeddingSection(context, quiet),
                  if ((_deviceOpen || _brain == 'device') && offers)
                    ..._deviceSection(context, quiet),
                  if (_ownOpen || _own != null) ..._ownSection(context, quiet),
                  if (_note != null) ...[
                    const SizedBox(height: Space.md),
                    Text(
                      context.tf(_note!, _noteArgs),
                      key: const ValueKey('thinks-note'),
                      style: quiet,
                    ),
                  ],
                  if (_error != null) ...[
                    const SizedBox(height: Space.md),
                    Text(
                      context.t(_error!),
                      key: const ValueKey('thinks-error'),
                      style: TextStyle(color: scheme.error),
                    ),
                  ],
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  List<Widget> _deviceSection(BuildContext context, TextStyle quiet) {
    final name = _device.builtInName;
    final gemma = GemmaModel.gemma4E2B.name;
    final g = _gemma;
    final rows = <Widget>[
      if (_device.builtIn == 'available')
        Text(
          context.tf(w.builtInReady, {'name': name}),
          key: const ValueKey('device-builtin-ready'),
        )
      else if (_device.builtIn == 'downloading')
        Text(context.tf(w.builtInGetting, {'name': name}), style: quiet)
      else if (_device.builtIn == 'downloadable')
        OutlinedButton(
          key: const ValueKey('device-builtin-get'),
          onPressed: _busy ? null : _prepareBuiltIn,
          child: Text(context.tf(w.builtInGet, {'name': name})),
        ),
      if (_device.gemma && _device.builtIn != 'available') ...[
        if (_device.builtIn != 'unavailable') const SizedBox(height: Space.lg),
        if (g.ready) ...[
          Text(
            g.apps.isEmpty
                ? context.tf(w.gemmaReady, {'name': gemma})
                : context.tf(w.gemmaShared, {
                    'name': gemma,
                    'size': _gb(port.device.gemmaBytes),
                    'apps': _appNames(g.apps),
                  }),
            key: const ValueKey('device-gemma-ready'),
          ),
          Align(
            alignment: AlignmentDirectional.centerStart,
            child: TextButton(
              key: const ValueKey('device-gemma-remove'),
              onPressed: _busy ? null : _removeGemma,
              child: Text(context.tf(w.gemmaRemove, {'name': gemma})),
            ),
          ),
        ] else if (g.moving) ...[
          Text(
            context.tf(
              switch (g.state) {
                'waiting' => w.gemmaWaiting,
                'checking' => w.gemmaChecking,
                _ => w.gemmaDownloading,
              },
              {'done': _gb(g.done), 'total': _gb(g.total == 0 ? port.device.gemmaBytes : g.total)},
            ),
            style: quiet,
          ),
          const SizedBox(height: Space.sm),
          LinearProgressIndicator(
            key: const ValueKey('device-gemma-progress'),
            value: g.total > 0 && g.state == 'downloading' ? g.done / g.total : null,
          ),
          Align(
            alignment: AlignmentDirectional.centerStart,
            child: TextButton(
              key: const ValueKey('device-gemma-stop'),
              onPressed: _busy
                  ? null
                  : () => _run(() async {
                      final s = await port.device.removeGemma();
                      if (mounted) setState(() => _gemma = s);
                    }),
              child: Text(context.t(w.gemmaStop)),
            ),
          ),
        ] else if (g.state == 'unsupported' && (g.why == 'memory' || g.why == 'room'))
          Text(
            context.tf(g.why == 'memory' ? w.gemmaNoMemory : w.gemmaNoRoom, {'name': gemma}),
            style: quiet,
          )
        else ...[
          Text(context.tf(w.gemmaIntro, {'name': gemma}), style: quiet),
          if (g.state == 'failed') ...[
            const SizedBox(height: Space.sm),
            Text(
              context.t(g.why == 'needs_access' ? w.gemmaNeedsAccess : w.gemmaFailed),
              key: const ValueKey('device-gemma-failed'),
              style: TextStyle(color: Theme.of(context).colorScheme.error),
            ),
          ],
          if (port.device.wifiChoice)
            SwitchListTile.adaptive(
              key: const ValueKey('device-gemma-wifi'),
              contentPadding: EdgeInsets.zero,
              value: _wifiOnly,
              onChanged: (v) {
                HapticFeedback.selectionClick();
                setState(() => _wifiOnly = v);
              },
              title: Text(context.t(w.gemmaWifiOnly)),
            ),
          const SizedBox(height: Space.sm),
          FilledButton(
            key: const ValueKey('device-gemma-get'),
            onPressed: _busy ? null : _downloadGemma,
            child: Text(
              context.tf(w.gemmaGet, {'name': gemma, 'size': _gb(port.device.gemmaBytes)}),
            ),
          ),
          ExpansionTile(
            expansionAnimationStyle: motionStyle(context),
            key: const ValueKey('device-gemma-advanced'),
            tilePadding: EdgeInsets.zero,
            title: Text(context.t(w.advanced)),
            children: [
              TextField(
                key: const ValueKey('device-gemma-token'),
                controller: _hfToken,
                obscureText: true,
                autocorrect: false,
                enableSuggestions: false,
                decoration: InputDecoration(
                  labelText: context.t(w.gemmaToken),
                  helperText: context.t(w.gemmaTokenHint),
                  helperMaxLines: 3,
                ),
              ),
              const SizedBox(height: Space.md),
            ],
          ),
        ],
      ],
    ];
    return [
      const SizedBox(height: Space.xl),
      Text(context.t(w.deviceTitle), style: Theme.of(context).textTheme.titleMedium),
      const SizedBox(height: Space.md),
      ...rows,
    ];
  }

  List<Widget> _ownSection(BuildContext context, TextStyle quiet) {
    final own = _own;
    final cloud = port.isCloud(_url.text);
    return [
      const SizedBox(height: Space.xl),
      Text(context.t(w.ownTitle), style: Theme.of(context).textTheme.titleMedium),
      const SizedBox(height: Space.sm),
      Text(context.t(w.ownIntro), style: quiet),
      const SizedBox(height: Space.md),
      Align(
        alignment: AlignmentDirectional.centerStart,
        child: OutlinedButton.icon(
          key: const ValueKey('own-find'),
          onPressed: _busy || _finding ? null : _find,
          icon: _finding
              ? const SizedBox.square(
                  dimension: 16,
                  child: CircularProgressIndicator.adaptive(strokeWidth: 2),
                )
              : const Icon(LucideIcons.search),
          label: Text(context.t(_finding ? w.ownFinding : w.ownFind)),
        ),
      ),
      if (_found.isNotEmpty) ...[
        const SizedBox(height: Space.sm),
        Wrap(
          spacing: Space.xs,
          runSpacing: Space.xs,
          children: [
            for (final name in _found)
              ChoiceChip(
                key: ValueKey('found-$name'),
                label: Text(name),
                selected: _model.text.trim() == name,
                onSelected: (_) => setState(() => _model.text = name),
              ),
          ],
        ),
      ],
      ExpansionTile(
        expansionAnimationStyle: motionStyle(context),
        key: const ValueKey('own-advanced'),
        tilePadding: EdgeInsets.zero,
        initiallyExpanded: own != null && !_found.contains(own.model),
        title: Text(context.t(w.advanced)),
        children: [
          TextField(
            key: const ValueKey('own-url'),
            controller: _url,
            enabled: !_busy,
            keyboardType: TextInputType.url,
            autocorrect: false,
            decoration: InputDecoration(
              labelText: context.t(w.ownAddress),
              hintText: context.t(w.ownAddressHint),
            ),
          ),
          const SizedBox(height: Space.md),
          TextField(
            key: const ValueKey('own-key'),
            controller: _key,
            enabled: !_busy,
            obscureText: true,
            autocorrect: false,
            enableSuggestions: false,
            decoration: InputDecoration(
              labelText: context.t(w.ownKey),
              helperText: own?.hasKey ?? false ? context.t(w.ownKeyKept) : null,
              helperMaxLines: 2,
            ),
          ),
          const SizedBox(height: Space.md),
          TextField(
            key: const ValueKey('own-model'),
            controller: _model,
            enabled: !_busy,
            autocorrect: false,
            decoration: InputDecoration(labelText: context.t(w.ownModel)),
          ),
          const SizedBox(height: Space.md),
        ],
      ),
      const SizedBox(height: Space.sm),
      Text(
        context.t(cloud ? w.ownCloudNote : w.ownLocalNote),
        key: ValueKey(cloud ? 'own-note-cloud' : 'own-note-local'),
        style: quiet,
      ),
      const SizedBox(height: Space.lg),
      FilledButton(
        key: const ValueKey('own-save'),
        onPressed: _busy || _url.text.trim().isEmpty ? null : _save,
        child: Text(context.t(w.ownSave)),
      ),
      if (own != null)
        TextButton(
          key: const ValueKey('own-forget'),
          onPressed: _busy ? null : _forget,
          child: Text(context.t(w.ownForget)),
        ),
    ];
  }
}

/// A dialog's action in the platform's own style.
Widget adaptiveAction(BuildContext context, VoidCallback onPressed, String label) =>
    switch (Theme.of(context).platform) {
      TargetPlatform.iOS ||
      TargetPlatform.macOS => CupertinoDialogAction(onPressed: onPressed, child: Text(label)),
      _ => TextButton(onPressed: onPressed, child: Text(label)),
    };
