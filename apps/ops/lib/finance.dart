// An entity's finance records (ADR-0023): accounts and the movements
// recorded on them, deals, commitments and their capital calls, holdings,
// and the decision journal. Every amount is the core's exact decimal with
// its currency, typed as the person writes it and shown with formatMoney;
// a balance and a commitment's received sum are the core's, never added up
// here. A record of decisions and events, not the books.

import 'package:dutiva_design/dutiva_design.dart';
import 'package:dutiva_l10n/dutiva_l10n.dart';
import 'package:dutiva_l10n/ops.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:material_ui/material_ui.dart';

import 'core_port.dart';
import 'ui.dart';
import 'workspace.dart';

class AccountForm extends StatefulWidget {
  const AccountForm({super.key, required this.workspace, required this.entityId, this.account});
  final Workspace workspace;
  final String entityId;
  final OpsAccount? account;

  @override
  State<AccountForm> createState() => _AccountFormState();
}

class _AccountFormState extends State<AccountForm> {
  late final a = widget.account;
  late final _name = TextEditingController(text: a?.name);
  late final _currency = TextEditingController(text: a?.currency ?? 'CAD');
  late final _institution = TextEditingController(text: a?.institution);
  late String _kind = a?.kind.isNotEmpty == true ? a!.kind : 'bank';
  String? _balance;

  @override
  void initState() {
    super.initState();
    widget.workspace.addListener(_read);
    _read();
  }

  @override
  void dispose() {
    widget.workspace.removeListener(_read);
    for (final c in [_name, _currency, _institution]) {
      c.dispose();
    }
    super.dispose();
  }

  /// The balance as the core summed it (`ops_account_balances`).
  Future<void> _read() async {
    final id = a?.id;
    if (id == null) return;
    if (mounted) setState(() => _balance = widget.workspace.balances[id]);
  }

  @override
  Widget build(BuildContext context) {
    final w = widget.workspace;
    final id = a?.id;
    final movements = [
      for (final m in w.movements)
        if (m.accountId == id) m,
    ];
    return OpsForm(
      workspace: w,
      title: a?.name ?? context.t(OpsAccounts.newOne),
      kind: 'account',
      id: id,
      linkType: 'finance_accounts',
      reopen: (id) => AccountForm(
        workspace: w,
        entityId: widget.entityId,
        account: w.accounts.where((x) => x.id == id).firstOrNull,
      ),
      save: () => w.core.saveAccount(
        OpsAccount(
          id: id ?? '',
          entityId: widget.entityId,
          name: _name.text,
          kind: _kind,
          currency: _currency.text,
          institution: _institution.text,
          createdAt: a?.createdAt,
          pendingSync: false,
        ),
      ),
      fields: [
        Field('account-name', OpsAccounts.name, _name),
        Choice(
          'account-kind',
          OpsAccounts.kind,
          _kind,
          OpsAccounts.kinds,
          (v) => setState(() => _kind = v ?? 'bank'),
        ),
        Field('account-currency', OpsCommon.currency, _currency),
        Field('account-institution', OpsAccounts.institution, _institution),
        if (id == null) Quiet(context.t(OpsAccounts.saveFirst)),
      ],
      after: [
        OpsCard(
          key: const ValueKey('account-balance'),
          title: context.t(OpsAccounts.balance),
          children: [
            Text(
              money(context, _balance, a?.currency ?? 'CAD'),
              key: const ValueKey('balance'),
              style: Theme.of(context).textTheme.headlineSmall
                  ?.copyWith(fontFeatures: const [FontFeature.tabularFigures()]),
            ),
            Quiet(context.t(OpsAccounts.balanceNote)),
          ],
        ),
        OpsCard(
          title: context.t(OpsAccounts.movements),
          trailing: id == null
              ? null
              : addButton(
                  context,
                  w,
                  'movement',
                  'new-movement',
                  OpsAccounts.newMovement,
                  () => MovementForm(workspace: w, account: a!),
                ),
          children: [
            if (movements.isEmpty) Quiet(context.t(OpsAccounts.noMovements)),
            for (final m in movements)
              RecordTile(
                key: ValueKey('movement-${m.id}'),
                title: money(context, m.amount, m.currency),
                subtitle: [
                  context.t(
                    OpsAccounts.movementKinds[m.kind] ?? OpsAccounts.movementKinds['other']!,
                  ),
                  day(context, m.bookedAt),
                  m.memo,
                ].where((s) => s.isNotEmpty).join(' · '),
                pending: m.pendingSync,
                error: m.syncError,
                workspace: w,
                kind: 'movement',
                id: m.id,
                onTap: () => open(context, MovementForm(workspace: w, account: a!, movement: m)),
              ),
          ],
        ),
      ],
    );
  }
}

class MovementForm extends StatefulWidget {
  const MovementForm({super.key, required this.workspace, required this.account, this.movement});
  final Workspace workspace;
  final OpsAccount account;
  final OpsMovement? movement;

  @override
  State<MovementForm> createState() => _MovementFormState();
}

class _MovementFormState extends State<MovementForm> {
  late final m = widget.movement;
  late final _amount = TextEditingController(text: m?.amount);
  late final _booked = TextEditingController(text: m?.bookedAt);
  late final _memo = TextEditingController(text: m?.memo);
  late String _kind = m?.kind.isNotEmpty == true ? m!.kind : 'deposit';

  @override
  void dispose() {
    for (final c in [_amount, _booked, _memo]) {
      c.dispose();
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final w = widget.workspace;
    final a = widget.account;
    return OpsForm(
      workspace: w,
      title: m == null
          ? context.t(OpsAccounts.newMovement)
          : money(context, m!.amount, m!.currency),
      kind: 'movement',
      id: m?.id,
      approvalSubject: 'finance_movements',
      save: () => w.core.saveMovement(
        OpsMovement(
          id: m?.id ?? '',
          accountId: a.id,
          amount: _amount.text,
          currency: a.currency,
          kind: _kind,
          bookedAt: orNull(_booked),
          memo: _memo.text,
          createdAt: m?.createdAt,
          pendingSync: false,
        ),
      ),
      fields: [
        Quiet('${a.name} · ${a.currency}'),
        const SizedBox(height: Space.md),
        MoneyField('movement-amount', OpsAccounts.amount, _amount, signed: true),
        Choice(
          'movement-kind',
          OpsAccounts.movementKind,
          _kind,
          OpsAccounts.movementKinds,
          (v) => setState(() => _kind = v ?? 'deposit'),
        ),
        DateField('movement-booked', OpsAccounts.booked, _booked),
        Field('movement-memo', OpsAccounts.memo, _memo),
      ],
    );
  }
}

class DealForm extends StatefulWidget {
  const DealForm({super.key, required this.workspace, required this.entityId, this.deal});
  final Workspace workspace;
  final String entityId;
  final OpsDeal? deal;

  @override
  State<DealForm> createState() => _DealFormState();
}

class _DealFormState extends State<DealForm> {
  late final d = widget.deal;
  late final _title = TextEditingController(text: d?.title);
  late final _value = TextEditingController(text: d?.value);
  late final _currency = TextEditingController(text: d?.currency ?? 'CAD');
  late final _target = TextEditingController(text: d?.targetDate);
  late final _notesEn = TextEditingController(text: d?.notesEn);
  late final _notesFr = TextEditingController(text: d?.notesFr);
  late String _kind = d?.kind.isNotEmpty == true ? d!.kind : 'acquisition';
  late String _stage = d?.stage.isNotEmpty == true ? d!.stage : 'sourcing';
  late String? _party = d?.counterpartyPartyId;
  late String? _owner = d?.ownerMemberId ?? widget.workspace.myId;
  late String? _holding = d?.holdingId;

  @override
  void dispose() {
    for (final c in [_title, _value, _currency, _target, _notesEn, _notesFr]) {
      c.dispose();
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final w = widget.workspace;
    final closed = d != null && (d!.stage == 'closed' || d!.stage == 'passed');
    return OpsForm(
      workspace: w,
      title: d?.title ?? context.t(OpsDeals.newOne),
      kind: 'deal',
      id: d?.id,
      approvalSubject: 'finance_deals',
      linkType: 'finance_deals',
      save: () => w.core.saveDeal(
        OpsDeal(
          id: d?.id ?? '',
          entityId: widget.entityId,
          title: _title.text,
          kind: _kind,
          stage: _stage,
          counterpartyPartyId: _party,
          value: orNull(_value),
          currency: _currency.text,
          targetDate: orNull(_target),
          ownerMemberId: _owner,
          notesEn: _notesEn.text,
          notesFr: _notesFr.text,
          holdingId: _holding,
          createdAt: d?.createdAt,
          pendingSync: false,
        ),
      ),
      fields: [
        Field('deal-title', OpsDeals.name, _title),
        Choice(
          'deal-kind',
          OpsDeals.kind,
          _kind,
          OpsDeals.kinds,
          (v) => setState(() => _kind = v ?? 'acquisition'),
        ),
        Moves(
          keyName: 'deal-stage',
          label: OpsDeals.stage,
          current: _stage,
          options: OpsDeals.stages,
          onMove: (s) => setState(() => _stage = s),
        ),
        if (closed) ...[
          Quiet(context.t(OpsOpportunities.closedNote)),
          const SizedBox(height: Space.md),
        ],
        RecordChoice(
          'deal-party',
          OpsDeals.counterparty,
          _party,
          w.recordsOf('finance_parties'),
          (v) => setState(() => _party = v),
        ),
        MoneyField('deal-value', OpsDeals.value, _value),
        Field('deal-currency', OpsCommon.currency, _currency),
        DateField('deal-target', OpsDeals.target, _target),
        MemberChoice('deal-owner', OpsDeals.owner, _owner, w, (v) => setState(() => _owner = v)),
        if (_stage == 'closed')
          RecordChoice('deal-holding', OpsDeals.holding, _holding, [
            for (final h in w.holdings)
              if (h.entityId == widget.entityId)
                (h.id, w.partyName(h.partyId) ?? context.t(OpsHoldings.kinds[h.kind]!)),
          ], (v) => setState(() => _holding = v)),
        Field('deal-notes-en', OpsCommon.notesEn, _notesEn, lines: 3),
        Field('deal-notes-fr', OpsCommon.notesFr, _notesFr, lines: 3),
      ],
      after: [
        if (d != null && w.writesKind('finance_decision'))
          Align(
            alignment: AlignmentDirectional.centerStart,
            child: TextButton.icon(
              key: const ValueKey('deal-log-decision'),
              icon: const Icon(LucideIcons.notebookPen),
              label: Text(context.t(OpsDeals.logDecision)),
              onPressed: () => open(
                context,
                FinanceDecisionForm(workspace: w, entityId: widget.entityId, dealId: d!.id),
              ),
            ),
          ),
      ],
    );
  }
}

class CommitmentForm extends StatefulWidget {
  const CommitmentForm({
    super.key,
    required this.workspace,
    required this.entityId,
    this.commitment,
  });
  final Workspace workspace;
  final String entityId;
  final OpsCommitment? commitment;

  @override
  State<CommitmentForm> createState() => _CommitmentFormState();
}

class _CommitmentFormState extends State<CommitmentForm> with Redraws {
  @override
  Workspace get redrawOn => widget.workspace;

  late final c = widget.commitment;
  late final _committed = TextEditingController(text: c?.committed);
  late final _currency = TextEditingController(text: c?.currency ?? 'CAD');
  late final _next = TextEditingController(text: c?.nextCallDate);
  late String? _party = c?.partyId;

  @override
  void dispose() {
    for (final t in [_committed, _currency, _next]) {
      t.dispose();
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final w = widget.workspace;
    final id = c?.id;
    // The stored commitment, with `called` as the core last summed it.
    final now = w.commitments.where((x) => x.id == id).firstOrNull ?? c;
    final calls = [
      for (final x in w.capitalCalls)
        if (x.commitmentId == id) x,
    ];
    return OpsForm(
      workspace: w,
      title: w.partyName(c?.partyId) ?? context.t(OpsCommitments.newOne),
      kind: 'commitment',
      id: id,
      approvalSubject: 'finance_commitments',
      linkType: 'finance_commitments',
      reopen: (id) => CommitmentForm(
        workspace: w,
        entityId: widget.entityId,
        commitment: w.commitments.where((x) => x.id == id).firstOrNull,
      ),
      save: () => w.core.saveCommitment(
        OpsCommitment(
          id: id ?? '',
          partyId: _party ?? '',
          entityId: widget.entityId,
          committed: _committed.text,
          called: c?.called ?? '0',
          currency: _currency.text,
          nextCallDate: orNull(_next),
          createdAt: c?.createdAt,
          pendingSync: false,
        ),
      ),
      fields: [
        if (w.parties.isEmpty) ...[
          Quiet(context.t(OpsParties.needsParty)),
          const SizedBox(height: Space.md),
        ],
        RecordChoice(
          'commitment-party',
          OpsCommitments.party,
          _party,
          w.recordsOf('finance_parties'),
          (v) => setState(() => _party = v),
        ),
        MoneyField('commitment-committed', OpsCommitments.committed, _committed),
        Field('commitment-currency', OpsCommon.currency, _currency),
        DateField('commitment-next', OpsCommitments.nextCall, _next),
        if (now != null) ...[
          Text(
            context.tf(OpsCommitments.calledLine, {
              'called': money(context, now.called, now.currency),
              'committed': money(context, now.committed, now.currency),
            }),
            key: const ValueKey('commitment-called'),
          ),
          Quiet(context.t(OpsCommitments.calledNote)),
        ] else
          Quiet(context.t(OpsCommitments.saveFirst)),
      ],
      after: [
        OpsCard(
          title: context.t(OpsCommitments.calls),
          trailing: id == null || now == null
              ? null
              : addButton(
                  context,
                  w,
                  'capital_call',
                  'new-call',
                  OpsCommitments.newCall,
                  () => CapitalCallForm(workspace: w, commitment: now),
                ),
          children: [
            if (calls.isEmpty) Quiet(context.t(OpsCommitments.noCalls)),
            for (final x in calls)
              RecordTile(
                key: ValueKey('call-${x.id}'),
                title: money(context, x.amount, x.currency),
                subtitle: [
                  context.t(
                    OpsCommitments.statuses[x.status] ?? OpsCommitments.statuses['scheduled']!,
                  ),
                  day(context, x.dueDate),
                  x.reference,
                ].where((s) => s.isNotEmpty).join(' · '),
                pending: x.pendingSync,
                error: x.syncError,
                workspace: w,
                kind: 'capital_call',
                id: x.id,
                onTap: () =>
                    open(context, CapitalCallForm(workspace: w, commitment: now!, call: x)),
              ),
          ],
        ),
      ],
    );
  }
}

class CapitalCallForm extends StatefulWidget {
  const CapitalCallForm({super.key, required this.workspace, required this.commitment, this.call});
  final Workspace workspace;
  final OpsCommitment commitment;
  final OpsCapitalCall? call;

  @override
  State<CapitalCallForm> createState() => _CapitalCallFormState();
}

class _CapitalCallFormState extends State<CapitalCallForm> {
  late final x = widget.call;
  late final _amount = TextEditingController(text: x?.amount);
  late final _due = TextEditingController(text: x?.dueDate);
  late final _reference = TextEditingController(text: x?.reference);
  late final _received = TextEditingController(text: x?.receivedAt);
  late String _status = x?.status.isNotEmpty == true ? x!.status : 'scheduled';

  @override
  void dispose() {
    for (final c in [_amount, _due, _reference, _received]) {
      c.dispose();
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final w = widget.workspace;
    final c = widget.commitment;
    return OpsForm(
      workspace: w,
      title: x == null ? context.t(OpsCommitments.newCall) : money(context, x!.amount, x!.currency),
      kind: 'capital_call',
      id: x?.id,
      approvalSubject: 'finance_capital_calls',
      linkType: 'finance_capital_calls',
      locked: x?.status == 'cancelled' ? context.t(OpsCommitments.statuses['cancelled']!) : null,
      save: () => w.core.saveCapitalCall(
        OpsCapitalCall(
          id: x?.id ?? '',
          commitmentId: c.id,
          status: _status,
          amount: _amount.text,
          currency: c.currency,
          dueDate: _due.text.trim(),
          reference: _reference.text,
          receivedAt: _status == 'received' ? orNull(_received) : null,
          createdAt: x?.createdAt,
          pendingSync: false,
        ),
      ),
      fields: [
        Quiet(
          context.tf(OpsCommitments.calledLine, {
            'called': money(context, c.called, c.currency),
            'committed': money(context, c.committed, c.currency),
          }),
        ),
        const SizedBox(height: Space.md),
        MoneyField('call-amount', OpsCommitments.amount, _amount),
        DateField('call-due', OpsCommitments.due, _due),
        Field('call-reference', OpsCommitments.reference, _reference),
        Moves(
          keyName: 'call-status',
          label: OpsCommitments.status,
          current: _status,
          options: OpsCommitments.statuses,
          onMove: (s) => setState(() => _status = s),
        ),
        if (_status == 'received')
          DateField(
            'call-received',
            OpsCommitments.received,
            _received,
            note: OpsCommitments.receivedNote,
          ),
      ],
    );
  }
}

class HoldingForm extends StatefulWidget {
  const HoldingForm({super.key, required this.workspace, required this.entityId, this.holding});
  final Workspace workspace;
  final String entityId;
  final OpsHolding? holding;

  @override
  State<HoldingForm> createState() => _HoldingFormState();
}

class _HoldingFormState extends State<HoldingForm> {
  late final h = widget.holding;
  late final _quantity = TextEditingController(text: h?.quantity);
  late final _cost = TextEditingController(text: h?.cost);
  late final _value = TextEditingController(text: h?.value);
  late final _currency = TextEditingController(text: h?.currency ?? 'CAD');
  late final _asOf = TextEditingController(text: h?.asOf);
  late String _kind = h?.kind.isNotEmpty == true ? h!.kind : 'equity';
  late String? _party = h?.partyId;
  late String? _deal = h?.sourceDealId;

  @override
  void dispose() {
    for (final c in [_quantity, _cost, _value, _currency, _asOf]) {
      c.dispose();
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final w = widget.workspace;
    return OpsForm(
      workspace: w,
      title:
          w.partyName(h?.partyId) ?? context.t(h == null ? OpsHoldings.newOne : OpsHoldings.title),
      kind: 'holding',
      id: h?.id,
      linkType: 'finance_holdings',
      save: () => w.core.saveHolding(
        OpsHolding(
          id: h?.id ?? '',
          entityId: widget.entityId,
          partyId: _party,
          kind: _kind,
          quantity: orNull(_quantity),
          cost: orNull(_cost),
          value: orNull(_value),
          currency: _currency.text,
          asOf: orNull(_asOf),
          sourceDealId: _deal,
          createdAt: h?.createdAt,
          pendingSync: false,
        ),
      ),
      fields: [
        Choice(
          'holding-kind',
          OpsHoldings.kind,
          _kind,
          OpsHoldings.kinds,
          (v) => setState(() => _kind = v ?? 'equity'),
        ),
        RecordChoice(
          'holding-party',
          OpsHoldings.party,
          _party,
          w.recordsOf('finance_parties'),
          (v) => setState(() => _party = v),
        ),
        Field(
          'holding-quantity',
          OpsHoldings.quantity,
          _quantity,
          type: const TextInputType.numberWithOptions(decimal: true),
        ),
        MoneyField('holding-cost', OpsHoldings.cost, _cost),
        MoneyField('holding-value', OpsHoldings.value, _value),
        Field('holding-currency', OpsCommon.currency, _currency),
        DateField('holding-as-of', OpsHoldings.asOf, _asOf),
        RecordChoice('holding-deal', OpsHoldings.deal, _deal, [
          for (final d in w.deals)
            if (d.entityId == widget.entityId) (d.id, d.title),
        ], (v) => setState(() => _deal = v)),
      ],
    );
  }
}

class FinanceDecisionForm extends StatefulWidget {
  const FinanceDecisionForm({
    super.key,
    required this.workspace,
    this.entityId,
    this.dealId,
    this.decision,
  });
  final Workspace workspace;
  final String? entityId;
  final String? dealId;
  final OpsFinanceDecision? decision;

  @override
  State<FinanceDecisionForm> createState() => _FinanceDecisionFormState();
}

class _FinanceDecisionFormState extends State<FinanceDecisionForm> {
  late final d = widget.decision;
  late final _title = TextEditingController(text: d?.title);
  late final _bodyEn = TextEditingController(text: d?.bodyEn);
  late final _bodyFr = TextEditingController(text: d?.bodyFr);
  late final _decided = TextEditingController(text: d?.decidedAt);
  late String? _deal = d?.dealId ?? widget.dealId;

  @override
  void dispose() {
    for (final c in [_title, _bodyEn, _bodyFr, _decided]) {
      c.dispose();
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final w = widget.workspace;
    final entity = d?.entityId ?? widget.entityId;
    return OpsForm(
      workspace: w,
      title: d?.title ?? context.t(OpsJournal.newOne),
      kind: 'finance_decision',
      id: d?.id,
      approvalSubject: 'finance_decisions',
      linkType: 'finance_decisions',
      save: () => w.core.saveFinanceDecision(
        OpsFinanceDecision(
          id: d?.id ?? '',
          entityId: entity,
          dealId: _deal,
          title: _title.text,
          bodyEn: _bodyEn.text,
          bodyFr: _bodyFr.text,
          decidedAt: orNull(_decided),
          authorMemberId: d?.authorMemberId,
          createdAt: d?.createdAt,
          pendingSync: false,
        ),
      ),
      fields: [
        Field('journal-title', OpsJournal.name, _title),
        Field('journal-body-en', OpsJournal.bodyEn, _bodyEn, lines: 4),
        Field('journal-body-fr', OpsJournal.bodyFr, _bodyFr, lines: 4),
        DateField('journal-decided', OpsJournal.decided, _decided),
        RecordChoice('journal-deal', OpsJournal.deal, _deal, [
          for (final x in w.deals)
            if (entity == null || x.entityId == entity) (x.id, x.title),
        ], (v) => setState(() => _deal = v)),
      ],
    );
  }
}
