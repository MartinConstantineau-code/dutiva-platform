// Setting up a model of the member's own (ADR-0012), step by step: install
// a model app, let the app find it, choose one of its models, try it, use
// it. "Find it for me" asks the usual addresses (the core's
// `LOCAL_MODEL_SUGGESTIONS`) in turn. The address, an access token and the
// model's name sit folded under "Advanced", for a model elsewhere at home;
// the address is checked by the core as it is typed (`private_endpoint`):
// only this computer or the home network. On the web, Advanced also says
// how a model app lets the site in.

import 'dart:async';

import 'package:dutiva_bridge/dutiva_bridge.dart';
import 'package:dutiva_design/wellness.dart';
import 'package:dutiva_l10n/dutiva_l10n.dart';
import 'package:dutiva_l10n/wellness.dart';
import 'package:material_ui/material_ui.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import 'adaptive.dart';
import 'core_port.dart';
import 'failures.dart';
import 'mira_data_screen.dart';
import 'vault.dart';

/// A model's failure, in plain words.
Msg localModelFailure(Failure f) => switch ((f.kind, f.code)) {
  (FailureKind.rejected, 'not_private') => WellnessMind.errNotPrivate,
  (FailureKind.rejected, 'bad_address') => WellnessMind.errBadAddress,
  (FailureKind.rejected, 'needs_token') => WellnessMind.errNeedsToken,
  (FailureKind.rejected, 'no_local_model') => WellnessMind.errNoModel,
  (FailureKind.offline, _) => WellnessMind.errOffline,
  (FailureKind.invalidMessage, _) => WellnessMind.errModelName,
  _ => failureMessage(f),
};

/// What "Find it for me" came back with.
enum _Found { none, models, empty, token }

class LocalModelSetupScreen extends StatefulWidget {
  const LocalModelSetupScreen({
    super.key,
    required this.vault,
    this.openLink = openOutside,
    this.web = false,
  });
  final Vault vault;
  final OpenLink openLink;

  /// The browser's own help shows (the web app).
  final bool web;

  @override
  State<LocalModelSetupScreen> createState() => _LocalModelSetupScreenState();
}

class _LocalModelSetupScreenState extends State<LocalModelSetupScreen> {
  final _address = TextEditingController();
  final _token = TextEditingController();
  final _name = TextEditingController();
  bool _showToken = false;
  bool _hasToken = false;

  /// The address being typed, as the core reads it (null when it isn't
  /// one), and why not.
  Msg? _addressError;

  bool _finding = false;
  _Found? _found;

  /// Where the models were found.
  String? _foundAt;
  List<String> _models = const [];
  String? _model;

  bool _trying = false;
  bool _tried = false;
  bool _using = false;
  Msg? _error;

  @override
  void initState() {
    super.initState();
    unawaited(_prefill());
  }

  /// A model already kept: its address and name, ready to try again.
  Future<void> _prefill() async {
    try {
      final kept = await widget.vault.core.localModel();
      if (kept == null || !mounted) return;
      setState(() {
        _address.text = kept.url;
        _name.text = kept.model;
        _model = kept.model;
        _models = [kept.model];
        _hasToken = kept.hasToken;
      });
    } on Failure {
      // Nothing kept to show: the steps start empty.
    }
  }

  @override
  void dispose() {
    _address.dispose();
    _token.dispose();
    _name.dispose();
    super.dispose();
  }

  CorePort get _core => widget.vault.core;

  String? get _tokenOrNull => _token.text.trim().isEmpty ? null : _token.text.trim();

  void _addressChanged(String text) {
    Msg? error;
    if (text.trim().isNotEmpty) {
      try {
        _core.localModelAddress(text);
      } on Failure catch (f) {
        error = localModelFailure(f);
      }
    }
    setState(() {
      _addressError = error;
      _tried = false;
    });
  }

  /// Asks the usual addresses in turn; the first that answers with models
  /// wins. One that wants a token is said so.
  Future<void> _find() async {
    setState(() {
      _finding = true;
      _found = null;
      _error = null;
    });
    var found = _Found.none;
    String? at;
    var models = const <String>[];
    for (final url in _core.localModelSuggestions()) {
      try {
        final got = await _core.localModelProbe(url, token: _tokenOrNull);
        at = url;
        models = got;
        found = got.isEmpty ? _Found.empty : _Found.models;
        if (got.isNotEmpty) break;
      } on Failure catch (f) {
        if (f.kind == FailureKind.rejected && f.code == 'needs_token') {
          found = _Found.token;
          at = url;
          break;
        }
        // Nothing there: the next address.
      }
    }
    if (!mounted) return;
    if (found != _Found.none) Feel.selection();
    setState(() {
      _finding = false;
      _found = found;
      _foundAt = at;
      if (at != null) {
        _address.text = at;
        _addressError = null;
      }
      _take(models);
    });
  }

  /// The models offered, the first chosen when none is yet.
  void _take(List<String> models) {
    _models = models;
    if (_model == null || !models.contains(_model)) {
      _model = models.firstOrNull;
      _name.text = _model ?? '';
    }
    _tried = false;
  }

  /// Advanced's own look: the address as typed.
  Future<void> _lookHere() async {
    final url = _address.text.trim();
    if (url.isEmpty || _addressError != null) return;
    setState(() {
      _finding = true;
      _error = null;
    });
    try {
      final got = await _core.localModelProbe(url, token: _tokenOrNull);
      if (!mounted) return;
      setState(() {
        _found = got.isEmpty ? _Found.empty : _Found.models;
        _foundAt = url;
        _take(got);
      });
    } on Failure catch (f) {
      if (mounted) setState(() => _error = localModelFailure(f));
    } finally {
      if (mounted) setState(() => _finding = false);
    }
  }

  /// Keeps the model, then asks its server once more: it answered.
  Future<void> _try() async {
    final url = _address.text.trim();
    final model = (_model ?? _name.text).trim();
    if (url.isEmpty) {
      setState(() => _error = WellnessMind.errOffline);
      return;
    }
    if (model.isEmpty) {
      setState(() => _error = WellnessMind.errNoModel);
      return;
    }
    setState(() {
      _trying = true;
      _error = null;
    });
    try {
      await _core.setLocalModel(url, model, token: _tokenOrNull);
      final offered = await _core.localModelProbe(url);
      if (!mounted) return;
      if (offered.isNotEmpty && !offered.contains(model)) {
        setState(() => _error = WellnessMind.errModelName);
        return;
      }
      Feel.selection();
      setState(() => _tried = true);
    } on Failure catch (f) {
      if (mounted) setState(() => _error = localModelFailure(f));
    } finally {
      if (mounted) setState(() => _trying = false);
    }
  }

  Future<void> _use() async {
    setState(() {
      _using = true;
      _error = null;
    });
    try {
      await _core.setMiraBrain('local');
      Feel.commit();
      await widget.vault.mira.brainChanged();
      if (!mounted) return;
      unawaited(widget.vault.loadGreeting(context.isFrench ? 'fr' : 'en'));
      Navigator.of(context).pop(true);
    } on Failure catch (f) {
      if (mounted) setState(() => _error = localModelFailure(f));
    } finally {
      if (mounted) setState(() => _using = false);
    }
  }

  Msg _foundLine() {
    final at = _foundAt ?? '';
    if (at.endsWith(':11434')) return WellnessMind.foundOllama;
    if (at.endsWith(':1234')) return WellnessMind.foundLmStudio;
    return WellnessMind.foundOther;
  }

  @override
  Widget build(BuildContext context) {
    final t = WellnessTokens.of(context);
    final body = TextStyle(color: t.text2, height: 1.5);
    final host = Uri.tryParse(_foundAt ?? '')?.host ?? '';
    final working = _finding || _trying || _using;
    return Scaffold(
      appBar: AppBar(title: Text(context.t(WellnessMind.localTitle))),
      body: SafeArea(
        child: Align(
          alignment: Alignment.topCenter,
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: wellnessReadingColumn),
            child: ListView(
              padding: const EdgeInsets.all(WellnessSpace.lg),
              children: [
                Text(context.t(WellnessMind.setupIntro), style: body.copyWith(height: 1.6)),
                const SizedBox(height: WellnessSpace.lg),
                _Step(
                  title: context.t(WellnessMind.step1Title),
                  children: [
                    Text(context.t(WellnessMind.step1Body), style: body),
                    const SizedBox(height: WellnessSpace.sm),
                    Wrap(
                      spacing: WellnessSpace.sm,
                      children: [
                        for (final (key, name, url) in [
                          ('setup-ollama', WellnessMind.ollama, 'https://ollama.com'),
                          ('setup-lmstudio', WellnessMind.lmStudio, 'https://lmstudio.ai'),
                        ])
                          TextButton.icon(
                            key: ValueKey(key),
                            onPressed: () => widget.openLink(Uri.parse(url)),
                            icon: const Icon(LucideIcons.externalLink, size: 16),
                            label: Text(context.t(name)),
                          ),
                      ],
                    ),
                  ],
                ),
                _Step(
                  title: context.t(WellnessMind.step2Title),
                  children: [
                    Text(context.t(WellnessMind.step2Body), style: body),
                    const SizedBox(height: WellnessSpace.md),
                    FilledButton.icon(
                      key: const ValueKey('local-find'),
                      onPressed: working ? null : _find,
                      icon: _finding
                          ? const SizedBox.square(
                              dimension: 16,
                              child: CircularProgressIndicator.adaptive(strokeWidth: 2),
                            )
                          : const Icon(LucideIcons.search, size: 18),
                      label: Text(context.t(_finding ? WellnessMind.finding : WellnessMind.find)),
                    ),
                    if (_found case final found?) ...[
                      const SizedBox(height: WellnessSpace.md),
                      Semantics(
                        liveRegion: true,
                        child: switch (found) {
                          _Found.models => _Line(
                            key: const ValueKey('local-found'),
                            icon: LucideIcons.circleCheck,
                            color: t.accentStrong,
                            text: context.tf(_foundLine(), {'host': host}),
                          ),
                          _Found.empty => _Line(
                            key: const ValueKey('local-found-empty'),
                            icon: LucideIcons.info,
                            color: t.text2,
                            text: context.t(WellnessMind.foundNoModels),
                          ),
                          _Found.token => _Line(
                            key: const ValueKey('local-found-token'),
                            icon: LucideIcons.info,
                            color: t.text2,
                            text: context.t(WellnessMind.errNeedsToken),
                          ),
                          _Found.none => Column(
                            key: const ValueKey('local-nothing'),
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                context.t(WellnessMind.nothingFound),
                                style: Theme.of(context).textTheme.titleSmall,
                              ),
                              const SizedBox(height: WellnessSpace.xs),
                              for (final tip in [
                                WellnessMind.tipOpen,
                                WellnessMind.tipLmStudio,
                                WellnessMind.tipOther,
                              ])
                                Padding(
                                  padding: const EdgeInsets.only(top: WellnessSpace.xs),
                                  child: _Line(
                                    icon: LucideIcons.dot,
                                    color: t.text2,
                                    text: context.t(tip),
                                  ),
                                ),
                            ],
                          ),
                        },
                      ),
                    ],
                  ],
                ),
                _Step(
                  title: context.t(WellnessMind.step3Title),
                  children: [
                    if (_models.isEmpty)
                      Text(context.t(WellnessMind.step3Empty), style: body)
                    else
                      Wrap(
                        spacing: WellnessSpace.sm,
                        runSpacing: WellnessSpace.sm,
                        children: [
                          for (final m in _models)
                            ChoiceChip(
                              key: ValueKey('local-model-$m'),
                              label: Text(m),
                              selected: _model == m,
                              onSelected: working
                                  ? null
                                  : (_) {
                                      Feel.selection();
                                      setState(() {
                                        _model = m;
                                        _name.text = m;
                                        _tried = false;
                                      });
                                    },
                            ),
                        ],
                      ),
                    const SizedBox(height: WellnessSpace.md),
                    Wrap(
                      spacing: WellnessSpace.sm,
                      runSpacing: WellnessSpace.sm,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: [
                        OutlinedButton.icon(
                          key: const ValueKey('local-try'),
                          onPressed: working || (_model ?? _name.text).trim().isEmpty ? null : _try,
                          icon: _trying
                              ? const SizedBox.square(
                                  dimension: 16,
                                  child: CircularProgressIndicator.adaptive(strokeWidth: 2),
                                )
                              : const Icon(LucideIcons.plug, size: 16),
                          label: Text(
                            context.t(_trying ? WellnessMind.trying : WellnessMind.tryIt),
                          ),
                        ),
                        FilledButton.icon(
                          key: const ValueKey('local-use'),
                          onPressed: working || !_tried ? null : _use,
                          icon: const Icon(LucideIcons.check, size: 16),
                          label: Text(context.t(WellnessMind.useModel)),
                        ),
                      ],
                    ),
                    if (_tried) ...[
                      const SizedBox(height: WellnessSpace.sm),
                      _Line(
                        key: const ValueKey('local-tried'),
                        icon: LucideIcons.circleCheck,
                        color: t.accentStrong,
                        text: context.t(WellnessMind.tried),
                      ),
                    ],
                    if (_error case final error?) ...[
                      const SizedBox(height: WellnessSpace.sm),
                      Semantics(
                        liveRegion: true,
                        child: Text(
                          context.t(error),
                          key: const ValueKey('local-error'),
                          style: TextStyle(color: t.clay, height: 1.5),
                        ),
                      ),
                    ],
                  ],
                ),
                Card(
                  key: const ValueKey('local-advanced'),
                  clipBehavior: Clip.antiAlias,
                  child: ExpansionTile(
                    expansionAnimationStyle: motionStyle(context),
                    tilePadding: const EdgeInsets.symmetric(horizontal: WellnessSpace.lg),
                    childrenPadding: const EdgeInsets.fromLTRB(
                      WellnessSpace.lg,
                      0,
                      WellnessSpace.lg,
                      WellnessSpace.lg,
                    ),
                    shape: const Border(),
                    collapsedShape: const Border(),
                    leading: Icon(LucideIcons.settings2, color: t.text2),
                    title: Text(context.t(WellnessMind.advanced)),
                    expandedCrossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      TextField(
                        key: const ValueKey('local-address'),
                        controller: _address,
                        keyboardType: TextInputType.url,
                        autocorrect: false,
                        textInputAction: TextInputAction.search,
                        onChanged: _addressChanged,
                        onSubmitted: (_) => _lookHere(),
                        decoration: InputDecoration(
                          labelText: context.t(WellnessMind.address),
                          hintText: 'http://localhost:11434',
                          errorText: _addressError == null ? null : context.t(_addressError!),
                          errorMaxLines: 3,
                        ),
                      ),
                      const SizedBox(height: WellnessSpace.md),
                      TextField(
                        key: const ValueKey('local-token'),
                        controller: _token,
                        obscureText: !_showToken,
                        autocorrect: false,
                        enableSuggestions: false,
                        decoration: InputDecoration(
                          labelText: context.t(WellnessMind.token),
                          helperText: _hasToken ? context.t(WellnessMind.tokenKept) : null,
                          helperMaxLines: 2,
                          suffixIcon: IconButton(
                            key: const ValueKey('local-token-show'),
                            tooltip: context.t(
                              _showToken ? WellnessMind.hideToken : WellnessMind.showToken,
                            ),
                            onPressed: () => setState(() => _showToken = !_showToken),
                            icon: Icon(_showToken ? LucideIcons.eyeOff : LucideIcons.eye),
                          ),
                        ),
                      ),
                      const SizedBox(height: WellnessSpace.md),
                      TextField(
                        key: const ValueKey('local-model-name'),
                        controller: _name,
                        autocorrect: false,
                        onChanged: (v) => setState(() {
                          _model = v.trim().isEmpty ? null : v.trim();
                          _tried = false;
                        }),
                        decoration: InputDecoration(labelText: context.t(WellnessMind.modelName)),
                      ),
                      const SizedBox(height: WellnessSpace.md),
                      Align(
                        alignment: AlignmentDirectional.centerStart,
                        child: OutlinedButton.icon(
                          key: const ValueKey('local-look'),
                          onPressed:
                              working || _addressError != null || _address.text.trim().isEmpty
                              ? null
                              : _lookHere,
                          icon: const Icon(LucideIcons.search, size: 16),
                          label: Text(context.t(WellnessMind.lookHere)),
                        ),
                      ),
                      if (widget.web) ...[
                        const SizedBox(height: WellnessSpace.md),
                        QuietNote(
                          key: const ValueKey('local-web-origins'),
                          icon: LucideIcons.globe,
                          text: context.t(WellnessMind.webOrigins),
                        ),
                      ],
                    ],
                  ),
                ),
                const SizedBox(height: WellnessSpace.md),
                QuietNote(
                  key: const ValueKey('local-privacy'),
                  icon: LucideIcons.shieldCheck,
                  text: '${context.t(WellnessMind.privacy)} ${context.t(WellnessMind.yourModel)}',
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

/// One numbered step, as a card.
class _Step extends StatelessWidget {
  const _Step({required this.title, required this.children});
  final String title;
  final List<Widget> children;

  @override
  Widget build(BuildContext context) => Card(
    child: Padding(
      padding: const EdgeInsets.all(WellnessSpace.lg),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Semantics(
            header: true,
            child: Text(title, style: Theme.of(context).textTheme.titleMedium),
          ),
          const SizedBox(height: WellnessSpace.sm),
          ...children,
        ],
      ),
    ),
  );
}

/// An icon and a line beside it.
class _Line extends StatelessWidget {
  const _Line({super.key, required this.icon, required this.color, required this.text});
  final IconData icon;
  final Color color;
  final String text;

  @override
  Widget build(BuildContext context) => Row(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Padding(
        padding: const EdgeInsets.only(top: 2),
        child: Icon(icon, size: 18, color: color),
      ),
      const SizedBox(width: WellnessSpace.sm),
      Expanded(
        child: Text(text, style: TextStyle(color: WellnessTokens.of(context).text, height: 1.5)),
      ),
    ],
  );
}
