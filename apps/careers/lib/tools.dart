// The four AI tools (ADR-0026, decision 8), on Dutiva's `candidate-ai`: tailor
// the résumé, draft a cover letter, see how well it matches, prepare for the
// interview. Over the profile's résumé and a role: a posting on the board,
// one applied to, or one pasted. Each answer is a draft to read and change;
// the match score is a working signal, never a hiring decision.

import 'package:dutiva_design/copy_text.dart';
import 'package:dutiva_l10n/careers.dart';
import 'package:dutiva_l10n/dutiva_l10n.dart';
import 'package:material_ui/material_ui.dart';

import 'board.dart';
import 'core_port.dart';
import 'profile.dart';
import 'ui.dart';
import 'workspace.dart';

class ToolsScreen extends StatefulWidget {
  const ToolsScreen({super.key, required this.workspace, this.posting});
  final Workspace workspace;

  /// The posting to work on, when opened from one.
  final CareersPosting? posting;

  @override
  State<ToolsScreen> createState() => _ToolsScreenState();
}

class _ToolsScreenState extends State<ToolsScreen> {
  late CareersPosting? _posting = widget.posting;
  final _title = TextEditingController();
  final _description = TextEditingController();
  CareersToolResult? _result;
  bool _busy = false;
  Msg? _error;

  @override
  void initState() {
    super.initState();
    widget.workspace.addListener(_changed);
    _title.addListener(_changed);
    _description.addListener(_changed);
  }

  void _changed() {
    if (mounted) setState(() {});
  }

  @override
  void dispose() {
    widget.workspace.removeListener(_changed);
    _title.dispose();
    _description.dispose();
    super.dispose();
  }

  Future<void> _pick(String? postingId) async {
    if (postingId == null) return;
    final p = await widget.workspace.core.posting(postingId);
    if (!mounted) return;
    setState(() {
      _posting = p;
      _result = null;
      _error = p == null ? CareersBoard.notFoundBody : null;
    });
  }

  Future<void> _run(String tool) async {
    final p = _posting;
    final title = p?.title ?? _title.text;
    final description = p?.description ?? _description.text;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final r = await widget.workspace.core.tool(
        tool,
        title,
        description,
        p?.requirements ?? const [],
        '',
        context.isFrench ? 'fr' : 'en',
      );
      Feel.commit();
      if (mounted) setState(() => _result = r);
    } on Failure catch (f) {
      if (mounted) setState(() => _error = failureWords(f));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Widget _list(BuildContext context, Msg title, List<String> items) => CareersCard(
    title: context.t(title),
    children: [
      for (final i in items)
        Padding(padding: const EdgeInsets.only(bottom: 4), child: Text('·  $i')),
    ],
  );

  @override
  Widget build(BuildContext context) {
    final w = widget.workspace;
    final hasResume = w.profile?.resumeText.trim().isNotEmpty ?? false;
    final applied = w.applications.where((a) => a.postingTitle != null).toList();
    final r = _result;
    final p = _posting;
    final jobReady = p != null
        ? p.title.trim().isNotEmpty && p.description.trim().isNotEmpty
        : _title.text.trim().isNotEmpty && _description.text.trim().isNotEmpty;
    return CareersScreen(
      title: context.t(CareersCommon.aiTools),
      children: [
        Quiet(context.t(CareersClaire.toolsIntro)),
        const SizedBox(height: 8),
        Quiet(context.t(CareersClaire.toolsHedge)),
        const SizedBox(height: 16),
        if (!hasResume)
          CareersCard(
            title: context.t(CareersClaire.resumeRequired),
            children: [
              Quiet(context.t(CareersClaire.resumeRequiredBody)),
              const SizedBox(height: 8),
              Align(
                alignment: AlignmentDirectional.centerStart,
                child: FilledButton(
                  key: const ValueKey('tools-profile'),
                  onPressed: () => open(context, ProfileForm(workspace: w)),
                  child: Text(context.t(CareersBoard.profileRequiredCta)),
                ),
              ),
            ],
          )
        else ...[
          CareersCard(
            title: context.t(CareersClaire.pickJob),
            children: [
              if (p != null)
                Text('${p.title} · ${p.organizationName}')
              else ...[
                if (applied.isNotEmpty)
                  Choice<String>('tools-from-application', CareersClaire.fromApplication, null, {
                    for (final a in applied) a.postingId: Msg(a.postingTitle!, a.postingTitle!),
                  }, _pick),
                Quiet(context.t(CareersClaire.orPaste)),
                const SizedBox(height: 8),
                Field('tools-title', CareersClaire.jobTitle, _title),
                Field('tools-description', CareersClaire.jobDescription, _description, lines: 6),
              ],
            ],
          ),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              for (final (tool, name) in const [
                ('tailor-resume', CareersClaire.tailor),
                ('cover-letter', CareersClaire.letter),
                ('match-score', CareersClaire.match),
                ('interview-prep', CareersClaire.prep),
              ])
                OutlinedButton(
                  key: ValueKey('tool-$tool'),
                  onPressed: _busy || !jobReady ? null : () => _run(tool),
                  child: Text(context.t(name)),
                ),
            ],
          ),
          const SizedBox(height: 16),
          if (_busy) const Center(child: CircularProgressIndicator.adaptive()),
          if (_error != null) FormError(context.t(_error!)),
          if (r != null) ...[
            if (r.score case final s?)
              CareersCard(
                children: [
                  Text(
                    context.tf(CareersClaire.score, {'score': '$s'}),
                    key: const ValueKey('tool-score'),
                    style: const TextStyle(fontFeatures: [FontFeature.tabularFigures()]),
                  ),
                  const SizedBox(height: 4),
                  Quiet(context.t(CareersClaire.scoreHedge)),
                ],
              ),
            if (r.text case final t?)
              CareersCard(
                children: [
                  CopyableText(t, textKey: const ValueKey('tool-text')),
                  if (r.tool == 'cover-letter' && p != null) ...[
                    const SizedBox(height: 8),
                    Align(
                      alignment: AlignmentDirectional.centerStart,
                      child: TextButton(
                        key: const ValueKey('use-letter'),
                        onPressed: () =>
                            open(context, ApplyScreen(workspace: w, posting: p, coverLetter: t)),
                        child: Text(context.t(CareersClaire.useAsCover)),
                      ),
                    ),
                  ],
                ],
              ),
            if (r.suggestions.isNotEmpty) _list(context, CareersClaire.suggestions, r.suggestions),
            if (r.questions.isNotEmpty) _list(context, CareersClaire.questions, r.questions),
            if (r.talkingPoints.isNotEmpty)
              _list(context, CareersClaire.talkingPoints, r.talkingPoints),
          ],
        ],
      ],
    );
  }
}
