// Records (ADR-0023; the specs' MODULES.md): the document library with
// its versions (never changed, a new one added), what each document is
// linked to, the duplicate warning (the same text's hash; never merged),
// and knowledge entries with when a person last reviewed them.

import 'package:dutiva_design/dutiva_design.dart';
import 'package:dutiva_l10n/dutiva_l10n.dart';
import 'package:dutiva_l10n/ops.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:material_ui/material_ui.dart';

import 'core_port.dart';
import 'helm.dart';
import 'ui.dart';
import 'workspace.dart';

class RecordsScreen extends StatelessWidget {
  const RecordsScreen({super.key, required this.workspace});
  final Workspace workspace;

  @override
  Widget build(BuildContext context) {
    final w = workspace;
    return ListenableBuilder(
      listenable: w,
      builder: (context, _) => OpsPage(
        title: context.t(OpsCommon.records),
        actions: [HelmButton(workspace: w)],
        children: [
          OpsCard(
            title: context.t(OpsDocuments.title),
            trailing: addButton(
              context,
              w,
              'document',
              'new-document',
              OpsDocuments.newOne,
              () => DocumentForm(workspace: w),
            ),
            children: [
              ?helmDraftButton(context, w, HelmDraftKind.document),
              if (w.documents.isEmpty) Quiet(context.t(OpsDocuments.empty)),
              for (final d in w.documents)
                RecordTile(
                  key: ValueKey('document-${d.id}'),
                  title: d.title,
                  subtitle: [
                    context.t(OpsDocuments.statuses[d.status] ?? OpsDocuments.statuses['draft']!),
                    if (d.folderPath.isNotEmpty && d.folderPath != '/') d.folderPath,
                    ...d.tags,
                  ].join(' · '),
                  pending: d.pendingSync,
                  error: d.syncError,
                  workspace: w,
                  kind: 'document',
                  id: d.id,
                  onTap: () => open(context, DocumentForm(workspace: w, document: d)),
                ),
            ],
          ),
          OpsCard(
            title: context.t(OpsKnowledge.title),
            trailing: addButton(
              context,
              w,
              'knowledge',
              'new-knowledge',
              OpsKnowledge.newOne,
              () => KnowledgeForm(workspace: w),
            ),
            children: [
              if (w.knowledge.isEmpty) Quiet(context.t(OpsKnowledge.empty)),
              for (final k in w.knowledge)
                RecordTile(
                  key: ValueKey('knowledge-${k.id}'),
                  title: k.title,
                  subtitle: [
                    context.t(OpsKnowledge.kinds[k.kind] ?? OpsKnowledge.kinds['note']!),
                    freshness(context, k),
                  ].join(' · '),
                  pending: k.pendingSync,
                  error: k.syncError,
                  workspace: w,
                  kind: 'knowledge',
                  id: k.id,
                  onTap: () => open(context, KnowledgeForm(workspace: w, entry: k)),
                ),
            ],
          ),
          Quiet(context.t(OpsCommon.recordsNote)),
        ],
      ),
    );
  }
}

/// When a person last reviewed an entry: shown, never hidden.
String freshness(BuildContext context, OpsKnowledgeEntry k) => k.reviewedAt == null
    ? context.t(OpsKnowledge.neverReviewed)
    : context.tf(OpsKnowledge.reviewed, {'day': day(context, k.reviewedAt)});

class DocumentForm extends StatefulWidget {
  const DocumentForm({super.key, required this.workspace, this.document});
  final Workspace workspace;
  final OpsDocument? document;

  @override
  State<DocumentForm> createState() => _DocumentFormState();
}

class _DocumentFormState extends State<DocumentForm> {
  late OpsDocument? d = widget.document;
  late final _title = TextEditingController(text: d?.title);
  late final _folder = TextEditingController(text: d?.folderPath ?? '/');
  late final _tags = TextEditingController(text: d?.tags.join(', '));
  late final _kind = TextEditingController(text: d?.kind);
  final _content = TextEditingController();
  final _path = TextEditingController();
  late String _status = d?.status.isNotEmpty == true ? d!.status : 'draft';
  List<OpsDocumentVersion> _versions = const [];
  List<String> _duplicates = const [];
  String? _linkType;
  String? _linkId;

  @override
  void initState() {
    super.initState();
    widget.workspace.addListener(_read);
    _read();
  }

  @override
  void dispose() {
    widget.workspace.removeListener(_read);
    for (final c in [_title, _folder, _tags, _kind, _content, _path]) {
      c.dispose();
    }
    super.dispose();
  }

  Future<void> _read() async {
    final id = d?.id;
    if (id == null) return;
    final core = widget.workspace.core;
    final versions = await core.documentVersions(id);
    final duplicates = await core.documentDuplicates(id);
    if (mounted) {
      setState(() {
        _versions = versions;
        _duplicates = duplicates;
        d = widget.workspace.documents.where((x) => x.id == id).firstOrNull ?? d;
      });
    }
  }

  Future<void> _addVersion() async {
    final w = widget.workspace;
    final id = d?.id;
    if (id == null) return;
    final ok = await attempt(
      context,
      () => w.core.addDocumentVersion(id, _path.text.trim(), _content.text),
    );
    if (!ok || !mounted) return;
    _content.clear();
    _path.clear();
    say(context, OpsDocuments.versionAdded);
    await w.changed();
  }

  Future<void> _link() async {
    final w = widget.workspace;
    final id = d?.id;
    final type = _linkType;
    final target = _linkId;
    if (id == null || type == null || target == null) return;
    final ok = await attempt(
      context,
      () => w.core.saveDocumentLink(
        OpsDocumentLink(
          id: '',
          documentId: id,
          entityType: type,
          entityId: target,
          pendingSync: false,
        ),
      ),
    );
    if (!ok || !mounted) return;
    setState(() => _linkId = null);
    say(context, OpsDocuments.linked);
    await w.changed();
  }

  @override
  Widget build(BuildContext context) {
    final w = widget.workspace;
    final writes = w.writesKind('document');
    final id = d?.id;
    final links = [
      for (final l in w.documentLinks)
        if (l.documentId == id) l,
    ];
    final types = {
      for (final k in w.linkable)
        k.table: OpsTables.names[k.table] ?? OpsTables.names['documents']!,
    };
    final dupTitles = [
      for (final other in _duplicates)
        w.documents.where((x) => x.id == other).firstOrNull?.title ?? '',
    ].where((t) => t.isNotEmpty).join(', ');
    return OpsForm(
      workspace: w,
      title: d?.title ?? context.t(OpsDocuments.newOne),
      kind: 'document',
      id: id,
      approvalSubject: 'documents',
      reopen: (id) =>
          DocumentForm(workspace: w, document: w.documents.where((x) => x.id == id).firstOrNull),
      save: () => w.core.saveDocument(
        OpsDocument(
          id: id ?? '',
          title: _title.text,
          folderPath: _folder.text,
          tags: tagsOf(_tags),
          kind: _kind.text,
          status: _status,
          currentVersionId: d?.currentVersionId,
          contentHash: d?.contentHash,
          createdAt: d?.createdAt,
          updatedAt: d?.updatedAt,
          pendingSync: false,
        ),
      ),
      fields: [
        if (_duplicates.isNotEmpty) ...[
          Row(
            key: const ValueKey('document-duplicates'),
            children: [
              Icon(LucideIcons.triangleAlert, size: 18, color: DutivaTokens.of(context).warn),
              const SizedBox(width: Space.sm),
              Expanded(child: Text(context.tf(OpsDocuments.duplicates, {'titles': dupTitles}))),
            ],
          ),
          const SizedBox(height: Space.md),
        ],
        Field('document-title', OpsDocuments.name, _title),
        Field('document-folder', OpsDocuments.folder, _folder),
        Field('document-tags', OpsDocuments.tags, _tags),
        Field('document-kind', OpsDocuments.kind, _kind),
        Moves(
          keyName: 'document-status',
          label: OpsDocuments.status,
          current: _status,
          options: OpsDocuments.statuses,
          onMove: (s) => setState(() => _status = s),
        ),
        if (id == null) Quiet(context.t(OpsDocuments.saveFirst)),
      ],
      after: [
        OpsCard(
          key: const ValueKey('document-versions'),
          title: context.t(OpsDocuments.versions),
          children: [
            if (_versions.isEmpty) Quiet(context.t(OpsDocuments.noVersions)),
            for (final v in _versions.reversed)
              ListTile(
                key: ValueKey('version-${v.versionNo}'),
                contentPadding: EdgeInsets.zero,
                title: Text(context.tf(OpsDocuments.version, {'n': '${v.versionNo}'})),
                subtitle: Text(
                  [
                    if (v.id == d?.currentVersionId) context.t(OpsDocuments.current),
                    day(context, v.createdAt),
                    memberWords(context, w, v.authorMemberId),
                    if (v.contentHash case final h? when h.length >= 12) h.substring(0, 12),
                  ].where((s) => s.isNotEmpty).join(' · '),
                ),
              ),
            if (writes) ...[
              const SizedBox(height: Space.sm),
              Quiet(context.t(OpsDocuments.versionNote)),
              const SizedBox(height: Space.sm),
              Field('version-content', OpsDocuments.content, _content, lines: 4),
              Field('version-path', OpsDocuments.path, _path),
              Align(
                alignment: AlignmentDirectional.centerStart,
                child: FilledButton.tonal(
                  key: const ValueKey('version-add'),
                  onPressed: _addVersion,
                  child: Text(context.t(OpsDocuments.newVersion)),
                ),
              ),
            ],
          ],
        ),
        OpsCard(
          key: const ValueKey('document-links'),
          title: context.t(OpsDocuments.links),
          children: [
            if (links.isEmpty) Quiet(context.t(OpsDocuments.noLinks)),
            for (final l in links)
              ListTile(
                key: ValueKey('link-${l.id}'),
                contentPadding: EdgeInsets.zero,
                title: Text(w.titleOf(l.entityType, l.entityId) ?? ''),
                subtitle: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(context.t(OpsTables.names[l.entityType] ?? OpsDocuments.links)),
                    SyncLine(
                      pending: l.pendingSync,
                      error: l.syncError,
                      useServerKey: ValueKey('use-server-document-link-${l.id}'),
                      tryDeviceKey: ValueKey('try-device-document-link-${l.id}'),
                      onUseServer: () async {
                        if (await attempt(
                          context,
                          () => w.core.useServerRow('document_link', l.id),
                        )) {
                          await w.changed();
                        }
                      },
                      onTryDevice: () async {
                        if (await attempt(
                          context,
                          () => w.core.keepLocalRow('document_link', l.id),
                        )) {
                          await w.changed();
                        }
                      },
                    ),
                  ],
                ),
                trailing: w.deletesKind('document_link')
                    ? IconButton(
                        key: ValueKey('unlink-${l.id}'),
                        tooltip: context.t(OpsDocuments.unlink),
                        icon: const Icon(LucideIcons.unlink),
                        onPressed: () async {
                          if (await attempt(
                            context,
                            () => w.core.deleteRecord('document_link', l.id),
                          )) {
                            await w.changed();
                          }
                        },
                      )
                    : null,
              ),
            if (w.writesKind('document_link')) ...[
              const SizedBox(height: Space.sm),
              Choice(
                'link-type',
                OpsDocuments.linkType,
                _linkType,
                types,
                (v) => setState(() {
                  _linkType = v;
                  _linkId = null;
                }),
              ),
              if (_linkType case final t?)
                RecordChoice(
                  'link-record-$t',
                  OpsDocuments.linkRecord,
                  _linkId,
                  w.recordsOf(t),
                  (v) => setState(() => _linkId = v),
                  required: true,
                ),
              Align(
                alignment: AlignmentDirectional.centerStart,
                child: OutlinedButton(
                  key: const ValueKey('link-add'),
                  onPressed: _linkId == null ? null : _link,
                  child: Text(context.t(OpsDocuments.link)),
                ),
              ),
            ],
          ],
        ),
      ],
    );
  }
}

class KnowledgeForm extends StatefulWidget {
  const KnowledgeForm({super.key, required this.workspace, this.entry});
  final Workspace workspace;
  final OpsKnowledgeEntry? entry;

  @override
  State<KnowledgeForm> createState() => _KnowledgeFormState();
}

class _KnowledgeFormState extends State<KnowledgeForm> {
  late OpsKnowledgeEntry? k = widget.entry;
  late final _title = TextEditingController(text: k?.title);
  late final _bodyEn = TextEditingController(text: k?.bodyEn);
  late final _bodyFr = TextEditingController(text: k?.bodyFr);
  late final _tags = TextEditingController(text: k?.tags.join(', '));
  late String _kind = k?.kind.isNotEmpty == true ? k!.kind : 'note';
  late String _status = k?.status.isNotEmpty == true ? k!.status : 'draft';

  @override
  void dispose() {
    for (final c in [_title, _bodyEn, _bodyFr, _tags]) {
      c.dispose();
    }
    super.dispose();
  }

  Future<void> _reviewed() async {
    final w = widget.workspace;
    final id = k?.id;
    if (id == null) return;
    if (!await attempt(context, () => w.core.markKnowledgeReviewed(id))) return;
    await w.changed();
    if (!mounted) return;
    say(context, OpsKnowledge.markedReviewed);
    setState(() => k = w.knowledge.where((x) => x.id == id).firstOrNull ?? k);
  }

  @override
  Widget build(BuildContext context) {
    final w = widget.workspace;
    return OpsForm(
      workspace: w,
      title: k?.title ?? context.t(OpsKnowledge.newOne),
      kind: 'knowledge',
      id: k?.id,
      approvalSubject: 'knowledge_entries',
      linkType: 'knowledge_entries',
      save: () => w.core.saveKnowledge(
        OpsKnowledgeEntry(
          id: k?.id ?? '',
          title: _title.text,
          kind: _kind,
          bodyEn: _bodyEn.text,
          bodyFr: _bodyFr.text,
          tags: tagsOf(_tags),
          reviewedAt: k?.reviewedAt,
          status: _status,
          createdAt: k?.createdAt,
          updatedAt: k?.updatedAt,
          pendingSync: false,
        ),
      ),
      fields: [
        if (k != null) ...[Quiet(freshness(context, k!)), const SizedBox(height: Space.md)],
        Field('knowledge-title', OpsKnowledge.name, _title),
        Choice(
          'knowledge-kind',
          OpsKnowledge.kind,
          _kind,
          OpsKnowledge.kinds,
          (v) => setState(() => _kind = v ?? 'note'),
        ),
        Field('knowledge-body-en', OpsKnowledge.bodyEn, _bodyEn, lines: 5),
        Field('knowledge-body-fr', OpsKnowledge.bodyFr, _bodyFr, lines: 5),
        Field('knowledge-tags', OpsKnowledge.tags, _tags),
        Moves(
          keyName: 'knowledge-status',
          label: OpsKnowledge.status,
          current: _status,
          options: OpsKnowledge.statuses,
          onMove: (s) => setState(() => _status = s),
        ),
      ],
      after: [
        if (w.writesKind('knowledge'))
          Align(
            alignment: AlignmentDirectional.centerStart,
            child: OutlinedButton.icon(
              key: const ValueKey('knowledge-reviewed'),
              icon: const Icon(LucideIcons.badgeCheck),
              label: Text(context.t(OpsKnowledge.markReviewed)),
              onPressed: _reviewed,
            ),
          ),
      ],
    );
  }
}
