// Where Dutiva's Advisor runs (ADR-0020): the server's model providers and
// routes, as the web's Settings, AI models section shows them. Dutiva
// staff only: the routes serve every organization, so the link shows only
// for staff and the core asks the server again before every change. All
// online; nothing is kept on the device.

import 'package:dutiva_design/hr.dart';
import 'package:dutiva_l10n/dutiva_l10n.dart';
import 'package:dutiva_l10n/hr.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:material_ui/material_ui.dart';

import 'adaptive.dart';
import 'core_port.dart';
import 'screens.dart';
import 'sign_in.dart' show FormError;
import 'workspace.dart';

/// The words for a refused change, by the core's code.
Msg modelsFailure(Failure f) => switch (f.code) {
  'bad_address' => HrModels.badAddress,
  'bad_secret_name' => HrModels.badSecret,
  'blank_name' => HrModels.blankName,
  'blank_model' => HrModels.blankModel,
  'not_allowed' => HrAccess.ruleNotAllowed,
  _ => HrModels.failed,
};

Msg _modality(String m) => switch (m) {
  'image' => HrModels.images,
  'document' => HrModels.documents,
  _ => HrModels.text,
};

/// What a route or provider accepts, as chips; text always.
class _Accepts extends StatelessWidget {
  const _Accepts({required this.value, required this.onChanged, this.prefix = ''});
  final Set<String> value;
  final ValueChanged<Set<String>> onChanged;
  final String prefix;

  @override
  Widget build(BuildContext context) => Wrap(
    spacing: Space.sm,
    children: [
      for (final m in const ['text', 'image', 'document'])
        FilterChip(
          key: ValueKey('$prefix$m'),
          label: Text(context.t(_modality(m))),
          selected: m == 'text' || value.contains(m),
          onSelected: m == 'text'
              ? null
              : (on) => onChanged(on ? {...value, m} : ({...value}..remove(m))),
        ),
    ],
  );
}

/// The staff's link from Settings: shown only once the server says so.
class ModelsLink extends StatefulWidget {
  const ModelsLink({super.key, required this.workspace});
  final Workspace workspace;

  @override
  State<ModelsLink> createState() => _ModelsLinkState();
}

class _ModelsLinkState extends State<ModelsLink> {
  late final Future<bool> _staff = widget.workspace.core.isStaff().catchError((Object _) => false);

  @override
  Widget build(BuildContext context) => FutureBuilder<bool>(
    future: _staff,
    builder: (context, snap) => snap.data != true
        ? const SizedBox.shrink()
        : ListTile(
            key: const ValueKey('open-models'),
            contentPadding: EdgeInsets.zero,
            leading: const Icon(LucideIcons.cpu),
            title: Text(context.t(HrModels.title)),
            trailing: Icon(LucideIcons.chevronRight, color: DutivaTokens.of(context).text3),
            onTap: () => Navigator.of(context).push(
              MaterialPageRoute<void>(builder: (_) => ModelsScreen(core: widget.workspace.core)),
            ),
          ),
  );
}

class ModelsScreen extends StatefulWidget {
  const ModelsScreen({super.key, required this.core});
  final CorePort core;

  @override
  State<ModelsScreen> createState() => _ModelsScreenState();
}

class _ModelsScreenState extends State<ModelsScreen> {
  List<HrModelProvider>? _providers;
  List<HrModelRoute> _routes = const [];
  Msg? _error;
  Msg? _done;
  // Where the last change was asked for: its words show right there.
  String _at = '';
  bool _busy = false;
  // What a test of each provider found: reachable, and how many models.
  final _probed = <String, (bool, int)>{};

  // Registering a provider.
  final _name = TextEditingController();
  final _url = TextEditingController();
  final _secret = TextEditingController();
  Set<String> _accepts = const {};

  // Pointing a route: each route's choices.
  final _routeProvider = <String, String?>{};
  final _routeModel = <String, TextEditingController>{};
  final _routeAccepts = <String, Set<String>>{};

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    for (final c in [_name, _url, _secret, ..._routeModel.values]) {
      c.dispose();
    }
    super.dispose();
  }

  Future<void> _load() async {
    try {
      final p = await widget.core.modelProviders();
      final r = await widget.core.modelRoutes();
      if (!mounted) return;
      setState(() {
        _providers = p;
        _routes = r;
        for (final route in r) {
          _routeProvider[route.id] = route.providerId;
          _routeModel.putIfAbsent(route.id, TextEditingController.new).text = route.modelName;
          _routeAccepts[route.id] = route.modalities.toSet();
        }
      });
    } on Failure catch (f) {
      if (mounted) setState(() => _error = modelsFailure(f));
    }
  }

  Future<void> _run(String at, Future<void> Function() change, Msg done) async {
    setState(() {
      _at = at;
      _busy = true;
      _error = null;
      _done = null;
    });
    try {
      await change();
      Feel.commit();
      await _load();
      if (mounted) setState(() => _done = done);
    } on Failure catch (f) {
      if (mounted) setState(() => _error = modelsFailure(f));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _probe(HrModelProvider p) async {
    final url = p.baseUrl;
    if (url == null) return;
    (bool, int) found;
    try {
      found = (true, (await widget.core.advisorOwnProbe(url, null)).length);
    } on Failure {
      found = (false, 0);
    }
    if (mounted) setState(() => _probed[p.id] = found);
  }

  @override
  Widget build(BuildContext context) {
    final t = DutivaTokens.of(context);
    final providers = _providers;
    return Scaffold(
      appBar: AppBar(title: Text(context.t(HrModels.title))),
      body: SafeArea(
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 720),
            child: ListView(
              keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
              padding: const EdgeInsets.all(Space.lg),
              children: [
                Quiet(context.t(HrModels.staffNote)),
                const SizedBox(height: Space.md),
                _said(context, ''),
                if (providers == null && _error == null)
                  const Center(child: CircularProgressIndicator.adaptive()),
                if (providers != null) ...[
                  HrCard(
                    title: context.t(HrModels.routes),
                    children: [
                      Quiet(context.t(HrModels.routesNote)),
                      if (_routes.isEmpty) Quiet(context.t(HrModels.routesMissing)),
                      for (final r in _routes) _route(context, r, providers),
                    ],
                  ),
                  HrCard(
                    title: context.t(HrModels.providers),
                    children: [
                      Quiet(context.t(HrModels.providersNote)),
                      if (providers.isEmpty) Quiet(context.t(HrModels.providersEmpty)),
                      _said(context, 'providers'),
                      for (final p in providers)
                        ListTile(
                          key: ValueKey('provider-${p.name}'),
                          contentPadding: EdgeInsets.zero,
                          title: Text(p.name),
                          subtitle: Text(
                            [
                              p.baseUrl ?? '—',
                              context.t(p.secretName == null ? HrModels.keyless : HrModels.keyed),
                              context.t(p.active ? HrModels.active : HrModels.inactive),
                              if (_probed[p.id] case (final ok, final n))
                                ok
                                    ? context.tf(HrModels.probeOk, {'count': '$n'})
                                    : context.t(HrModels.probeFail),
                            ].join(' · '),
                            style: TextStyle(color: t.text2),
                          ),
                          trailing: Wrap(
                            spacing: Space.xs,
                            children: [
                              if (p.baseUrl != null)
                                TextButton(
                                  onPressed: _busy ? null : () => _probe(p),
                                  child: Text(context.t(HrModels.probe)),
                                ),
                              TextButton(
                                key: ValueKey('provider-toggle-${p.name}'),
                                onPressed: _busy
                                    ? null
                                    : () => _run(
                                        'providers',
                                        () => widget.core.setModelProviderActive(p.id, !p.active),
                                        p.active ? HrModels.inactive : HrModels.active,
                                      ),
                                child: Text(
                                  context.t(p.active ? HrModels.deactivate : HrModels.activate),
                                ),
                              ),
                            ],
                          ),
                        ),
                    ],
                  ),
                  HrCard(
                    title: context.t(HrModels.register),
                    children: [
                      TextField(
                        key: const ValueKey('provider-name'),
                        controller: _name,
                        decoration: InputDecoration(
                          labelText: context.t(HrModels.name),
                          hintText: context.t(HrModels.namePlaceholder),
                        ),
                      ),
                      const SizedBox(height: Space.md),
                      TextField(
                        key: const ValueKey('provider-url'),
                        controller: _url,
                        keyboardType: TextInputType.url,
                        autocorrect: false,
                        decoration: InputDecoration(
                          labelText: context.t(HrModels.url),
                          hintText: context.t(HrModels.urlPlaceholder),
                        ),
                      ),
                      const SizedBox(height: Space.md),
                      TextField(
                        key: const ValueKey('provider-secret'),
                        controller: _secret,
                        autocorrect: false,
                        decoration: InputDecoration(
                          labelText: context.t(HrModels.secret),
                          hintText: 'LOCAL_LLM_API_KEY',
                          helperText: context.t(HrModels.secretNote),
                          helperMaxLines: 3,
                        ),
                      ),
                      const SizedBox(height: Space.md),
                      Text(context.t(HrModels.accepts)),
                      _Accepts(
                        prefix: 'new-',
                        value: _accepts,
                        onChanged: (v) => setState(() => _accepts = v),
                      ),
                      const SizedBox(height: Space.md),
                      FilledButton(
                        key: const ValueKey('provider-register'),
                        onPressed: _busy
                            ? null
                            : () => _run('register', () async {
                                await widget.core.registerModelProvider(
                                  _name.text,
                                  _url.text,
                                  _secret.text.trim().isEmpty ? null : _secret.text,
                                  _accepts.toList(),
                                );
                                _name.clear();
                                _url.clear();
                                _secret.clear();
                                _accepts = const {};
                              }, HrModels.registered),
                        child: Text(context.t(HrModels.registerSubmit)),
                      ),
                      _said(context, 'register'),
                    ],
                  ),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }

  /// What the last change said, where it was asked for.
  Widget _said(BuildContext context, String at) {
    if (_at != at) return const SizedBox.shrink();
    if (_error case final e?) return FormError(context.t(e));
    if (_done case final d?) {
      return Padding(
        padding: const EdgeInsets.only(top: Space.sm),
        child: Semantics(liveRegion: true, child: Text(context.t(d))),
      );
    }
    return const SizedBox.shrink();
  }

  Widget _route(BuildContext context, HrModelRoute r, List<HrModelProvider> providers) {
    final current = providers.where((p) => p.id == r.providerId).firstOrNull;
    final chosen = _routeProvider[r.id];
    return Padding(
      padding: const EdgeInsets.only(top: Space.md),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(r.routeKey, style: Theme.of(context).textTheme.titleSmall),
          Quiet(
            '${context.t(HrModels.current)}: ${current?.name ?? '—'} · ${r.modelName} · '
            '${context.t(r.active ? HrModels.active : HrModels.inactive)}',
          ),
          const SizedBox(height: Space.sm),
          DropdownButtonFormField<String>(
            key: ValueKey('route-provider-${r.routeKey}'),
            initialValue: providers.any((p) => p.id == chosen) ? chosen : null,
            isExpanded: true,
            decoration: InputDecoration(labelText: context.t(HrModels.provider)),
            items: [for (final p in providers) DropdownMenuItem(value: p.id, child: Text(p.name))],
            onChanged: (v) => setState(() => _routeProvider[r.id] = v),
          ),
          const SizedBox(height: Space.md),
          TextField(
            key: ValueKey('route-model-${r.routeKey}'),
            controller: _routeModel[r.id],
            autocorrect: false,
            decoration: InputDecoration(
              labelText: context.t(HrModels.model),
              hintText: context.t(HrModels.modelPlaceholder),
            ),
          ),
          const SizedBox(height: Space.sm),
          _Accepts(
            prefix: '${r.routeKey}-',
            value: _routeAccepts[r.id] ?? const {},
            onChanged: (v) => setState(() => _routeAccepts[r.id] = v),
          ),
          const SizedBox(height: Space.sm),
          Align(
            alignment: Alignment.centerLeft,
            child: FilledButton(
              key: ValueKey('route-apply-${r.routeKey}'),
              onPressed: _busy || chosen == null
                  ? null
                  : () => _run(
                      'route-${r.id}',
                      () => widget.core.assignModelRoute(
                        r.id,
                        chosen,
                        _routeModel[r.id]!.text,
                        (_routeAccepts[r.id] ?? const {}).toList(),
                      ),
                      HrModels.saved,
                    ),
              child: Text(context.t(HrModels.apply)),
            ),
          ),
          _said(context, 'route-${r.id}'),
        ],
      ),
    );
  }
}
