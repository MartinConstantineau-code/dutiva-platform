// "Where Paige thinks" (ADR-0018, decision 8; ADR-0022, decision 5): the three
// choices for this device, the device's model (the platform's own, or Gemma
// downloaded on the member's say with its size shown first), and the
// member's own model with "Find it for me" and the address, model and key
// folded under Advanced. Plain words say whose model it is, what it sees,
// and that a crisis message goes to no model.

import 'package:dutiva_design/dutiva_design.dart';
import 'package:dutiva_l10n/dutiva_l10n.dart';
import 'package:dutiva_l10n/press.dart';
import 'package:material_ui/material_ui.dart';

import 'core_port.dart';
import 'device_model.dart';
import 'ui.dart';

String _size(int bytes, bool french) {
  final gb = (bytes / 1e9).toStringAsFixed(1);
  return french ? '${gb.replaceAll('.', ',')} Go' : '$gb GB';
}

class PaigeSettings extends StatefulWidget {
  const PaigeSettings({super.key, required this.core, required this.models});
  final CorePort core;
  final DeviceModels models;

  @override
  State<PaigeSettings> createState() => _PaigeSettingsState();
}

class _PaigeSettingsState extends State<PaigeSettings> {
  String _brain = 'dutiva';
  PressOwnModel? _own;
  String _builtIn = 'unavailable';
  String _builtInName = '';
  bool _gemmaHere = false;
  bool _gemmaReady = false;
  double? _progress;
  final _url = TextEditingController();
  final _model = TextEditingController();
  final _key = TextEditingController();
  List<String> _found = const [];
  Msg? _error;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _url.dispose();
    _model.dispose();
    _key.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    final brain = await widget.core.paigeBrain();
    final own = await widget.core.paigeOwnModel();
    final status = await widget.models.status();
    final ready = await widget.models.gemmaReady();
    if (!mounted) return;
    setState(() {
      _brain = brain;
      _own = own;
      _builtIn = status.builtIn;
      _builtInName = status.builtInName;
      _gemmaHere = status.gemma;
      _gemmaReady = ready;
      if (own != null) {
        _url.text = own.url;
        _model.text = own.model;
      }
    });
  }

  Future<void> _choose(String brain) async {
    try {
      await widget.core.setPaigeBrain(brain);
      Feel.selection();
      setState(() {
        _brain = brain;
        _error = null;
      });
    } on Failure {
      setState(() => _error = PressPaige.errOwn);
    }
  }

  Future<void> _find() async {
    try {
      final found = await widget.core.paigeOwnProbe(
        _url.text,
        _key.text.isEmpty ? null : _key.text,
      );
      setState(() {
        _found = found;
        _error = found.isEmpty ? PressPaige.nothingFound : null;
        if (found.isNotEmpty && _model.text.isEmpty) _model.text = found.first;
      });
    } on Failure catch (f) {
      setState(
        () => _error = f.code == 'bad_address' || f.code == 'not_private'
            ? PressPaige.badAddress
            : PressPaige.nothingFound,
      );
    }
  }

  Future<void> _keep() async {
    try {
      await widget.core.setPaigeOwnModel(
        _url.text,
        _model.text,
        _key.text.isEmpty ? null : _key.text,
      );
      _key.clear();
      Feel.commit();
      await _load();
      await _choose('own');
    } on Failure catch (f) {
      setState(
        () => _error = f.code == 'bad_address' || f.code == 'not_private'
            ? PressPaige.badAddress
            : PressPaige.errGeneric,
      );
    }
  }

  Future<void> _forgetOwn() async {
    await widget.core.clearPaigeOwnModel();
    _url.clear();
    _model.clear();
    await _load();
  }

  Future<void> _download() async {
    setState(() => _progress = 0);
    try {
      await for (final p in widget.models.downloadGemma()) {
        if (mounted) setState(() => _progress = p);
      }
    } finally {
      if (mounted) setState(() => _progress = null);
      await _load();
    }
  }

  Widget _choice(BuildContext context, String brain, Msg name, Msg note) => RadioListTile.adaptive(
    key: ValueKey('brain-$brain'),
    contentPadding: EdgeInsets.zero,
    value: brain,
    title: Text(context.t(name)),
    subtitle: Quiet(context.t(note)),
  );

  @override
  Widget build(BuildContext context) {
    final french = context.isFrench;
    final gemma = widget.models.gemma;
    final t = DutivaTokens.of(context);
    return Scaffold(
      appBar: AppBar(title: Text(context.t(PressPaige.thinksTitle))),
      body: SafeArea(
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 720),
            child: ListView(
              keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
              padding: const EdgeInsets.all(Space.lg),
              children: [
                Quiet(context.t(PressPaige.thinksIntro)),
                const SizedBox(height: Space.md),
                PressCard(
                  children: [
                    RadioGroup<String>(
                      groupValue: _brain,
                      onChanged: (v) => _choose(v!),
                      child: Column(
                        children: [
                          _choice(
                            context,
                            'dutiva',
                            PressPaige.brainDutiva,
                            PressPaige.brainDutivaNote,
                          ),
                          _choice(
                            context,
                            'device',
                            PressPaige.brainDevice,
                            PressPaige.brainDeviceNote,
                          ),
                          _choice(context, 'own', PressPaige.brainOwn, PressPaige.brainOwnNote),
                        ],
                      ),
                    ),
                    const SizedBox(height: Space.sm),
                    Quiet(context.t(PressPaige.safetyNote)),
                  ],
                ),
                if (_error != null) FormError(context.t(_error!)),
                PressCard(
                  title: context.t(PressPaige.brainDevice),
                  children: [
                    if (_builtIn == 'available')
                      Text(context.tf(PressPaige.deviceReady, {'name': _builtInName}))
                    else if (_gemmaReady)
                      Text(context.tf(PressPaige.deviceReady, {'name': gemma.name}))
                    else if (_builtIn != 'downloadable' && !_gemmaHere)
                      Quiet(context.t(PressPaige.deviceNone)),
                    if (_builtIn == 'downloadable')
                      TextButton(
                        onPressed: () async {
                          await widget.models.prepareBuiltIn();
                          await _load();
                        },
                        child: Text(context.tf(PressPaige.getBuiltIn, {'name': _builtInName})),
                      ),
                    if (_gemmaHere && !_gemmaReady && _builtIn != 'available')
                      _progress == null
                          ? TextButton(
                              key: const ValueKey('download-gemma'),
                              onPressed: _download,
                              child: Text(
                                context.tf(PressPaige.downloadGemma, {
                                  'name': gemma.name,
                                  'size': _size(gemma.deviceBytes, french),
                                }),
                              ),
                            )
                          : LinearProgressIndicator(value: _progress),
                    if (_gemmaReady)
                      TextButton(
                        onPressed: () async {
                          await widget.models.removeGemma();
                          await _load();
                        },
                        child: Text(context.tf(PressPaige.removeGemma, {'name': gemma.name})),
                      ),
                  ],
                ),
                PressCard(
                  title: context.t(PressPaige.brainOwn),
                  children: [
                    if (_own case final own?) ...[
                      Text('${own.model} · ${own.url}'),
                      if (own.cloud)
                        Text(context.t(PressPaige.cloudNote), style: TextStyle(color: t.warn)),
                      TextButton(
                        onPressed: _forgetOwn,
                        child: Text(context.t(PressPaige.forgetModel)),
                      ),
                    ],
                    ExpansionTile(
                      key: const ValueKey('own-advanced'),
                      tilePadding: EdgeInsets.zero,
                      title: Text(context.t(PressPaige.advanced)),
                      children: [
                        TextField(
                          key: const ValueKey('own-url'),
                          controller: _url,
                          keyboardType: TextInputType.url,
                          decoration: InputDecoration(labelText: context.t(PressPaige.address)),
                        ),
                        const SizedBox(height: Space.sm),
                        TextField(
                          key: const ValueKey('own-key'),
                          controller: _key,
                          obscureText: true,
                          decoration: InputDecoration(
                            labelText: context.t(PressPaige.key),
                            helperText: (_own?.hasKey ?? false)
                                ? context.t(PressPaige.keyKept)
                                : null,
                          ),
                        ),
                        const SizedBox(height: Space.sm),
                        Align(
                          alignment: Alignment.centerLeft,
                          child: TextButton(
                            key: const ValueKey('own-find'),
                            onPressed: _find,
                            child: Text(context.t(PressPaige.findIt)),
                          ),
                        ),
                        if (_found.isNotEmpty)
                          Wrap(
                            spacing: Space.sm,
                            children: [
                              for (final m in _found)
                                ChoiceChip(
                                  label: Text(m),
                                  selected: _model.text == m,
                                  onSelected: (_) => setState(() => _model.text = m),
                                ),
                            ],
                          ),
                        TextField(
                          key: const ValueKey('own-model'),
                          controller: _model,
                          decoration: InputDecoration(labelText: context.t(PressPaige.modelName)),
                        ),
                        const SizedBox(height: Space.md),
                        Align(
                          alignment: Alignment.centerLeft,
                          child: FilledButton(
                            key: const ValueKey('own-keep'),
                            onPressed: _keep,
                            child: Text(context.t(PressPaige.keep)),
                          ),
                        ),
                        const SizedBox(height: Space.md),
                      ],
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
