// An entity's governance records (ADR-0023): the minute book and its
// decisions, directors and officers, shareholders, and filings. A minute
// records what was decided and certifies nothing; a filing is filed only
// when a member records that it was, with the day, and the mark may be
// taken back. Its status otherwise follows its day, as the core shows it.

import 'package:dutiva_design/dutiva_design.dart';
import 'package:dutiva_l10n/dutiva_l10n.dart';
import 'package:dutiva_l10n/ops.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:material_ui/material_ui.dart';

import 'core_port.dart';
import 'ui.dart';
import 'workspace.dart';

/// A filing's line: its status as the core shows it (by its day) and its
/// due day, or the day a member recorded it filed.
String filingLine(BuildContext context, OpsFiling f) => [
  context.t(OpsFilings.statuses[f.displayStatus] ?? OpsFilings.statuses['upcoming']!),
  if (f.filedAt != null)
    context.tf(OpsFilings.filedOn, {'day': day(context, f.filedAt)})
  else
    context.tf(OpsFilings.dueOn, {'day': day(context, f.dueAt)}),
  f.jurisdiction,
].where((s) => s.isNotEmpty).join(' · ');

class GovRecordForm extends StatefulWidget {
  const GovRecordForm({super.key, required this.workspace, required this.entityId, this.record});
  final Workspace workspace;
  final String entityId;
  final OpsGovRecord? record;

  @override
  State<GovRecordForm> createState() => _GovRecordFormState();
}

class _GovRecordFormState extends State<GovRecordForm> {
  late final r = widget.record;
  late final _title = TextEditingController(text: r?.title);
  late final _date = TextEditingController(text: r?.recordDate);
  late String _kind = r?.kind.isNotEmpty == true ? r!.kind : 'minutes';
  late String _status = r?.status.isNotEmpty == true ? r!.status : 'draft';
  late String? _document = r?.documentId;

  @override
  void dispose() {
    _title.dispose();
    _date.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final w = widget.workspace;
    return OpsForm(
      workspace: w,
      title: r?.title ?? context.t(OpsMinutes.newOne),
      kind: 'gov_record',
      id: r?.id,
      approvalSubject: 'gov_records',
      linkType: 'gov_records',
      save: () => w.core.saveGovRecord(
        OpsGovRecord(
          id: r?.id ?? '',
          entityId: widget.entityId,
          kind: _kind,
          title: _title.text,
          recordDate: orNull(_date),
          documentId: _document,
          status: _status,
          createdAt: r?.createdAt,
          pendingSync: false,
        ),
      ),
      fields: [
        Quiet(context.t(OpsMinutes.note)),
        const SizedBox(height: Space.md),
        Field('minute-title', OpsMinutes.name, _title),
        Choice(
          'minute-kind',
          OpsMinutes.kind,
          _kind,
          OpsMinutes.kinds,
          (v) => setState(() => _kind = v ?? 'minutes'),
        ),
        DateField('minute-date', OpsMinutes.date, _date),
        Moves(
          keyName: 'minute-status',
          label: OpsMinutes.status,
          current: _status,
          options: OpsMinutes.statuses,
          onMove: (s) => setState(() => _status = s),
        ),
        if (w.reads('records'))
          RecordChoice(
            'minute-document',
            OpsMinutes.document,
            _document,
            w.recordsOf('documents'),
            (v) => setState(() => _document = v),
          ),
      ],
    );
  }
}

class GovDecisionForm extends StatefulWidget {
  const GovDecisionForm({
    super.key,
    required this.workspace,
    required this.entityId,
    this.decision,
  });
  final Workspace workspace;
  final String entityId;
  final OpsGovDecision? decision;

  @override
  State<GovDecisionForm> createState() => _GovDecisionFormState();
}

class _GovDecisionFormState extends State<GovDecisionForm> {
  late final d = widget.decision;
  late final _title = TextEditingController(text: d?.title);
  late final _decided = TextEditingController(text: d?.decidedAt);
  late final _en = TextEditingController(text: d?.resolutionEn);
  late final _fr = TextEditingController(text: d?.resolutionFr);
  late String? _record = d?.recordId;

  @override
  void dispose() {
    for (final c in [_title, _decided, _en, _fr]) {
      c.dispose();
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final w = widget.workspace;
    return OpsForm(
      workspace: w,
      title: d?.title ?? context.t(OpsMinutes.newDecision),
      kind: 'gov_decision',
      id: d?.id,
      approvalSubject: 'gov_decisions',
      linkType: 'gov_decisions',
      save: () => w.core.saveGovDecision(
        OpsGovDecision(
          id: d?.id ?? '',
          entityId: widget.entityId,
          title: _title.text,
          decidedAt: orNull(_decided),
          resolutionEn: _en.text,
          resolutionFr: _fr.text,
          recordId: _record,
          createdAt: d?.createdAt,
          pendingSync: false,
        ),
      ),
      fields: [
        Field('gov-decision-title', OpsMinutes.decision, _title),
        DateField('gov-decision-decided', OpsMinutes.decidedOn, _decided),
        Field('gov-decision-en', OpsMinutes.resolutionEn, _en, lines: 4),
        Field('gov-decision-fr', OpsMinutes.resolutionFr, _fr, lines: 4),
        RecordChoice('gov-decision-record', OpsMinutes.record, _record, [
          for (final r in w.govRecords)
            if (r.entityId == widget.entityId) (r.id, r.title),
        ], (v) => setState(() => _record = v)),
      ],
    );
  }
}

class OfficerForm extends StatefulWidget {
  const OfficerForm({super.key, required this.workspace, required this.entityId, this.officer});
  final Workspace workspace;
  final String entityId;
  final OpsOfficer? officer;

  @override
  State<OfficerForm> createState() => _OfficerFormState();
}

class _OfficerFormState extends State<OfficerForm> {
  late final o = widget.officer;
  late final _title = TextEditingController(text: o?.title);
  late final _appointed = TextEditingController(text: o?.appointedAt);
  late final _resigned = TextEditingController(text: o?.resignedAt);
  late String _role = o?.role.isNotEmpty == true ? o!.role : 'director';
  late String? _party = o?.partyId;

  @override
  void dispose() {
    for (final c in [_title, _appointed, _resigned]) {
      c.dispose();
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final w = widget.workspace;
    return OpsForm(
      workspace: w,
      title: w.partyName(o?.partyId) ?? context.t(OpsOfficers.newOne),
      kind: 'officer',
      id: o?.id,
      linkType: 'gov_officers',
      save: () => w.core.saveOfficer(
        OpsOfficer(
          id: o?.id ?? '',
          entityId: widget.entityId,
          partyId: _party ?? '',
          role: _role,
          title: _title.text,
          appointedAt: orNull(_appointed),
          resignedAt: orNull(_resigned),
          createdAt: o?.createdAt,
          pendingSync: false,
        ),
      ),
      fields: [
        if (w.parties.isEmpty) ...[
          Quiet(context.t(OpsParties.needsParty)),
          const SizedBox(height: Space.md),
        ],
        RecordChoice(
          'officer-party',
          OpsOfficers.party,
          _party,
          w.recordsOf('finance_parties'),
          (v) => setState(() => _party = v),
        ),
        Choice(
          'officer-role',
          OpsOfficers.role,
          _role,
          OpsOfficers.roles,
          (v) => setState(() => _role = v ?? 'director'),
        ),
        Field('officer-title', OpsOfficers.jobTitle, _title),
        DateField('officer-appointed', OpsOfficers.appointed, _appointed),
        DateField('officer-resigned', OpsOfficers.resigned, _resigned),
      ],
    );
  }
}

class ShareholderForm extends StatefulWidget {
  const ShareholderForm({super.key, required this.workspace, required this.entityId, this.holder});
  final Workspace workspace;
  final String entityId;
  final OpsShareholder? holder;

  @override
  State<ShareholderForm> createState() => _ShareholderFormState();
}

class _ShareholderFormState extends State<ShareholderForm> {
  late final h = widget.holder;
  late final _class = TextEditingController(text: h?.shareClass);
  late final _count = TextEditingController(text: h?.shareCount);
  late final _pct = TextEditingController(text: h?.ownershipPct);
  late final _asOf = TextEditingController(text: h?.asOf);
  late String? _party = h?.partyId;

  @override
  void dispose() {
    for (final c in [_class, _count, _pct, _asOf]) {
      c.dispose();
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final w = widget.workspace;
    return OpsForm(
      workspace: w,
      title: w.partyName(h?.partyId) ?? context.t(OpsShareholders.newOne),
      kind: 'shareholder',
      id: h?.id,
      linkType: 'gov_shareholders',
      save: () => w.core.saveShareholder(
        OpsShareholder(
          id: h?.id ?? '',
          entityId: widget.entityId,
          partyId: _party ?? '',
          shareClass: _class.text,
          shareCount: _count.text,
          ownershipPct: orNull(_pct),
          asOf: orNull(_asOf),
          createdAt: h?.createdAt,
          pendingSync: false,
        ),
      ),
      fields: [
        if (w.parties.isEmpty) ...[
          Quiet(context.t(OpsParties.needsParty)),
          const SizedBox(height: Space.md),
        ],
        RecordChoice(
          'shareholder-party',
          OpsShareholders.party,
          _party,
          w.recordsOf('finance_parties'),
          (v) => setState(() => _party = v),
        ),
        Field('shareholder-class', OpsShareholders.shareClass, _class),
        Field(
          'shareholder-count',
          OpsShareholders.count,
          _count,
          type: const TextInputType.numberWithOptions(decimal: true),
        ),
        Field(
          'shareholder-pct',
          OpsShareholders.pct,
          _pct,
          type: const TextInputType.numberWithOptions(decimal: true),
        ),
        DateField('shareholder-as-of', OpsShareholders.asOf, _asOf),
      ],
    );
  }
}

class FilingForm extends StatefulWidget {
  const FilingForm({super.key, required this.workspace, required this.entityId, this.filing});
  final Workspace workspace;
  final String entityId;
  final OpsFiling? filing;

  @override
  State<FilingForm> createState() => _FilingFormState();
}

class _FilingFormState extends State<FilingForm> {
  late OpsFiling? f = widget.filing;
  late final _kind = TextEditingController(text: f?.kind);
  late final _jurisdiction = TextEditingController(text: f?.jurisdiction);
  late final _due = TextEditingController(text: f?.dueAt);

  @override
  void dispose() {
    for (final c in [_kind, _jurisdiction, _due]) {
      c.dispose();
    }
    super.dispose();
  }

  Future<void> _markFiled() async {
    final w = widget.workspace;
    final id = f?.id;
    if (id == null) return;
    final on = await pickDay(context, initial: dayOf(), help: context.t(OpsFilings.filedAsk));
    if (on == null || !mounted) return;
    final yes = await confirm(
      context,
      key: 'filed',
      title: context.t(OpsFilings.filedAsk),
      body: context.t(OpsFilings.filedBody),
      action: OpsFilings.markFiled,
    );
    if (!yes || !mounted) return;
    if (!await attempt(context, () => w.core.markFilingFiled(id, on))) return;
    await w.changed();
    if (mounted) setState(() => f = w.filings.where((x) => x.id == id).firstOrNull ?? f);
  }

  Future<void> _unfile() async {
    final w = widget.workspace;
    final id = f?.id;
    if (id == null) return;
    final yes = await confirm(
      context,
      key: 'unfile',
      title: context.t(OpsFilings.unfileAsk),
      body: context.t(OpsFilings.unfileBody),
      action: OpsFilings.unfile,
    );
    if (!yes || !mounted) return;
    if (!await attempt(context, () => w.core.unfileFiling(id))) return;
    await w.changed();
    if (mounted) setState(() => f = w.filings.where((x) => x.id == id).firstOrNull ?? f);
  }

  @override
  Widget build(BuildContext context) {
    final w = widget.workspace;
    final filed = f?.status == 'filed';
    return OpsForm(
      workspace: w,
      title: f?.kind ?? context.t(OpsFilings.newOne),
      kind: 'filing',
      id: f?.id,
      approvalSubject: filed ? null : 'gov_filings',
      linkType: 'gov_filings',
      locked: filed ? context.tf(OpsFilings.filedOn, {'day': day(context, f!.filedAt)}) : null,
      save: () => w.core.saveFiling(
        OpsFiling(
          id: f?.id ?? '',
          entityId: widget.entityId,
          kind: _kind.text,
          jurisdiction: _jurisdiction.text,
          dueAt: _due.text.trim(),
          filedAt: f?.filedAt,
          // Kept as stored: the sweep moves it by date, never a save.
          status: f?.status ?? '',
          displayStatus: f?.displayStatus ?? '',
          createdAt: f?.createdAt,
          pendingSync: false,
        ),
      ),
      fields: [
        Field('filing-kind', OpsFilings.kind, _kind),
        Field('filing-jurisdiction', OpsFilings.jurisdiction, _jurisdiction),
        DateField('filing-due', OpsFilings.due, _due),
        if (f case final x? when !filed)
          Quiet(
            key: const ValueKey('filing-status'),
            context.tf(OpsFilings.statusByDate, {
              'status': context.t(
                OpsFilings.statuses[x.displayStatus] ?? OpsFilings.statuses['upcoming']!,
              ),
            }),
          ),
      ],
      after: [
        if (filed && w.writesKind('filing'))
          Align(
            alignment: AlignmentDirectional.centerStart,
            child: TextButton.icon(
              key: const ValueKey('filing-unfile'),
              icon: const Icon(LucideIcons.undo2),
              label: Text(context.t(OpsFilings.unfile)),
              onPressed: _unfile,
            ),
          ),
        if (!filed && w.writesKind('filing'))
          Align(
            alignment: AlignmentDirectional.centerStart,
            child: FilledButton.tonalIcon(
              key: const ValueKey('filing-mark-filed'),
              icon: const Icon(LucideIcons.stamp),
              label: Text(context.t(OpsFilings.markFiled)),
              onPressed: _markFiled,
            ),
          ),
      ],
    );
  }
}
