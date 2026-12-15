// Settings (ADR-0020): the organization's profile, jurisdictions and the
// areas it uses (synced, changed by owners and admins); the team and its
// invitations (online, as the web); plan and billing (Stripe, in the
// browser). The core holds the rules: nobody changes their own access here,
// only an owner touches an owner, and the plan is the server's.

import 'package:dutiva_design/frame.dart';
import 'package:dutiva_design/hr.dart';
import 'package:dutiva_l10n/dutiva_l10n.dart';
import 'package:dutiva_l10n/hr.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter/foundation.dart' show mapEquals;
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:url_launcher/url_launcher.dart';

import 'adaptive.dart';
import 'close.dart';
import 'core_port.dart';
import 'models.dart';
import 'records.dart' show ChoiceField, DateField, SyncLine, resolveConflict;
import 'screens.dart';
import 'sections.dart';
import 'sign_in.dart' show FormError;
import 'hr_places.dart';
import 'workspace.dart';

const _jurisdictions = [
  'Ontario',
  'Quebec',
  'British Columbia',
  'Alberta',
  'Federal',
  'Remote Federal',
];
const _roles = ['owner', 'admin', 'manager', 'professional', 'member', 'consultant', 'viewer'];
const _modules = [
  ('advisor', HrCommon.advisor),
  ('workflows', HrCommon.workflows),
  ('documents', HrCommon.documents),
  ('knowledge', HrCommon.knowledge),
  ('employees', HrCommon.people),
  ('cases', HrCommon.cases),
  ('hiring', HrCommon.hiring),
  ('wellbeing', HrCommon.wellbeing),
  ('communications', HrCommon.messages),
  ('compensation', HrCommon.compensation),
  ('compliance', HrCommon.compliance),
  ('policies', HrCommon.policies),
  ('analytics', HrCommon.analytics),
];

Msg roleName(String r) => switch (r) {
  'owner' => HrSettings.roleOwner,
  'admin' => HrSettings.roleAdmin,
  'manager' => HrSettings.roleManager,
  'professional' => HrSettings.roleProfessional,
  'consultant' => HrSettings.roleConsultant,
  'viewer' => HrSettings.roleViewer,
  _ => HrSettings.roleMember,
};

Msg _jurisdictionName(String j) => switch (j) {
  'Quebec' => const Msg('Québec', 'Québec'),
  'British Columbia' => const Msg('British Columbia', 'Colombie-Britannique'),
  'Federal' => const Msg('Federal', 'Fédéral'),
  'Remote Federal' => const Msg('Federal, remote', 'Fédéral, à distance'),
  _ => Msg(j, j),
};

Msg _online(Failure f) => switch (f) {
  Failure(kind: FailureKind.offline) => HrSettings.teamNeedsNetwork,
  Failure(kind: FailureKind.invalidHr, code: 'not_yourself') => HrSettings.notYourself,
  Failure(kind: FailureKind.invalidHr, code: 'not_allowed') => HrSettings.ownersOnly,
  _ => ruleMessage(f),
};

Widget _sheet(BuildContext context, String title, List<Widget> children) =>
    DutivaPage(title: title, padding: const EdgeInsets.all(Space.lg), children: children);

/// The settings links in All areas.
class SettingsLinks extends StatelessWidget {
  const SettingsLinks({super.key, required this.workspace});
  final Workspace workspace;

  @override
  Widget build(BuildContext context) {
    final t = DutivaTokens.of(context);
    // Each opens with its own address (`/settings/…`).
    Widget link(String key, Msg name, IconData icon, String path) => ListTile(
      key: ValueKey(key),
      contentPadding: EdgeInsets.zero,
      leading: Icon(icon),
      title: Text(context.t(name)),
      trailing: Icon(LucideIcons.chevronRight, color: t.text3),
      onTap: () => Navigator.of(context).push(settingsPageRoute(path, workspace)!),
    );
    return Column(
      children: [
        ClosingOrganizations(workspace: workspace),
        link(
          'open-organization',
          HrSettings.organization,
          LucideIcons.building2,
          HrSettingsPaths.organization,
        ),
        if (workspace.opens('advisor'))
          link('open-memory', HrCare.memory, LucideIcons.brain, HrSettingsPaths.memory),
        link('open-export', HrCare.export, LucideIcons.download, HrSettingsPaths.export),
        link('open-help', HrCare.help, LucideIcons.lifeBuoy, HrSettingsPaths.help),
        // Dutiva staff only, once the server says so.
        ModelsLink(workspace: workspace),
        if (workspace.writes) ...[
          link('open-team', HrSettings.team, LucideIcons.usersRound, HrSettingsPaths.team),
          link('open-billing', HrSettings.billing, LucideIcons.creditCard, HrSettingsPaths.billing),
        ],
        if (workspace.active != null) LeaveLink(workspace: workspace),
        DeleteAccountLink(workspace: workspace),
        // Its owner only: the server says the same.
        if (workspace.active?.role == 'owner')
          link('open-close-organization', HrClose.link, LucideIcons.trash2, HrSettingsPaths.close),
      ],
    );
  }
}

/// The kinds of action HR's assistant prepares, for the organization's
/// ceiling: today every suggestion is a record (a task the team sees).
const _ceilingKinds = ['record'];

class OrganizationScreen extends StatefulWidget {
  const OrganizationScreen({super.key, required this.workspace});
  final Workspace workspace;

  @override
  State<OrganizationScreen> createState() => _OrganizationScreenState();
}

class _OrganizationScreenState extends State<OrganizationScreen> {
  HrOrganization? _o;
  final _name = TextEditingController();
  final _legal = TextEditingController();
  final _website = TextEditingController();
  final _industry = TextEditingController();
  final _review = TextEditingController();
  final _remind = TextEditingController();
  Msg? _error;

  /// The organization's ceiling for the Advisor (ADR-0034), kind by kind,
  /// as the core lists it; [_capsAt] is what was read, to save only a change.
  Map<String, String> _caps = const {};
  Map<String, String> _capsAt = const {};

  /// The ceiling was read (a dropdown starts from its first value).
  bool _capsRead = false;

  @override
  void initState() {
    super.initState();
    _readOrganization();
    widget.workspace.core.agentCeiling().then((caps) {
      if (!mounted) return;
      final read = {for (final c in caps) c.kind: c.level};
      setState(() {
        _caps = _capsAt = read;
        _capsRead = true;
      });
    }, onError: (Object _) {});
  }

  @override
  void dispose() {
    for (final c in [_name, _legal, _website, _industry, _review, _remind]) {
      c.dispose();
    }
    super.dispose();
  }

  Future<void> _readOrganization() async {
    final o = await widget.workspace.core.organizationSettings();
    if (!mounted) return;
    _name.text = o.name;
    _legal.text = o.legalName ?? '';
    _website.text = o.website ?? '';
    _industry.text = o.industry ?? '';
    _review.text = '${o.policyReviewDays}';
    _remind.text = '${o.signingReminderDays}';
    setState(() => _o = o);
  }

  Future<void> _resolveRow(bool useServer) async {
    final o = _o;
    if (o == null) return;
    await resolveConflict(context, widget.workspace, 'organization', o.id, useServer: useServer);
    await _readOrganization();
  }

  HrOrganization _with({String? main, String? language, List<String>? places, List<String>? off}) {
    final o = _o!;
    String? opt(TextEditingController c) => c.text.trim().isEmpty ? null : c.text.trim();
    return HrOrganization(
      id: o.id,
      name: _name.text,
      legalName: opt(_legal),
      website: opt(_website),
      industry: opt(_industry),
      defaultJurisdiction: main ?? o.defaultJurisdiction,
      defaultLanguage: language ?? o.defaultLanguage,
      jurisdictions: places ?? o.jurisdictions,
      modulesOff: off ?? o.modulesOff,
      policyReviewDays: int.tryParse(_review.text.trim()) ?? 0,
      signingReminderDays: int.tryParse(_remind.text.trim()) ?? 0,
      plan: o.plan,
      subscriptionStatus: o.subscriptionStatus,
      billingPeriod: o.billingPeriod,
      pendingSync: false,
    );
  }

  Future<void> _save() async {
    try {
      await widget.workspace.core.saveOrganization(_with());
      if (!mapEquals(_caps, _capsAt)) {
        await widget.workspace.core.setAgentCeiling([
          for (final MapEntry(:key, :value) in _caps.entries) AgentCap(kind: key, level: value),
        ]);
      }
      Feel.commit();
      widget.workspace.changed();
      if (mounted) Navigator.of(context).pop();
    } on Failure catch (f) {
      setState(() => _error = f.code == 'bad_number' ? HrSettings.badDays : ruleMessage(f));
    }
  }

  @override
  Widget build(BuildContext context) {
    final o = _o;
    if (o == null) return const Scaffold(body: Center(child: CircularProgressIndicator.adaptive()));
    final writes = widget.workspace.writes;
    Widget field(Msg label, TextEditingController c, {Key? key, TextInputType? type}) => Padding(
      padding: const EdgeInsets.only(bottom: Space.md),
      child: TextField(
        key: key,
        controller: c,
        enabled: writes,
        keyboardType: type,
        decoration: InputDecoration(labelText: context.t(label)),
      ),
    );
    return _sheet(context, context.t(HrSettings.organization), [
      SyncLine(
        pending: o.pendingSync,
        error: o.syncError,
        workspace: widget.workspace,
        kind: 'organization',
        id: o.id,
        onUseServer: () => _resolveRow(true),
        onTryDevice: () => _resolveRow(false),
      ),
      if (!writes) Quiet(context.t(HrAccess.readOnly)),
      const SizedBox(height: Space.sm),
      field(HrSettings.name, _name, key: const ValueKey('org-name-field')),
      field(HrSettings.legalName, _legal),
      field(HrSettings.website, _website, type: TextInputType.url),
      field(HrSettings.industry, _industry),
      ChoiceField(
        label: HrSettings.mainJurisdiction,
        value: o.defaultJurisdiction,
        options: _jurisdictions,
        name: (v) => _jurisdictionName(v!),
        onChanged: (v) => setState(() => _o = _with(main: v)),
        enabled: writes,
      ),
      const SizedBox(height: Space.md),
      ChoiceField(
        label: HrSettings.language,
        value: o.defaultLanguage,
        options: const ['EN', 'FR', 'BOTH'],
        name: (v) => switch (v) {
          'FR' => const Msg('French', 'Français'),
          'BOTH' => HrSettings.both,
          _ => const Msg('English', 'Anglais'),
        },
        onChanged: (v) => setState(() => _o = _with(language: v)),
        enabled: writes,
      ),
      const SizedBox(height: Space.md),
      Text(context.t(HrSettings.jurisdictions), style: Theme.of(context).textTheme.titleSmall),
      Wrap(
        spacing: Space.sm,
        children: [
          for (final j in _jurisdictions)
            FilterChip(
              label: Text(context.t(_jurisdictionName(j))),
              selected: o.jurisdictions.contains(j),
              onSelected: writes
                  ? (on) => setState(
                      () => _o = _with(
                        places: on
                            ? [...o.jurisdictions, j]
                            : o.jurisdictions.where((x) => x != j).toList(),
                      ),
                    )
                  : null,
            ),
        ],
      ),
      const SizedBox(height: Space.md),
      HrCard(
        title: context.t(HrSettings.modules),
        children: [
          Quiet(context.t(HrSettings.modulesNote)),
          for (final (code, name) in _modules)
            SwitchListTile.adaptive(
              key: ValueKey('module-$code'),
              contentPadding: EdgeInsets.zero,
              title: Text(context.t(name)),
              value: !o.modulesOff.contains(code),
              onChanged: writes
                  ? (on) => setState(
                      () => _o = _with(
                        off: on
                            ? o.modulesOff.where((x) => x != code).toList()
                            : [...o.modulesOff, code],
                      ),
                    )
                  : null,
            ),
        ],
      ),
      // How far every member's Advisor may go here: the kinds HR's
      // assistant prepares, each lowered or left to the person.
      if (_capsRead)
        HrCard(
          key: const ValueKey('org-agent'),
          title: context.t(HrAgent.orgTitle),
          children: [
            Quiet(context.t(HrAgent.orgNote)),
            const SizedBox(height: Space.sm),
            for (final kind in _ceilingKinds)
              Padding(
                padding: const EdgeInsets.only(bottom: Space.sm),
                child: ChoiceField(
                  key: ValueKey('org-cap-$kind'),
                  label: AgentText.kinds[kind]!,
                  value: _caps[kind] ?? 'each',
                  options: const ['each', 'suggest', 'off'],
                  name: (v) => v == 'each' ? HrAgent.capEach : AgentText.caps[v]!,
                  onChanged: (v) => setState(
                    () => _caps = {
                      for (final e in _caps.entries)
                        if (e.key != kind) e.key: e.value,
                      if (v != null && v != 'each') kind: v,
                    },
                  ),
                  enabled: writes,
                ),
              ),
          ],
        ),
      field(HrSettings.reviewDays, _review, type: TextInputType.number),
      field(HrSettings.reminderDays, _remind, type: TextInputType.number),
      if (_error != null) FormError(context.t(_error!)),
      if (writes)
        FilledButton(
          key: const ValueKey('save-organization'),
          onPressed: _save,
          child: Text(context.t(HrAccess.save)),
        ),
    ]);
  }
}

class TeamScreen extends StatefulWidget {
  const TeamScreen({super.key, required this.workspace});
  final Workspace workspace;

  @override
  State<TeamScreen> createState() => _TeamScreenState();
}

class _TeamScreenState extends State<TeamScreen> {
  List<HrTeamMember> _team = const [];
  List<HrInvitation> _invited = const [];
  Msg? _error;
  Msg? _notice;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      final team = await widget.workspace.core.team();
      final invited = await widget.workspace.core.invitations();
      if (mounted) {
        setState(() {
          _team = team;
          _invited = invited;
          _error = null;
        });
      }
    } on Failure catch (f) {
      if (mounted) setState(() => _error = _online(f));
    }
  }

  Future<void> _do(Future<void> Function() action) async {
    try {
      await action();
      Feel.commit();
    } on Failure catch (f) {
      setState(() => _error = _online(f));
    }
    await _load();
  }

  Future<void> _invite() async {
    final result = await showModalBottomSheet<(String, String)>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      builder: (_) => const _InviteSheet(),
    );
    if (result == null) return;
    try {
      final emailed = await widget.workspace.core.invite(result.$1, result.$2, const [], null);
      Feel.commit();
      setState(() {
        _notice = emailed ? HrSettings.inviteSent : HrSettings.inviteNotEmailed;
        _error = null;
      });
    } on Failure catch (f) {
      setState(() => _error = _online(f));
    }
    await _load();
  }

  Future<void> _member(HrTeamMember m) => showModalBottomSheet<void>(
    context: context,
    sheetAnimationStyle: motionStyle(context),
    isScrollControlled: true,
    useSafeArea: true,
    builder: (_) => _MemberSheet(
      member: m,
      onRole: (r) => _do(() => widget.workspace.core.setMemberRole(m.memberId, r)),
      onScope: (mods, until) =>
          _do(() => widget.workspace.core.setMemberScope(m.memberId, mods, until)),
      onRemove: () => _do(() => widget.workspace.core.removeMember(m.memberId)),
    ),
  );

  @override
  Widget build(BuildContext context) {
    final t = DutivaTokens.of(context);
    return _sheet(context, context.t(HrSettings.team), [
      Align(
        alignment: Alignment.centerLeft,
        child: FilledButton.icon(
          key: const ValueKey('invite'),
          onPressed: _invite,
          icon: const Icon(LucideIcons.mailPlus),
          label: Text(context.t(HrSettings.invite)),
        ),
      ),
      if (_notice != null) ...[const SizedBox(height: Space.sm), Quiet(context.t(_notice!))],
      if (_error != null) FormError(context.t(_error!)),
      const SizedBox(height: Space.md),
      HrCard(
        title: context.t(HrSettings.members),
        children: [
          CappedList(
            count: _team.length,
            cap: 3,
            toggleKey: 'settings-team-cap',
            row: (i) {
              final m = _team[i];
              return ListTile(
                key: ValueKey('member-${m.email}'),
                contentPadding: EdgeInsets.zero,
                title: Text(m.displayName.isEmpty ? m.email : m.displayName),
                subtitle: Text(
                  [
                    context.t(roleName(m.role)),
                    if (m.me) context.t(HrSettings.you),
                    if (m.displayName.isNotEmpty) m.email,
                  ].join(' · '),
                  style: TextStyle(color: t.text2),
                ),
                trailing: m.me ? null : Icon(LucideIcons.chevronRight, color: t.text3),
                onTap: m.me ? null : () => _member(m),
              );
            },
            showAllLabel: () => context.tf(HrCommon.showAll, {'n': '${_team.length}'}),
            showFewerLabel: context.t(HrCommon.showFewer),
          ),
        ],
      ),
      if (_invited.isNotEmpty)
        HrCard(
          title: context.t(HrSettings.invited),
          children: [
            CappedList(
              count: _invited.length,
              cap: 3,
              toggleKey: 'settings-invited-cap',
              row: (index) {
                final i = _invited[index];
                return ListTile(
                  contentPadding: EdgeInsets.zero,
                  title: Text(i.email),
                  subtitle: Text(context.t(roleName(i.role))),
                  trailing: TextButton(
                    key: ValueKey('revoke-${i.email}'),
                    onPressed: () => _do(() => widget.workspace.core.revokeInvitation(i.id)),
                    child: Text(context.t(HrSettings.revoke)),
                  ),
                );
              },
              showAllLabel: () => context.tf(HrCommon.showAll, {'n': '${_invited.length}'}),
              showFewerLabel: context.t(HrCommon.showFewer),
            ),
          ],
        ),
    ]);
  }
}

class _InviteSheet extends StatefulWidget {
  const _InviteSheet();

  @override
  State<_InviteSheet> createState() => _InviteSheetState();
}

class _InviteSheetState extends State<_InviteSheet> {
  final _email = TextEditingController();
  String _role = 'member';

  @override
  void dispose() {
    _email.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Padding(
    padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(context).bottom),
    child: ListView(
      shrinkWrap: true,
      padding: const EdgeInsets.all(Space.lg),
      children: [
        Text(context.t(HrSettings.invite), style: Theme.of(context).textTheme.titleLarge),
        const SizedBox(height: Space.md),
        TextField(
          key: const ValueKey('invite-email'),
          controller: _email,
          keyboardType: TextInputType.emailAddress,
          decoration: InputDecoration(labelText: context.t(HrSettings.inviteEmail)),
        ),
        const SizedBox(height: Space.md),
        ChoiceField(
          label: HrSettings.role,
          value: _role,
          options: _roles,
          name: (v) => roleName(v!),
          onChanged: (v) => setState(() => _role = v!),
        ),
        const SizedBox(height: Space.lg),
        FilledButton(
          key: const ValueKey('send-invite'),
          onPressed: () => Navigator.of(context).pop((_email.text, _role)),
          child: Text(context.t(HrSettings.sendInvite)),
        ),
      ],
    ),
  );
}

class _MemberSheet extends StatefulWidget {
  const _MemberSheet({
    required this.member,
    required this.onRole,
    required this.onScope,
    required this.onRemove,
  });
  final HrTeamMember member;
  final void Function(String) onRole;
  final void Function(List<String>, String?) onScope;
  final VoidCallback onRemove;

  @override
  State<_MemberSheet> createState() => _MemberSheetState();
}

class _MemberSheetState extends State<_MemberSheet> {
  late String _role = widget.member.role;
  late final Set<String> _granted = {...widget.member.grantedModules};
  late String? _until = widget.member.accessExpiresAt?.substring(0, 10);

  @override
  Widget build(BuildContext context) {
    final scoped = _role == 'consultant' || _role == 'viewer';
    final m = widget.member;
    return ListView(
      shrinkWrap: true,
      padding: const EdgeInsets.all(Space.lg),
      children: [
        Text(
          m.displayName.isEmpty ? m.email : m.displayName,
          style: Theme.of(context).textTheme.titleLarge,
        ),
        const SizedBox(height: Space.md),
        ChoiceField(
          label: HrSettings.role,
          value: _role,
          options: _roles,
          name: (v) => roleName(v!),
          onChanged: (v) {
            setState(() => _role = v!);
            widget.onRole(v!);
          },
        ),
        if (scoped) ...[
          const SizedBox(height: Space.md),
          Text(context.t(HrSettings.scope), style: Theme.of(context).textTheme.titleSmall),
          Quiet(context.t(HrSettings.scopeNote)),
          Wrap(
            spacing: Space.sm,
            children: [
              for (final (code, name) in _modules)
                FilterChip(
                  label: Text(context.t(name)),
                  selected: _granted.contains(code),
                  onSelected: (on) =>
                      setState(() => on ? _granted.add(code) : _granted.remove(code)),
                ),
            ],
          ),
          const SizedBox(height: Space.md),
          DateField(
            label: HrSettings.until,
            value: _until,
            onChanged: (v) => setState(() => _until = v),
          ),
          const SizedBox(height: Space.sm),
          FilledButton(
            onPressed: () {
              widget.onScope(_granted.toList(), _until);
              Navigator.of(context).pop();
            },
            child: Text(context.t(HrAccess.save)),
          ),
        ],
        const SizedBox(height: Space.lg),
        TextButton.icon(
          key: const ValueKey('remove-member'),
          onPressed: () {
            widget.onRemove();
            Navigator.of(context).pop();
          },
          icon: Icon(LucideIcons.userMinus, color: DutivaTokens.of(context).neg),
          label: Text(
            context.t(HrSettings.remove),
            style: TextStyle(color: DutivaTokens.of(context).neg),
          ),
        ),
      ],
    );
  }
}

class BillingScreen extends StatefulWidget {
  const BillingScreen({super.key, required this.workspace});
  final Workspace workspace;

  @override
  State<BillingScreen> createState() => _BillingScreenState();
}

class _BillingScreenState extends State<BillingScreen> {
  HrOrganization? _o;
  String _period = 'monthly';
  Msg? _error;

  @override
  void initState() {
    super.initState();
    widget.workspace.core.organizationSettings().then((o) {
      if (mounted) {
        setState(() {
          _o = o;
          _period = o.billingPeriod;
        });
      }
    });
  }

  Future<void> _open(Future<String> url) async {
    try {
      final u = await url;
      Feel.commit();
      await launchUrl(Uri.parse(u), mode: LaunchMode.externalApplication);
    } on Failure catch (f) {
      setState(
        () => _error = f.kind == FailureKind.offline
            ? HrSettings.billingNeedsNetwork
            : ruleMessage(f),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final o = _o;
    if (o == null) return const Scaffold(body: Center(child: CircularProgressIndicator.adaptive()));
    Msg plan(String p) => switch (p) {
      'starter' => HrSettings.planStarter,
      'growth' => HrSettings.planGrowth,
      'pro' => HrSettings.planPro,
      _ => HrSettings.planFree,
    };
    return _sheet(context, context.t(HrSettings.billing), [
      HrCard(
        title: context.t(HrSettings.currentPlan),
        children: [
          Text(context.t(plan(o.plan)), key: const ValueKey('current-plan')),
          Quiet(context.t(HrSettings.billingNote)),
        ],
      ),
      SegmentedButton<String>(
        showSelectedIcon: false,
        segments: [
          ButtonSegment(value: 'monthly', label: Text(context.t(HrSettings.monthly))),
          ButtonSegment(value: 'annual', label: Text(context.t(HrSettings.annual))),
        ],
        selected: {_period},
        onSelectionChanged: (s) => setState(() => _period = s.single),
      ),
      const SizedBox(height: Space.md),
      for (final p in const ['starter', 'growth', 'pro'])
        if (p != o.plan)
          Padding(
            padding: const EdgeInsets.only(bottom: Space.sm),
            child: OutlinedButton(
              key: ValueKey('choose-$p'),
              onPressed: () => _open(widget.workspace.core.billingCheckout(p, _period)),
              child: Text(context.tf(HrSettings.choose, {'plan': context.t(plan(p))})),
            ),
          ),
      if (o.plan != 'free')
        FilledButton(
          key: const ValueKey('manage-billing'),
          onPressed: () => _open(widget.workspace.core.billingPortal()),
          child: Text(context.t(HrSettings.manage)),
        ),
      if (_error != null) FormError(context.t(_error!)),
    ]);
  }
}
