// The job board (ADR-0026, decision 6): the postings open today, as the core
// last read them, filtered and sorted by the core's rules (the web board's).
// A posting, then applying: once, with the profile's résumé unless the
// candidate changes it here, after a review that says who receives it.

import 'package:dutiva_design/copy_text.dart';
import 'package:dutiva_design/dutiva_design.dart';
import 'package:dutiva_l10n/careers.dart';
import 'package:dutiva_l10n/dutiva_l10n.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:material_ui/material_ui.dart';

import 'app.dart';
import 'assistant.dart';
import 'brand.dart';
import 'core_port.dart';
import 'profile.dart';
import 'tools.dart';
import 'ui.dart';
import 'workspace.dart';

/// A posting's salary as money, never a bare figure: a range or one amount,
/// a year or an hour. None when it is not published.
String? salaryOf(BuildContext context, CareersPosting p) {
  final fr = context.isFrench;
  String money(String v) => formatMoney(v, 'CAD', french: fr);
  final per = context.t(p.salaryPeriod == 'hour' ? CareersBoard.perHour : CareersBoard.perYear);
  final (lo, hi) = (p.salaryMin, p.salaryMax);
  if (lo == null && hi == null) return null;
  if (lo != null && hi != null && lo != hi) return '${money(lo)} – ${money(hi)}$per';
  return '${money((lo ?? hi)!)}$per';
}

/// The empty filter: everything, newest first.
CareersBoardFilter noFilter({String query = ''}) => CareersBoardFilter(
  query: query,
  location: '',
  workplace: '',
  employer: '',
  department: '',
  salaryMin: 0,
  sort: 'newest',
);

CareersBoardFilter _with(
  CareersBoardFilter f, {
  String? query,
  String? location,
  String? workplace,
  String? employer,
  String? department,
  int? salaryMin,
  String? sort,
}) => CareersBoardFilter(
  query: query ?? f.query,
  location: location ?? f.location,
  workplace: workplace ?? f.workplace,
  employer: employer ?? f.employer,
  department: department ?? f.department,
  salaryMin: salaryMin ?? f.salaryMin,
  sort: sort ?? f.sort,
);

class BoardScreen extends StatefulWidget {
  const BoardScreen({
    super.key,
    required this.workspace,
    required this.prefs,
    this.onClaire,
    this.onProfile,
  });
  final Workspace workspace;
  final Prefs prefs;

  /// Goes to Claire's place.
  final VoidCallback? onClaire;

  /// Goes to the profile's place.
  final VoidCallback? onProfile;

  @override
  State<BoardScreen> createState() => _BoardScreenState();
}

class _BoardScreenState extends State<BoardScreen> {
  CareersBoardFilter _filter = noFilter();
  List<CareersPosting> _postings = const [];
  CareersFacets? _facets;
  final _query = TextEditingController();

  Workspace get _w => widget.workspace;

  @override
  void initState() {
    super.initState();
    _w.addListener(_load);
    _load();
  }

  @override
  void dispose() {
    _w.removeListener(_load);
    _query.dispose();
    super.dispose();
  }

  int _loadSeq = 0;

  Future<void> _load() async {
    final seq = ++_loadSeq;
    final postings = await _w.core.board(_filter, _w.today);
    final facets = await _w.core.facets(_w.today);
    if (mounted && seq == _loadSeq) {
      setState(() {
        _postings = postings;
        _facets = facets;
      });
    }
  }

  void _set(CareersBoardFilter f) {
    setState(() => _filter = f);
    _load();
  }

  bool get _filtered =>
      _filter.query.trim().isNotEmpty ||
      _filter.location.isNotEmpty ||
      _filter.workplace.isNotEmpty ||
      _filter.employer.isNotEmpty ||
      _filter.department.isNotEmpty ||
      _filter.salaryMin > 0;

  Widget _filters(BuildContext context, CareersFacets f) {
    Map<String, Msg> options(List<String> values, Msg all) => {
      '': all,
      for (final v in values) v: Msg(v, v),
    };
    return ExpansionTile(
      expansionAnimationStyle: motionStyle(context),
      key: const ValueKey('filters'),
      tilePadding: EdgeInsets.zero,
      title: Text(context.t(CareersBoard.filters)),
      children: [
        if (f.locations.isNotEmpty)
          Choice<String>(
            'filter-location',
            CareersBoard.location,
            _filter.location,
            options(f.locations, CareersBoard.locationAll),
            (v) => _set(_with(_filter, location: v ?? '')),
          ),
        if (f.workplaces.isNotEmpty)
          Choice<String>('filter-workplace', CareersBoard.workplace, _filter.workplace, {
            '': CareersBoard.workplaceAll,
            for (final w in f.workplaces) w: CareersBoard.workplaceName(w),
          }, (v) => _set(_with(_filter, workplace: v ?? ''))),
        if (f.employers.length > 1)
          Choice<String>(
            'filter-employer',
            CareersBoard.employer,
            _filter.employer,
            options(f.employers, CareersBoard.employerAll),
            (v) => _set(_with(_filter, employer: v ?? '')),
          ),
        if (f.departments.isNotEmpty)
          Choice<String>(
            'filter-department',
            CareersBoard.department,
            _filter.department,
            options(f.departments, CareersBoard.departmentAll),
            (v) => _set(_with(_filter, department: v ?? '')),
          ),
        if (f.salaryBands.isNotEmpty)
          Choice<int>('filter-salary', CareersBoard.salary, _filter.salaryMin, {
            0: CareersBoard.salaryAll,
            for (final b in f.salaryBands)
              b: Msg(
                '${formatMoney('$b', 'CAD', french: false)}+',
                '${formatMoney('$b', 'CAD', french: true)} ou plus',
              ),
          }, (v) => _set(_with(_filter, salaryMin: v ?? 0))),
        Choice<String>('filter-sort', CareersBoard.sort, _filter.sort, const {
          'newest': CareersBoard.newest,
          'relevance': CareersBoard.relevance,
        }, (v) => _set(_with(_filter, sort: v ?? 'newest'))),
        if (_filtered)
          Align(
            alignment: AlignmentDirectional.centerStart,
            child: TextButton(
              key: const ValueKey('clear-filters'),
              onPressed: () {
                _query.clear();
                _set(noFilter());
              },
              child: Text(context.t(CareersBoard.clearAll)),
            ),
          ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final fr = context.isFrench;
    final f = _facets;
    return CareersPage(
      // Opened as Wellness opens its places: the brand, the welcome, and
      // Claire's warm corner, then the board.
      header: [
        BrandHeader(prefs: widget.prefs, onProfile: widget.onProfile),
        const SizedBox(height: Space.lg),
        Welcome(now: _w.clock, name: _w.profile?.name),
        const SizedBox(height: Space.md),
        WarmPanel(
          key: const ValueKey('claire-corner'),
          children: [
            Text(context.t(CareersCommon.claireCorner)),
            Align(
              alignment: AlignmentDirectional.centerStart,
              child: TextButton.icon(
                key: const ValueKey('ask-claire'),
                icon: const Icon(LucideIcons.messageCircle),
                onPressed: widget.onClaire,
                label: Text(context.t(CareersCommon.askClaire)),
              ),
            ),
          ],
        ),
        // Claire's help (ADR-0034): asked once the candidate has a
        // profile, then what waits for their tap.
        if (_w.profile != null && _w.agent?.chosen == false) ...[
          const SizedBox(height: Space.md),
          AgentQuestion(host: _w, look: careersLook),
        ],
        if (_w.proposals.isNotEmpty) ...[
          const SizedBox(height: Space.md),
          AgentSuggestions(host: _w, look: careersLook),
        ],
        const SizedBox(height: Space.xl),
      ],
      title: context.t(CareersBoard.title),
      children: [
        Quiet(context.t(CareersBoard.subtitle)),
        if (_w.notice case final n?) ...[const SizedBox(height: Space.sm), Quiet(context.t(n))],
        const SizedBox(height: Space.md),
        TextField(
          key: const ValueKey('search'),
          controller: _query,
          textInputAction: TextInputAction.search,
          onChanged: (q) => _set(_with(_filter, query: q)),
          decoration: InputDecoration(
            prefixIcon: const Icon(LucideIcons.search),
            hintText: context.t(CareersBoard.search),
          ),
        ),
        if (f != null) _filters(context, f),
        const SizedBox(height: Space.sm),
        if (_postings.isEmpty)
          CareersCard(
            title: context.t(_filtered ? CareersBoard.noResults : CareersBoard.empty),
            children: [
              Quiet(context.t(_filtered ? CareersBoard.noResultsBody : CareersBoard.emptyBody)),
            ],
          )
        else ...[
          Semantics(
            liveRegion: true,
            child: Quiet(
              context.tf(_postings.length == 1 ? CareersBoard.foundOne : CareersBoard.found, {
                'count': '${_postings.length}',
              }),
            ),
          ),
          const SizedBox(height: Space.sm),
          CareersCard(
            children: [
              for (final p in _postings)
                RecordTile(
                  key: ValueKey('posting-${p.id}'),
                  title: p.title,
                  subtitle: [
                    p.organizationName,
                    p.location,
                    context.t(CareersBoard.workplaceName(p.workplace)),
                    ?salaryOf(context, p),
                    if (p.posted != null)
                      '${context.t(CareersBoard.posted)} ${formatDay(p.posted!.substring(0, 10), french: fr)}',
                  ].where((s) => s.isNotEmpty).join(' · '),
                  onTap: () => open(context, PostingScreen(workspace: _w, postingId: p.id)),
                ),
            ],
          ),
          const CaughtUp(),
        ],
        const Disclaimer(),
      ],
    );
  }
}

/// One posting, in the employer's words.
class PostingScreen extends StatefulWidget {
  const PostingScreen({super.key, required this.workspace, required this.postingId});
  final Workspace workspace;
  final String postingId;

  @override
  State<PostingScreen> createState() => _PostingScreenState();
}

class _PostingScreenState extends State<PostingScreen> {
  CareersPosting? _p;
  bool _loaded = false;

  @override
  void initState() {
    super.initState();
    widget.workspace.addListener(_load);
    _load();
  }

  @override
  void dispose() {
    widget.workspace.removeListener(_load);
    super.dispose();
  }

  Future<void> _load() async {
    final p = await widget.workspace.core.posting(widget.postingId);
    if (mounted && (p != null || !_loaded)) {
      setState(() {
        _p = p ?? _p;
        _loaded = true;
      });
    }
  }

  Widget _list(BuildContext context, Msg title, List<String> items) => CareersCard(
    title: context.t(title),
    children: [
      for (final i in items)
        Padding(
          padding: const EdgeInsets.only(bottom: Space.xs),
          child: Text('·  $i'),
        ),
    ],
  );

  @override
  Widget build(BuildContext context) {
    final p = _p;
    final w = widget.workspace;
    final fr = context.isFrench;
    if (!_loaded) {
      return const Scaffold(body: Center(child: CircularProgressIndicator.adaptive()));
    }
    if (p == null) {
      return CareersScreen(
        title: context.t(CareersBoard.notFound),
        children: [Quiet(context.t(CareersBoard.notFoundBody))],
      );
    }
    final applied = w.applications.any((a) => a.postingId == p.id);
    return CareersScreen(
      title: p.title,
      children: [
        Text(p.organizationName, style: Theme.of(context).textTheme.titleMedium),
        const SizedBox(height: Space.xs),
        Quiet(
          [
            p.location,
            context.t(CareersBoard.workplaceName(p.workplace)),
            p.employment,
          ].where((s) => s.isNotEmpty).join(' · '),
        ),
        if (salaryOf(context, p) case final s?)
          Padding(
            padding: const EdgeInsets.only(top: Space.xs),
            child: Text(
              '${context.t(CareersBoard.salaryLabel)}: $s',
              style: const TextStyle(fontFeatures: [FontFeature.tabularFigures()]),
            ),
          ),
        if (p.closing != null)
          Quiet(
            '${context.t(CareersBoard.closes)} ${formatDay(p.closing!.substring(0, 10), french: fr)}',
          ),
        const SizedBox(height: Space.md),
        if (applied)
          CareersCard(children: [Text(context.t(CareersBoard.alreadyApplied))])
        else
          FilledButton(
            key: const ValueKey('apply'),
            onPressed: () => open(context, ApplyScreen(workspace: w, posting: p)),
            child: Text(context.t(CareersBoard.applyCta)),
          ),
        const SizedBox(height: Space.sm),
        OutlinedButton.icon(
          key: const ValueKey('tools-for-posting'),
          icon: const Icon(LucideIcons.sparkles),
          onPressed: () => open(context, ToolsScreen(workspace: w, posting: p)),
          label: Text(context.t(CareersCommon.aiTools)),
        ),
        const SizedBox(height: Space.md),
        if (p.description.trim().isNotEmpty)
          CareersCard(
            title: context.t(CareersBoard.aboutRole),
            children: [CopyableText(p.description)],
          ),
        if (p.responsibilities.isNotEmpty)
          _list(context, CareersBoard.responsibilities, p.responsibilities),
        if (p.requirements.isNotEmpty) _list(context, CareersBoard.requirements, p.requirements),
        if (p.benefits.isNotEmpty) _list(context, CareersBoard.benefits, p.benefits),
        if (p.employerBlurb case final b?)
          CareersCard(
            title: context.tf(CareersBoard.about, {'employer': p.organizationName}),
            children: [Text(b)],
          ),
      ],
    );
  }
}

/// Applying: the cover letter, the résumé (the profile's unless changed
/// here), then a review that says who receives it.
class ApplyScreen extends StatefulWidget {
  const ApplyScreen({super.key, required this.workspace, required this.posting, this.coverLetter});
  final Workspace workspace;
  final CareersPosting posting;

  /// A letter drafted by the tools, to start from.
  final String? coverLetter;

  @override
  State<ApplyScreen> createState() => _ApplyScreenState();
}

class _ApplyScreenState extends State<ApplyScreen> {
  late final _letter = TextEditingController(
    text: widget.coverLetter ?? widget.workspace.profile?.coverLetter ?? '',
  );
  late final _resume = TextEditingController(text: widget.workspace.profile?.resumeText ?? '');
  Msg? _error;
  bool _done = false;
  bool _sending = false;
  late bool _couldApply = widget.workspace.canApply;

  @override
  void initState() {
    super.initState();
    widget.workspace.addListener(_workspaceChanged);
  }

  void _workspaceChanged() {
    final w = widget.workspace;
    final can = w.canApply;
    if (!_couldApply && can) {
      if (_letter.text.trim().isEmpty) _letter.text = w.profile?.coverLetter ?? _letter.text;
      if (_resume.text.trim().isEmpty) _resume.text = w.profile?.resumeText ?? _resume.text;
    }
    _couldApply = can;
    if (mounted) setState(() {});
  }

  @override
  void dispose() {
    widget.workspace.removeListener(_workspaceChanged);
    _letter.dispose();
    _resume.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    final w = widget.workspace;
    final p = widget.posting;
    final ok = await confirm(
      context,
      CareersBoard.confirmTitle,
      Msg(
        CareersBoard.confirmBody.en.replaceAll('{employer}', p.organizationName),
        CareersBoard.confirmBody.fr.replaceAll('{employer}', p.organizationName),
      ),
      CareersBoard.confirmSubmit,
    );
    if (!ok || _sending) return;
    setState(() => _sending = true);
    try {
      final resume = _resume.text.trim() == (w.profile?.resumeText ?? '').trim()
          ? ''
          : _resume.text;
      await w.core.apply(p.id, _letter.text.trim().isEmpty ? null : _letter.text, resume, w.today);
      Feel.commit();
      await w.changed();
      if (mounted) setState(() => _done = true);
    } on Failure catch (f) {
      if (mounted) setState(() => _error = failureWords(f));
    } finally {
      if (mounted) setState(() => _sending = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final w = widget.workspace;
    final p = widget.posting;
    if (_done) {
      return CareersScreen(
        title: context.t(CareersBoard.submitted),
        children: [
          Semantics(
            liveRegion: true,
            child: Text(context.tf(CareersBoard.submittedBody, {'employer': p.organizationName})),
          ),
        ],
      );
    }
    if (!w.canApply) {
      return CareersScreen(
        title: '${context.t(CareersBoard.applyTitle)} ${p.title}',
        children: [
          Text(context.t(CareersBoard.profileRequired)),
          const SizedBox(height: Space.md),
          FilledButton(
            key: const ValueKey('go-profile'),
            onPressed: () => open(context, ProfileForm(workspace: w)),
            child: Text(context.t(CareersBoard.profileRequiredCta)),
          ),
        ],
      );
    }
    return CareersScreen(
      title: '${context.t(CareersBoard.applyTitle)} ${p.title}',
      children: [
        Quiet(context.t(CareersBoard.applyIntro)),
        const SizedBox(height: Space.md),
        Field(
          'cover-letter',
          CareersBoard.coverLetter,
          _letter,
          lines: 6,
          help: CareersBoard.coverLetterHint,
        ),
        Field(
          'resume',
          CareersBoard.resume,
          _resume,
          lines: 8,
          help: CareersBoard.resumeFromProfile,
        ),
        if (_error != null) FormError(context.t(_error!)),
        const SizedBox(height: Space.md),
        FilledButton(
          key: const ValueKey('submit-application'),
          onPressed: _sending ? null : _submit,
          child: Text(context.t(CareersBoard.submit)),
        ),
      ],
    );
  }
}
