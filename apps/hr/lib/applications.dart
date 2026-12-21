// The applications inbox (ADR-0026, build order step 0): what candidates
// sent through the careers portal to the organization's postings. The
// core keeps a copy, so the inbox reads offline. An employer moves an
// application's status and nothing else (the server's guard); the
// statuses an employer may choose are the core's, and `withdrawn` is the
// candidate's alone. The match score is the server's signal (rule 3): this
// screen shows it and says that a person decides.

import 'package:dutiva_design/copy_text.dart';
import 'package:dutiva_design/frame.dart';
import 'package:dutiva_design/hr.dart';
import 'package:dutiva_l10n/dutiva_l10n.dart';
import 'package:dutiva_l10n/hr.dart';
import 'package:material_ui/material_ui.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import 'adaptive.dart';
import 'core_port.dart';
import 'records.dart' show ChoiceField, SyncLine;
import 'screens.dart';
import 'sections.dart';
import 'sign_in.dart' show FormError;
import 'workspace.dart';

/// The local day an RFC 3339 time falls on, in words.
String _applied(BuildContext context, String at) {
  final t = DateTime.tryParse(at)?.toLocal();
  if (t == null) return at;
  final iso =
      '${t.year.toString().padLeft(4, '0')}-${t.month.toString().padLeft(2, '0')}-'
      '${t.day.toString().padLeft(2, '0')}';
  return formatDay(iso, french: context.isFrench);
}

/// An application's status in its one colour.
class ApplicationStatusText extends StatelessWidget {
  const ApplicationStatusText(this.status, {super.key});
  final String status;

  @override
  Widget build(BuildContext context) => Text(
    context.t(HrHiring.applicationStatusName(status)),
    style: TextStyle(color: DutivaTokens.of(context).status(status), fontWeight: FontWeight.w600),
  );
}

/// Every application to the organization's postings, newest first.
class ApplicationsScreen extends StatefulWidget {
  const ApplicationsScreen({super.key, required this.workspace});
  final Workspace workspace;

  @override
  State<ApplicationsScreen> createState() => _ApplicationsScreenState();
}

class _ApplicationsScreenState extends State<ApplicationsScreen> {
  List<HrApplication>? _apps;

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
    final a = await widget.workspace.core.applications();
    if (mounted) setState(() => _apps = a);
  }

  @override
  Widget build(BuildContext context) {
    final apps = _apps;
    final t = DutivaTokens.of(context);
    return (apps == null)
        ? DutivaPage(
            title: context.t(HrHiring.applications),
            body: const Center(child: CircularProgressIndicator.adaptive()),
          )
        : DutivaPage(
            title: context.t(HrHiring.applications),
            padding: const EdgeInsets.all(Space.lg),
            children: [
              if (!widget.workspace.writes) ...[
                Quiet(context.t(HrAccess.readOnly)),
                const SizedBox(height: Space.md),
              ],
              if (apps.isEmpty)
                HrCard(
                  title: context.t(HrHiring.applicationsEmpty),
                  children: [Quiet(context.t(HrHiring.applicationsEmptyBody))],
                )
              else
                HrCard(
                  children: [
                    Builder(
                      builder: (context) {
                        Widget row(HrApplication a) => ListTile(
                          key: ValueKey('application-${a.id}'),
                          contentPadding: EdgeInsets.zero,
                          title: Text(
                            a.candidateName ?? '—',
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                          ),
                          subtitle: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                [
                                  a.postingTitle ?? '—',
                                  ?a.candidateLocation,
                                  _applied(context, a.appliedAt),
                                ].join(' · '),
                                style: TextStyle(color: t.text2),
                              ),
                              ApplicationStatusText(a.status),
                              SyncLine(
                                pending: a.pendingSync,
                                error: a.syncError,
                                workspace: widget.workspace,
                                kind: 'application',
                                id: a.id,
                              ),
                            ],
                          ),
                          trailing: Icon(LucideIcons.chevronRight, color: t.text3),
                          onTap: () => Navigator.of(context).push(
                            MaterialPageRoute<void>(
                              builder: (_) => ApplicationScreen(
                                workspace: widget.workspace,
                                applicationId: a.id,
                              ),
                            ),
                          ),
                        );
                        bool done(HrApplication a) =>
                            a.status == 'hired' ||
                            a.status == 'rejected' ||
                            a.status == 'withdrawn';
                        final open = [
                          for (final a in apps)
                            if (!done(a)) a,
                        ];
                        final finished = [
                          for (final a in apps)
                            if (done(a)) a,
                        ];
                        Widget capped(List<HrApplication> applications, String key) => CappedList(
                          count: applications.length,
                          cap: 3,
                          toggleKey: key,
                          row: (i) => row(applications[i]),
                          showAllLabel: () =>
                              context.tf(HrCommon.showAll, {'n': '${applications.length}'}),
                          showFewerLabel: context.t(HrCommon.showFewer),
                        );
                        return Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            if (open.isNotEmpty)
                              Disclosure(
                                title: context.t(HrCommon.openNow),
                                count: open.length,
                                toggleKey: 'applications-open',
                                open: true,
                                child: capped(open, 'applications-open-cap'),
                              ),
                            if (finished.isNotEmpty)
                              Disclosure(
                                title: context.t(HrCommon.finished),
                                count: finished.length,
                                toggleKey: 'applications-finished',
                                child: capped(finished, 'applications-finished-cap'),
                              ),
                          ],
                        );
                      },
                    ),
                  ],
                ),
            ],
          );
  }
}

/// One application: who sent it, for what, what they sent, and its status.
class ApplicationScreen extends StatefulWidget {
  const ApplicationScreen({super.key, required this.workspace, required this.applicationId});
  final Workspace workspace;
  final String applicationId;

  @override
  State<ApplicationScreen> createState() => _ApplicationScreenState();
}

class _ApplicationScreenState extends State<ApplicationScreen> {
  HrApplication? _a;
  Msg? _error;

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
    final all = await widget.workspace.core.applications();
    if (mounted) {
      setState(() => _a = all.where((a) => a.id == widget.applicationId).firstOrNull);
    }
  }

  Future<void> _move(String? status) async {
    final a = _a;
    if (status == null || a == null || status == a.status) return;
    try {
      await widget.workspace.core.setApplicationStatus(a.id, status);
      Feel.commit();
      setState(() => _error = null);
      widget.workspace.changed();
    } on Failure catch (f) {
      setState(() => _error = ruleMessage(f));
    }
  }

  Widget _text(Msg title, String body, Key key) => HrCard(
    title: context.t(title),
    children: [CopyableText(body, textKey: key)],
  );

  @override
  Widget build(BuildContext context) {
    final a = _a;
    final t = DutivaTokens.of(context);
    final core = widget.workspace.core;
    return (a == null)
        ? DutivaPage(
            title: context.t(HrHiring.applications),
            body: const Center(child: CircularProgressIndicator.adaptive()),
          )
        : DutivaPage(
            title: a.candidateName,
            padding: const EdgeInsets.all(Space.lg),
            children: [
              HrCard(
                title: a.postingTitle ?? '—',
                children: [
                  for (final line in [
                    a.candidateHeadline,
                    a.candidateEmail,
                    a.candidateLocation,
                    _applied(context, a.appliedAt),
                  ])
                    if (line != null)
                      Padding(
                        padding: const EdgeInsets.only(bottom: Space.xs),
                        child: CopyableText(line, style: TextStyle(color: t.text2)),
                      ),
                  const SizedBox(height: Space.sm),
                  SyncLine(
                    pending: a.pendingSync,
                    error: a.syncError,
                    workspace: widget.workspace,
                    kind: 'application',
                    id: a.id,
                  ),
                  if (a.status == 'withdrawn') ...[
                    ApplicationStatusText(a.status),
                    const SizedBox(height: Space.xs),
                    Quiet(context.t(HrHiring.withdrawnNote)),
                  ] else if (!widget.workspace.writes) ...[
                    ApplicationStatusText(a.status),
                    const SizedBox(height: Space.xs),
                    Quiet(context.t(HrAccess.readOnly)),
                  ] else
                    ChoiceField(
                      key: const ValueKey('application-status'),
                      label: HrHiring.status,
                      value: a.status,
                      options: core.applicationStatusChoices(a.status),
                      name: (v) => HrHiring.applicationStatusName(v ?? ''),
                      onChanged: _move,
                    ),
                  if (_error != null) FormError(context.t(_error!)),
                ],
              ),
              if (a.matchScore case final score?)
                HrCard(
                  title: context.t(HrHiring.match),
                  children: [
                    Text(
                      '$score / 100',
                      key: const ValueKey('application-match'),
                      style: const TextStyle(
                        fontFeatures: [FontFeature.tabularFigures()],
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    const SizedBox(height: Space.xs),
                    Quiet(context.t(HrHiring.matchNote)),
                  ],
                ),
              if (a.coverLetter case final letter?)
                _text(HrHiring.coverLetter, letter, const ValueKey('application-letter')),
              if (a.resume.trim().isNotEmpty)
                _text(HrHiring.submittedResume, a.resume, const ValueKey('application-resume')),
              if (a.suggestions.isNotEmpty)
                HrCard(
                  title: context.t(HrHiring.suggestions),
                  children: [
                    CappedList(
                      count: a.suggestions.length,
                      cap: 3,
                      toggleKey: 'application-suggestions-cap',
                      row: (i) => Padding(
                        padding: const EdgeInsets.only(bottom: Space.xs),
                        child: Text('·  ${a.suggestions[i]}'),
                      ),
                      showAllLabel: () =>
                          context.tf(HrCommon.showAll, {'n': '${a.suggestions.length}'}),
                      showFewerLabel: context.t(HrCommon.showFewer),
                    ),
                  ],
                ),
            ],
          );
  }
}
