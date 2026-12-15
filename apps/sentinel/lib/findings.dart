// Findings (ADR-0024, decision 3): the board in triage order, a finding's
// evidence and history, triage and risk-accepts. The server writes the
// finding; a person acknowledges or dismisses it, or an owner or admin
// accepts its risk. Nothing here offers `resolved`: that belongs to the
// check that passes.

import 'package:dutiva_design/dutiva_design.dart';
import 'package:dutiva_l10n/dutiva_l10n.dart';
import 'package:dutiva_l10n/sentinel.dart';
import 'package:material_ui/material_ui.dart';

import 'core_port.dart';
import 'ui.dart';
import 'vigil.dart';
import 'workspace.dart';

bool _open(String status) => const {'new', 'acknowledged', 'reopened'}.contains(status);

class FindingsScreen extends StatelessWidget {
  const FindingsScreen({super.key, required this.workspace});
  final Workspace workspace;

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: workspace,
    builder: (context, _) {
      final all = workspace.findings;
      final open = [
        for (final f in all)
          if (_open(f.status)) f,
      ];
      final closed = [
        for (final f in all)
          if (!_open(f.status)) f,
      ];
      return SentinelPage(
        actions: [VigilButton(workspace: workspace)],
        title: context.t(SentinelCommon.findings),
        children: [
          Quiet(context.t(SentinelFindings.intro)),
          const SizedBox(height: Space.md),
          if (all.isEmpty)
            SentinelCard(
              key: const ValueKey('empty-findings'),
              children: [Quiet(context.t(SentinelFindings.empty))],
            )
          else ...[
            SentinelCard(
              title: context.t(SentinelFindings.open),
              children: [
                if (open.isEmpty) Quiet(context.t(SentinelFindings.queueEmpty)),
                for (final f in open) FindingTile(workspace: workspace, finding: f),
              ],
            ),
            if (closed.isNotEmpty)
              SentinelCard(
                title: context.t(SentinelFindings.closed),
                children: [for (final f in closed) FindingTile(workspace: workspace, finding: f)],
              ),
          ],
        ],
      );
    },
  );
}

/// A finding in a list: its severity and status in words, its title, its asset.
class FindingTile extends StatelessWidget {
  const FindingTile({super.key, required this.workspace, required this.finding});
  final Workspace workspace;
  final SentinelFinding finding;

  @override
  Widget build(BuildContext context) {
    final f = finding;
    final asset = workspace.asset(f.assetId);
    return RecordTile(
      key: ValueKey('finding-${f.id}'),
      title: inLang(context, f.titleEn, f.titleFr),
      subtitle: [
        context.t(SentinelFindings.statuses[f.status] ?? SentinelCommon.none),
        asset?.identifier ?? context.t(SentinelFindings.orgWide),
      ].join(' · '),
      leading: StatusChip(
        f.severity,
        SentinelFindings.severities[f.severity] ?? SentinelCommon.none,
      ),
      pending: f.pendingSync,
      error: f.syncError,
      workspace: workspace,
      kind: 'finding',
      id: f.id,
      onTap: () => open(context, FindingScreen(workspace: workspace, id: f.id)),
    );
  }
}

class FindingScreen extends StatefulWidget {
  const FindingScreen({super.key, required this.workspace, required this.id});
  final Workspace workspace;
  final String id;

  @override
  State<FindingScreen> createState() => _FindingScreenState();
}

class _FindingScreenState extends State<FindingScreen> {
  final _note = TextEditingController();
  List<SentinelFindingEvent> _events = const [];

  @override
  void initState() {
    super.initState();
    final f = _finding;
    _note.text = f?.triageNote ?? '';
    _readEvents();
  }

  @override
  void dispose() {
    _note.dispose();
    super.dispose();
  }

  SentinelFinding? get _finding =>
      widget.workspace.findings.where((f) => f.id == widget.id).firstOrNull;

  Future<void> _readEvents() async {
    final e = await widget.workspace.core.findingEvents(widget.id);
    if (mounted) setState(() => _events = e);
  }

  Future<void> _triage(String status) async {
    final w = widget.workspace;
    if (await attempt(context, w, () => w.core.triage(widget.id, status, _note.text))) {
      await _readEvents();
    }
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: widget.workspace,
    builder: (context, _) {
      final w = widget.workspace;
      final f = _finding;
      if (f == null) {
        return SentinelScreen(
          title: context.t(SentinelFindings.finding),
          children: [Quiet(context.t(SentinelRules.codes['not_found']!))],
        );
      }
      final asset = w.asset(f.assetId);
      final accept = w.riskAccepts.where((r) => r.id == f.riskAcceptId).firstOrNull;
      final line = inLang(context, f.lineEn, f.lineFr);
      final body = inLang(context, f.bodyEn, f.bodyFr);
      return SentinelScreen(
        title: context.t(SentinelFindings.finding),
        children: [
          Text(
            inLang(context, f.titleEn, f.titleFr),
            style: Theme.of(context).textTheme.titleLarge,
          ),
          const SizedBox(height: Space.sm),
          Wrap(
            spacing: Space.sm,
            runSpacing: Space.xs,
            children: [
              StatusChip(
                f.severity,
                SentinelFindings.severities[f.severity] ?? SentinelCommon.none,
              ),
              StatusChip(f.status, SentinelFindings.statuses[f.status] ?? SentinelCommon.none),
            ],
          ),
          const SizedBox(height: Space.sm),
          Quiet(
            asset == null
                ? context.t(SentinelFindings.orgWide)
                : context.tf(SentinelFindings.onAsset, {'asset': asset.identifier}),
          ),
          SyncLine(
            pending: f.pendingSync,
            error: f.syncError,
            useServerKey: ValueKey('use-server-finding-${f.id}'),
            tryDeviceKey: ValueKey('try-device-finding-${f.id}'),
            onUseServer: () async {
              await attempt(context, w, () => w.core.useServerRow('finding', f.id));
            },
            onTryDevice: () async {
              await attempt(context, w, () => w.core.keepLocalRow('finding', f.id));
            },
          ),
          const SizedBox(height: Space.md),
          SentinelCard(
            children: [
              if (body.isNotEmpty) ...[Text(body), const SizedBox(height: Space.sm)],
              if (line.isNotEmpty) ...[Text(line), const SizedBox(height: Space.sm)],
              if (f.observed.isNotEmpty)
                Quiet('${context.t(SentinelFindings.observed)}: ${f.observed}'),
              if (f.expected.isNotEmpty)
                Quiet('${context.t(SentinelFindings.expected)}: ${f.expected}'),
              const SizedBox(height: Space.sm),
              Quiet(context.tf(SentinelFindings.firstSeen, {'when': when(context, f.firstSeenAt)})),
              Quiet(context.tf(SentinelFindings.lastSeen, {'when': when(context, f.lastSeenAt)})),
              if (f.status == 'resolved')
                Quiet(
                  context.tf(SentinelFindings.resolvedOn, {'when': when(context, f.resolvedAt)}),
                ),
            ],
          ),
          if (f.status != 'resolved')
            SentinelCard(
              children: [
                Field('triage-note', SentinelFindings.triageNote, _note, lines: 2),
                Wrap(
                  spacing: Space.sm,
                  runSpacing: Space.sm,
                  children: [
                    if (f.status != 'acknowledged')
                      FilledButton.tonal(
                        key: const ValueKey('acknowledge'),
                        onPressed: () => _triage('acknowledged'),
                        child: Text(context.t(SentinelFindings.acknowledge)),
                      ),
                    if (f.status != 'dismissed')
                      OutlinedButton(
                        key: const ValueKey('dismiss'),
                        onPressed: () => _triage('dismissed'),
                        child: Text(context.t(SentinelFindings.dismissFinding)),
                      ),
                  ],
                ),
                const SizedBox(height: Space.sm),
                Quiet(context.t(SentinelFindings.dismissNote)),
              ],
            ),
          if (accept != null)
            SentinelCard(
              children: [
                Text(
                  accept.revokedAt != null
                      ? context.t(SentinelFindings.revoked)
                      : context.tf(SentinelFindings.riskAccepted, {
                          'when': when(context, accept.expiresAt),
                        }),
                ),
                Quiet(accept.reason),
                if (accept.revokedAt == null && w.manages)
                  Align(
                    alignment: Alignment.centerLeft,
                    child: TextButton(
                      key: const ValueKey('revoke'),
                      onPressed: () =>
                          attempt(context, w, () => w.core.revokeRiskAccept(accept.id)),
                      child: Text(context.t(SentinelFindings.revoke)),
                    ),
                  ),
              ],
            )
          else if (f.status != 'resolved' && w.manages)
            Align(
              alignment: Alignment.centerLeft,
              child: TextButton(
                key: const ValueKey('accept-risk'),
                onPressed: () => open(context, _AcceptRisk(workspace: w, finding: f)),
                child: Text(context.t(SentinelFindings.acceptRisk)),
              ),
            ),
          if (_events.isNotEmpty)
            SentinelCard(
              title: context.t(SentinelFindings.history),
              children: [
                for (final e in _events)
                  Padding(
                    padding: const EdgeInsets.only(bottom: Space.xs),
                    child: Quiet(
                      '${when(context, e.at)}  ${context.tf(SentinelFindings.event, {'to': context.t(SentinelFindings.statuses[e.toStatus] ?? SentinelCommon.none), 'actor': context.t(SentinelFindings.actors[e.actor] ?? SentinelCommon.none)})}${e.note.isEmpty || e.note == 'risk_accepted' ? '' : ': ${e.note}'}',
                    ),
                  ),
              ],
            ),
        ],
      );
    },
  );
}

class _AcceptRisk extends StatefulWidget {
  const _AcceptRisk({required this.workspace, required this.finding});
  final Workspace workspace;
  final SentinelFinding finding;

  @override
  State<_AcceptRisk> createState() => _AcceptRiskState();
}

class _AcceptRiskState extends State<_AcceptRisk> {
  final _reason = TextEditingController();
  late DateTime _until = widget.workspace.clock.add(const Duration(days: 90));
  Msg? _error;

  @override
  void dispose() {
    _reason.dispose();
    super.dispose();
  }

  Future<void> _pick() async {
    final now = widget.workspace.clock;
    final picked = await showAccessibleDatePicker(
      context: context,
      initialDate: _until,
      firstDate: now.add(const Duration(days: 1)),
      lastDate: now.add(const Duration(days: 365)),
    );
    if (picked != null) setState(() => _until = picked);
  }

  Future<void> _save() async {
    final w = widget.workspace;
    final navigator = Navigator.of(context);
    try {
      await w.core.acceptRisk(widget.finding.id, _reason.text, '${dayOf(_until)}T23:59:59Z');
      Feel.commit();
      await w.changed();
      navigator.pop();
    } on Failure catch (f) {
      setState(() => _error = failureWords(f));
    }
  }

  @override
  Widget build(BuildContext context) => SentinelScreen(
    title: context.t(SentinelFindings.acceptRisk),
    children: [
      Quiet(context.t(SentinelFindings.acceptRiskIntro)),
      const SizedBox(height: Space.md),
      Field('risk-reason', SentinelFindings.reason, _reason, lines: 3),
      ListTile(
        key: const ValueKey('risk-until'),
        contentPadding: EdgeInsets.zero,
        title: Text(context.t(SentinelFindings.until)),
        subtitle: Text(formatDay(dayOf(_until), french: context.isFrench)),
        onTap: _pick,
      ),
      if (_error != null) FormError(context.t(_error!)),
      const SizedBox(height: Space.md),
      FilledButton(
        key: const ValueKey('risk-save'),
        onPressed: _save,
        child: Text(context.t(SentinelFindings.acceptRisk)),
      ),
    ],
  );
}
