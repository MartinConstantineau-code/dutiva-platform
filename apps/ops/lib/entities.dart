// Entities (ADR-0023, decision 3): the registry as a holdings tree, and
// per entity, finance and governance meeting on the entity both are keyed
// on. Finance is a record of decisions and events, never the books;
// governance minutes what was decided and certifies nothing. A module the
// member doesn't reach is absent here, not greyed.

import 'package:dutiva_design/dutiva_design.dart';
import 'package:dutiva_l10n/dutiva_l10n.dart';
import 'package:dutiva_l10n/ops.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:material_ui/material_ui.dart';

import 'core_port.dart';
import 'finance.dart';
import 'governance.dart';
import 'helm.dart';
import 'ui.dart';
import 'workspace.dart';

class EntitiesScreen extends StatelessWidget {
  const EntitiesScreen({super.key, required this.workspace});
  final Workspace workspace;

  /// The registry as a tree: roots first (no parent, or one not stored
  /// here), each followed by what it holds. The core keeps it acyclic;
  /// the walk still stops at an entity it has seen.
  List<(OpsEntity, int)> _tree() {
    final all = workspace.entities;
    final ids = {for (final e in all) e.id};
    final seen = <String>{};
    final out = <(OpsEntity, int)>[];
    void walk(OpsEntity e, int depth) {
      if (!seen.add(e.id)) return;
      out.add((e, depth));
      for (final c in all.where((x) => x.parentEntityId == e.id)) {
        walk(c, depth + 1);
      }
    }

    for (final e in all.where((e) => e.parentEntityId == null || !ids.contains(e.parentEntityId))) {
      walk(e, 0);
    }
    for (final e in all) {
      walk(e, 0);
    }
    return out;
  }

  @override
  Widget build(BuildContext context) {
    final w = workspace;
    return ListenableBuilder(
      listenable: w,
      builder: (context, _) => OpsPage(
        title: context.t(OpsCommon.entities),
        actions: [HelmButton(workspace: w)],
        children: [
          Quiet(context.t(OpsEntities.intro)),
          const SizedBox(height: Space.md),
          OpsCard(
            title: context.t(OpsEntities.title),
            trailing: addButton(
              context,
              w,
              'entity',
              'new-entity',
              OpsEntities.newOne,
              () => EntityForm(workspace: w),
            ),
            children: [
              if (w.entities.isEmpty) Quiet(context.t(OpsEntities.empty)),
              for (final (e, depth) in _tree())
                Padding(
                  padding: EdgeInsetsDirectional.only(start: Space.lg * depth),
                  child: RecordTile(
                    key: ValueKey('entity-${e.id}'),
                    leading: Icon(depth == 0 ? LucideIcons.landmark : LucideIcons.cornerDownRight),
                    title: e.legalName,
                    subtitle: entityLine(context, w, e),
                    pending: e.pendingSync,
                    error: e.syncError,
                    workspace: w,
                    kind: 'entity',
                    id: e.id,
                    onTap: () => open(context, EntityScreen(workspace: w, entityId: e.id)),
                  ),
                ),
            ],
          ),
          OpsCard(
            title: context.t(OpsParties.title),
            trailing: addButton(
              context,
              w,
              'party',
              'new-party',
              OpsParties.newOne,
              () => PartyForm(workspace: w),
            ),
            children: [
              if (w.parties.isEmpty) Quiet(context.t(OpsParties.empty)),
              for (final p in w.parties)
                RecordTile(
                  key: ValueKey('party-${p.id}'),
                  title: p.name,
                  subtitle: [
                    context.t(OpsParties.types[p.partyType] ?? OpsParties.types['company']!),
                    p.contactName,
                  ].where((s) => s.isNotEmpty).join(' · '),
                  pending: p.pendingSync,
                  error: p.syncError,
                  workspace: w,
                  kind: 'party',
                  id: p.id,
                  onTap: () => open(context, PartyForm(workspace: w, party: p)),
                ),
            ],
          ),
          Quiet(context.t(OpsCommon.recordsNote)),
        ],
      ),
    );
  }
}

/// An entity's line: its form, where, and who holds how much of it.
String entityLine(BuildContext context, Workspace w, OpsEntity e) {
  final parent = w.entityName(e.parentEntityId);
  return [
    context.t(OpsEntities.forms[e.legalForm] ?? OpsEntities.forms['other']!),
    e.jurisdiction,
    if (parent != null && e.ownershipPct != null)
      context.tf(OpsEntities.heldBy, {
        'pct': formatPct(e.ownershipPct!, french: context.isFrench),
        'parent': parent,
      }),
  ].where((s) => s.isNotEmpty).join(' · ');
}

/// One entity: its details, then its finance and its governance, each
/// only where the member reaches that module.
class EntityScreen extends StatefulWidget {
  const EntityScreen({super.key, required this.workspace, required this.entityId});
  final Workspace workspace;
  final String entityId;

  @override
  State<EntityScreen> createState() => _EntityScreenState();
}

class _EntityScreenState extends State<EntityScreen> {
  /// Each account's recorded balance, as the core summed it.
  Map<String, String> _balances = const {};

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

  /// The balances as the core summed them, all in one call
  /// (`ops_account_balances`, on the workspace's read).
  Future<void> _read() async {
    final w = widget.workspace;
    if (!w.reads('finance')) return;
    if (mounted) setState(() => _balances = w.balances);
  }

  @override
  Widget build(BuildContext context) {
    final w = widget.workspace;
    return ListenableBuilder(
      listenable: w,
      builder: (context, _) {
        final e = w.entities.where((x) => x.id == widget.entityId).firstOrNull;
        if (e == null) {
          return OpsScreen(
            title: context.t(OpsCommon.entities),
            children: [Quiet(context.t(OpsRules.codes['not_found']!))],
          );
        }
        final id = e.id;
        Widget card(
          String key,
          Msg title,
          String kind,
          Msg newOne,
          Widget Function() page,
          Msg empty,
          List<Widget> rows,
        ) => OpsCard(
          key: ValueKey(key),
          title: context.t(title),
          trailing: addButton(context, w, kind, 'new-$kind', newOne, page),
          children: [if (rows.isEmpty) Quiet(context.t(empty)), ...rows],
        );
        final held = w.entities.where((x) => x.parentEntityId == id).toList();
        return OpsScreen(
          title: e.legalName,
          actions: [
            if (w.writesKind('entity'))
              IconButton(
                key: const ValueKey('entity-edit'),
                tooltip: context.t(OpsCommon.edit),
                icon: const Icon(LucideIcons.pencil),
                onPressed: () => open(context, EntityForm(workspace: w, entity: e)),
              ),
          ],
          children: [
            OpsCard(
              title: context.t(OpsEntities.details),
              children: [
                Text(entityLine(context, w, e)),
                SyncLine(
                  pending: e.pendingSync,
                  error: e.syncError,
                  useServerKey: ValueKey('use-server-entity-detail-${e.id}'),
                  tryDeviceKey: ValueKey('try-device-entity-detail-${e.id}'),
                  onUseServer: () async {
                    if (await attempt(context, () => w.core.useServerRow('entity', e.id))) {
                      await w.changed();
                    }
                  },
                  onTryDevice: () async {
                    if (await attempt(context, () => w.core.keepLocalRow('entity', e.id))) {
                      await w.changed();
                    }
                  },
                ),
                for (final c in held)
                  ListTile(
                    key: ValueKey('holds-${c.id}'),
                    contentPadding: EdgeInsets.zero,
                    leading: const Icon(LucideIcons.cornerDownRight),
                    title: Text(c.legalName),
                    subtitle: c.ownershipPct == null
                        ? null
                        : Text(formatPct(c.ownershipPct!, french: context.isFrench)),
                    onTap: () => open(context, EntityScreen(workspace: w, entityId: c.id)),
                  ),
              ],
            ),
            if (w.reads('finance')) ...[
              _Heading(context.t(OpsEntities.finance)),
              card(
                'entity-accounts',
                OpsAccounts.title,
                'account',
                OpsAccounts.newOne,
                () => AccountForm(workspace: w, entityId: id),
                OpsAccounts.empty,
                [
                  for (final a in w.accounts.where((a) => a.entityId == id))
                    RecordTile(
                      key: ValueKey('account-${a.id}'),
                      title: a.name,
                      subtitle: [
                        context.t(OpsAccounts.kinds[a.kind] ?? OpsAccounts.kinds['bank']!),
                        money(context, _balances[a.id], a.currency),
                      ].where((s) => s.isNotEmpty).join(' · '),
                      pending: a.pendingSync,
                      error: a.syncError,
                      workspace: w,
                      kind: 'account',
                      id: a.id,
                      onTap: () =>
                          open(context, AccountForm(workspace: w, entityId: id, account: a)),
                    ),
                ],
              ),
              card(
                'entity-deals',
                OpsDeals.title,
                'deal',
                OpsDeals.newOne,
                () => DealForm(workspace: w, entityId: id),
                OpsDeals.empty,
                [
                  for (final d in w.deals.where((d) => d.entityId == id))
                    RecordTile(
                      key: ValueKey('deal-${d.id}'),
                      title: d.title,
                      subtitle: [
                        context.t(OpsDeals.stages[d.stage] ?? OpsDeals.stages['sourcing']!),
                        money(context, d.value, d.currency),
                      ].where((s) => s.isNotEmpty).join(' · '),
                      pending: d.pendingSync,
                      error: d.syncError,
                      workspace: w,
                      kind: 'deal',
                      id: d.id,
                      onTap: () => open(context, DealForm(workspace: w, entityId: id, deal: d)),
                    ),
                ],
              ),
              card(
                'entity-commitments',
                OpsCommitments.title,
                'commitment',
                OpsCommitments.newOne,
                () => CommitmentForm(workspace: w, entityId: id),
                OpsCommitments.empty,
                [
                  for (final c in w.commitments.where((c) => c.entityId == id))
                    RecordTile(
                      key: ValueKey('commitment-${c.id}'),
                      title: w.partyName(c.partyId) ?? '',
                      subtitle: context.tf(OpsCommitments.calledLine, {
                        'called': money(context, c.called, c.currency),
                        'committed': money(context, c.committed, c.currency),
                      }),
                      pending: c.pendingSync,
                      error: c.syncError,
                      workspace: w,
                      kind: 'commitment',
                      id: c.id,
                      onTap: () =>
                          open(context, CommitmentForm(workspace: w, entityId: id, commitment: c)),
                    ),
                ],
              ),
              card(
                'entity-holdings',
                OpsHoldings.title,
                'holding',
                OpsHoldings.newOne,
                () => HoldingForm(workspace: w, entityId: id),
                OpsHoldings.empty,
                [
                  for (final h in w.holdings.where((h) => h.entityId == id))
                    RecordTile(
                      key: ValueKey('holding-${h.id}'),
                      title:
                          w.partyName(h.partyId) ??
                          context.t(OpsHoldings.kinds[h.kind] ?? OpsHoldings.kinds['other']!),
                      subtitle: [
                        context.t(OpsHoldings.kinds[h.kind] ?? OpsHoldings.kinds['other']!),
                        if (h.value != null)
                          h.asOf == null
                              ? money(context, h.value, h.currency)
                              : context.tf(OpsHoldings.valueOn, {
                                  'value': money(context, h.value, h.currency),
                                  'day': day(context, h.asOf),
                                }),
                      ].join(' · '),
                      pending: h.pendingSync,
                      error: h.syncError,
                      workspace: w,
                      kind: 'holding',
                      id: h.id,
                      onTap: () =>
                          open(context, HoldingForm(workspace: w, entityId: id, holding: h)),
                    ),
                ],
              ),
              card(
                'entity-journal',
                OpsJournal.title,
                'finance_decision',
                OpsJournal.newOne,
                () => FinanceDecisionForm(workspace: w, entityId: id),
                OpsJournal.empty,
                [
                  for (final d in w.financeDecisions.where((d) => d.entityId == id))
                    RecordTile(
                      key: ValueKey('journal-${d.id}'),
                      title: d.title,
                      subtitle: day(context, d.decidedAt),
                      pending: d.pendingSync,
                      error: d.syncError,
                      workspace: w,
                      kind: 'finance_decision',
                      id: d.id,
                      onTap: () => open(
                        context,
                        FinanceDecisionForm(workspace: w, entityId: id, decision: d),
                      ),
                    ),
                ],
              ),
            ],
            if (w.reads('governance')) ...[
              _Heading(context.t(OpsEntities.governance)),
              card(
                'entity-minutes',
                OpsMinutes.title,
                'gov_record',
                OpsMinutes.newOne,
                () => GovRecordForm(workspace: w, entityId: id),
                OpsMinutes.empty,
                [
                  for (final r in w.govRecords.where((r) => r.entityId == id))
                    RecordTile(
                      key: ValueKey('minute-${r.id}'),
                      title: r.title,
                      subtitle: [
                        context.t(OpsMinutes.kinds[r.kind] ?? OpsMinutes.kinds['minutes']!),
                        context.t(OpsMinutes.statuses[r.status] ?? OpsMinutes.statuses['draft']!),
                        day(context, r.recordDate),
                      ].where((s) => s.isNotEmpty).join(' · '),
                      pending: r.pendingSync,
                      error: r.syncError,
                      workspace: w,
                      kind: 'gov_record',
                      id: r.id,
                      onTap: () =>
                          open(context, GovRecordForm(workspace: w, entityId: id, record: r)),
                    ),
                ],
              ),
              card(
                'entity-decisions',
                OpsMinutes.decisions,
                'gov_decision',
                OpsMinutes.newDecision,
                () => GovDecisionForm(workspace: w, entityId: id),
                OpsMinutes.noDecisions,
                [
                  for (final d in w.govDecisions.where((d) => d.entityId == id))
                    RecordTile(
                      key: ValueKey('gov-decision-${d.id}'),
                      title: d.title,
                      subtitle: day(context, d.decidedAt),
                      pending: d.pendingSync,
                      error: d.syncError,
                      workspace: w,
                      kind: 'gov_decision',
                      id: d.id,
                      onTap: () =>
                          open(context, GovDecisionForm(workspace: w, entityId: id, decision: d)),
                    ),
                ],
              ),
              card(
                'entity-officers',
                OpsOfficers.title,
                'officer',
                OpsOfficers.newOne,
                () => OfficerForm(workspace: w, entityId: id),
                OpsOfficers.empty,
                [
                  for (final o in w.officers.where((o) => o.entityId == id))
                    RecordTile(
                      key: ValueKey('officer-${o.id}'),
                      title: w.partyName(o.partyId) ?? '',
                      subtitle: [
                        context.t(OpsOfficers.roles[o.role] ?? OpsOfficers.roles['director']!),
                        o.title,
                        if (o.resignedAt == null)
                          context.t(OpsOfficers.serving)
                        else
                          context.tf(OpsOfficers.resignedOn, {'day': day(context, o.resignedAt)}),
                      ].where((s) => s.isNotEmpty).join(' · '),
                      pending: o.pendingSync,
                      error: o.syncError,
                      workspace: w,
                      kind: 'officer',
                      id: o.id,
                      onTap: () =>
                          open(context, OfficerForm(workspace: w, entityId: id, officer: o)),
                    ),
                ],
              ),
              card(
                'entity-shareholders',
                OpsShareholders.title,
                'shareholder',
                OpsShareholders.newOne,
                () => ShareholderForm(workspace: w, entityId: id),
                OpsShareholders.empty,
                [
                  for (final h in w.shareholders.where((h) => h.entityId == id))
                    RecordTile(
                      key: ValueKey('shareholder-${h.id}'),
                      title: w.partyName(h.partyId) ?? '',
                      subtitle: [
                        context.tf(OpsShareholders.line, {
                          'count': h.shareCount,
                          'class': h.shareClass,
                        }),
                        if (h.ownershipPct != null)
                          formatPct(h.ownershipPct!, french: context.isFrench),
                      ].join(' · '),
                      pending: h.pendingSync,
                      error: h.syncError,
                      workspace: w,
                      kind: 'shareholder',
                      id: h.id,
                      onTap: () =>
                          open(context, ShareholderForm(workspace: w, entityId: id, holder: h)),
                    ),
                ],
              ),
              card(
                'entity-filings',
                OpsFilings.title,
                'filing',
                OpsFilings.newOne,
                () => FilingForm(workspace: w, entityId: id),
                OpsFilings.empty,
                [
                  for (final f in w.filings.where((f) => f.entityId == id))
                    RecordTile(
                      key: ValueKey('filing-${f.id}'),
                      title: f.kind,
                      subtitle: filingLine(context, f),
                      pending: f.pendingSync,
                      error: f.syncError,
                      workspace: w,
                      kind: 'filing',
                      id: f.id,
                      onTap: () => open(context, FilingForm(workspace: w, entityId: id, filing: f)),
                    ),
                ],
              ),
              Quiet(context.t(OpsMinutes.note)),
            ],
            if (w.reads('records'))
              LinkedDocuments(workspace: w, entityType: 'finance_entities', entityId: id),
          ],
        );
      },
    );
  }
}

class _Heading extends StatelessWidget {
  const _Heading(this.text);
  final String text;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(top: Space.md, bottom: Space.sm),
    child: Semantics(
      header: true,
      child: Text(text, style: Theme.of(context).textTheme.titleLarge),
    ),
  );
}

class EntityForm extends StatefulWidget {
  const EntityForm({super.key, required this.workspace, this.entity});
  final Workspace workspace;
  final OpsEntity? entity;

  @override
  State<EntityForm> createState() => _EntityFormState();
}

class _EntityFormState extends State<EntityForm> {
  late final e = widget.entity;
  late final _name = TextEditingController(text: e?.legalName);
  late final _jurisdiction = TextEditingController(text: e?.jurisdiction);
  late final _pct = TextEditingController(text: e?.ownershipPct);
  late String _form = e?.legalForm.isNotEmpty == true ? e!.legalForm : 'corp';
  late String? _parent = e?.parentEntityId;

  @override
  void dispose() {
    for (final c in [_name, _jurisdiction, _pct]) {
      c.dispose();
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final w = widget.workspace;
    return OpsForm(
      workspace: w,
      title: e?.legalName ?? context.t(OpsEntities.newOne),
      kind: 'entity',
      id: e?.id,
      save: () => w.core.saveEntity(
        OpsEntity(
          id: e?.id ?? '',
          legalName: _name.text,
          legalForm: _form,
          jurisdiction: _jurisdiction.text,
          parentEntityId: _parent,
          ownershipPct: _parent == null ? null : orNull(_pct),
          createdAt: e?.createdAt,
          pendingSync: false,
        ),
      ),
      fields: [
        Field('entity-name', OpsEntities.legalName, _name),
        Choice(
          'entity-form',
          OpsEntities.legalForm,
          _form,
          OpsEntities.forms,
          (v) => setState(() => _form = v ?? 'corp'),
        ),
        Field('entity-jurisdiction', OpsEntities.jurisdiction, _jurisdiction),
        RecordChoice('entity-parent', OpsEntities.parent, _parent, [
          for (final x in w.entities)
            if (x.id != e?.id) (x.id, x.legalName),
        ], (v) => setState(() => _parent = v)),
        if (_parent != null)
          Field(
            'entity-pct',
            OpsEntities.ownership,
            _pct,
            type: const TextInputType.numberWithOptions(decimal: true),
          ),
      ],
    );
  }
}

class PartyForm extends StatefulWidget {
  const PartyForm({super.key, required this.workspace, this.party});
  final Workspace workspace;
  final OpsParty? party;

  @override
  State<PartyForm> createState() => _PartyFormState();
}

class _PartyFormState extends State<PartyForm> {
  late final p = widget.party;
  late final _name = TextEditingController(text: p?.name);
  late final _contact = TextEditingController(text: p?.contactName);
  late final _email = TextEditingController(text: p?.contactEmail);
  late final _phone = TextEditingController(text: p?.contactPhone);
  late String _type = p?.partyType.isNotEmpty == true ? p!.partyType : 'company';
  late String? _company = p?.crmCompanyId;

  @override
  void dispose() {
    for (final c in [_name, _contact, _email, _phone]) {
      c.dispose();
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final w = widget.workspace;
    return OpsForm(
      workspace: w,
      title: p?.name ?? context.t(OpsParties.newOne),
      kind: 'party',
      id: p?.id,
      linkType: 'finance_parties',
      save: () => w.core.saveParty(
        OpsParty(
          id: p?.id ?? '',
          name: _name.text,
          partyType: _type,
          contactName: _contact.text,
          contactEmail: _email.text,
          contactPhone: _phone.text,
          crmCompanyId: _company,
          createdAt: p?.createdAt,
          pendingSync: false,
        ),
      ),
      fields: [
        Field('party-name', OpsParties.name, _name),
        Choice(
          'party-type',
          OpsParties.type,
          _type,
          OpsParties.types,
          (v) => setState(() => _type = v ?? 'company'),
        ),
        Field('party-contact', OpsParties.contactName, _contact),
        Field('party-email', OpsParties.contactEmail, _email, type: TextInputType.emailAddress),
        Field('party-phone', OpsParties.contactPhone, _phone, type: TextInputType.phone),
        // A soft link to Relationships, offered only to a member who reaches it.
        if (w.reads('relationships'))
          RecordChoice(
            'party-company',
            OpsParties.crmCompany,
            _company,
            w.recordsOf('crm_companies'),
            (v) => setState(() => _company = v),
          ),
      ],
    );
  }
}
