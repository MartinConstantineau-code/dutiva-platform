// Your own storage (ADR-0028, decision 14): a storage server the person
// runs — MinIO, Garage, a NAS with an S3 service, or a bucket they rent.
// Everything goes there encrypted the same way it is kept here, so the
// server holds only sealed pieces; the core checks the address (`http`
// only on their own network), keeps the secret in the vault, and words
// the server's refusals plainly. Dutiva can't recover what only the
// person's server holds — the screen says so.

import 'package:dutiva_design/dutiva_design.dart';
import 'package:dutiva_l10n/dutiva_l10n.dart';
import 'package:dutiva_l10n/library.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:material_ui/material_ui.dart';

import 'core_port.dart';
import 'ui.dart';
import 'workspace.dart';

class OwnScreen extends StatefulWidget {
  const OwnScreen({super.key, required this.workspace, this.web = false});
  final Workspace workspace;

  /// The browser build: `http` is never allowed there (ADR-0028,
  /// decision 14; ADR-0008, decision 3), which the intro says.
  final bool web;

  @override
  State<OwnScreen> createState() => _OwnScreenState();
}

class _OwnScreenState extends State<OwnScreen> {
  late final _url = TextEditingController(text: widget.workspace.own?.url ?? '');
  late final _bucket = TextEditingController(text: widget.workspace.own?.bucket ?? '');
  late final _prefix = TextEditingController(text: widget.workspace.own?.prefix ?? '');
  late final _region = TextEditingController(text: widget.workspace.own?.region ?? '');
  late final _keyId = TextEditingController(text: widget.workspace.own?.keyId ?? '');
  final _secret = TextEditingController();
  late bool _byDefault = widget.workspace.own?.byDefault ?? true;
  Msg? _error;
  bool _busy = false;
  bool _testing = false;
  bool _testOk = false;
  OwnSync? _last;

  @override
  void initState() {
    super.initState();
    for (final c in [_url, _bucket, _prefix, _region, _keyId, _secret]) {
      c.addListener(_edited);
    }
  }

  void _edited() {
    if (_testOk) setState(() => _testOk = false);
  }

  @override
  void dispose() {
    for (final c in [_url, _bucket, _prefix, _region, _keyId, _secret]) {
      c.dispose();
    }
    super.dispose();
  }

  bool get _hasSite => widget.workspace.own != null;

  Future<void> _run(Future<void> Function() work) async {
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await work();
    } on Object catch (e) {
      if (mounted) setState(() => _error = failureWords(e));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  /// Saves if every required field is there, then connects; the core's
  /// checks (`bad_address`, `not_private`, `empty_key`) word the error.
  Future<void> _save() => _run(() async {
    await widget.workspace.ownSave(
      _url.text,
      _bucket.text,
      _prefix.text,
      _region.text,
      _keyId.text,
      _secret.text,
      _byDefault,
    );
    _secret.clear();
    if (mounted) say(context, context.t(LibraryCommon.saved));
  });

  /// "Test the connection" against the form as typed: it saves first,
  /// so the check signs with these fields.
  Future<void> _test() async {
    setState(() {
      _testing = true;
      _testOk = false;
      _error = null;
    });
    try {
      await widget.workspace.ownSave(
        _url.text,
        _bucket.text,
        _prefix.text,
        _region.text,
        _keyId.text,
        _secret.text,
        _byDefault,
      );
      _secret.clear();
      await widget.workspace.ownCheck();
      if (mounted) setState(() => _testOk = true);
    } on Object catch (e) {
      if (mounted) setState(() => _error = failureWords(e));
    } finally {
      if (mounted) setState(() => _testing = false);
    }
  }

  Future<void> _sync() => _run(() async {
    final s = await widget.workspace.ownSync();
    if (mounted) setState(() => _last = s);
  });

  Future<void> _forget() async {
    final yes = await confirm(
      context,
      title: context.t(LibraryCommon.ownForget),
      body: context.t(LibraryCommon.ownForgetBody),
      yes: context.t(LibraryCommon.ownForget),
      destructive: true,
    );
    if (!yes) return;
    await _run(widget.workspace.ownForget);
    if (mounted && widget.workspace.own == null) Navigator.of(context).pop();
  }

  @override
  Widget build(BuildContext context) {
    final t = DutivaTokens.of(context);
    InputDecoration label(Msg m, [Msg? hint]) => InputDecoration(
      labelText: context.t(m),
      helperText: hint == null ? null : context.t(hint),
      helperMaxLines: 4,
    );
    return LibraryScreen(
      title: context.t(LibraryCommon.ownStorage),
      children: [
        Quiet(context.t(widget.web ? LibraryCommon.ownIntroWeb : LibraryCommon.ownIntro)),
        const SizedBox(height: Space.lg),
        TextField(
          key: const ValueKey('own-url'),
          controller: _url,
          decoration: label(
            LibraryCommon.ownUrl,
            widget.web ? LibraryCommon.ownUrlHintWeb : LibraryCommon.ownUrlHint,
          ),
          keyboardType: TextInputType.url,
          textInputAction: TextInputAction.next,
        ),
        const SizedBox(height: Space.md),
        TextField(
          key: const ValueKey('own-bucket'),
          controller: _bucket,
          decoration: label(LibraryCommon.ownBucket),
          textInputAction: TextInputAction.next,
        ),
        const SizedBox(height: Space.md),
        TextField(
          key: const ValueKey('own-prefix'),
          controller: _prefix,
          decoration: label(LibraryCommon.ownPrefix, LibraryCommon.ownPrefixHint),
          textInputAction: TextInputAction.next,
        ),
        const SizedBox(height: Space.md),
        TextField(
          key: const ValueKey('own-region'),
          controller: _region,
          decoration: label(LibraryCommon.ownRegion, LibraryCommon.ownRegionHint),
          textInputAction: TextInputAction.next,
        ),
        const SizedBox(height: Space.md),
        TextField(
          key: const ValueKey('own-key-id'),
          controller: _keyId,
          decoration: label(LibraryCommon.ownKeyId),
          textInputAction: TextInputAction.next,
        ),
        const SizedBox(height: Space.md),
        TextField(
          key: const ValueKey('own-secret'),
          controller: _secret,
          decoration: label(
            LibraryCommon.ownSecret,
            _hasSite && widget.workspace.own!.hasKey ? LibraryCommon.ownSecretKept : null,
          ),
          obscureText: true,
          textInputAction: TextInputAction.done,
        ),
        const SizedBox(height: Space.sm),
        SwitchListTile.adaptive(
          key: const ValueKey('own-by-default'),
          title: Text(context.t(LibraryCommon.ownByDefault)),
          subtitle: Text(context.t(LibraryCommon.ownByDefaultBody)),
          value: _byDefault,
          onChanged: (v) {
            Feel.selection();
            setState(() => _byDefault = v);
          },
        ),
        if (_error case final e?) ...[
          const SizedBox(height: Space.sm),
          Semantics(
            liveRegion: true,
            child: Text(context.t(e), style: TextStyle(color: t.neg)),
          ),
        ] else if (_testOk) ...[
          const SizedBox(height: Space.sm),
          Semantics(
            liveRegion: true,
            child: Text(context.t(LibraryCommon.ownTestOk), style: TextStyle(color: t.pos)),
          ),
        ],
        const SizedBox(height: Space.lg),
        Wrap(
          spacing: Space.md,
          runSpacing: Space.sm,
          children: [
            OutlinedButton(
              key: const ValueKey('own-test'),
              onPressed: _busy || _testing ? null : _test,
              child: _testing
                  ? const SizedBox.square(
                      dimension: 16,
                      child: CircularProgressIndicator.adaptive(strokeWidth: 2),
                    )
                  : Text(context.t(LibraryCommon.ownTest)),
            ),
            FilledButton(
              key: const ValueKey('own-save'),
              onPressed: _busy || _testing ? null : _save,
              child: _busy
                  ? const SizedBox.square(
                      dimension: 16,
                      child: CircularProgressIndicator.adaptive(strokeWidth: 2),
                    )
                  : Text(context.t(LibraryCommon.save)),
            ),
          ],
        ),
        if (_hasSite) ...[
          const SizedBox(height: Space.xxl),
          Text(context.t(LibraryCommon.ownSync), style: Theme.of(context).textTheme.titleMedium),
          const SizedBox(height: Space.sm),
          Quiet(context.t(LibraryCommon.ownSyncBody)),
          const SizedBox(height: Space.md),
          OutlinedButton.icon(
            key: const ValueKey('own-sync-now'),
            onPressed: _busy || _testing ? null : _sync,
            icon: const Icon(LucideIcons.refreshCw),
            label: Text(context.t(LibraryCommon.ownSyncNow)),
          ),
          if (_last case final s?) ...[
            const SizedBox(height: Space.sm),
            Quiet(
              context.tf(LibraryCommon.ownSyncDone, {
                'sent': '${s.pushed}',
                'got': '${s.pulled}',
                'removed': '${s.removed}',
              }),
            ),
          ],
          const SizedBox(height: Space.xl),
          TextButton.icon(
            key: const ValueKey('own-forget'),
            style: TextButton.styleFrom(foregroundColor: t.neg),
            onPressed: _busy || _testing ? null : _forget,
            icon: const Icon(LucideIcons.unlink),
            label: Text(context.t(LibraryCommon.ownForget)),
          ),
        ],
      ],
    );
  }
}
