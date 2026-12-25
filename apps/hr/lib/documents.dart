// Documents (ADR-0020, decision 8): the organization's documents and the
// template library; a template's questions with a live preview from the
// core's engine; a document's page (its frozen content, history, signers)
// with approve, send for signature, take back and archive. The core does
// every rule: the gates, the merge, the frozen first version, the
// signing sequence. The app draws the blocks it is given.

import 'package:dutiva_design/frame.dart';
import 'package:dutiva_design/hr.dart';
import 'package:dutiva_l10n/dutiva_l10n.dart';
import 'package:dutiva_l10n/hr.dart';
import 'package:material_ui/material_ui.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:url_launcher/url_launcher.dart';

import 'adaptive.dart';
import 'care.dart' show ShareBytes, shareBytes;
import 'compliance.dart' show today;
import 'core_port.dart';
import 'hr_places.dart';
import 'records.dart' show ChoiceField, DateField, SyncLine;
import 'screens.dart';
import 'sections.dart';
import 'sign_in.dart' show FormError;
import 'workspace.dart';

String _lang(BuildContext context) => context.isFrench ? 'fr' : 'en';
const _jurisdictionCodes = {'ON': 'Ontario', 'QC': 'Québec', 'FED': 'Fédéral'};

Msg _jurisdictionName(String code) => switch (code) {
  'QC' => const Msg('Québec', 'Québec'),
  'FED' => const Msg('Federal', 'Fédéral'),
  _ => const Msg('Ontario', 'Ontario'),
};

Msg docStatusName(String s) => switch (s) {
  'draft' => HrDocuments.statusDraft,
  'approved' => HrDocuments.statusApproved,
  'sent_for_signature' => HrDocuments.statusSent,
  'partially_signed' => HrDocuments.statusPartial,
  'signed' => HrDocuments.statusSigned,
  'archived' => HrDocuments.statusArchived,
  'exported' => HrDocuments.statusExported,
  _ => HrDocuments.statusOther,
};

Msg _applies(String kind) => switch (kind) {
  'required' => HrDocuments.appRequired,
  'below' => HrDocuments.appBelow,
  'union' => HrDocuments.appUnion,
  _ => HrDocuments.appApplies,
};

/// A document drawn on a page: the core's blocks, merge fields filled or
/// shown by name, clauses numbered, signature lines ruled.
class DocPaper extends StatelessWidget {
  const DocPaper({super.key, required this.blocks});
  final List<HrDocBlock> blocks;

  Widget _words(BuildContext context, List<HrSegment> segments, {TextStyle? style}) {
    final t = DutivaTokens.of(context);
    final base = style ?? Theme.of(context).textTheme.bodyLarge ?? const TextStyle();
    return Text.rich(
      TextSpan(
        style: base,
        children: [
          for (final s in segments)
            switch (s.kind) {
              'unfilled' => TextSpan(
                text: '[${s.text}]',
                style: TextStyle(color: t.warn, backgroundColor: t.goldSoft),
              ),
              'filled' => TextSpan(
                text: s.text,
                style: const TextStyle(fontWeight: FontWeight.w600),
              ),
              _ => TextSpan(text: s.text.replaceAll('**', '')),
            },
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final t = DutivaTokens.of(context);
    return Container(
      padding: const EdgeInsets.all(Space.lg),
      decoration: BoxDecoration(
        color: t.panel,
        borderRadius: BorderRadius.circular(Radii.panel),
        border: Border.all(color: t.line),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          for (final b in blocks)
            Padding(
              padding: const EdgeInsets.only(bottom: Space.md),
              child: switch (b.kind) {
                'title' => Semantics(
                  header: true,
                  child: _words(context, b.segments, style: hrDisplay(color: t.text1)),
                ),
                'clause' => Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    if (b.heading != null)
                      Text(
                        '${b.n != null ? '${b.n}. ' : ''}${b.heading}',
                        style: Theme.of(context).textTheme.titleSmall,
                      ),
                    _words(context, b.segments),
                  ],
                ),
                'note' => Container(
                  padding: const EdgeInsets.all(Space.md),
                  decoration: BoxDecoration(
                    color: b.tone == 'risk' ? t.claySoft : t.raised,
                    borderRadius: BorderRadius.circular(Radii.panel),
                  ),
                  child: _words(context, b.segments, style: Theme.of(context).textTheme.bodyMedium),
                ),
                'sig' => Wrap(
                  spacing: Space.xl,
                  runSpacing: Space.lg,
                  children: [
                    for (final role in b.roles)
                      SizedBox(
                        width: 220,
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            const SizedBox(height: Space.xl),
                            Divider(color: t.lineStrong),
                            Text(role, style: TextStyle(color: t.text2)),
                          ],
                        ),
                      ),
                  ],
                ),
                'fill' => Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    if (b.heading != null)
                      Text(b.heading!, style: Theme.of(context).textTheme.titleSmall),
                    _words(context, b.segments),
                    for (var i = 0; i < (b.lines ?? 3); i++)
                      Divider(height: Space.xl, color: t.line),
                  ],
                ),
                'letterhead' => Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Expanded(child: _words(context, b.segments)),
                    if (b.date != null) Text(b.date!),
                  ],
                ),
                _ => Align(
                  alignment: b.align == 'right' ? Alignment.centerRight : Alignment.centerLeft,
                  child: _words(
                    context,
                    b.segments,
                    style: b.kind == 'meta' ? Theme.of(context).textTheme.bodySmall : null,
                  ),
                ),
              },
            ),
        ],
      ),
    );
  }
}

class DocumentsScreen extends StatefulWidget {
  const DocumentsScreen({super.key, required this.workspace, this.library = false});
  final Workspace workspace;

  /// Opens on the template library.
  final bool library;

  @override
  State<DocumentsScreen> createState() => _DocumentsScreenState();
}

class _DocumentsScreenState extends State<DocumentsScreen> {
  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    widget.workspace.readDocumentsIn(_lang(context));
  }

  @override
  Widget build(BuildContext context) {
    final wide = isWideWindow(context);
    return DefaultTabController(
      length: 2,
      initialIndex: widget.library ? 1 : 0,
      child: DutivaPage(
        title: context.t(HrCommon.documents),
        width: PageWidth.working,
        bottom: TabBar(
          // On a wide window the tabs sit together at the left.
          isScrollable: wide,
          tabAlignment: wide ? TabAlignment.start : null,
          tabs: [
            Tab(text: context.t(HrDocuments.yours)),
            Tab(key: const ValueKey('library-tab'), text: context.t(HrDocuments.library)),
          ],
        ),
        body: TabBarView(
          children: [
            _Yours(workspace: widget.workspace),
            _Library(workspace: widget.workspace),
          ],
        ),
      ),
    );
  }
}

class _Yours extends StatelessWidget {
  const _Yours({required this.workspace});
  final Workspace workspace;

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: workspace,
    builder: (context, _) {
      final t = DutivaTokens.of(context);
      return SelectionArea(
        child: ListView(
          padding: const EdgeInsets.all(Space.lg),
          children: [
            if (workspace.documents.isEmpty)
              HrCard(children: [Quiet(context.t(HrDocuments.empty))])
            else
              HrCard(
                children: [
                  Builder(
                    builder: (context) {
                      Widget row(HrDocument d) => ListTile(
                        contentPadding: EdgeInsets.zero,
                        title: Text(d.title),
                        subtitle: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              [
                                d.reference,
                                context.t(docStatusName(d.status)),
                                if (workspace.person(d.employeeId) case final p?) p.name,
                              ].join(' · '),
                              style: TextStyle(color: t.text2),
                            ),
                            SyncLine(
                              pending: d.pendingSync,
                              error: d.syncError,
                              workspace: workspace,
                              kind: 'document',
                              id: d.id,
                            ),
                          ],
                        ),
                        trailing: Icon(LucideIcons.chevronRight, color: t.text3),
                        onTap: () =>
                            Navigator.of(context).push(documentRoute(workspace, d.id, d.title)),
                      );
                      bool finished(HrDocument d) => d.status == 'signed' || d.status == 'archived';
                      final attention = [
                        for (final d in workspace.documents)
                          if (!finished(d)) d,
                      ];
                      final finishedDocs = [
                        for (final d in workspace.documents)
                          if (finished(d)) d,
                      ];
                      Widget capped(List<HrDocument> docs, String key) => CappedList(
                        count: docs.length,
                        cap: 3,
                        toggleKey: key,
                        row: (i) => row(docs[i]),
                        showAllLabel: () => context.tf(HrCommon.showAll, {'n': '${docs.length}'}),
                        showFewerLabel: context.t(HrCommon.showFewer),
                      );
                      return Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          if (attention.isNotEmpty)
                            Disclosure(
                              title: context.t(HrCommon.needsYou),
                              count: attention.length,
                              toggleKey: 'documents-attention',
                              open: true,
                              child: capped(attention, 'documents-attention-cap'),
                            ),
                          if (finishedDocs.isNotEmpty)
                            Disclosure(
                              title: context.t(HrCommon.finished),
                              count: finishedDocs.length,
                              toggleKey: 'documents-finished',
                              child: capped(finishedDocs, 'documents-finished-cap'),
                            ),
                        ],
                      );
                    },
                  ),
                ],
              ),
          ],
        ),
      );
    },
  );
}

/// The template library: found by words and by jurisdiction, its
/// categories side by side on a wide window.
class _Library extends StatefulWidget {
  const _Library({required this.workspace});
  final Workspace workspace;

  @override
  State<_Library> createState() => _LibraryState();
}

class _LibraryState extends State<_Library> {
  String _query = '';

  /// `ON`, `QC` or `FED`; null for every jurisdiction.
  String? _where;

  bool _matches(HrTemplateSummary x) {
    if (_where case final j? when !x.jurisdictions.contains(j)) return false;
    final words = foldForFind(_query).split(RegExp(r'\s+')).where((w) => w.isNotEmpty);
    final hay = foldForFind('${x.name} ${x.tid} ${x.description}');
    return words.every(hay.contains);
  }

  @override
  Widget build(BuildContext context) {
    final workspace = widget.workspace;
    final lang = _lang(context);
    final t = DutivaTokens.of(context);
    final all = workspace.core.templates(lang, workspace.headcount, false).where(_matches);
    final cards = [
      for (final c in workspace.core.templateCategories(lang))
        if (all.where((x) => x.category == c.id).toList() case final items when items.isNotEmpty)
          HrCard(
            title: c.name,
            children: [
              Quiet(c.description),
              CappedList(
                count: items.length,
                cap: 3,
                toggleKey: 'templates-${c.id}-cap',
                row: (i) {
                  final x = items[i];
                  return ListTile(
                    key: ValueKey('template-${x.tid}'),
                    contentPadding: EdgeInsets.zero,
                    title: Text(x.name),
                    subtitle: Text(
                      [
                        x.tid,
                        context.t(_applies(x.applicability)),
                        x.jurisdictions.join(' / '),
                      ].join(' · '),
                      style: TextStyle(color: x.applicability == 'required' ? t.warn : t.text2),
                    ),
                    trailing: Icon(LucideIcons.chevronRight, color: t.text3),
                    onTap: () => Navigator.of(context).push(templateRoute(workspace, x)),
                  );
                },
                showAllLabel: () => context.tf(HrCommon.showAll, {'n': '${items.length}'}),
                showFewerLabel: context.t(HrCommon.showFewer),
              ),
            ],
          ),
    ];
    return ListView(
      padding: const EdgeInsets.all(Space.lg),
      children: [
        Wrap(
          spacing: Space.md,
          runSpacing: Space.sm,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 420),
              child: TextField(
                key: const ValueKey('library-find'),
                decoration: InputDecoration(
                  prefixIcon: const Icon(LucideIcons.search),
                  labelText: context.t(HrDocuments.libraryFind),
                ),
                onChanged: (q) => setState(() => _query = q),
              ),
            ),
            Wrap(
              spacing: Space.sm,
              children: [
                for (final (code, name) in [
                  (null, HrDocuments.libraryEverywhere),
                  ('ON', _jurisdictionName('ON')),
                  ('QC', _jurisdictionName('QC')),
                  ('FED', _jurisdictionName('FED')),
                ])
                  ChoiceChip(
                    key: ValueKey('library-where-${code ?? 'all'}'),
                    label: Text(context.t(name)),
                    selected: _where == code,
                    onSelected: (_) => setState(() => _where = code),
                  ),
              ],
            ),
          ],
        ),
        const SizedBox(height: Space.md),
        if (cards.isEmpty)
          HrCard(children: [Quiet(context.t(HrDocuments.libraryNone))])
        else
          CardGrid(children: cards),
      ],
    );
  }
}

/// A template's questions, with the document drawn as they are answered.
class GenerateScreen extends StatefulWidget {
  const GenerateScreen({super.key, required this.workspace, required this.template});
  final Workspace workspace;
  final HrTemplateSummary template;

  @override
  State<GenerateScreen> createState() => _GenerateScreenState();
}

class _GenerateScreenState extends State<GenerateScreen> {
  final _answers = <String, String>{};
  final _controllers = <String, TextEditingController>{};
  late String _jurisdiction = widget.template.jurisdictions.firstOrNull ?? 'ON';
  String? _docLang;
  String? _person;
  Msg? _error;

  @override
  void dispose() {
    for (final c in _controllers.values) {
      c.dispose();
    }
    super.dispose();
  }

  List<HrAnswer> get _list => [
    for (final e in _answers.entries) HrAnswer(id: e.key, value: e.value),
  ];

  HrRendered? _render(String lang) {
    try {
      return widget.workspace.core.renderDocument(
        widget.template.tid,
        _list,
        HrDocContext(
          jurisdiction: _jurisdiction,
          lang: lang,
          today: today(),
          orgName: widget.workspace.active?.organizationName ?? '',
          headcount: widget.workspace.headcount,
          unionized: false,
        ),
      );
    } on Failure {
      return null;
    }
  }

  Future<void> _create(String lang) async {
    try {
      final id = await widget.workspace.createDocument(
        HrNewDocument(
          tid: widget.template.tid,
          answers: _list,
          jurisdiction: _jurisdiction,
          language: lang,
          employeeId: _person,
        ),
      );
      Feel.commit();
      if (!mounted) return;
      await Navigator.of(context)
          .pushReplacement(documentRoute(widget.workspace, id, widget.template.name));
    } on Failure catch (f) {
      setState(() => _error = f.code == 'missing_answers' ? HrDocuments.missing : ruleMessage(f));
    }
  }

  Widget _question(BuildContext context, HrTemplateQuestion q) {
    final label = q.required_ ? '${q.label} *' : q.label;
    void set(String? v) => setState(() {
      if (v == null || v.isEmpty) {
        _answers.remove(q.id);
      } else {
        _answers[q.id] = v;
      }
    });
    return Padding(
      padding: const EdgeInsets.only(bottom: Space.md),
      child: switch (q.kind) {
        'date' => DateField(label: Msg(label, label), value: _answers[q.id], onChanged: set),
        'select' || 'radio' => ChoiceField(
          label: Msg(label, label),
          value: _answers[q.id],
          options: [null, for (final o in q.options) o.value],
          name: (v) {
            final o = q.options.where((x) => x.value == v).firstOrNull;
            return Msg(o?.label ?? '—', o?.label ?? '—');
          },
          onChanged: set,
        ),
        _ => TextField(
          key: ValueKey('q-${q.id}'),
          controller: _controllers.putIfAbsent(
            q.id,
            () => TextEditingController(text: _answers[q.id]),
          ),
          minLines: q.kind == 'textarea' ? 2 : 1,
          maxLines: q.kind == 'textarea' ? 8 : 1,
          keyboardType: q.kind == 'number' ? TextInputType.number : null,
          onChanged: set,
          decoration: InputDecoration(
            labelText: label,
            hintText: q.placeholder,
            helperText: q.hint,
            helperMaxLines: 3,
          ),
        ),
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    final lang = _docLang ?? _lang(context);
    final x = widget.template;
    final questions = widget.workspace.core.templateQuestions(x.tid, _lang(context));
    final rendered = _render(lang);
    final wide = MediaQuery.sizeOf(context).width >= wideBreakpoint;
    // The questions under their sections, in the template's order.
    final asked = <Widget>[];
    String? section;
    for (final q in questions) {
      if (q.section != section) {
        section = q.section;
        asked.add(
          Padding(
            padding: const EdgeInsets.only(top: Space.sm, bottom: Space.sm),
            child: Text(q.section, style: Theme.of(context).textTheme.titleSmall),
          ),
        );
      }
      asked.add(_question(context, q));
    }
    final form = <Widget>[
      Quiet(x.description),
      if (x.requiresLawyerReview) ...[
        const SizedBox(height: Space.sm),
        Quiet(context.t(HrDocuments.lawyer)),
      ],
      if (x.bilingual) Quiet(context.t(HrDocuments.bilingual)),
      const SizedBox(height: Space.md),
      ChoiceField(
        label: HrDocuments.jurisdiction,
        value: _jurisdiction,
        options: x.jurisdictions.isEmpty ? _jurisdictionCodes.keys.toList() : x.jurisdictions,
        name: (v) => _jurisdictionName(v!),
        onChanged: (v) => setState(() => _jurisdiction = v!),
      ),
      const SizedBox(height: Space.md),
      ChoiceField(
        label: HrDocuments.language,
        value: lang,
        options: const ['en', 'fr'],
        name: (v) => v == 'fr' ? const Msg('French', 'Français') : const Msg('English', 'Anglais'),
        onChanged: (v) => setState(() => _docLang = v),
      ),
      const SizedBox(height: Space.md),
      ChoiceField(
        label: HrDocuments.about,
        value: _person,
        options: [null, for (final p in widget.workspace.people) p.id],
        name: (v) {
          final n = widget.workspace.person(v)?.name;
          return n == null ? HrDocuments.nobody : Msg(n, n);
        },
        onChanged: (v) => setState(() => _person = v),
      ),
      const SizedBox(height: Space.md),
      ...asked,
      if (rendered != null)
        Quiet(
          context.tf(HrDocuments.filled, {
            'filled': '${rendered.filled}',
            'total': '${rendered.total}',
          }),
        ),
      if (_error != null) FormError(context.t(_error!)),
      const SizedBox(height: Space.md),
      if (widget.workspace.writes)
        FilledButton(
          key: const ValueKey('create-document'),
          onPressed: () => _create(lang),
          child: Text(context.t(HrDocuments.create)),
        )
      else
        Quiet(context.t(HrAccess.readOnly)),
    ];
    final paper = rendered == null ? const SizedBox.shrink() : DocPaper(blocks: rendered.blocks);
    return DutivaPage(
      title: x.name,
      width: PageWidth.working,
      body: wide
          ? Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(
                  child: ListView(
                    primary: true,
                    padding: const EdgeInsets.all(Space.lg),
                    children: form,
                  ),
                ),
                Expanded(
                  child: ListView(
                    primary: false,
                    padding: const EdgeInsets.all(Space.lg),
                    children: [
                      Text(
                        context.t(HrDocuments.preview),
                        style: Theme.of(context).textTheme.titleSmall,
                      ),
                      const SizedBox(height: Space.sm),
                      paper,
                    ],
                  ),
                ),
              ],
            )
          : ListView(
              primary: true,
              keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
              padding: const EdgeInsets.all(Space.lg),
              children: [
                ...form,
                const SizedBox(height: Space.lg),
                ExpansionTile(
                  expansionAnimationStyle: motionStyle(context),
                  tilePadding: EdgeInsets.zero,
                  title: Text(context.t(HrDocuments.preview)),
                  children: [paper],
                ),
              ],
            ),
    );
  }
}

/// A document's page.
class DocumentScreen extends StatefulWidget {
  const DocumentScreen({
    super.key,
    required this.workspace,
    required this.id,
    this.share = shareBytes,
    this.open = openLink,
  });
  final Workspace workspace;
  final String id;
  final ShareBytes share;
  final Future<void> Function(String url) open;

  static Future<void> openLink(String url) async {
    await launchUrl(Uri.parse(url), mode: LaunchMode.externalApplication);
  }

  @override
  State<DocumentScreen> createState() => _DocumentScreenState();
}

class _DocumentScreenState extends State<DocumentScreen> {
  HrDocumentDetail? _detail;
  List<HrStoredExport> _stored = const [];
  Msg? _error;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _load();
  }

  Future<void> _load() async {
    try {
      final d = await widget.workspace.core.document(widget.id, _lang(context));
      final stored = await widget.workspace.core.documentExports(widget.id);
      if (mounted) {
        setState(() {
          _detail = d;
          _stored = stored;
        });
      }
    } on Failure {
      // Shown as it was.
    }
  }

  Future<void> _do(Future<void> Function() action) async {
    try {
      await action();
      Feel.commit();
      setState(() => _error = null);
    } on Failure catch (f) {
      setState(
        () => _error = switch (f) {
          Failure(kind: FailureKind.offline) => HrDocuments.needsNetwork,
          Failure(kind: FailureKind.invalidHr, code: 'pending_sync') => HrDocuments.pendingSync,
          Failure(kind: FailureKind.rejected, code: 'invite_failed') => HrDocuments.inviteFailed,
          Failure(kind: FailureKind.invalidHr, code: 'export_limit') => HrDocuments.exportLimit,
          Failure(kind: FailureKind.rejected || FailureKind.server) => HrDocuments.exportFailed,
          _ => ruleMessage(f),
        },
      );
    }
    await _load();
  }

  Future<void> _shareFile(Future<HrExportFile> Function(String lang) make) async {
    final lang = _lang(context);
    await _do(() async {
      final f = await make(lang);
      await widget.share(f.name, f.bytes, f.mime);
      widget.workspace.changed();
    });
  }

  Future<void> _send() async {
    final signers = await showModalBottomSheet<List<HrSigner>>(
      context: context,
      sheetAnimationStyle: motionStyle(context),
      isScrollControlled: true,
      useSafeArea: true,
      builder: (_) =>
          _SignersSheet(people: widget.workspace.people, about: _detail?.document.employeeId),
    );
    if (signers == null || signers.isEmpty || !mounted) return;
    final lang = _lang(context);
    await _do(() => widget.workspace.sendForSignature(widget.id, signers, lang));
  }

  @override
  Widget build(BuildContext context) {
    final d = _detail;
    final t = DutivaTokens.of(context);
    if (d == null) return const Scaffold(body: Center(child: CircularProgressIndicator.adaptive()));
    final doc = d.document;
    final w = widget.workspace;
    final out = doc.status == 'sent_for_signature' || doc.status == 'partially_signed';
    return DutivaPage(
      title: doc.title,
      width: PageWidth.paper,
      padding: const EdgeInsets.all(Space.lg),
      children: [
        Text(
          [
            doc.reference,
            context.t(docStatusName(doc.status)),
            context.t(_jurisdictionName(doc.jurisdiction)),
          ].join(' · '),
          key: const ValueKey('doc-status'),
        ),
        SyncLine(
          pending: doc.pendingSync,
          error: doc.syncError,
          workspace: w,
          kind: 'document',
          id: doc.id,
        ),
        if (_error != null) FormError(context.t(_error!)),
        const SizedBox(height: Space.md),
        if (w.writes)
          Wrap(
            spacing: Space.sm,
            runSpacing: Space.sm,
            children: [
              if (doc.status == 'draft')
                FilledButton(
                  key: const ValueKey('approve-document'),
                  onPressed: () => _do(() => w.approveDocument(doc.id)),
                  child: Text(context.t(HrDocuments.approve)),
                ),
              if (doc.status == 'approved' && doc.signatureStatus == 'not_sent')
                FilledButton.icon(
                  key: const ValueKey('send-document'),
                  onPressed: _send,
                  icon: const Icon(LucideIcons.penLine),
                  label: Text(context.t(HrDocuments.send)),
                ),
              if (out)
                OutlinedButton(
                  key: const ValueKey('void-document'),
                  onPressed: () => _do(() => w.voidSignature(doc.id)),
                  child: Text(context.t(HrDocuments.voidIt)),
                ),
              if (doc.signatureStatus == 'signed')
                FilledButton.icon(
                  key: const ValueKey('export-pdf'),
                  onPressed: () => _shareFile((lang) => w.core.exportDocumentPdf(doc.id, lang)),
                  icon: const Icon(LucideIcons.fileDown),
                  label: Text(context.t(HrDocuments.exportPdf)),
                ),
              if (!out && doc.status != 'archived')
                TextButton(
                  key: const ValueKey('archive-document'),
                  onPressed: () => _do(() => w.archiveDocument(doc.id)),
                  child: Text(context.t(HrDocuments.archive)),
                ),
            ],
          ),
        const SizedBox(height: Space.md),
        DocPaper(blocks: d.blocks),
        const SizedBox(height: Space.md),
        // Any document, signed or not, as the web's document studio.
        HrCard(
          title: context.t(HrDocCopy.title),
          children: [
            Quiet(context.t(HrDocCopy.note)),
            const SizedBox(height: Space.sm),
            Wrap(
              spacing: Space.sm,
              runSpacing: Space.sm,
              children: [
                OutlinedButton.icon(
                  key: const ValueKey('export-docx'),
                  onPressed: () =>
                      _shareFile((lang) => w.core.exportDocument(doc.id, lang, 'docx')),
                  icon: const Icon(LucideIcons.fileType),
                  label: Text(context.t(HrDocCopy.word)),
                ),
                OutlinedButton.icon(
                  key: const ValueKey('export-copy-pdf'),
                  onPressed: () => _shareFile((lang) => w.core.exportDocument(doc.id, lang, 'pdf')),
                  icon: const Icon(LucideIcons.fileDown),
                  label: Text(context.t(HrDocCopy.pdf)),
                ),
              ],
            ),
          ],
        ),
        const SizedBox(height: Space.md),
        if (d.signers.isNotEmpty)
          HrCard(
            title: context.t(HrDocuments.signers),
            children: [
              CappedList(
                count: d.signers.length,
                cap: 3,
                toggleKey: 'document-signers-cap',
                row: (i) {
                  final s = d.signers[i];
                  return ListTile(
                    contentPadding: EdgeInsets.zero,
                    leading: Text('${s.order}'),
                    title: Text(s.name),
                    subtitle: Text(
                      s.signedAt != null
                          ? context.tf(HrDocuments.signed, {'date': s.signedAt!.substring(0, 10)})
                          : '${s.email} · ${s.status}',
                    ),
                  );
                },
                showAllLabel: () => context.tf(HrCommon.showAll, {'n': '${d.signers.length}'}),
                showFewerLabel: context.t(HrCommon.showFewer),
              ),
            ],
          ),
        if (doc.signatureStatus == 'signed')
          HrCard(
            title: context.t(HrDocuments.completionRecord),
            children: [
              if (w.writes) Quiet(context.t(HrDocuments.exportNote)),
              TextButton.icon(
                key: const ValueKey('completion-record'),
                onPressed: () => _shareFile((lang) => w.core.completionRecord(doc.id, lang)),
                icon: const Icon(LucideIcons.fileText),
                label: Text(context.t(HrDocuments.downloadRecord)),
              ),
            ],
          ),
        if (_stored.isNotEmpty)
          Disclosure(
            title: context.t(HrDocuments.storedExports),
            count: _stored.length,
            toggleKey: 'document-stored',
            child: HrCard(
              children: [
                CappedList(
                  count: _stored.length,
                  cap: 3,
                  toggleKey: 'document-stored-cap',
                  row: (i) {
                    final e = _stored[i];
                    return ListTile(
                      key: ValueKey('stored-${e.id}'),
                      contentPadding: EdgeInsets.zero,
                      leading: const Icon(LucideIcons.fileDown),
                      title: Text(
                        context.tf(HrDocuments.exportVersion, {
                          'n': '${e.version}',
                          'date': e.createdAt == null
                              ? ''
                              : formatDay(e.createdAt!.substring(0, 10), french: context.isFrench),
                        }),
                      ),
                      onTap: () {
                        final lang = _lang(context);
                        _do(() async => widget.open(await w.core.storedExportLink(e.id, lang)));
                      },
                    );
                  },
                  showAllLabel: () => context.tf(HrCommon.showAll, {'n': '${_stored.length}'}),
                  showFewerLabel: context.t(HrCommon.showFewer),
                ),
              ],
            ),
          ),
        Disclosure(
          title: context.t(HrDocuments.trail),
          count: d.events.length,
          toggleKey: 'document-trail',
          child: HrCard(
            children: [
              CappedList(
                count: d.events.length,
                cap: 3,
                toggleKey: 'document-trail-cap',
                row: (i) {
                  final e = d.events[i];
                  return Text(
                    [
                      e.at?.substring(0, 10) ?? '',
                      e.event.replaceAll('_', ' '),
                      e.actor,
                    ].join(' · '),
                    style: TextStyle(color: t.text2),
                  );
                },
                showAllLabel: () => context.tf(HrCommon.showAll, {'n': '${d.events.length}'}),
                showFewerLabel: context.t(HrCommon.showFewer),
              ),
            ],
          ),
        ),
        Quiet(context.t(HrCommon.disclaimer)),
      ],
    );
  }
}

class _SignersSheet extends StatefulWidget {
  const _SignersSheet({required this.people, this.about});
  final List<HrPerson> people;
  final String? about;

  @override
  State<_SignersSheet> createState() => _SignersSheetState();
}

class _SignersSheetState extends State<_SignersSheet> {
  final _rows = <(TextEditingController, TextEditingController)>[];

  @override
  void initState() {
    super.initState();
    final p = widget.people.where((x) => x.id == widget.about).firstOrNull;
    _add(name: p?.name, email: p?.email);
  }

  void _add({String? name, String? email}) => setState(
    () => _rows.add((TextEditingController(text: name), TextEditingController(text: email))),
  );

  @override
  void dispose() {
    for (final (a, b) in _rows) {
      a.dispose();
      b.dispose();
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Padding(
    padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(context).bottom),
    child: ListView(
      shrinkWrap: true,
      padding: const EdgeInsets.all(Space.lg),
      children: [
        Text(context.t(HrDocuments.signers), style: Theme.of(context).textTheme.titleLarge),
        const SizedBox(height: Space.sm),
        Quiet(context.t(HrDocuments.sendNote)),
        for (final (i, (name, email)) in _rows.indexed) ...[
          const SizedBox(height: Space.md),
          TextField(
            key: ValueKey('signer-name-$i'),
            controller: name,
            decoration: InputDecoration(
              labelText: '${i + 1}. ${context.t(HrDocuments.signerName)}',
            ),
          ),
          TextField(
            key: ValueKey('signer-email-$i'),
            controller: email,
            keyboardType: TextInputType.emailAddress,
            decoration: InputDecoration(labelText: context.t(HrDocuments.signerEmail)),
          ),
        ],
        TextButton.icon(
          onPressed: _add,
          icon: const Icon(LucideIcons.userPlus),
          label: Text(context.t(HrDocuments.addSigner)),
        ),
        const SizedBox(height: Space.md),
        FilledButton(
          key: const ValueKey('send-now'),
          onPressed: () => Navigator.of(context).pop([
            for (final (i, (name, email)) in _rows.indexed)
              if (name.text.trim().isNotEmpty || email.text.trim().isNotEmpty)
                HrSigner(
                  name: name.text,
                  email: email.text,
                  kind: i == 0 && widget.about != null ? 'employee' : 'external',
                  order: i + 1,
                  status: 'pending',
                ),
          ]),
          child: Text(context.t(HrDocuments.sendNow)),
        ),
      ],
    ),
  );
}
