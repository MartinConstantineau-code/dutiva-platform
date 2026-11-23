// Standing (ADR-0024, decision 3): the record. The posture curve from the
// sweep's marks and the components of the latest, the compliance ledger by
// framework (evidence the sweep filed, assessments an owner or admin made),
// and the organization's attestations. The ledger records evidence; it
// certifies nothing.

import 'package:dutiva_design/dutiva_design.dart';
import 'package:dutiva_l10n/dutiva_l10n.dart';
import 'package:dutiva_l10n/sentinel.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:material_ui/material_ui.dart';

import 'core_port.dart';
import 'ui.dart';
import 'vigil.dart';
import 'workspace.dart';

class StandingScreen extends StatefulWidget {
  const StandingScreen({super.key, required this.workspace});
  final Workspace workspace;

  @override
  State<StandingScreen> createState() => _StandingScreenState();
}

class _StandingScreenState extends State<StandingScreen> {
  String _framework = 'cybersecure_ca';
  List<SentinelControl> _controls = const [];

  @override
  void initState() {
    super.initState();
    widget.workspace.addListener(_read);
    _read();
  }

  @override
  void dispose() {
    widget.workspace.removeListener(_read);
    super.dispose();
  }

  Future<void> _read() async {
    final c = await widget.workspace.core.controls(_framework);
    if (mounted) setState(() => _controls = c);
  }

  @override
  Widget build(BuildContext context) {
    final w = widget.workspace;
    final marks = w.marks.take(30).toList().reversed.toList();
    final latest = w.marks.firstOrNull;
    return SentinelPage(
      actions: [VigilButton(workspace: w)],
      title: context.t(SentinelCommon.standing),
      children: [
        Quiet(context.t(SentinelStanding.intro)),
        const SizedBox(height: Space.md),
        SentinelCard(
          title: context.t(SentinelStanding.curve),
          children: [
            if (marks.isEmpty)
              Quiet(context.t(SentinelStanding.curveEmpty))
            else ...[
              _Curve(marks: marks),
              if (latest != null) ...[
                const SizedBox(height: Space.md),
                Text(
                  context.t(SentinelStanding.components),
                  style: Theme.of(context).textTheme.titleSmall,
                ),
                for (final (key, value) in [
                  ('exposure', latest.exposure),
                  ('vulnerabilities', latest.vulnerabilities),
                  ('hygiene', latest.hygiene),
                  ('compliance', latest.compliance),
                ])
                  _Bar(label: context.t(SentinelStanding.componentNames[key]!), value: value),
                const SizedBox(height: Space.sm),
                Quiet(
                  context.tf(SentinelStanding.counted, {
                    'n':
                        '${latest.critical + latest.high + latest.medium + latest.low + latest.info}',
                    'critical': '${latest.critical}',
                    'high': '${latest.high}',
                    'medium': '${latest.medium}',
                    'low': '${latest.low}',
                  }),
                ),
              ],
            ],
          ],
        ),
        SentinelCard(
          title: context.t(SentinelStanding.ledger),
          children: [
            Quiet(context.t(SentinelStanding.ledgerIntro)),
            const SizedBox(height: Space.md),
            SegmentedButton<String>(
              key: const ValueKey('framework'),
              segments: [
                for (final MapEntry(:key, :value) in SentinelStanding.frameworks.entries)
                  ButtonSegment(value: key, label: Text(context.t(value))),
              ],
              selected: {_framework},
              onSelectionChanged: (s) {
                Feel.selection();
                setState(() => _framework = s.first);
                _read();
              },
            ),
            const SizedBox(height: Space.md),
            if (_controls.isEmpty) Quiet(context.t(SentinelStanding.ledgerEmpty)),
            for (final c in _controls)
              RecordTile(
                key: ValueKey('control-${c.code}'),
                title: '${c.code}  ${inLang(context, c.titleEn, c.titleFr)}',
                subtitle: [
                  context.t(
                    c.assessedBy == 'user' ? SentinelStanding.byPerson : SentinelStanding.bySweep,
                  ),
                  if (c.evidenceCount > 0)
                    context.tf(SentinelStanding.evidence, {'n': '${c.evidenceCount}'}),
                ].join(' · '),
                trailing: StatusChip(
                  c.status,
                  SentinelStanding.controlStatus[c.status] ?? SentinelCommon.none,
                ),
                pending: c.pendingSync,
                error: c.syncError,
                onTap: () => open(context, _Control(workspace: w, control: c)),
              ),
          ],
        ),
        SentinelCard(
          title: context.t(SentinelStanding.attestations),
          trailing: IconButton(
            key: const ValueKey('add-attestation'),
            tooltip: context.t(SentinelStanding.attest),
            icon: const Icon(LucideIcons.plus),
            onPressed: () => open(context, _Attest(workspace: w)),
          ),
          children: [
            if (w.attestations.isEmpty) Quiet(context.t(SentinelStanding.attestationsEmpty)),
            for (final a in w.attestations)
              RecordTile(
                key: ValueKey('attestation-${a.id}'),
                title: context.t(SentinelStanding.claims[a.claim] ?? SentinelCommon.none),
                subtitle: [
                  w.asset(a.assetId)?.identifier ?? a.subject,
                  context.tf(SentinelStanding.holdsUntil, {'when': when(context, a.attestedUntil)}),
                ].join(' · '),
                pending: a.pendingSync,
                error: a.syncError,
                trailing: DeleteButton(
                  onDelete: () => attempt(context, w, () => w.core.deleteAttestation(a.id)),
                ),
                onTap: () {},
              ),
          ],
        ),
      ],
    );
  }
}

/// The marks as bars, oldest to newest, with one label that says it all.
class _Curve extends StatelessWidget {
  const _Curve({required this.marks});
  final List<SentinelPostureMark> marks;

  @override
  Widget build(BuildContext context) {
    final t = DutivaTokens.of(context);
    final label = context.tf(SentinelStanding.curveLabel, {
      'from': formatDay(marks.first.markDate, french: context.isFrench),
      'to': formatDay(marks.last.markDate, french: context.isFrench),
      'first': '${marks.first.score}',
      'last': '${marks.last.score}',
    });
    return Semantics(
      label: label,
      excludeSemantics: true,
      child: SizedBox(
        height: 96,
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.end,
          children: [
            for (final m in marks)
              Expanded(
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 1),
                  child: FractionallySizedBox(
                    heightFactor: (m.score.clamp(2, 100)) / 100,
                    child: DecoratedBox(
                      decoration: BoxDecoration(
                        color: t.status(m.band),
                        borderRadius: BorderRadius.circular(2),
                      ),
                    ),
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

class _Bar extends StatelessWidget {
  const _Bar({required this.label, required this.value});
  final String label;
  final int value;

  @override
  Widget build(BuildContext context) {
    final t = DutivaTokens.of(context);
    return Padding(
      padding: const EdgeInsets.only(top: Space.sm),
      child: Semantics(
        label: '$label: $value / 100',
        excludeSemantics: true,
        child: Row(
          children: [
            Expanded(flex: 2, child: Text(label)),
            Expanded(
              flex: 3,
              child: ClipRRect(
                borderRadius: BorderRadius.circular(Radii.pill),
                child: LinearProgressIndicator(
                  value: value.clamp(0, 100) / 100,
                  minHeight: 8,
                  color: t.signal,
                  backgroundColor: t.line,
                ),
              ),
            ),
            SizedBox(
              width: 40,
              child: Text(
                '$value',
                textAlign: TextAlign.end,
                style: const TextStyle(fontFeatures: [FontFeature.tabularFigures()]),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _Control extends StatefulWidget {
  const _Control({required this.workspace, required this.control});
  final Workspace workspace;
  final SentinelControl control;

  @override
  State<_Control> createState() => _ControlState();
}

class _ControlState extends State<_Control> {
  late String _status = widget.control.status;
  late final _note = TextEditingController(text: widget.control.note);

  @override
  void dispose() {
    _note.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final c = widget.control;
    final w = widget.workspace;
    return SentinelScreen(
      title: c.code,
      children: [
        Text(inLang(context, c.titleEn, c.titleFr), style: Theme.of(context).textTheme.titleLarge),
        const SizedBox(height: Space.sm),
        Text(inLang(context, c.bodyEn, c.bodyFr)),
        const SizedBox(height: Space.md),
        StatusChip(c.status, SentinelStanding.controlStatus[c.status] ?? SentinelCommon.none),
        const SizedBox(height: Space.md),
        if (w.manages) ...[
          Choice<String>(
            'control-status',
            SentinelStanding.assess,
            _status,
            SentinelStanding.controlStatus,
            (v) => setState(() => _status = v ?? _status),
          ),
          Field('control-note', SentinelStanding.assessNote, _note, lines: 2),
          FilledButton(
            key: const ValueKey('control-save'),
            onPressed: () async {
              final navigator = Navigator.of(context);
              if (await attempt(
                context,
                w,
                () => w.core.assessControl(c.id, _status, _note.text),
              )) {
                navigator.pop();
              }
            },
            child: Text(context.t(SentinelCommon.save)),
          ),
        ] else
          Quiet(context.t(SentinelCommon.adminOnly)),
      ],
    );
  }
}

class _Attest extends StatefulWidget {
  const _Attest({required this.workspace});
  final Workspace workspace;

  @override
  State<_Attest> createState() => _AttestState();
}

class _AttestState extends State<_Attest> {
  String _claim = 'mfa';
  String? _asset;
  final _subject = TextEditingController();
  final _note = TextEditingController();
  Msg? _error;

  @override
  void dispose() {
    _subject.dispose();
    _note.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    final w = widget.workspace;
    final navigator = Navigator.of(context);
    try {
      await w.core.saveAttestation(
        SentinelAttestation(
          id: '',
          assetId: _asset,
          subject: _subject.text,
          claim: _claim,
          note: _note.text,
          pendingSync: false,
        ),
      );
      Feel.commit();
      await w.changed();
      navigator.pop();
    } on Failure catch (f) {
      setState(() => _error = failureWords(f));
    }
  }

  @override
  Widget build(BuildContext context) {
    final w = widget.workspace;
    return SentinelScreen(
      title: context.t(SentinelStanding.attest),
      children: [
        Choice<String>('claim', SentinelStanding.claim, _claim, SentinelStanding.claims, (v) {
          setState(() => _claim = v ?? _claim);
        }),
        Choice<String>('attest-asset', SentinelEstate.asset, _asset ?? '', {
          '': SentinelCommon.none,
          for (final a in w.assets)
            if (a.archivedAt == null) a.id: Msg(a.identifier, a.identifier),
        }, (v) => setState(() => _asset = v == null || v.isEmpty ? null : v)),
        Field('attest-subject', SentinelStanding.subject, _subject),
        Field('attest-note', SentinelEstate.note, _note, lines: 2),
        if (_error != null) FormError(context.t(_error!)),
        const SizedBox(height: Space.md),
        FilledButton(
          key: const ValueKey('attest-save'),
          onPressed: _save,
          child: Text(context.t(SentinelStanding.attest)),
        ),
      ],
    );
  }
}
