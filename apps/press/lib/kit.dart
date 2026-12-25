// Studio's press kit and briefs (SURFACES.md). A press-kit item reaches the
// public newsroom only by its own act, asked for in words; the core wants
// its text in both languages, and a logo or photo its file.

import 'package:dutiva_design/dutiva_design.dart';
import 'package:dutiva_l10n/dutiva_l10n.dart';
import 'package:dutiva_l10n/press.dart';
import 'package:file_selector/file_selector.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:material_ui/material_ui.dart';

import 'core_port.dart';
import 'ui.dart';
import 'workspace.dart';

/// The press kit's card on Studio.
class KitCard extends StatelessWidget {
  const KitCard({super.key, required this.workspace});
  final Workspace workspace;

  @override
  Widget build(BuildContext context) {
    final w = workspace;
    return PressCard(
      title: context.t(PressKit.assets),
      trailing: IconButton(
        key: const ValueKey('new-asset'),
        tooltip: context.t(PressKit.newAsset),
        icon: const Icon(LucideIcons.plus),
        onPressed: () => open(context, AssetForm(workspace: w)),
      ),
      children: [
        if (w.assets.isEmpty) Quiet(context.t(PressKit.noAssets)),
        for (final a in w.assets)
          RecordTile(
            key: ValueKey('asset-${a.id}'),
            title: a.title,
            subtitle: [
              context.t(PressKit.kinds[a.kind] ?? PressKit.kinds['other']!),
              if (a.newsroomVisible) context.t(PressKit.inNewsroom),
            ].join(' · '),
            pending: a.pendingSync,
            error: a.syncError,
            workspace: w,
            kind: 'asset',
            id: a.id,
            onTap: () => open(context, AssetForm(workspace: w, asset: a)),
          ),
      ],
    );
  }
}

/// The briefs' card on Studio.
class BriefsCard extends StatelessWidget {
  const BriefsCard({super.key, required this.workspace});
  final Workspace workspace;

  @override
  Widget build(BuildContext context) {
    final w = workspace;
    return PressCard(
      title: context.t(PressKit.briefs),
      trailing: IconButton(
        key: const ValueKey('new-brief'),
        tooltip: context.t(PressKit.newBrief),
        icon: const Icon(LucideIcons.plus),
        onPressed: () => open(context, BriefForm(workspace: w)),
      ),
      children: [
        if (w.briefs.isEmpty) Quiet(context.t(PressKit.noBriefs)),
        Align(
          alignment: AlignmentDirectional.centerStart,
          child: TextButton.icon(
            key: const ValueKey('ask-brief'),
            icon: const Icon(LucideIcons.sparkles),
            onPressed: () => open(context, AskBriefScreen(workspace: w)),
            label: Text(context.t(PressHelp.askBrief)),
          ),
        ),
        for (final b in w.briefs)
          RecordTile(
            key: ValueKey('brief-${b.id}'),
            title: inLang(context, b.titleEn, b.titleFr),
            subtitle: context.t(
              PressKit.briefKinds[b.kind] ?? PressKit.briefKinds['interview_prep']!,
            ),
            pending: b.pendingSync,
            error: b.syncError,
            workspace: w,
            kind: 'brief',
            id: b.id,
            onTap: () => open(context, BriefForm(workspace: w, brief: b)),
          ),
      ],
    );
  }
}

class AssetForm extends StatefulWidget {
  const AssetForm({super.key, required this.workspace, this.asset});
  final Workspace workspace;
  final PressAsset? asset;

  @override
  State<AssetForm> createState() => _AssetFormState();
}

class _AssetFormState extends State<AssetForm> {
  late PressAsset? a = widget.asset;
  late final _title = TextEditingController(text: a?.title);
  late final _en = TextEditingController(text: a?.bodyEn);
  late final _fr = TextEditingController(text: a?.bodyFr);
  late String _kind = a?.kind.isNotEmpty == true ? a!.kind : 'boilerplate';
  Msg? _error;

  bool get _shown => a?.newsroomVisible ?? false;

  /// A logo or photo can't be shown without its file.
  bool get _needsFile => const {'logo', 'photo'}.contains(_kind) && a?.storageKey == null;

  @override
  void dispose() {
    for (final t in [_title, _en, _fr]) {
      t.dispose();
    }
    super.dispose();
  }

  PressAsset _draft(String id) => PressAsset(
    id: id,
    kind: _kind,
    title: _title.text,
    bodyEn: _en.text,
    bodyFr: _fr.text,
    storageKey: a?.storageKey,
    newsroomVisible: false,
    pendingSync: false,
  );

  Future<void> _reread(String id) async {
    await widget.workspace.changed();
    if (!mounted) return;
    setState(() => a = widget.workspace.assets.where((x) => x.id == id).firstOrNull ?? a);
  }

  Future<void> _save() async {
    final navigator = Navigator.of(context);
    try {
      await widget.workspace.core.saveAsset(_draft(a?.id ?? ''));
      Feel.commit();
      await widget.workspace.changed();
      navigator.pop();
    } on Failure catch (f) {
      setState(() => _error = failureWords(f));
    }
  }

  Future<void> _pickFile() async {
    final image = _kind != 'fact_sheet';
    final file = await openFile(
      acceptedTypeGroups: [
        XTypeGroup(
          label: image ? 'images' : 'PDF',
          extensions: image ? const ['png', 'jpg', 'jpeg', 'webp'] : const ['pdf'],
          mimeTypes: image
              ? const ['image/png', 'image/jpeg', 'image/webp']
              : const ['application/pdf'],
          uniformTypeIdentifiers: image ? const ['public.image'] : const ['com.adobe.pdf'],
          webWildCards: image ? const ['image/*'] : const ['application/pdf'],
        ),
      ],
    );
    if (file == null || !mounted) return;
    final bytes = await file.readAsBytes();
    final core = widget.workspace.core;
    try {
      final id = await core.saveAsset(_draft(a?.id ?? ''));
      await widget.workspace.sync();
      await core.uploadAssetFile(id, bytes);
      Feel.commit();
      await _reread(id);
      setState(() => _error = null);
    } on Failure catch (f) {
      if (mounted) setState(() => _error = failureWords(f));
    }
  }

  Future<void> _show() async {
    final yes = await showAdaptiveDialog<bool>(
      context: context,
      animationStyle: motionStyle(context),
      builder: (c) => AlertDialog.adaptive(
        title: Text(c.t(PressKit.showAsk)),
        content: Text(c.t(PressKit.showBody)),
        actions: [
          TextButton(
            key: const ValueKey('show-cancel'),
            onPressed: () => Navigator.of(c).pop(false),
            child: Text(c.t(PressCommon.cancel)),
          ),
          TextButton(
            key: const ValueKey('show-confirm'),
            onPressed: () => Navigator.of(c).pop(true),
            child: Text(c.t(PressKit.show)),
          ),
        ],
      ),
    );
    if (yes != true || !mounted) return;
    final core = widget.workspace.core;
    try {
      // What is on screen is saved first, so the newsroom shows these words.
      final id = await core.saveAsset(_draft(a?.id ?? ''));
      await _reread(id);
      await core.setAssetVisible(id, true);
      Feel.commit();
      await _reread(id);
      setState(() => _error = null);
    } on Failure catch (f) {
      if (mounted) setState(() => _error = failureWords(f));
    }
  }

  Future<void> _hide() async {
    final id = a?.id;
    if (id == null) return;
    try {
      await widget.workspace.core.setAssetVisible(id, false);
      Feel.commit();
      await _reread(id);
      setState(() => _error = null);
    } on Failure catch (f) {
      setState(() => _error = failureWords(f));
    }
  }

  @override
  Widget build(BuildContext context) => PressScreen(
    title: a?.title ?? context.t(PressKit.newAsset),
    actions: [
      if (a case final x?) DeleteAction(workspace: widget.workspace, kind: 'asset', id: x.id),
    ],
    children: [
      Choice(
        'asset-kind',
        PressKit.kind,
        _kind,
        PressKit.kinds,
        (v) => setState(() => _kind = v ?? 'boilerplate'),
      ),
      Field('asset-title', PressKit.title, _title),
      if (const {'logo', 'photo', 'fact_sheet'}.contains(_kind)) ...[
        Padding(
          padding: const EdgeInsets.only(bottom: Space.xs),
          child: Quiet(context.t(PressKit.fileHelp)),
        ),
        Padding(
          padding: const EdgeInsets.only(bottom: Space.md),
          child: OutlinedButton.icon(
            key: const ValueKey('asset-file'),
            icon: const Icon(LucideIcons.paperclip),
            onPressed: _pickFile,
            label: Text(
              context.t(a?.storageKey == null ? PressKit.uploadFile : PressKit.replaceFile),
            ),
          ),
        ),
      ],
      Field('asset-en', PressKit.textEn, _en, lines: 5),
      Field('asset-fr', PressKit.textFr, _fr, lines: 5),
      if (_error != null) FormError(context.t(_error!)),
      const SizedBox(height: Space.md),
      FilledButton(
        key: const ValueKey('asset-save'),
        onPressed: _save,
        child: Text(context.t(PressCommon.save)),
      ),
      const SizedBox(height: Space.sm),
      if (_shown) ...[
        Text(
          context.t(PressKit.inNewsroom),
          key: const ValueKey('asset-in-newsroom'),
          style: TextStyle(color: DutivaTokens.of(context).pos),
        ),
        const SizedBox(height: Space.sm),
        OutlinedButton(
          key: const ValueKey('asset-hide'),
          onPressed: _hide,
          child: Text(context.t(PressKit.hide)),
        ),
      ] else if (!_needsFile)
        OutlinedButton(
          key: const ValueKey('asset-show'),
          onPressed: _show,
          child: Text(context.t(PressKit.show)),
        ),
    ],
  );
}

class BriefForm extends StatefulWidget {
  const BriefForm({super.key, required this.workspace, this.brief});
  final Workspace workspace;
  final PressBrief? brief;

  @override
  State<BriefForm> createState() => _BriefFormState();
}

class _BriefFormState extends State<BriefForm> {
  late final b = widget.brief;
  late final _titleEn = TextEditingController(text: b?.titleEn);
  late final _titleFr = TextEditingController(text: b?.titleFr);
  late final _bodyEn = TextEditingController(text: b?.bodyEn);
  late final _bodyFr = TextEditingController(text: b?.bodyFr);
  late String _kind = b?.kind.isNotEmpty == true ? b!.kind : 'interview_prep';
  Msg? _error;

  @override
  void dispose() {
    for (final t in [_titleEn, _titleFr, _bodyEn, _bodyFr]) {
      t.dispose();
    }
    super.dispose();
  }

  Future<void> _save() async {
    final navigator = Navigator.of(context);
    try {
      await widget.workspace.core.saveBrief(
        PressBrief(
          id: b?.id ?? '',
          kind: _kind,
          titleEn: _titleEn.text,
          titleFr: _titleFr.text,
          bodyEn: _bodyEn.text,
          bodyFr: _bodyFr.text,
          createdAt: b?.createdAt,
          pendingSync: false,
        ),
      );
      Feel.commit();
      await widget.workspace.changed();
      navigator.pop();
    } on Failure catch (f) {
      setState(() => _error = failureWords(f));
    }
  }

  @override
  Widget build(BuildContext context) => PressScreen(
    title: b == null ? context.t(PressKit.newBrief) : inLang(context, b!.titleEn, b!.titleFr),
    actions: [
      if (b case final x?) DeleteAction(workspace: widget.workspace, kind: 'brief', id: x.id),
    ],
    children: [
      Choice(
        'brief-kind',
        PressKit.kind,
        _kind,
        PressKit.briefKinds,
        (v) => setState(() => _kind = v ?? 'interview_prep'),
      ),
      Field('brief-title-en', PressStudio.titleEn, _titleEn),
      Field('brief-title-fr', PressStudio.titleFr, _titleFr),
      Field('brief-body-en', PressStudio.bodyEn, _bodyEn, lines: 6),
      Field('brief-body-fr', PressStudio.bodyFr, _bodyFr, lines: 6),
      if (_error != null) FormError(context.t(_error!)),
      const SizedBox(height: Space.md),
      FilledButton(
        key: const ValueKey('brief-save'),
        onPressed: _save,
        child: Text(context.t(PressCommon.save)),
      ),
    ],
  );
}

/// Asks Paige for a brief; it waits in the review queue.
class AskBriefScreen extends StatefulWidget {
  const AskBriefScreen({super.key, required this.workspace});
  final Workspace workspace;

  @override
  State<AskBriefScreen> createState() => _AskBriefScreenState();
}

class _AskBriefScreenState extends State<AskBriefScreen> {
  final _subject = TextEditingController();
  String _kind = 'interview_prep';
  String? _contact;

  @override
  void dispose() {
    _subject.dispose();
    super.dispose();
  }

  Future<void> _ask() async {
    if (_subject.text.trim().isEmpty) return;
    final navigator = Navigator.of(context);
    final w = widget.workspace;
    final ok = await withPaige(context, () async {
      await w.core.proposeBrief(_kind, _subject.text, _kind == 'crisis' ? null : _contact);
      return true;
    });
    if (ok != true || !mounted) return;
    say(context, PressHelp.proposed);
    await w.sync();
    navigator.pop();
  }

  @override
  Widget build(BuildContext context) {
    final contacts = {for (final c in widget.workspace.contacts) c.id: Msg(c.name, c.name)};
    return PressScreen(
      title: context.t(PressHelp.askBrief),
      children: [
        Choice('ask-brief-kind', PressKit.kind, _kind, {
          for (final k in ['interview_prep', 'crisis']) k: PressKit.briefKinds[k]!,
        }, (v) => setState(() => _kind = v ?? 'interview_prep')),
        Field('ask-brief-subject', PressHelp.subject, _subject, lines: 3),
        if (_kind == 'interview_prep' && contacts.isNotEmpty)
          Choice(
            'ask-brief-contact',
            PressMedia.contact,
            _contact,
            contacts,
            (v) => setState(() => _contact = v),
            empty: PressCommon.none,
          ),
        const SizedBox(height: Space.md),
        FilledButton.icon(
          key: const ValueKey('ask-brief-send'),
          icon: const Icon(LucideIcons.sparkles),
          onPressed: _ask,
          label: Text(context.t(PressHelp.askBrief)),
        ),
      ],
    );
  }
}
