// The job-search agent (ADR-0026, decision 9). It runs on Dutiva's server:
// here the candidate turns it on, names the boards it watches, asks for a
// search now, and reads what it prepared: approve and send, skip, or open
// the posting to apply by hand. Each package waits for their tap unless
// they agreed, in the consent's own words, to applications sent in their
// name up to a daily limit; stopping is one tap, and raising the limit
// asks again (ADR-0034, amended 2026-11-27; the core and the server's
// check hold the rule).

import 'package:dutiva_l10n/careers.dart';
import 'package:dutiva_l10n/dutiva_l10n.dart';
import 'package:material_ui/material_ui.dart';
import 'package:url_launcher/url_launcher.dart';

import 'core_port.dart';
import 'ui.dart';
import 'workspace.dart';

import 'package:dutiva_design/copy_text.dart';
import 'package:dutiva_design/motion.dart';

class AgentScreen extends StatefulWidget {
  const AgentScreen({super.key, required this.workspace});
  final Workspace workspace;

  @override
  State<AgentScreen> createState() => _AgentScreenState();
}

class _AgentScreenState extends State<AgentScreen> {
  CareersAgentSettings? _s;
  List<CareersAgentApplication> _log = const [];
  final _keywords = TextEditingController();
  final _locations = TextEditingController();
  final _boards = TextEditingController();
  final _score = TextEditingController();
  final _cap = TextEditingController();
  bool _enabled = false;
  bool _remote = true;
  String _autonomy = 'review';
  Msg? _error;
  String? _scanned;
  bool _scanning = false;

  CorePort get _core => widget.workspace.core;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    for (final c in [_keywords, _locations, _boards, _score, _cap]) {
      c.dispose();
    }
    super.dispose();
  }

  Future<void> _load() async {
    final s = await _core.agentSettings();
    final log = await _core.agentApplications();
    if (!mounted) return;
    setState(() {
      _s = s;
      _log = log;
      _enabled = s.enabled;
      _remote = s.remoteOk;
      _autonomy = s.autonomy;
      _keywords.text = s.keywords.join(', ');
      _locations.text = s.locations.join(', ');
      _boards.text = s.boards.join(', ');
      _score.text = '${s.minMatchScore}';
      _cap.text = '${s.dailyApplyCap}';
    });
  }

  /// Choosing to have the agent apply asks for consent first, in its own
  /// words; nothing changes until the candidate agrees.
  Future<void> _choose(String v) async {
    if (v != 'auto_submit' || _s?.autoSubmitConsentedAt != null) {
      setState(() => _autonomy = v);
      if (v == 'review' && _s?.autoSubmitConsentedAt != null) await _stop();
      return;
    }
    await _askConsent();
  }

  Future<void> _askConsent() async {
    final cap = int.tryParse(_cap.text.trim()) ?? 0;
    if (cap < 1 || cap > 25) {
      setState(() => _error = CareersRules.codes['bad_number']);
      return;
    }
    final agreed =
        await showAdaptiveDialog<bool>(
          context: context,
          animationStyle: motionStyle(context),
          builder: (c) => AlertDialog.adaptive(
            title: Text(c.t(CareersAgent.consentTitle)),
            content: Text(c.tf(CareersAgent.consentBody, {'cap': '$cap'})),
            actions: [
              TextButton(
                key: const ValueKey('consent-no'),
                onPressed: () => Navigator.of(c).pop(false),
                child: Text(c.t(CareersAgent.consentNotNow)),
              ),
              TextButton(
                key: const ValueKey('consent-yes'),
                onPressed: () => Navigator.of(c).pop(true),
                child: Text(c.t(CareersAgent.consentAgree)),
              ),
            ],
          ),
        ) ==
        true;
    if (!agreed) return;
    try {
      await _core.consentAutoSubmit(CareersAgent.consentVersion, cap);
      Feel.commit();
      await widget.workspace.changed();
      setState(() => _error = null);
      await _load();
    } on Failure catch (f) {
      setState(() => _error = failureWords(f));
    }
  }

  Future<void> _stop() async {
    try {
      await _core.withdrawAutoSubmit();
      Feel.commit();
      await widget.workspace.changed();
      if (mounted) say(context, CareersAgent.consentStopped);
      await _load();
    } on Failure catch (f) {
      setState(() => _error = failureWords(f));
    }
  }

  Future<void> _save() async {
    try {
      await _core.saveAgentSettings(
        CareersAgentSettings(
          enabled: _enabled,
          autonomy: _autonomy,
          keywords: words(_keywords.text),
          locations: words(_locations.text),
          remoteOk: _remote,
          minMatchScore: int.tryParse(_score.text.trim()) ?? -1,
          boards: words(_boards.text),
          dailyApplyCap: int.tryParse(_cap.text.trim()) ?? 0,
          pendingSync: false,
        ),
      );
      Feel.commit();
      await widget.workspace.changed();
      if (mounted) say(context, CareersCommon.saved);
      setState(() => _error = null);
      await _load();
    } on Failure catch (f) {
      if (f.code == 'consent_needed') {
        setState(() => _error = CareersAgent.consentAgain);
        await _askConsent();
        return;
      }
      setState(() => _error = failureWords(f));
    }
  }

  Future<void> _scan() async {
    if (_scanning) return;
    final words = context.tf;
    setState(() {
      _scanning = true;
      _error = null;
    });
    try {
      final r = await _core.agentScan();
      await widget.workspace.sync();
      if (mounted) {
        setState(
          () => _scanned = words(CareersAgent.scanned, {
            'found': '${r.discovered}',
            'prepared': '${r.prepared}',
            'sent': '${r.submitted}',
          }),
        );
      }
      await _load();
    } on Failure catch (f) {
      if (mounted) setState(() => _error = failureWords(f));
    } finally {
      if (mounted) setState(() => _scanning = false);
    }
  }

  Future<void> _act(Future<void> Function() act) async {
    try {
      await act();
      Feel.commit();
      await widget.workspace.changed();
      await _load();
    } on Failure catch (f) {
      setState(() => _error = failureWords(f));
    }
  }

  @override
  Widget build(BuildContext context) {
    if (_s == null) {
      return const Scaffold(body: Center(child: CircularProgressIndicator.adaptive()));
    }
    return CareersScreen(
      title: context.t(CareersAgent.title),
      children: [
        Quiet(context.t(CareersAgent.intro)),
        const SizedBox(height: 16),
        CareersCard(
          children: [
            Toggle('agent-enabled', CareersAgent.enabled, _enabled, (v) {
              setState(() => _enabled = v);
            }),
            Choice<String>('agent-autonomy', CareersAgent.autonomy, _autonomy, const {
              'review': CareersAgent.review,
              'auto_submit': CareersAgent.autoSubmit,
            }, (v) => _choose(v ?? _autonomy)),
            if (_s!.autoSubmitConsentedAt case final at?) ...[
              Quiet(
                context.tf(CareersAgent.consentGiven, {
                  'date': at.length >= 10 ? at.substring(0, 10) : at,
                  'cap': '${_s!.autoSubmitConsentedCap ?? ''}',
                }),
                key: const ValueKey('consent-given'),
              ),
              Align(
                alignment: AlignmentDirectional.centerStart,
                child: TextButton(
                  key: const ValueKey('consent-stop'),
                  onPressed: _stop,
                  child: Text(context.t(CareersAgent.consentStop)),
                ),
              ),
            ],
            const SizedBox(height: 12),
            Field('agent-boards', CareersAgent.boards, _boards, help: CareersAgent.boardsHint),
            Field(
              'agent-keywords',
              CareersAgent.keywords,
              _keywords,
              help: CareersAgent.keywordsHint,
            ),
            Field(
              'agent-locations',
              CareersAgent.locations,
              _locations,
              help: CareersAgent.locationsHint,
            ),
            Toggle('agent-remote', CareersAgent.remote, _remote, (v) {
              setState(() => _remote = v);
            }),
            Field('agent-score', CareersAgent.minScore, _score, type: TextInputType.number),
            Field('agent-cap', CareersAgent.cap, _cap, type: TextInputType.number),
            SyncLine(
              pending: _s!.pendingSync,
              error: _s!.syncError,
              useServerKey: const ValueKey('agent-settings-use-server-row'),
              keepLocalKey: const ValueKey('agent-settings-keep-local-row'),
              onUseServer: () async {
                await attempt(
                  context,
                  widget.workspace,
                  () => widget.workspace.core.useServerRow('agent_settings', ''),
                );
              },
              onKeepLocal: () async {
                await attempt(
                  context,
                  widget.workspace,
                  () => widget.workspace.core.keepLocalRow('agent_settings', ''),
                );
              },
            ),
            if (_error != null) FormError(context.t(_error!)),
            const SizedBox(height: 8),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                FilledButton(
                  key: const ValueKey('agent-save'),
                  onPressed: _save,
                  child: Text(context.t(CareersAgent.saveSettings)),
                ),
                OutlinedButton(
                  key: const ValueKey('agent-scan'),
                  onPressed: _scanning ? null : _scan,
                  child: Text(context.t(CareersAgent.scan)),
                ),
              ],
            ),
            if (_scanned != null) Semantics(liveRegion: true, child: Text(_scanned!)),
          ],
        ),
        CareersCard(
          title: context.t(CareersAgent.log),
          children: [
            if (_log.isEmpty) Quiet(context.t(CareersAgent.logEmpty)),
            for (final a in _log)
              ExpansionTile(
                expansionAnimationStyle: motionStyle(context),
                key: ValueKey('package-${a.id}'),
                tilePadding: EdgeInsets.zero,
                leading: StatusChip(a.status, CareersAgent.status(a.status)),
                title: Text(a.title),
                subtitle: Text(
                  [
                    a.company,
                    a.location,
                    if (a.matchScore case final s?)
                      context.tf(CareersClaire.score, {'score': '$s'}),
                  ].where((x) => x.isNotEmpty).join(' · '),
                ),
                children: [
                  if (a.status == 'queued') Quiet(context.t(CareersAgent.queuedBody)),
                  if (a.status == 'unconfirmed') Quiet(context.t(CareersAgent.unconfirmedBody)),
                  if (a.error case final error?)
                    if (error != 'submission_outcome_unconfirmed')
                      Quiet('${context.t(CareersAgent.error)}: $error'),
                  if (a.channel case final channel?)
                    Quiet('${context.t(CareersAgent.channel)}: $channel'),
                  if (a.submittedAt case final at?)
                    Quiet(
                      '${context.t(CareersAgent.sentAt)}: ${formatDay(at.length >= 10 ? at.substring(0, 10) : at, french: context.isFrench)}',
                    ),
                  SyncLine(
                    pending: a.pendingSync,
                    error: a.syncError,
                    useServerKey: ValueKey('package-${a.id}-use-server-row'),
                    keepLocalKey: ValueKey('package-${a.id}-keep-local-row'),
                    onUseServer: () async {
                      await attempt(
                        context,
                        widget.workspace,
                        () => widget.workspace.core.useServerRow('agent_application', a.id),
                      );
                    },
                    onKeepLocal: () async {
                      await attempt(
                        context,
                        widget.workspace,
                        () => widget.workspace.core.keepLocalRow('agent_application', a.id),
                      );
                    },
                  ),
                  if (a.tailoredResume.isNotEmpty)
                    CareersCard(
                      title: context.t(CareersAgent.tailored),
                      children: [CopyableText(a.tailoredResume)],
                    ),
                  if (a.coverLetter.isNotEmpty)
                    CareersCard(
                      title: context.t(CareersAgent.letter),
                      children: [CopyableText(a.coverLetter)],
                    ),
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: [
                      if (a.awaiting)
                        FilledButton(
                          key: ValueKey('approve-${a.id}'),
                          onPressed: () => _act(() async {
                            await _core.agentSubmit(a.id);
                          }),
                          child: Text(context.t(CareersAgent.approve)),
                        ),
                      if (a.awaiting || a.status == 'unconfirmed')
                        TextButton(
                          key: ValueKey('skip-${a.id}'),
                          onPressed: () => _act(() => _core.agentSkip(a.id)),
                          child: Text(
                            context.t(
                              a.status == 'unconfirmed' ? CareersAgent.close : CareersAgent.skip,
                            ),
                          ),
                        ),
                      if (safeHttpsUri((a.applyUrl?.isNotEmpty ?? false) ? a.applyUrl! : a.url)
                          case final uri?)
                        TextButton(
                          onPressed: () => launchUrl(uri),
                          child: Text(context.t(CareersAgent.openPosting)),
                        ),
                    ],
                  ),
                  const SizedBox(height: 8),
                ],
              ),
          ],
        ),
      ],
    );
  }
}
