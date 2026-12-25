// Studio (SURFACES.md): content and press releases, each in English and
// French. Publishing a release to the public newsroom is its own act, asked
// for in words; the core refuses one without both languages.

import 'package:dutiva_design/dutiva_design.dart';
import 'package:dutiva_l10n/dutiva_l10n.dart';
import 'package:dutiva_l10n/press.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:material_ui/material_ui.dart';

import 'core_port.dart';
import 'media.dart' show openLinkOrTell;
import 'kit.dart';
import 'paige.dart';
import 'ui.dart';
import 'workspace.dart';

class StudioScreen extends StatelessWidget {
  const StudioScreen({super.key, required this.workspace});
  final Workspace workspace;

  @override
  Widget build(BuildContext context) {
    final w = workspace;
    final fr = context.isFrench;
    return ListenableBuilder(
      listenable: w,
      builder: (context, _) => PressPage(
        title: context.t(PressCommon.studio),
        actions: [PaigeButton(workspace: w)],
        children: [
          PressCard(
            title: context.t(PressStudio.releases),
            trailing: IconButton(
              key: const ValueKey('new-release'),
              tooltip: context.t(PressStudio.newRelease),
              icon: const Icon(LucideIcons.plus),
              onPressed: () => open(context, ReleaseForm(workspace: w)),
            ),
            children: [
              if (w.releases.isEmpty) Quiet(context.t(PressStudio.noReleases)),
              for (final r in w.releases)
                RecordTile(
                  key: ValueKey('release-${r.id}'),
                  title: inLang(context, r.titleEn, r.titleFr),
                  subtitle: [
                    context.t(PressStudio.statuses[r.state] ?? PressStudio.statuses['draft']!),
                    if (r.scheduledFor != null) formatDay(r.scheduledFor!, french: fr),
                  ].join(' · '),
                  pending: r.pendingSync,
                  error: r.syncError,
                  workspace: w,
                  kind: 'release',
                  id: r.id,
                  onTap: () => open(context, ReleaseForm(workspace: w, release: r)),
                ),
            ],
          ),
          PressCard(
            title: context.t(PressStudio.content),
            trailing: IconButton(
              key: const ValueKey('new-content'),
              tooltip: context.t(PressStudio.newContent),
              icon: const Icon(LucideIcons.plus),
              onPressed: () => open(context, ContentForm(workspace: w)),
            ),
            children: [
              if (w.content.isEmpty) Quiet(context.t(PressStudio.noContent)),
              for (final c in w.content)
                RecordTile(
                  key: ValueKey('content-${c.id}'),
                  title: inLang(context, c.titleEn, c.titleFr),
                  subtitle: [
                    context.t(PressStudio.kinds[c.kind] ?? PressStudio.kinds['post']!),
                    context.t(PressStudio.statuses[c.status] ?? PressStudio.statuses['draft']!),
                    if (c.scheduledFor != null) formatDay(c.scheduledFor!, french: fr),
                  ].join(' · '),
                  pending: c.pendingSync,
                  error: c.syncError,
                  workspace: w,
                  kind: 'content',
                  id: c.id,
                  onTap: () => open(context, ContentForm(workspace: w, content: c)),
                ),
            ],
          ),
          KitCard(workspace: w),
          BriefsCard(workspace: w),
          Quiet(context.t(PressCommon.recordsNote)),
        ],
      ),
    );
  }
}

/// The statuses a person may pick for content (the core's list).
const _contentStatuses = ['draft', 'scheduled', 'published'];

class ContentForm extends StatefulWidget {
  const ContentForm({super.key, required this.workspace, this.content});
  final Workspace workspace;
  final PressContent? content;

  @override
  State<ContentForm> createState() => _ContentFormState();
}

class _ContentFormState extends State<ContentForm> {
  late final c = widget.content;
  late final _titleEn = TextEditingController(text: c?.titleEn);
  late final _titleFr = TextEditingController(text: c?.titleFr);
  late final _bodyEn = TextEditingController(text: c?.bodyEn);
  late final _bodyFr = TextEditingController(text: c?.bodyFr);
  late final _channel = TextEditingController(text: c?.channel);
  late final _scheduled = TextEditingController(text: c?.scheduledFor);
  late final _url = TextEditingController(text: c?.publishedUrl);
  late String _kind = c?.kind.isNotEmpty == true ? c!.kind : 'post';
  late String _status = c?.status.isNotEmpty == true ? c!.status : 'draft';
  late String? _campaign = c?.campaignId;
  Msg? _error;

  @override
  void dispose() {
    for (final t in [_titleEn, _titleFr, _bodyEn, _bodyFr, _channel, _scheduled, _url]) {
      t.dispose();
    }
    super.dispose();
  }

  /// Paige fills the four fields from the kind, the channel and the
  /// English title and text as notes; the person saves.
  Future<void> _draft() async {
    if (_titleEn.text.trim().isEmpty && _bodyEn.text.trim().isEmpty) {
      say(context, PressHelp.needNotes);
      return;
    }
    final core = widget.workspace.core;
    final d = await withPaige(
      context,
      () => core.draftContent(_kind, _channel.text, _titleEn.text, _bodyEn.text),
    );
    if (d == null || !mounted) return;
    setState(() {
      _titleEn.text = d.titleEn;
      _titleFr.text = d.titleFr;
      _bodyEn.text = d.bodyEn;
      _bodyFr.text = d.bodyFr;
    });
    say(context, PressHelp.drafted);
  }

  Future<void> _save() async {
    final navigator = Navigator.of(context);
    try {
      await widget.workspace.core.saveContent(
        PressContent(
          id: c?.id ?? '',
          campaignId: _campaign,
          kind: _kind,
          titleEn: _titleEn.text,
          titleFr: _titleFr.text,
          bodyEn: _bodyEn.text,
          bodyFr: _bodyFr.text,
          channel: _channel.text,
          status: _status,
          scheduledFor: orNull(_scheduled),
          publishedUrl: _url.text,
          publishedAt: c?.publishedAt,
          createdAt: c?.createdAt,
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
    title: c == null ? context.t(PressStudio.newContent) : inLang(context, c!.titleEn, c!.titleFr),
    actions: [
      if (c case final x?) DeleteAction(workspace: widget.workspace, kind: 'content', id: x.id),
    ],
    children: [
      Choice(
        'content-kind',
        PressStudio.kind,
        _kind,
        PressStudio.kinds,
        (v) => setState(() => _kind = v ?? 'post'),
      ),
      CampaignChoice(
        workspace: widget.workspace,
        keyName: 'content-campaign',
        value: _campaign,
        onChanged: (v) => setState(() => _campaign = v),
      ),
      Field('content-title-en', PressStudio.titleEn, _titleEn),
      Field('content-title-fr', PressStudio.titleFr, _titleFr),
      Field('content-body-en', PressStudio.bodyEn, _bodyEn, lines: 4),
      Field('content-body-fr', PressStudio.bodyFr, _bodyFr, lines: 4),
      Align(
        alignment: AlignmentDirectional.centerStart,
        child: TextButton.icon(
          key: const ValueKey('content-draft'),
          icon: const Icon(LucideIcons.sparkles),
          onPressed: _draft,
          label: Text(context.t(PressHelp.draft)),
        ),
      ),
      Field('content-channel', PressStudio.channel, _channel),
      Choice('content-status', PressStudio.status, _status, {
        for (final s in _contentStatuses) s: PressStudio.statuses[s]!,
      }, (v) => setState(() => _status = v ?? 'draft')),
      if (_status == 'scheduled')
        DateField('content-scheduled', PressStudio.scheduledFor, _scheduled),
      if (_status == 'published')
        Field('content-url', PressStudio.publishedUrl, _url, type: TextInputType.url),
      if (_error != null) FormError(context.t(_error!)),
      const SizedBox(height: Space.md),
      FilledButton(
        key: const ValueKey('content-save'),
        onPressed: _save,
        child: Text(context.t(PressCommon.save)),
      ),
    ],
  );
}

class ReleaseForm extends StatefulWidget {
  const ReleaseForm({super.key, required this.workspace, this.release});
  final Workspace workspace;
  final PressRelease? release;

  @override
  State<ReleaseForm> createState() => _ReleaseFormState();
}

class _ReleaseFormState extends State<ReleaseForm> {
  late PressRelease? r = widget.release;
  late final _titleEn = TextEditingController(text: r?.titleEn);
  late final _titleFr = TextEditingController(text: r?.titleFr);
  late final _bodyEn = TextEditingController(text: r?.bodyEn);
  late final _bodyFr = TextEditingController(text: r?.bodyFr);
  late final _slug = TextEditingController(text: r?.slug);
  late final _scheduled = TextEditingController(text: r?.scheduledFor);
  late String _state = r?.state == 'scheduled' ? 'scheduled' : 'draft';
  late String? _campaign = r?.campaignId;
  Msg? _error;

  bool get _inNewsroom => r?.newsroomState == 'published';

  /// The release's public address, once it is in the newsroom.
  String? _publicUrl;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _findUrl();
  }

  Future<void> _findUrl() async {
    final id = r?.id;
    final lang = context.isFrench ? 'fr' : 'en';
    final url = id == null || !_inNewsroom
        ? null
        : await widget.workspace.core.newsroomUrl(lang, id);
    if (mounted) setState(() => _publicUrl = url);
  }

  @override
  void dispose() {
    for (final t in [_titleEn, _titleFr, _bodyEn, _bodyFr, _slug, _scheduled]) {
      t.dispose();
    }
    super.dispose();
  }

  PressRelease _draft(String id) => PressRelease(
    id: id,
    campaignId: _campaign,
    slug: _slug.text,
    titleEn: _titleEn.text,
    titleFr: _titleFr.text,
    bodyEn: _bodyEn.text,
    bodyFr: _bodyFr.text,
    state: _state,
    scheduledFor: _state == 'scheduled' ? orNull(_scheduled) : null,
    publishedAt: r?.publishedAt,
    newsroomState: r?.newsroomState ?? 'internal',
    createdAt: r?.createdAt,
    pendingSync: false,
  );

  Future<void> _save() async {
    final navigator = Navigator.of(context);
    try {
      await widget.workspace.core.saveRelease(_draft(r?.id ?? ''));
      Feel.commit();
      await widget.workspace.changed();
      navigator.pop();
    } on Failure catch (f) {
      setState(() => _error = failureWords(f));
    }
  }

  /// Paige writes both languages from the English headline (the angle)
  /// and text (the facts); the person reads, changes and saves.
  Future<void> _write() async {
    if (_titleEn.text.trim().isEmpty) {
      say(context, PressHelp.needAngle);
      return;
    }
    final core = widget.workspace.core;
    final d = await withPaige(context, () => core.writeRelease(_titleEn.text, _bodyEn.text));
    if (d == null || !mounted) return;
    setState(() {
      _titleEn.text = d.titleEn;
      _titleFr.text = d.titleFr;
      _bodyEn.text = d.bodyEn;
      _bodyFr.text = d.bodyFr;
    });
    say(context, PressHelp.drafted);
  }

  Future<void> _publish() async {
    final yes = await showAdaptiveDialog<bool>(
      context: context,
      animationStyle: motionStyle(context),
      builder: (c) => AlertDialog.adaptive(
        title: Text(c.t(PressStudio.publishAsk)),
        content: Text(c.t(PressStudio.publishBody)),
        actions: [
          TextButton(
            key: const ValueKey('publish-cancel'),
            onPressed: () => Navigator.of(c).pop(false),
            child: Text(c.t(PressCommon.cancel)),
          ),
          TextButton(
            key: const ValueKey('publish-confirm'),
            onPressed: () => Navigator.of(c).pop(true),
            child: Text(c.t(PressStudio.publish)),
          ),
        ],
      ),
    );
    if (yes != true || !mounted) return;
    final core = widget.workspace.core;
    try {
      // What is on screen is saved first, so the newsroom gets these words.
      final id = await core.saveRelease(_draft(r?.id ?? ''));
      // Saved now, so a refused publish leaves this the same release.
      await _reread(id);
      await core.publishRelease(id);
      Feel.commit();
      await _reread(id);
      setState(() => _error = null);
    } on Failure catch (f) {
      if (mounted) setState(() => _error = failureWords(f));
    }
  }

  Future<void> _reread(String id) async {
    await widget.workspace.changed();
    if (!mounted) return;
    setState(() => r = widget.workspace.releases.where((x) => x.id == id).firstOrNull ?? r);
    await _findUrl();
  }

  Future<void> _unpublish() async {
    final id = r?.id;
    if (id == null) return;
    try {
      await widget.workspace.core.unpublishRelease(id);
      Feel.commit();
      await widget.workspace.changed();
      setState(() {
        _error = null;
        _state = 'draft';
        r = widget.workspace.releases.where((x) => x.id == id).firstOrNull ?? r;
      });
    } on Failure catch (f) {
      setState(() => _error = failureWords(f));
    }
  }

  @override
  Widget build(BuildContext context) {
    final fr = context.isFrench;
    return PressScreen(
      title: r == null
          ? context.t(PressStudio.newRelease)
          : inLang(context, r!.titleEn, r!.titleFr),
      actions: [
        if (r case final x?) DeleteAction(workspace: widget.workspace, kind: 'release', id: x.id),
      ],
      children: [
        CampaignChoice(
          workspace: widget.workspace,
          keyName: 'release-campaign',
          value: _campaign,
          onChanged: (v) => setState(() => _campaign = v),
        ),
        Field('release-title-en', PressStudio.headlineEn, _titleEn),
        Field('release-title-fr', PressStudio.headlineFr, _titleFr),
        Field('release-body-en', PressStudio.bodyEn, _bodyEn, lines: 6),
        Field('release-body-fr', PressStudio.bodyFr, _bodyFr, lines: 6),
        if (!_inNewsroom)
          Align(
            alignment: AlignmentDirectional.centerStart,
            child: TextButton.icon(
              key: const ValueKey('release-draft'),
              icon: const Icon(LucideIcons.sparkles),
              onPressed: _write,
              label: Text(context.t(PressHelp.draft)),
            ),
          ),
        Field('release-slug', PressStudio.slug, _slug),
        if (!_inNewsroom) ...[
          Choice('release-state', PressStudio.status, _state, {
            for (final s in ['draft', 'scheduled']) s: PressStudio.statuses[s]!,
          }, (v) => setState(() => _state = v ?? 'draft')),
          if (_state == 'scheduled')
            DateField('release-scheduled', PressStudio.scheduledFor, _scheduled),
        ],
        if (_error != null) FormError(context.t(_error!)),
        const SizedBox(height: Space.md),
        FilledButton(
          key: const ValueKey('release-save'),
          onPressed: _save,
          child: Text(context.t(PressCommon.save)),
        ),
        const SizedBox(height: Space.sm),
        if (_inNewsroom) ...[
          Text(
            context.t(PressStudio.published),
            key: const ValueKey('release-in-newsroom'),
            style: TextStyle(color: DutivaTokens.of(context).pos),
          ),
          if (r?.publishedAt case final at?) Quiet(formatDay(at, french: fr)),
          if (_publicUrl case final u?)
            Align(
              alignment: AlignmentDirectional.centerStart,
              child: TextButton(
                key: const ValueKey('release-open-newsroom'),
                onPressed: () => openLinkOrTell(context, Uri.parse(u)),
                child: Text(context.t(PressNewsroom.openRelease)),
              ),
            ),
          const SizedBox(height: Space.sm),
        ],
        if (_inNewsroom)
          OutlinedButton(
            key: const ValueKey('release-unpublish'),
            onPressed: _unpublish,
            child: Text(context.t(PressStudio.unpublish)),
          )
        else
          OutlinedButton(
            key: const ValueKey('release-publish'),
            onPressed: _publish,
            child: Text(context.t(PressStudio.publish)),
          ),
      ],
    );
  }
}

/// Which campaign a record belongs to, or none.
class CampaignChoice extends StatelessWidget {
  const CampaignChoice({
    super.key,
    required this.workspace,
    required this.keyName,
    required this.value,
    required this.onChanged,
  });
  final Workspace workspace;
  final String keyName;
  final String? value;
  final ValueChanged<String?> onChanged;

  @override
  Widget build(BuildContext context) {
    final options = {for (final c in workspace.campaigns) c.id: Msg(c.name, c.name)};
    return Choice(
      keyName,
      PressCampaigns.one,
      options.containsKey(value) ? value : null,
      options,
      onChanged,
      empty: PressCommon.none,
    );
  }
}
