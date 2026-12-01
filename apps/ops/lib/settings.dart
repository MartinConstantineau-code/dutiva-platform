// Settings: which organization and its profile (owners and admins edit
// it), the member's own name, role and reach, the team by name and address
// (owners and admins: roles, a consultant's modules and window, invites
// handed to the inviter's own mail in the core's words, withdrawing them,
// the audit trail), taking one's data (the core's export, through the
// platform's share sheet), this device's choices (language, theme, sensory
// and access), syncing, leaving and signing out, closing the organization
// (its owner) and deleting one's account (`leaving.dart`). Self-serve
// throughout (AGENTS.md): nothing here waits on anyone at Dutiva.

import 'package:dutiva_access/dutiva_access.dart';
import 'package:dutiva_design/dutiva_design.dart';
import 'package:dutiva_l10n/dutiva_l10n.dart';
import 'package:dutiva_l10n/ops.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:material_ui/material_ui.dart';
import 'package:dutiva_web/install_card.dart';
import 'package:dutiva_notice/background.dart' show BackgroundLookSwitches;

import 'app.dart';
import 'assistant.dart';
import 'core_port.dart';
import 'leaving.dart';
import 'ui.dart';
import 'workspace.dart';

/// The modules a consultant may be granted, in the server's order.
const moduleOrder = ['relationships', 'work', 'records', 'finance', 'governance'];

/// The member's modules, in words.
String modulesWords(BuildContext context, List<String> m) =>
    [for (final x in m) context.t(OpsModules.names[x] ?? OpsCommon.none)].join(', ');

class SettingsScreen extends StatefulWidget {
  const SettingsScreen({super.key, required this.workspace, required this.prefs});
  final Workspace workspace;
  final Prefs prefs;

  @override
  State<SettingsScreen> createState() => _SettingsScreenState();
}

class _SettingsScreenState extends State<SettingsScreen> {
  Msg? _error;

  Future<void> _leave() async {
    final w = widget.workspace;
    final name = w.active?.name ?? '';
    final yes = await showAdaptiveDialog<bool>(
      context: context,
      builder: (c) => AlertDialog.adaptive(
        title: Text(c.tf(OpsCommon.leaveAsk, {'name': name})),
        content: Text(c.t(OpsCommon.leaveBody)),
        actions: [
          TextButton(
            key: const ValueKey('leave-cancel'),
            onPressed: () => Navigator.of(c).pop(false),
            child: Text(c.t(OpsCommon.stay)),
          ),
          TextButton(
            key: const ValueKey('leave-confirm'),
            style: TextButton.styleFrom(foregroundColor: DutivaTokens.of(c).neg),
            onPressed: () => Navigator.of(c).pop(true),
            child: Text(c.t(OpsCommon.leave)),
          ),
        ],
      ),
    );
    if (yes != true || !mounted) return;
    final navigator = Navigator.of(context);
    try {
      await w.leaveOrganization();
      Feel.commit();
      navigator.popUntil((r) => r.isFirst);
    } on Failure catch (f) {
      if (mounted) setState(() => _error = failureWords(f));
    }
  }

  @override
  Widget build(BuildContext context) {
    final w = widget.workspace;
    final prefs = widget.prefs;
    return ListenableBuilder(
      listenable: Listenable.merge([w, prefs]),
      builder: (context, _) {
        final m = w.active;
        return OpsScreen(
          title: context.t(OpsCommon.settings),
          children: [
            // Installing it from the browser, where it isn't yet.
            InstallCard(
              offer: appInstallOffer,
              appName: OpsCommon.appName,
              padding: const EdgeInsets.only(bottom: Space.md),
            ),
            OpsCard(
              title: context.t(OpsCommon.organization),
              children: [
                if (m != null) ...[
                  Text(m.name, style: Theme.of(context).textTheme.titleMedium),
                  if ([m.legalName, m.country].where((x) => x.isNotEmpty).join(' · ')
                      case final line when line.isNotEmpty)
                    Quiet(line),
                  Quiet(
                    context.tf(OpsCommon.yourRole, {
                      'role': context.t(OpsRoles.names[m.role] ?? OpsCommon.none),
                    }),
                  ),
                  if (m.grantedModules.isNotEmpty)
                    Quiet(
                      context.tf(OpsCommon.yourModules, {
                        'modules': modulesWords(context, m.grantedModules),
                      }),
                    ),
                  if (dayPart(m.accessExpiresAt) case final d?)
                    Quiet(
                      context.tf(OpsCommon.accessUntil, {
                        'day': formatDay(d, french: context.isFrench),
                      }),
                    ),
                ],
                if (w.email case final e?) Quiet(e),
                if (m != null && m.manages)
                  ListTile(
                    key: const ValueKey('org-edit'),
                    contentPadding: EdgeInsets.zero,
                    leading: const Icon(LucideIcons.building2),
                    title: Text(context.t(OpsProfile.edit)),
                    onTap: () => open(context, OrganizationScreen(workspace: w)),
                  ),
                if (m != null && m.manages)
                  AgentCeilingEditor(
                    host: w,
                    look: helmLook(w),
                    kinds: const ['record', 'remind'],
                    title: OpsAgent.orgTitle,
                    note: OpsAgent.orgNote,
                    each: OpsAgent.capEach,
                    save: (caps) async {
                      final kept = await w.core.setAgentCeiling(caps);
                      await w.changed();
                      return kept;
                    },
                  ),
                if (m != null)
                  ListTile(
                    key: const ValueKey('my-name'),
                    contentPadding: EdgeInsets.zero,
                    leading: const Icon(LucideIcons.idCard),
                    title: Text(context.t(OpsProfile.yourName)),
                    subtitle: Text(
                      w.member(w.myId)?.displayName.isNotEmpty == true
                          ? w.member(w.myId)!.displayName
                          : context.t(OpsTeam.noName),
                    ),
                    onTap: () => open(context, NameScreen(workspace: w)),
                  ),
                for (final other in w.memberships)
                  if (other.organizationId != m?.organizationId)
                    ListTile(
                      key: ValueKey('switch-${other.organizationId}'),
                      contentPadding: EdgeInsets.zero,
                      leading: const Icon(LucideIcons.arrowLeftRight),
                      title: Text(other.name),
                      subtitle: Text(
                        context.t(
                          other.closing
                              ? OpsLeaving.closingOrg
                              : other.expired
                              ? OpsCommon.expiredOrg
                              : OpsCommon.switchOrg,
                        ),
                      ),
                      onTap: () async {
                        final navigator = Navigator.of(context);
                        await w.switchTo(other.organizationId);
                        navigator.popUntil((r) => r.isFirst);
                      },
                    ),
                ListTile(
                  key: const ValueKey('sync-now'),
                  contentPadding: EdgeInsets.zero,
                  leading: const Icon(LucideIcons.refreshCw),
                  title: Text(context.t(OpsCommon.syncNow)),
                  onTap: w.syncing ? null : w.sync,
                ),
                ListTile(
                  key: const ValueKey('leave'),
                  contentPadding: EdgeInsets.zero,
                  leading: const Icon(LucideIcons.logOut),
                  title: Text(context.t(OpsCommon.leave)),
                  onTap: _leave,
                ),
                if (_error != null) FormError(context.t(_error!)),
                const SizedBox(height: Space.sm),
                Quiet(context.t(OpsCommon.signOutNote)),
                Align(
                  alignment: AlignmentDirectional.centerStart,
                  child: TextButton(
                    key: const ValueKey('sign-out'),
                    onPressed: () async {
                      final navigator = Navigator.of(context);
                      await w.signOut();
                      navigator.popUntil((r) => r.isFirst);
                    },
                    child: Text(context.t(OpsCommon.signOut)),
                  ),
                ),
              ],
            ),
            TeamCard(workspace: w),
            if (m?.manages ?? false) AuditCard(workspace: w),
            if (m != null && !m.expired) ExportCard(workspace: w),
            if (m != null && (m.manages || m.role == 'owner')) CloseCard(workspace: w),
            OpsCard(
              title: context.t(OpsCommon.language),
              children: [
                SegmentedButton<String>(
                  showSelectedIcon: false,
                  segments: [
                    ButtonSegment(value: 'system', label: Text(context.t(OpsCommon.themeSystem))),
                    const ButtonSegment(value: 'en', label: Text('English')),
                    const ButtonSegment(value: 'fr', label: Text('Français')),
                  ],
                  selected: {prefs.locale?.languageCode ?? 'system'},
                  onSelectionChanged: (s) {
                    Feel.selection();
                    final v = s.single;
                    prefs.setLocale(v == 'system' ? null : Locale(v, 'CA'));
                  },
                ),
              ],
            ),
            OpsCard(
              title: context.t(OpsCommon.theme),
              children: [
                SegmentedButton<ThemeMode>(
                  showSelectedIcon: false,
                  segments: [
                    ButtonSegment(
                      value: ThemeMode.system,
                      label: Text(context.t(OpsCommon.themeSystem)),
                    ),
                    ButtonSegment(
                      value: ThemeMode.light,
                      label: Text(context.t(OpsCommon.themeLight)),
                    ),
                    ButtonSegment(
                      value: ThemeMode.dark,
                      label: Text(context.t(OpsCommon.themeDark)),
                    ),
                  ],
                  selected: {prefs.themeMode},
                  onSelectionChanged: (s) {
                    Feel.selection();
                    prefs.setThemeMode(s.single);
                  },
                ),
              ],
            ),
            OpsCard(
              title: context.t(AccessText.title),
              children: [
                AccessPanel(
                  settings: prefs.access,
                  hints: const {
                    AccessSetting.lowStimulation: OpsCommon.lowStimulationHint,
                    AccessSetting.reduceMotion: OpsCommon.reduceMotionHint,
                    AccessSetting.largerText: AccessText.largerTextHint,
                    AccessSetting.readingType: AccessText.readingTypeHint,
                    AccessSetting.hideCounts: OpsCommon.hideCountsHint,
                    AccessSetting.focusMode: OpsCommon.focusModeHint,
                  },
                  onChanged: (s, on) {
                    Feel.selection();
                    prefs.setAccess(s, on);
                  },
                ),
              ],
            ),
            if (w.agent != null)
              OpsCard(
                key: const ValueKey('agent-settings'),
                title: helmLook(w).fill(context, AgentText.heading),
                children: [
                  AgentSettingsSection(
                    host: w,
                    look: helmLook(w),
                    heading: false,
                    about: OpsAgent.what,
                  ),
                  BackgroundLookSwitches(
                    app: 'ops',
                    assistant: OpsHelm.name,
                    available: !w.standIn,
                    unavailable: OpsCommon.testingUnavailable,
                  ),
                ],
              ),
            DeleteAccountCard(workspace: w),
          ],
        );
      },
    );
  }
}

/// The team as the last sync read it, and the open invitations (online).
class TeamCard extends StatefulWidget {
  const TeamCard({super.key, required this.workspace});
  final Workspace workspace;

  @override
  State<TeamCard> createState() => _TeamCardState();
}

class _TeamCardState extends State<TeamCard> {
  List<OpsInvitation> _invitations = const [];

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
    if (!(widget.workspace.active?.manages ?? false)) return;
    try {
      final list = await widget.workspace.core.invitations();
      if (mounted) setState(() => _invitations = list);
    } on Failure {
      // Offline: the invitations are read when the server answers.
    }
  }

  Future<void> _withdraw(OpsInvitation i) async {
    final w = widget.workspace;
    if (await attempt(context, () => w.core.withdrawInvitation(i.id))) await _read();
  }

  @override
  Widget build(BuildContext context) {
    final w = widget.workspace;
    final manages = w.active?.manages ?? false;
    return OpsCard(
      key: const ValueKey('team'),
      title: context.t(OpsTeam.title),
      trailing: manages
          ? IconButton(
              key: const ValueKey('invite'),
              tooltip: context.t(OpsTeam.invite),
              icon: const Icon(LucideIcons.userPlus),
              onPressed: () async {
                await open(context, InviteScreen(workspace: w));
                await _read();
              },
            )
          : null,
      children: [
        for (final m in w.team)
          ListTile(
            key: ValueKey('member-${m.id}'),
            contentPadding: EdgeInsets.zero,
            leading: const Icon(LucideIcons.user),
            title: Text(
              '${w.isMe(m.id) ? context.t(OpsCommon.you) : personWords(m)} · '
              '${context.t(OpsRoles.names[m.role] ?? OpsCommon.none)}',
            ),
            subtitle: Text(
              [
                if (m.displayName.isNotEmpty || w.isMe(m.id)) m.email,
                if (m.joinedAt != null)
                  context.tf(OpsTeam.joined, {'day': day(context, m.joinedAt)}),
                if (m.grantedModules.isNotEmpty) modulesWords(context, m.grantedModules),
                if (m.accessExpiresAt != null)
                  context.tf(OpsTeam.until, {'day': day(context, m.accessExpiresAt)}),
              ].join(' · '),
            ),
            trailing: manages
                ? Icon(Icons.chevron_right, color: DutivaTokens.of(context).text3)
                : null,
            onTap: manages ? () => open(context, MemberScreen(workspace: w, member: m)) : null,
          ),
        if (!manages) Quiet(context.t(OpsTeam.onlyManagers)),
        if (manages) ...[
          const SizedBox(height: Space.sm),
          Text(context.t(OpsTeam.invitations), style: Theme.of(context).textTheme.titleSmall),
          if (_invitations.isEmpty) Quiet(context.t(OpsTeam.noInvitations)),
          for (final i in _invitations)
            ListTile(
              key: ValueKey('invitation-${i.id}'),
              contentPadding: EdgeInsets.zero,
              title: Text(i.email),
              subtitle: Text(
                [
                  context.t(OpsRoles.names[i.role] ?? OpsCommon.none),
                  if (i.grantedModules.isNotEmpty) modulesWords(context, i.grantedModules),
                ].join(' · '),
              ),
              trailing: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  IconButton(
                    key: ValueKey('invitation-mail-${i.id}'),
                    tooltip: context.t(OpsTeam.writeAgain),
                    icon: const Icon(LucideIcons.mail),
                    onPressed: () => mailInvitation(context, w, i.email, i.role),
                  ),
                  TextButton(
                    key: ValueKey('withdraw-${i.id}'),
                    onPressed: () => _withdraw(i),
                    child: Text(context.t(OpsTeam.withdraw)),
                  ),
                ],
              ),
            ),
        ],
      ],
    );
  }
}

/// The note for an invited person, written by the core in the reader's
/// language (who invites them, as what, where to sign in and with which
/// address), handed to the inviter's own mail. Ops sends nothing (ADR-0023,
/// decision 6).
Future<void> mailInvitation(BuildContext context, Workspace w, String email, String role) async {
  final lang = context.isFrench ? 'fr' : 'en';
  await attempt(context, () async {
    await openLink(Uri.parse(await w.core.invitationMailto(email, role, lang)));
  });
}

/// The role, a consultant's modules and the access window, set together.
class _Grant extends StatelessWidget {
  const _Grant({
    required this.role,
    required this.modules,
    required this.expires,
    required this.onRole,
    required this.onModule,
    this.roles,
  });
  final String role;
  final Set<String> modules;
  final TextEditingController expires;
  final ValueChanged<String> onRole;
  final void Function(String module, bool on) onModule;
  final Map<String, Msg>? roles;

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      Choice(
        'grant-role',
        OpsTeam.role,
        role,
        roles ?? OpsRoles.names,
        (v) => onRole(v ?? 'member'),
      ),
      if (role == 'consultant') ...[
        Quiet(context.t(OpsTeam.modules)),
        const SizedBox(height: Space.xs),
        Wrap(
          spacing: Space.sm,
          runSpacing: Space.sm,
          children: [
            for (final m in moduleOrder)
              FilterChip(
                key: ValueKey('grant-module-$m'),
                label: Text(context.t(OpsModules.names[m]!)),
                selected: modules.contains(m),
                onSelected: (on) {
                  Feel.selection();
                  onModule(m, on);
                },
              ),
          ],
        ),
        const SizedBox(height: Space.xs),
        Quiet(context.t(OpsTeam.modulesNote)),
        const SizedBox(height: Space.md),
      ],
      DateField('grant-expires', OpsTeam.expires, expires, note: OpsTeam.expiresNote),
    ],
  );
}

class MemberScreen extends StatefulWidget {
  const MemberScreen({super.key, required this.workspace, required this.member});
  final Workspace workspace;
  final OpsTeamMember member;

  @override
  State<MemberScreen> createState() => _MemberScreenState();
}

class _MemberScreenState extends State<MemberScreen> {
  late final m = widget.member;
  late String _role = m.role;
  late final Set<String> _modules = {...m.grantedModules};
  late final _expires = TextEditingController(text: dayPart(m.accessExpiresAt));
  Msg? _error;

  @override
  void dispose() {
    _expires.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    final w = widget.workspace;
    final navigator = Navigator.of(context);
    try {
      await w.core.setRole(
        m.userId,
        _role,
        _role == 'consultant'
            ? [
                for (final x in moduleOrder)
                  if (_modules.contains(x)) x,
              ]
            : const [],
        keptInstant(_expires, m.accessExpiresAt),
      );
      Feel.commit();
      await w.changed();
      navigator.pop();
    } on Failure catch (f) {
      if (mounted) setState(() => _error = failureWords(f));
    }
  }

  Future<void> _remove() async {
    final w = widget.workspace;
    final navigator = Navigator.of(context);
    final yes = await confirm(
      context,
      key: 'remove',
      title: context.t(OpsTeam.removeAsk),
      body: context.t(OpsTeam.removeBody),
      action: OpsTeam.remove,
    );
    if (!yes || !mounted) return;
    try {
      await w.core.removeMember(m.userId);
      Feel.commit();
      await w.changed();
      navigator.pop();
    } on Failure catch (f) {
      if (mounted) setState(() => _error = failureWords(f));
    }
  }

  @override
  Widget build(BuildContext context) {
    final w = widget.workspace;
    return OpsScreen(
      title: w.isMe(m.id) ? context.t(OpsCommon.you) : context.t(OpsTeam.member),
      children: [
        if (personWords(m).isNotEmpty)
          Text(personWords(m), style: Theme.of(context).textTheme.titleMedium),
        if (m.displayName.isNotEmpty) Quiet(m.email),
        if (m.joinedAt != null) ...[
          Quiet(context.tf(OpsTeam.joined, {'day': day(context, m.joinedAt)})),
          const SizedBox(height: Space.md),
        ],
        _Grant(
          role: _role,
          modules: _modules,
          expires: _expires,
          onRole: (r) => setState(() => _role = r),
          onModule: (x, on) => setState(() => on ? _modules.add(x) : _modules.remove(x)),
        ),
        if (_error != null) FormError(context.t(_error!)),
        const SizedBox(height: Space.md),
        FilledButton(
          key: const ValueKey('member-save'),
          onPressed: _save,
          child: Text(context.t(OpsCommon.save)),
        ),
        const SizedBox(height: Space.sm),
        if (!w.isMe(m.id))
          TextButton(
            key: const ValueKey('member-remove'),
            style: TextButton.styleFrom(foregroundColor: DutivaTokens.of(context).neg),
            onPressed: _remove,
            child: Text(context.t(OpsTeam.remove)),
          ),
      ],
    );
  }
}

/// Invites someone (online): the core records the invitation, then the
/// inviter's own mail opens with the note and the sign-in address.
class InviteScreen extends StatefulWidget {
  const InviteScreen({super.key, required this.workspace});
  final Workspace workspace;

  @override
  State<InviteScreen> createState() => _InviteScreenState();
}

class _InviteScreenState extends State<InviteScreen> {
  final _email = TextEditingController();
  final _expires = TextEditingController();
  String _role = 'member';
  final Set<String> _modules = {};
  Msg? _error;

  @override
  void dispose() {
    _email.dispose();
    _expires.dispose();
    super.dispose();
  }

  Future<void> _invite() async {
    final w = widget.workspace;
    final email = _email.text.trim();
    final navigator = Navigator.of(context);
    try {
      await w.core.invite(
        email,
        _role,
        _role == 'consultant'
            ? [
                for (final x in moduleOrder)
                  if (_modules.contains(x)) x,
              ]
            : const [],
        orNull(_expires),
      );
      Feel.commit();
      if (!mounted) return;
      say(context, OpsTeam.invited);
      await mailInvitation(context, w, email, _role);
      navigator.pop();
    } on Failure catch (f) {
      if (mounted) setState(() => _error = failureWords(f));
    }
  }

  @override
  Widget build(BuildContext context) => OpsScreen(
    title: context.t(OpsTeam.invite),
    children: [
      Quiet(context.t(OpsTeam.inviteNote)),
      const SizedBox(height: Space.md),
      Field('invite-email', OpsTeam.inviteEmail, _email, type: TextInputType.emailAddress),
      _Grant(
        role: _role,
        modules: _modules,
        expires: _expires,
        // Any role but owner: ownership is given from the team, not by mail.
        roles: {
          for (final MapEntry(:key, :value) in OpsRoles.names.entries)
            if (key != 'owner') key: value,
        },
        onRole: (r) => setState(() => _role = r),
        onModule: (x, on) => setState(() => on ? _modules.add(x) : _modules.remove(x)),
      ),
      if (_error != null) FormError(context.t(_error!)),
      const SizedBox(height: Space.md),
      FilledButton.icon(
        key: const ValueKey('invite-send'),
        icon: const Icon(LucideIcons.mail),
        onPressed: _invite,
        label: Text(context.t(OpsTeam.sendInvite)),
      ),
    ],
  );
}

/// The organization's profile, by its owners and admins (online).
class OrganizationScreen extends StatefulWidget {
  const OrganizationScreen({super.key, required this.workspace});
  final Workspace workspace;

  @override
  State<OrganizationScreen> createState() => _OrganizationScreenState();
}

class _OrganizationScreenState extends State<OrganizationScreen> {
  late final m = widget.workspace.active;
  late final _name = TextEditingController(text: m?.name);
  late final _legal = TextEditingController(text: m?.legalName);
  late final _country = TextEditingController(text: m?.country);
  late String _locale = m?.defaultLocale == 'fr' ? 'fr' : 'en';
  Msg? _error;

  @override
  void dispose() {
    for (final c in [_name, _legal, _country]) {
      c.dispose();
    }
    super.dispose();
  }

  Future<void> _save() async {
    final w = widget.workspace;
    final navigator = Navigator.of(context);
    try {
      await w.core.updateOrganization(
        name: _name.text,
        legalName: _legal.text,
        country: _country.text,
        defaultLocale: _locale,
      );
      Feel.commit();
      await w.changed();
      if (mounted) say(context, OpsProfile.saved);
      navigator.pop();
    } on Failure catch (f) {
      if (mounted) setState(() => _error = failureWords(f));
    }
  }

  @override
  Widget build(BuildContext context) => OpsScreen(
    title: context.t(OpsProfile.edit),
    children: [
      Field('org-name', OpsProfile.name, _name),
      Field('org-legal-name', OpsProfile.legalName, _legal, note: OpsProfile.legalNameNote),
      Field('org-country', OpsProfile.country, _country, note: OpsProfile.countryNote),
      Choice(
        'org-locale',
        OpsProfile.language,
        _locale,
        OpsProfile.languages,
        (v) => setState(() => _locale = v ?? 'en'),
      ),
      if (_error != null) FormError(context.t(_error!)),
      const SizedBox(height: Space.md),
      FilledButton(
        key: const ValueKey('org-save'),
        onPressed: _save,
        child: Text(context.t(OpsCommon.save)),
      ),
    ],
  );
}

/// The name the member goes by, which their teams see (online).
class NameScreen extends StatefulWidget {
  const NameScreen({super.key, required this.workspace});
  final Workspace workspace;

  @override
  State<NameScreen> createState() => _NameScreenState();
}

class _NameScreenState extends State<NameScreen> {
  late final _name = TextEditingController(
    text: widget.workspace.member(widget.workspace.myId)?.displayName,
  );
  Msg? _error;

  @override
  void dispose() {
    _name.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    final w = widget.workspace;
    final navigator = Navigator.of(context);
    try {
      await w.core.setDisplayName(_name.text);
      Feel.commit();
      await w.changed();
      navigator.pop();
    } on Failure catch (f) {
      if (mounted) setState(() => _error = failureWords(f));
    }
  }

  @override
  Widget build(BuildContext context) => OpsScreen(
    title: context.t(OpsProfile.yourName),
    children: [
      Quiet(context.t(OpsProfile.yourNameNote)),
      const SizedBox(height: Space.md),
      Field('my-name-field', OpsProfile.name, _name),
      if (_error != null) FormError(context.t(_error!)),
      const SizedBox(height: Space.md),
      FilledButton(
        key: const ValueKey('my-name-save'),
        onPressed: _save,
        child: Text(context.t(OpsCommon.save)),
      ),
    ],
  );
}

/// Taking one's data (self-serve): the core's export of what the member
/// reaches, as JSON or one CSV per table, through the platform's share
/// sheet (a download in the browser). The trail hears of it on the next
/// sync.
class ExportCard extends StatelessWidget {
  const ExportCard({super.key, required this.workspace});
  final Workspace workspace;

  String _stem() {
    final org = (workspace.active?.name ?? 'ops')
        .toLowerCase()
        .replaceAll(RegExp(r'[^a-z0-9]+'), '-')
        .replaceAll(RegExp(r'^-+|-+$'), '');
    return 'dutiva-ops-${org.isEmpty ? 'export' : org}-${dayOf()}';
  }

  Future<void> _json(BuildContext context) async {
    final w = workspace;
    final lang = context.isFrench ? 'fr' : 'en';
    final subject = context.tf(OpsExport.subject, {'org': w.active?.name ?? ''});
    final ok = await attempt(context, () async {
      final text = await w.core.export(lang);
      await shareFiles([('${_stem()}.json', 'application/json', text)], subject);
    });
    if (ok) await w.sync();
  }

  Future<void> _csv(BuildContext context) async {
    final w = workspace;
    final subject = context.tf(OpsExport.subject, {'org': w.active?.name ?? ''});
    var none = false;
    final ok = await attempt(context, () async {
      final files = await w.core.exportCsv();
      if (files.isEmpty) {
        none = true;
        return;
      }
      await shareFiles([for (final f in files) ('${_stem()}-${f.name}', f.mime, f.text)], subject);
    });
    if (!context.mounted) return;
    if (none) say(context, OpsExport.nothing);
    if (ok) await w.sync();
  }

  @override
  Widget build(BuildContext context) => OpsCard(
    key: const ValueKey('export'),
    title: context.t(OpsExport.title),
    children: [
      Quiet(context.t(OpsExport.note)),
      const SizedBox(height: Space.sm),
      Wrap(
        spacing: Space.sm,
        runSpacing: Space.sm,
        children: [
          FilledButton.tonalIcon(
            key: const ValueKey('export-json'),
            icon: const Icon(LucideIcons.download),
            label: Text(context.t(OpsExport.json)),
            onPressed: () => _json(context),
          ),
          OutlinedButton.icon(
            key: const ValueKey('export-csv'),
            icon: const Icon(LucideIcons.sheet),
            label: Text(context.t(OpsExport.csv)),
            onPressed: () => _csv(context),
          ),
        ],
      ),
    ],
  );
}

/// The organization's trail (owners and admins), as the last sync read it.
class AuditCard extends StatefulWidget {
  const AuditCard({super.key, required this.workspace});
  final Workspace workspace;

  @override
  State<AuditCard> createState() => _AuditCardState();
}

class _AuditCardState extends State<AuditCard> {
  List<OpsAuditEvent> _events = const [];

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
    final events = await widget.workspace.core.auditEvents();
    if (mounted) setState(() => _events = events);
  }

  @override
  Widget build(BuildContext context) => OpsCard(
    key: const ValueKey('audit'),
    title: context.t(OpsTeam.audit),
    children: [
      if (_events.isEmpty) Quiet(context.t(OpsTeam.noAudit)),
      for (final e in _events.take(20))
        ListTile(
          contentPadding: EdgeInsets.zero,
          title: Text(
            '${context.t(OpsTeam.actions[e.action] ?? OpsTeam.actions['update']!)} · '
            '${context.t(OpsTables.names[e.entityType] ?? OpsTeam.audit)}',
          ),
          subtitle: e.createdAt == null
              ? null
              : Text(formatWhen(e.createdAt!, french: context.isFrench)),
        ),
    ],
  );
}
