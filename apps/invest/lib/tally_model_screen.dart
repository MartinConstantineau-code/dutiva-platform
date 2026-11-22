// Where Tally thinks (ADR-0015): Dutiva's servers, a model on this
// device, or the holder's own model (on their computer or network, or a
// provider with their own key). The choice is this device's; the key stays
// in the vault and is never shown again. With a device or own model, the
// conversations stay on this device.

import 'package:dutiva_bridge/dutiva_bridge.dart';
import 'package:dutiva_design/dutiva_design.dart';
import 'package:dutiva_l10n/dutiva_l10n.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:material_ui/material_ui.dart';

import 'adaptive.dart';
import 'book.dart';
import 'failures.dart';
import 'strings.dart';

/// The words for a refusal on this screen.
Msg ownModelMessage(Failure f) => switch ((f.kind, f.code)) {
  (FailureKind.rejected, 'not_private') => S.errNotPrivate,
  (FailureKind.rejected, 'bad_address') => S.errBadAddress,
  (FailureKind.rejected, 'needs_key') => S.errNeedsKey,
  (FailureKind.offline, _) => S.errOwnUnreachable,
  _ => failureMessage(f),
};

/// A public `https` address: a cloud provider gets what the holder types.
/// Only for the words on screen; the core decides what is allowed.
bool looksCloud(String url) {
  final u = url.trim().toLowerCase();
  if (!u.startsWith('https://')) return false;
  final host = u.substring(8).split(RegExp('[/:?#]')).first;
  return !(host == 'localhost' ||
      host.endsWith('.local') ||
      host.startsWith('127.') ||
      host.startsWith('10.') ||
      host.startsWith('192.168.'));
}

class TallyModelScreen extends StatefulWidget {
  const TallyModelScreen({super.key, required this.book});
  final Book book;

  @override
  State<TallyModelScreen> createState() => _TallyModelScreenState();
}

class _TallyModelScreenState extends State<TallyModelScreen> {
  late final _url = TextEditingController(text: widget.book.tallyOwn?.url ?? '');
  late final _model = TextEditingController(text: widget.book.tallyOwn?.model ?? '');
  final _key = TextEditingController();
  late bool _ownOpen = widget.book.tallyBrain == 'own' || widget.book.tallyOwn == null;
  late final Future<bool> _deviceReady = widget.book.deviceModelReady();
  List<String> _found = const [];
  bool _busy = false;
  Msg? _error;
  Msg? _note;

  Book get book => widget.book;

  @override
  void initState() {
    super.initState();
    _url.addListener(() => setState(() {}));
  }

  @override
  void dispose() {
    _url.dispose();
    _model.dispose();
    _key.dispose();
    super.dispose();
  }

  Future<void> _run(Future<void> Function() action) async {
    setState(() {
      _busy = true;
      _error = null;
      _note = null;
    });
    try {
      await action();
    } on Failure catch (f) {
      if (mounted) setState(() => _error = ownModelMessage(f));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  String? get _typedKey => _key.text.trim().isEmpty ? null : _key.text.trim();

  Future<void> _choose(String brain) => _run(() async {
    if (brain == 'own' && book.tallyOwn == null) {
      setState(() => _ownOpen = true);
      return;
    }
    await book.setTallyBrain(brain);
    Feel.selection();
  });

  Future<void> _find() => _run(() async {
    final names = await book.findOwnModels(_url.text, _typedKey);
    setState(() {
      _found = names;
      _note = names.isEmpty ? S.ownNoneFound : null;
      if (names.isNotEmpty && _model.text.trim().isEmpty) _model.text = names.first;
    });
  });

  Future<void> _save() => _run(() async {
    if (_url.text.trim().isEmpty || _model.text.trim().isEmpty) return;
    await book.useOwnModel(_url.text, _model.text, _typedKey);
    _key.clear();
    Feel.commit();
    setState(() => _note = S.ownSaved);
  });

  Future<void> _forget() => _run(() async {
    await book.forgetOwnModel();
    _url.clear();
    _model.clear();
    _key.clear();
    Feel.commit();
    setState(() => _found = const []);
  });

  @override
  Widget build(BuildContext context) {
    final t = DutivaTokens.of(context);
    return ListenableBuilder(
      listenable: book,
      builder: (context, _) {
        final brain = book.tallyBrain;
        final own = book.tallyOwn;
        Widget choice(String value, Msg title, Msg hint, IconData icon, {bool enabled = true}) =>
            ListTile(
              key: ValueKey('brain-$value'),
              minTileHeight: 72,
              enabled: enabled && !_busy,
              leading: Icon(icon, color: enabled ? t.signal : t.text3),
              title: Text(context.t(title)),
              subtitle: Text(context.t(hint), style: TextStyle(color: t.text2)),
              trailing: brain == value ? Icon(LucideIcons.check, color: t.signal) : null,
              selected: brain == value,
              onTap: () => _choose(value),
            );
        return Scaffold(
          appBar: AppBar(title: Text(context.t(S.brainTitle))),
          body: SafeArea(
            child: Align(
              alignment: Alignment.topCenter,
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 640),
                child: ListView(
                  padding: const EdgeInsets.all(Space.lg),
                  children: [
                    Card(
                      clipBehavior: Clip.antiAlias,
                      child: Column(
                        children: [
                          choice('dutiva', S.brainDutiva, S.brainDutivaHint, LucideIcons.cloud),
                          const Divider(height: 1),
                          FutureBuilder<bool>(
                            future: _deviceReady,
                            builder: (context, snap) {
                              final ready = snap.data ?? false;
                              return choice(
                                'device',
                                S.brainDevice,
                                ready ? S.brainDeviceHint : S.brainDeviceNone,
                                LucideIcons.smartphone,
                                enabled: ready,
                              );
                            },
                          ),
                          const Divider(height: 1),
                          choice('own', S.brainOwn, S.brainOwnHint, LucideIcons.server),
                        ],
                      ),
                    ),
                    const SizedBox(height: Space.md),
                    Text(
                      context.t(S.brainLocalNote),
                      style: TextStyle(color: t.text2, height: 1.4),
                    ),
                    if (_ownOpen || own != null) ...[
                      const SizedBox(height: Space.xl),
                      Text(context.t(S.brainOwn), style: Theme.of(context).textTheme.titleMedium),
                      const SizedBox(height: Space.md),
                      TextField(
                        key: const ValueKey('own-url'),
                        controller: _url,
                        enabled: !_busy,
                        keyboardType: TextInputType.url,
                        autocorrect: false,
                        decoration: InputDecoration(
                          labelText: context.t(S.ownAddress),
                          hintText: context.t(S.ownAddressHint),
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
                          labelText: context.t(S.ownKey),
                          helperText: own?.hasKey ?? false ? context.t(S.ownKeyKept) : null,
                          helperMaxLines: 2,
                        ),
                      ),
                      const SizedBox(height: Space.md),
                      Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Expanded(
                            child: TextField(
                              key: const ValueKey('own-model'),
                              controller: _model,
                              enabled: !_busy,
                              autocorrect: false,
                              decoration: InputDecoration(labelText: context.t(S.ownModel)),
                            ),
                          ),
                          const SizedBox(width: Space.sm),
                          Padding(
                            padding: const EdgeInsets.only(top: Space.sm),
                            child: OutlinedButton(
                              key: const ValueKey('own-find'),
                              onPressed: _busy || _url.text.trim().isEmpty ? null : _find,
                              child: Text(context.t(S.ownFind)),
                            ),
                          ),
                        ],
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
                      const SizedBox(height: Space.md),
                      Text(
                        context.t(looksCloud(_url.text) ? S.ownCloudNote : S.ownLocalNote),
                        key: const ValueKey('own-note'),
                        style: TextStyle(color: t.text2, height: 1.4),
                      ),
                      const SizedBox(height: Space.lg),
                      FilledButton(
                        key: const ValueKey('own-save'),
                        onPressed: _busy ? null : _save,
                        child: Text(context.t(S.ownSave)),
                      ),
                      if (own != null)
                        TextButton(
                          key: const ValueKey('own-forget'),
                          onPressed: _busy ? null : _forget,
                          child: Text(context.t(S.ownForget)),
                        ),
                    ],
                    if (_note != null) ...[
                      const SizedBox(height: Space.md),
                      Text(context.t(_note!), style: TextStyle(color: t.text2)),
                    ],
                    if (_error != null) ...[
                      const SizedBox(height: Space.md),
                      Text(
                        context.t(_error!),
                        key: const ValueKey('own-error'),
                        style: TextStyle(color: t.neg),
                      ),
                    ],
                  ],
                ),
              ),
            ),
          ),
        );
      },
    );
  }
}
