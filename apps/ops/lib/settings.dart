// Settings: which organization, the member's own role and reach, the team
// (owners and admins: roles, a consultant's modules and window, invites
// handed to the inviter's own mail, withdrawing them, the audit trail),
// this device's choices (language, theme, sensory and access), syncing,
// leaving and signing out. Self-serve throughout (AGENTS.md): nothing here
// waits on anyone at Dutiva.

import 'package:dutiva_access/dutiva_access.dart';
import 'package:dutiva_design/dutiva_design.dart';
import 'package:dutiva_l10n/dutiva_l10n.dart';
import 'package:dutiva_l10n/ops.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:material_ui/material_ui.dart';

import 'app.dart';
import 'core_port.dart';
import 'ui.dart';
import 'workspace.dart';

/// Where an invited person signs in (FACTS.md: `ops.dutiva.ca`).
const signInAddress = 'https://ops.dutiva.ca';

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
            OpsCard(
              title: context.t(OpsCommon.organization),
              children: [
                if (m != null) ...[
                  Text(m.name, style: Theme.of(context).textTheme.titleMedium),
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
                for (final other in w.memberships)
                  if (other.organizationId != m?.organizationId)
                    ListTile(
                      key: ValueKey('switch-${other.organizationId}'),
                      contentPadding: EdgeInsets.zero,
                      leading: const Icon(LucideIcons.arrowLeftRight),
                      title: Text(other.name),
                      subtitle: Text(
                        context.t(other.expired ? OpsCommon.expiredOrg : OpsCommon.switchOrg),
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
              w.isMe(m.id)
                  ? '${context.t(OpsCommon.you)} · ${context.t(OpsRoles.names[m.role] ?? OpsCommon.none)}'
                  : context.t(OpsRoles.names[m.role] ?? OpsCommon.none),
            ),
            subtitle: Text(
              [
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
                    onPressed: () => openLink(inviteMailto(context, w, i.email, i.role)),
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

/// The note for an invited person, handed to the inviter's own mail: who
/// invites them, as what, and where to sign in with which address. Ops
/// sends nothing (ADR-0023, decision 6).
Uri inviteMailto(BuildContext context, Workspace w, String email, String role) {
  final org = w.active?.name ?? '';
  final subject = context.tf(OpsTeam.mailSubject, {'org': org});
  final body = context.tf(OpsTeam.mailBody, {
    'org': org,
    'role': context.t(OpsRoles.names[role] ?? OpsCommon.none).toLowerCase(),
    'url': signInAddress,
    'email': email,
  });
  return Uri.parse(
    'mailto:$email'
    '?subject=${Uri.encodeComponent(subject)}&body=${Uri.encodeComponent(body)}',
  );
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
      final link = inviteMailto(context, w, email, _role);
      say(context, OpsTeam.invited);
      await openLink(link);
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
