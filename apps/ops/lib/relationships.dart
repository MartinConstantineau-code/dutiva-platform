// Relationships (ADR-0023; the specs' MODULES.md): the pipeline, companies
// and contacts (with merges that keep history), what happened, and
// correspondence. A draft is handed to the member's own mail (the core
// writes the `mailto:`); Ops records that it went out only when the member
// says so. Nothing transmits.

import 'package:dutiva_design/dutiva_design.dart';
import 'package:dutiva_l10n/dutiva_l10n.dart';
import 'package:dutiva_l10n/ops.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:material_ui/material_ui.dart';

import 'core_port.dart';
import 'helm.dart';
import 'ui.dart';
import 'workspace.dart';

class RelationshipsScreen extends StatefulWidget {
  const RelationshipsScreen({super.key, required this.workspace});
  final Workspace workspace;

  @override
  State<RelationshipsScreen> createState() => _RelationshipsScreenState();
}

class _RelationshipsScreenState extends State<RelationshipsScreen> {
  /// The pipeline's stage shown; null for every stage.
  String? _stage;

  @override
  Widget build(BuildContext context) {
    final w = widget.workspace;
    return ListenableBuilder(
      listenable: w,
      builder: (context, _) {
        final shown = [
          for (final o in w.opportunities)
            if (_stage == null || o.stage == _stage) o,
        ];
        return OpsPage(
          title: context.t(OpsCommon.relationships),
          actions: [HelmButton(workspace: w)],
          children: [
            OpsCard(
              title: context.t(OpsOpportunities.title),
              trailing: addButton(
                context,
                w,
                'opportunity',
                'new-opportunity',
                OpsOpportunities.newOne,
                () => OpportunityForm(workspace: w),
              ),
              children: [
                if (w.opportunities.isEmpty)
                  Quiet(context.t(OpsOpportunities.empty))
                else ...[
                  Wrap(
                    spacing: Space.sm,
                    runSpacing: Space.sm,
                    children: [
                      ChoiceChip(
                        key: const ValueKey('stage-all'),
                        label: Text(context.t(OpsCommon.all)),
                        selected: _stage == null,
                        onSelected: (_) => setState(() => _stage = null),
                      ),
                      for (final MapEntry(:key, :value) in OpsOpportunities.stages.entries)
                        ChoiceChip(
                          key: ValueKey('stage-$key'),
                          label: Text(context.t(value)),
                          selected: _stage == key,
                          onSelected: (_) {
                            Feel.selection();
                            setState(() => _stage = key);
                          },
                        ),
                    ],
                  ),
                  const SizedBox(height: Space.sm),
                  if (shown.isEmpty) Quiet(context.t(OpsOpportunities.noneAtStage)),
                  for (final o in shown)
                    RecordTile(
                      key: ValueKey('opportunity-${o.id}'),
                      title: o.title,
                      subtitle: [
                        context.t(
                          OpsOpportunities.stages[o.stage] ?? OpsOpportunities.stages['lead']!,
                        ),
                        w.companyName(o.companyId) ?? '',
                        money(context, o.value, o.currency),
                      ].where((s) => s.isNotEmpty).join(' · '),
                      pending: o.pendingSync,
                      error: o.syncError,
                      workspace: w,
                      kind: 'opportunity',
                      id: o.id,
                      onTap: () => open(context, OpportunityForm(workspace: w, opportunity: o)),
                    ),
                ],
              ],
            ),
            OpsCard(
              title: context.t(OpsCompanies.title),
              trailing: addButton(
                context,
                w,
                'company',
                'new-company',
                OpsCompanies.newOne,
                () => CompanyForm(workspace: w),
              ),
              children: [
                if (w.companies.isEmpty) Quiet(context.t(OpsCompanies.empty)),
                for (final c in w.companies)
                  RecordTile(
                    key: ValueKey('company-${c.id}'),
                    title: c.name,
                    subtitle: [
                      context.t(OpsCompanies.kinds[c.kind] ?? OpsCompanies.kinds['prospect']!),
                      c.domain,
                    ].where((s) => s.isNotEmpty).join(' · '),
                    pending: c.pendingSync,
                    error: c.syncError,
                    workspace: w,
                    kind: 'company',
                    id: c.id,
                    onTap: () => open(context, CompanyForm(workspace: w, company: c)),
                  ),
              ],
            ),
            OpsCard(
              title: context.t(OpsContacts.title),
              trailing: addButton(
                context,
                w,
                'contact',
                'new-contact',
                OpsContacts.newOne,
                () => ContactForm(workspace: w),
              ),
              children: [
                if (w.contacts.isEmpty) Quiet(context.t(OpsContacts.empty)),
                for (final c in w.contacts)
                  RecordTile(
                    key: ValueKey('contact-${c.id}'),
                    title: c.name,
                    subtitle: [
                      c.title,
                      w.companyName(c.companyId) ?? '',
                      c.email,
                    ].where((s) => s.isNotEmpty).join(' · '),
                    pending: c.pendingSync,
                    error: c.syncError,
                    workspace: w,
                    kind: 'contact',
                    id: c.id,
                    onTap: () => open(context, ContactForm(workspace: w, contact: c)),
                  ),
              ],
            ),
            OpsCard(
              title: context.t(OpsActivities.title),
              trailing: addButton(
                context,
                w,
                'activity',
                'new-activity',
                OpsActivities.newOne,
                () => ActivityForm(workspace: w),
              ),
              children: [
                if (w.activities.isEmpty) Quiet(context.t(OpsActivities.empty)),
                for (final a in w.activities)
                  RecordTile(
                    key: ValueKey('activity-${a.id}'),
                    title: inLang(context, a.bodyEn, a.bodyFr),
                    subtitle: [
                      context.t(OpsActivities.kinds[a.kind] ?? OpsActivities.kinds['note']!),
                      day(context, a.occurredAt),
                    ].where((s) => s.isNotEmpty).join(' · '),
                    pending: a.pendingSync,
                    error: a.syncError,
                    workspace: w,
                    kind: 'activity',
                    id: a.id,
                    onTap: () => open(context, ActivityForm(workspace: w, activity: a)),
                  ),
              ],
            ),
            OpsCard(
              title: context.t(OpsComms.drafts),
              trailing: addButton(
                context,
                w,
                'comms_draft',
                'new-draft',
                OpsComms.newDraft,
                () => CommsDraftForm(workspace: w),
              ),
              children: [
                Quiet(context.t(OpsComms.neverSends)),
                ?helmDraftButton(context, w, HelmDraftKind.comms),
                const SizedBox(height: Space.sm),
                if (w.commsDrafts.isEmpty) Quiet(context.t(OpsComms.noDrafts)),
                for (final d in w.commsDrafts)
                  RecordTile(
                    key: ValueKey('draft-${d.id}'),
                    title: d.subject,
                    subtitle: [
                      context.t(OpsComms.statuses[d.status] ?? OpsComms.statuses['draft']!),
                      context.t(OpsComms.channels[d.channel] ?? OpsComms.channels['email']!),
                    ].join(' · '),
                    pending: d.pendingSync,
                    error: d.syncError,
                    workspace: w,
                    kind: 'comms_draft',
                    id: d.id,
                    onTap: () => open(context, CommsDraftForm(workspace: w, draft: d)),
                  ),
              ],
            ),
            OpsCard(
              title: context.t(OpsComms.log),
              trailing: addButton(
                context,
                w,
                'comms_log',
                'new-log',
                OpsComms.newLog,
                () => CommsLogForm(workspace: w),
              ),
              children: [
                if (w.commsLog.isEmpty) Quiet(context.t(OpsComms.noLog)),
                for (final l in w.commsLog)
                  RecordTile(
                    key: ValueKey('log-${l.id}'),
                    title: l.counterparty,
                    subtitle: [
                      context.t(
                        OpsComms.directions[l.direction] ?? OpsComms.directions['inbound']!,
                      ),
                      context.t(OpsComms.channels[l.channel] ?? OpsComms.channels['email']!),
                      day(context, l.occurredAt),
                    ].join(' · '),
                    pending: l.pendingSync,
                    error: l.syncError,
                    workspace: w,
                    kind: 'comms_log',
                    id: l.id,
                    onTap: () => open(context, CommsLogForm(workspace: w, entry: l)),
                  ),
              ],
            ),
            Quiet(context.t(OpsCommon.recordsNote)),
          ],
        );
      },
    );
  }
}

class CompanyForm extends StatefulWidget {
  const CompanyForm({super.key, required this.workspace, this.company});
  final Workspace workspace;
  final OpsCompany? company;

  @override
  State<CompanyForm> createState() => _CompanyFormState();
}

class _CompanyFormState extends State<CompanyForm> {
  late final c = widget.company;
  late final _name = TextEditingController(text: c?.name);
  late final _domain = TextEditingController(text: c?.domain);
  late final _notesEn = TextEditingController(text: c?.notesEn);
  late final _notesFr = TextEditingController(text: c?.notesFr);
  late String _kind = c?.kind.isNotEmpty == true ? c!.kind : 'prospect';

  @override
  void dispose() {
    for (final t in [_name, _domain, _notesEn, _notesFr]) {
      t.dispose();
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => OpsForm(
    workspace: widget.workspace,
    title: c?.name ?? context.t(OpsCompanies.newOne),
    kind: 'company',
    id: c?.id,
    linkType: 'crm_companies',
    save: () => widget.workspace.core.saveCompany(
      OpsCompany(
        id: c?.id ?? '',
        name: _name.text,
        domain: _domain.text,
        kind: _kind,
        notesEn: _notesEn.text,
        notesFr: _notesFr.text,
        createdAt: c?.createdAt,
        pendingSync: false,
      ),
    ),
    fields: [
      Field('company-name', OpsCompanies.name, _name),
      Choice(
        'company-kind',
        OpsCompanies.kind,
        _kind,
        OpsCompanies.kinds,
        (v) => setState(() => _kind = v ?? 'prospect'),
      ),
      Field('company-domain', OpsCompanies.domain, _domain, type: TextInputType.url),
      Field('company-notes-en', OpsCommon.notesEn, _notesEn, lines: 3),
      Field('company-notes-fr', OpsCommon.notesFr, _notesFr, lines: 3),
    ],
  );
}

class ContactForm extends StatefulWidget {
  const ContactForm({super.key, required this.workspace, this.contact});
  final Workspace workspace;
  final OpsContact? contact;

  @override
  State<ContactForm> createState() => _ContactFormState();
}

class _ContactFormState extends State<ContactForm> with Redraws {
  @override
  Workspace get redrawOn => widget.workspace;

  late final c = widget.contact;
  late final _name = TextEditingController(text: c?.name);
  late final _email = TextEditingController(text: c?.email);
  late final _phone = TextEditingController(text: c?.phone);
  late final _title = TextEditingController(text: c?.title);
  late String? _company = c?.companyId;
  String? _into;

  @override
  void dispose() {
    for (final t in [_name, _email, _phone, _title]) {
      t.dispose();
    }
    super.dispose();
  }

  Future<void> _merge() async {
    final w = widget.workspace;
    final from = c;
    final into = w.contacts.where((x) => x.id == _into).firstOrNull;
    if (from == null || into == null) return;
    final navigator = Navigator.of(context);
    final yes = await confirm(
      context,
      key: 'merge',
      title: context.tf(OpsContacts.mergeAsk, {'from': from.name, 'into': into.name}),
      body: context.t(OpsContacts.mergeBody),
      action: OpsContacts.mergeAction,
    );
    if (!yes || !mounted) return;
    final ok = await attempt(context, () => w.core.mergeContact(from.id, into.id));
    if (!ok || !mounted) return;
    say(context, OpsContacts.merged);
    await w.changed();
    navigator.pop();
  }

  @override
  Widget build(BuildContext context) {
    final w = widget.workspace;
    final others = [
      for (final x in w.contacts)
        if (x.id != c?.id) (x.id, x.name),
    ];
    return OpsForm(
      workspace: w,
      title: c?.name ?? context.t(OpsContacts.newOne),
      kind: 'contact',
      id: c?.id,
      linkType: 'crm_contacts',
      save: () => w.core.saveContact(
        OpsContact(
          id: c?.id ?? '',
          companyId: _company,
          name: _name.text,
          email: _email.text,
          phone: _phone.text,
          title: _title.text,
          dedupeKey: c?.dedupeKey ?? '',
          mergedIntoId: c?.mergedIntoId,
          createdAt: c?.createdAt,
          pendingSync: false,
        ),
      ),
      fields: [
        Field('contact-name', OpsContacts.name, _name),
        Field('contact-email', OpsContacts.email, _email, type: TextInputType.emailAddress),
        Field('contact-phone', OpsContacts.phone, _phone, type: TextInputType.phone),
        Field('contact-title', OpsContacts.jobTitle, _title),
        RecordChoice(
          'contact-company',
          OpsContacts.company,
          _company,
          w.recordsOf('crm_companies'),
          (v) => setState(() => _company = v),
        ),
      ],
      after: [
        if (w.writesKind('contact') && others.isNotEmpty)
          OpsCard(
            title: context.t(OpsContacts.merge),
            children: [
              RecordChoice(
                'merge-into',
                OpsContacts.mergeInto,
                _into,
                others,
                (v) => setState(() => _into = v),
              ),
              Align(
                alignment: AlignmentDirectional.centerStart,
                child: OutlinedButton(
                  key: const ValueKey('merge'),
                  onPressed: _into == null ? null : _merge,
                  child: Text(context.t(OpsContacts.mergeAction)),
                ),
              ),
            ],
          ),
      ],
    );
  }
}

class OpportunityForm extends StatefulWidget {
  const OpportunityForm({super.key, required this.workspace, this.opportunity});
  final Workspace workspace;
  final OpsOpportunity? opportunity;

  @override
  State<OpportunityForm> createState() => _OpportunityFormState();
}

class _OpportunityFormState extends State<OpportunityForm> with Redraws {
  @override
  Workspace get redrawOn => widget.workspace;

  late final o = widget.opportunity;
  late final _title = TextEditingController(text: o?.title);
  late final _value = TextEditingController(text: o?.value);
  late final _currency = TextEditingController(text: o?.currency ?? 'CAD');
  late final _close = TextEditingController(text: o?.expectedClose);
  late final _reason = TextEditingController(text: o?.lostReason);
  late String? _company = o?.companyId;
  late String _stage = o?.stage.isNotEmpty == true ? o!.stage : 'lead';
  late String? _owner = o?.ownerMemberId ?? widget.workspace.myId;

  @override
  void dispose() {
    for (final t in [_title, _value, _currency, _close, _reason]) {
      t.dispose();
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final w = widget.workspace;
    final closed = o != null && (o!.stage == 'won' || o!.stage == 'lost');
    return OpsForm(
      workspace: w,
      title: o?.title ?? context.t(OpsOpportunities.newOne),
      kind: 'opportunity',
      id: o?.id,
      approvalSubject: 'crm_opportunities',
      linkType: 'crm_opportunities',
      save: () => w.core.saveOpportunity(
        OpsOpportunity(
          id: o?.id ?? '',
          companyId: _company ?? '',
          title: _title.text,
          stage: _stage,
          value: orNull(_value),
          currency: _currency.text,
          expectedClose: orNull(_close),
          ownerMemberId: _owner,
          closedAt: o?.closedAt,
          lostReason: _stage == 'lost' ? orNull(_reason) : null,
          createdAt: o?.createdAt,
          pendingSync: false,
        ),
      ),
      fields: [
        if (w.companies.isEmpty) ...[
          Quiet(context.t(OpsOpportunities.needsCompany)),
          const SizedBox(height: Space.md),
        ],
        RecordChoice(
          'opportunity-company',
          OpsOpportunities.company,
          _company,
          w.recordsOf('crm_companies'),
          (v) => setState(() => _company = v),
        ),
        Field('opportunity-title', OpsOpportunities.name, _title),
        Moves(
          keyName: 'opportunity-stage',
          label: OpsOpportunities.stage,
          current: _stage,
          options: OpsOpportunities.stages,
          onMove: (s) => setState(() => _stage = s),
        ),
        if (closed && o!.closedAt != null) ...[
          Quiet(context.tf(OpsOpportunities.closedOn, {'day': day(context, o!.closedAt)})),
          Quiet(context.t(OpsOpportunities.closedNote)),
          const SizedBox(height: Space.md),
        ],
        if (_stage == 'lost') Field('opportunity-reason', OpsOpportunities.lostReason, _reason),
        MoneyField('opportunity-value', OpsOpportunities.value, _value),
        Field('opportunity-currency', OpsCommon.currency, _currency),
        DateField('opportunity-close', OpsOpportunities.expectedClose, _close),
        MemberChoice(
          'opportunity-owner',
          OpsOpportunities.owner,
          _owner,
          w,
          (v) => setState(() => _owner = v),
        ),
      ],
    );
  }
}

class ActivityForm extends StatefulWidget {
  const ActivityForm({super.key, required this.workspace, this.activity});
  final Workspace workspace;
  final OpsActivity? activity;

  @override
  State<ActivityForm> createState() => _ActivityFormState();
}

class _ActivityFormState extends State<ActivityForm> {
  late final a = widget.activity;
  late final _bodyEn = TextEditingController(text: a?.bodyEn);
  late final _bodyFr = TextEditingController(text: a?.bodyFr);
  late final _when = TextEditingController(text: dayPart(a?.occurredAt));
  late String _kind = a?.kind.isNotEmpty == true ? a!.kind : 'note';
  late String? _contact = a?.contactId;
  late String? _company = a?.companyId;
  late String? _opportunity = a?.opportunityId;

  @override
  void dispose() {
    for (final t in [_bodyEn, _bodyFr, _when]) {
      t.dispose();
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final w = widget.workspace;
    return OpsForm(
      workspace: w,
      title: context.t(
        a == null ? OpsActivities.newOne : OpsActivities.kinds[a!.kind] ?? OpsActivities.title,
      ),
      kind: 'activity',
      id: a?.id,
      save: () => w.core.saveActivity(
        OpsActivity(
          id: a?.id ?? '',
          contactId: _contact,
          companyId: _company,
          opportunityId: _opportunity,
          kind: _kind,
          bodyEn: _bodyEn.text,
          bodyFr: _bodyFr.text,
          occurredAt: keptInstant(_when, a?.occurredAt),
          authorMemberId: a?.authorMemberId,
          createdAt: a?.createdAt,
          pendingSync: false,
        ),
      ),
      fields: [
        Choice(
          'activity-kind',
          OpsActivities.kind,
          _kind,
          OpsActivities.kinds,
          (v) => setState(() => _kind = v ?? 'note'),
        ),
        Field('activity-body-en', OpsActivities.bodyEn, _bodyEn, lines: 3),
        Field('activity-body-fr', OpsActivities.bodyFr, _bodyFr, lines: 3),
        DateField('activity-when', OpsActivities.when, _when, note: OpsActivities.whenNote),
        RecordChoice(
          'activity-contact',
          OpsActivities.contact,
          _contact,
          w.recordsOf('crm_contacts'),
          (v) => setState(() => _contact = v),
        ),
        RecordChoice(
          'activity-company',
          OpsActivities.company,
          _company,
          w.recordsOf('crm_companies'),
          (v) => setState(() => _company = v),
        ),
        RecordChoice(
          'activity-opportunity',
          OpsActivities.opportunity,
          _opportunity,
          w.recordsOf('crm_opportunities'),
          (v) => setState(() => _opportunity = v),
        ),
      ],
    );
  }
}

class CommsDraftForm extends StatefulWidget {
  const CommsDraftForm({super.key, required this.workspace, this.draft});
  final Workspace workspace;
  final OpsCommsDraft? draft;

  @override
  State<CommsDraftForm> createState() => _CommsDraftFormState();
}

class _CommsDraftFormState extends State<CommsDraftForm> {
  late OpsCommsDraft? d = widget.draft;
  late final _subject = TextEditingController(text: d?.subject);
  late final _bodyEn = TextEditingController(text: d?.bodyEn);
  late final _bodyFr = TextEditingController(text: d?.bodyFr);
  late final _to = TextEditingController(text: d?.toAddress);
  late String _channel = d?.channel.isNotEmpty == true ? d!.channel : 'email';
  late String _status = d?.status.isNotEmpty == true ? d!.status : 'draft';

  @override
  void dispose() {
    for (final t in [_subject, _bodyEn, _bodyFr, _to]) {
      t.dispose();
    }
    super.dispose();
  }

  OpsCommsDraft _draft() => OpsCommsDraft(
    id: d?.id ?? '',
    channel: _channel,
    subject: _subject.text,
    bodyEn: _bodyEn.text,
    bodyFr: _bodyFr.text,
    toAddress: _to.text,
    status: _status,
    recordedAt: d?.recordedAt,
    authorMemberId: d?.authorMemberId,
    origin: d?.origin ?? 'manual',
    createdAt: d?.createdAt,
    pendingSync: false,
  );

  /// What is on screen is kept first, so the mail carries it.
  Future<void> _openMail() async {
    final w = widget.workspace;
    final lang = context.isFrench ? 'fr' : 'en';
    await attempt(context, () async {
      final id = await w.core.saveCommsDraft(_draft());
      final link = await w.core.commsMailto(id, lang);
      await w.changed();
      await openLink(Uri.parse(link));
    });
  }

  Future<void> _sent() async {
    final w = widget.workspace;
    final id = d?.id;
    if (id == null) return;
    final yes = await confirm(
      context,
      key: 'sent',
      title: context.t(OpsComms.sentAsk),
      body: context.t(OpsComms.sentBody),
      action: OpsComms.iSentIt,
    );
    if (!yes || !mounted) return;
    final ok = await attempt(context, () => w.core.recordCommsSent(id));
    if (!ok) return;
    await w.changed();
    if (mounted) setState(() => d = w.commsDrafts.where((x) => x.id == id).firstOrNull ?? d);
  }

  @override
  Widget build(BuildContext context) {
    final w = widget.workspace;
    final sent = d?.status == 'sent_recorded';
    final dismissed = d?.status == 'dismissed';
    return OpsForm(
      workspace: w,
      title: d?.subject ?? context.t(OpsComms.newDraft),
      kind: 'comms_draft',
      id: d?.id,
      approvalSubject: sent || dismissed ? null : 'comms_drafts',
      locked: sent
          ? context.tf(OpsComms.sentOn, {'when': day(context, d!.recordedAt)})
          : dismissed
          ? context.t(OpsComms.statuses['dismissed']!)
          : null,
      save: () => w.core.saveCommsDraft(_draft()),
      fields: [
        Choice(
          'draft-channel',
          OpsComms.channel,
          _channel,
          OpsComms.channels,
          (v) => setState(() => _channel = v ?? 'email'),
        ),
        Field('draft-subject', OpsComms.subject, _subject),
        Field(
          'draft-to',
          OpsComms.to,
          _to,
          type: TextInputType.emailAddress,
          note: OpsComms.toNote,
        ),
        Field('draft-body-en', OpsComms.bodyEn, _bodyEn, lines: 5),
        Field('draft-body-fr', OpsComms.bodyFr, _bodyFr, lines: 5),
        if (!sent)
          Moves(
            keyName: 'draft-status',
            label: OpsComms.status,
            current: _status,
            options: {
              for (final s in const ['draft', 'approved', 'dismissed']) s: OpsComms.statuses[s]!,
            },
            onMove: (s) => setState(() => _status = s),
          ),
      ],
      after: [
        if (!sent && !dismissed && w.writesKind('comms_draft'))
          OpsCard(
            children: [
              Quiet(context.t(OpsComms.neverSends)),
              const SizedBox(height: Space.sm),
              Wrap(
                spacing: Space.sm,
                runSpacing: Space.sm,
                children: [
                  FilledButton.tonalIcon(
                    key: const ValueKey('draft-mail'),
                    icon: const Icon(LucideIcons.mail),
                    label: Text(context.t(OpsComms.openMail)),
                    onPressed: _openMail,
                  ),
                  OutlinedButton(
                    key: const ValueKey('draft-sent'),
                    onPressed: _sent,
                    child: Text(context.t(OpsComms.iSentIt)),
                  ),
                ],
              ),
            ],
          ),
      ],
    );
  }
}

class CommsLogForm extends StatefulWidget {
  const CommsLogForm({super.key, required this.workspace, this.entry});
  final Workspace workspace;
  final OpsCommsLog? entry;

  @override
  State<CommsLogForm> createState() => _CommsLogFormState();
}

class _CommsLogFormState extends State<CommsLogForm> {
  late final l = widget.entry;
  late final _with = TextEditingController(text: l?.counterparty);
  late final _summaryEn = TextEditingController(text: l?.summaryEn);
  late final _summaryFr = TextEditingController(text: l?.summaryFr);
  late final _when = TextEditingController(text: dayPart(l?.occurredAt));
  late String _channel = l?.channel.isNotEmpty == true ? l!.channel : 'email';
  late String _direction = l?.direction.isNotEmpty == true ? l!.direction : 'inbound';

  @override
  void dispose() {
    for (final t in [_with, _summaryEn, _summaryFr, _when]) {
      t.dispose();
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final w = widget.workspace;
    return OpsForm(
      workspace: w,
      title: l?.counterparty ?? context.t(OpsComms.newLog),
      kind: 'comms_log',
      id: l?.id,
      linkType: 'comms_log',
      save: () => w.core.saveCommsLog(
        OpsCommsLog(
          id: l?.id ?? '',
          channel: _channel,
          direction: _direction,
          counterparty: _with.text,
          occurredAt: keptInstant(_when, l?.occurredAt),
          summaryEn: _summaryEn.text,
          summaryFr: _summaryFr.text,
          loggedByMemberId: l?.loggedByMemberId,
          createdAt: l?.createdAt,
          pendingSync: false,
        ),
      ),
      fields: [
        Field('log-with', OpsComms.counterparty, _with),
        Choice(
          'log-direction',
          OpsComms.direction,
          _direction,
          OpsComms.directions,
          (v) => setState(() => _direction = v ?? 'inbound'),
        ),
        Choice(
          'log-channel',
          OpsComms.channel,
          _channel,
          OpsComms.channels,
          (v) => setState(() => _channel = v ?? 'email'),
        ),
        DateField('log-when', OpsComms.when, _when, note: OpsActivities.whenNote),
        Field('log-summary-en', OpsComms.summaryEn, _summaryEn, lines: 3),
        Field('log-summary-fr', OpsComms.summaryFr, _summaryFr, lines: 3),
      ],
    );
  }
}
