// Settings: which organization's desk, this device's choices (language,
// theme, sensory and access), syncing, leaving and signing out.

import 'dart:convert';

import 'package:dutiva_access/dutiva_access.dart';
import 'package:dutiva_design/copy_text.dart';
import 'package:dutiva_design/dutiva_design.dart';
import 'package:dutiva_files/dutiva_files.dart';
import 'package:dutiva_l10n/dutiva_l10n.dart';
import 'package:dutiva_l10n/press.dart';
import 'package:file_selector/file_selector.dart';
import 'package:flutter/foundation.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:material_ui/material_ui.dart';
import 'package:dutiva_web/install_card.dart';
import 'package:dutiva_notice/background.dart' show BackgroundLookSwitches;

import 'app.dart';
import 'assistant.dart';
import 'core_port.dart';
import 'media.dart' show openLinkOrTell;
import 'ui.dart';
import 'workspace.dart';

/// Where the export is saved; a test swaps it.
@visibleForTesting
Future<bool> Function(String name, String json) saveExport = _saveExport;

Future<bool> _saveExport(String name, String json) async {
  final where = await getSaveLocation(suggestedName: name);
  if (where == null) return false;
  final bytes = Uint8List.fromList(utf8.encode(json));
  if (!kIsWeb) {
    await writeOwnerOnlyBytes(where.path, bytes, flush: true, replace: true);
    return true;
  }
  await XFile.fromData(bytes, mimeType: 'application/json', name: name).saveTo(where.path);
  return true;
}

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
      animationStyle: motionStyle(context),
      builder: (c) => AlertDialog.adaptive(
        title: Text(c.tf(PressCommon.leaveAsk, {'name': name})),
        content: Text(c.t(PressCommon.leaveBody)),
        actions: [
          TextButton(
            key: const ValueKey('leave-cancel'),
            onPressed: () => Navigator.of(c).pop(false),
            child: Text(c.t(PressCommon.stay)),
          ),
          TextButton(
            key: const ValueKey('leave-confirm'),
            style: TextButton.styleFrom(foregroundColor: DutivaTokens.of(c).neg),
            onPressed: () => Navigator.of(c).pop(true),
            child: Text(c.t(PressCommon.leave)),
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

  Future<void> _closeOrganization() async {
    final w = widget.workspace;
    final m = w.active;
    if (m == null) return;
    final yes = await showAdaptiveDialog<String>(
      context: context,
      animationStyle: motionStyle(context),
      builder: (_) => _CloseOrganizationDialog(name: m.name),
    );
    if (yes == null || !mounted) return;
    final words = context.t;
    final messenger = ScaffoldMessenger.of(context);
    try {
      await w.closeOrganization(yes);
      Feel.commit();
    } on Failure catch (f) {
      messenger.showSnackBar(SnackBar(content: Text(words(failureWords(f)))));
    }
  }

  Future<void> _keepOrganization(PressMembership m) async {
    final words = context.t;
    final messenger = ScaffoldMessenger.of(context);
    try {
      await widget.workspace.cancelOrganizationClose(m.organizationId);
      Feel.commit();
    } on Failure catch (f) {
      messenger.showSnackBar(SnackBar(content: Text(words(failureWords(f)))));
    }
  }

  Future<void> _export() async {
    final words = context.t;
    final messenger = ScaffoldMessenger.of(context);
    try {
      final json = await widget.workspace.core.exportJson();
      final saved = await saveExport('dutiva-press-${dayOf()}.json', json);
      if (!saved) return;
      messenger
        ..hideCurrentSnackBar()
        ..showSnackBar(SnackBar(content: Text(words(PressCommon.exported))));
    } on Failure catch (f) {
      messenger.showSnackBar(SnackBar(content: Text(words(failureWords(f)))));
    } on Object {
      messenger.showSnackBar(SnackBar(content: Text(words(PressCommon.failed))));
    }
  }

  Future<void> _deleteAccount() async {
    final yes = await showAdaptiveDialog<bool>(
      context: context,
      animationStyle: motionStyle(context),
      builder: (c) => AlertDialog.adaptive(
        title: Text(c.t(PressCommon.deleteAccountAsk)),
        content: Text(c.t(PressCommon.deleteAccountBody)),
        actions: [
          TextButton(
            key: const ValueKey('delete-account-cancel'),
            onPressed: () => Navigator.of(c).pop(false),
            child: Text(c.t(PressCommon.cancel)),
          ),
          TextButton(
            key: const ValueKey('delete-account-confirm'),
            style: TextButton.styleFrom(foregroundColor: DutivaTokens.of(c).neg),
            onPressed: () => Navigator.of(c).pop(true),
            child: Text(c.t(PressCommon.deleteAccount)),
          ),
        ],
      ),
    );
    if (yes != true || !mounted) return;
    final words = context.t;
    final messenger = ScaffoldMessenger.of(context);
    final navigator = Navigator.of(context);
    try {
      await widget.workspace.deleteAccount();
      Feel.commit();
      navigator.popUntil((r) => r.isFirst);
    } on Failure catch (f) {
      messenger.showSnackBar(SnackBar(content: Text(words(failureWords(f)))));
    }
  }

  @override
  Widget build(BuildContext context) {
    final w = widget.workspace;
    final prefs = widget.prefs;
    return ListenableBuilder(
      listenable: Listenable.merge([w, prefs]),
      builder: (context, _) => PressScreen(
        title: context.t(PressCommon.settings),
        children: [
          // Installing it from the browser, where it isn't yet.
          InstallCard(
            offer: appInstallOffer,
            appName: PressCommon.appName,
            padding: const EdgeInsets.only(bottom: Space.md),
          ),
          PressCard(
            title: context.t(PressCommon.organization),
            children: [
              if (w.active case final m?) Text(m.name),
              if (w.email case final e?) Quiet(e),
              if (w.active?.closing ?? false) ...[
                const SizedBox(height: Space.sm),
                Text(context.t(PressCommon.closingOrganization)),
                Quiet(context.t(PressCommon.closingOrganizationBody)),
                if (w.active?.role == 'owner')
                  Align(
                    alignment: AlignmentDirectional.centerStart,
                    child: FilledButton.tonal(
                      key: const ValueKey('keep-organization'),
                      onPressed: () => _keepOrganization(w.active!),
                      child: Text(context.t(PressCommon.keepOrganization)),
                    ),
                  ),
              ],
              for (final m in w.memberships)
                if (m.organizationId != w.active?.organizationId)
                  ListTile(
                    contentPadding: EdgeInsets.zero,
                    leading: const Icon(LucideIcons.arrowLeftRight),
                    title: Text(m.name),
                    subtitle: Text(
                      context.t(
                        m.closing ? PressCommon.closingOrganization : PressCommon.switchOrg,
                      ),
                    ),
                    trailing: m.closing && m.role == 'owner'
                        ? TextButton(
                            key: ValueKey('keep-${m.organizationId}'),
                            onPressed: () => _keepOrganization(m),
                            child: Text(context.t(PressCommon.keepOrganization)),
                          )
                        : null,
                    onTap: () => w.switchTo(m.organizationId),
                  ),
              if ((w.active?.manages ?? false) && !(w.active?.closing ?? false)) ...[
                WebsiteEditor(workspace: w),
                AgentCeilingEditor(
                  host: w,
                  look: paigeLook(w),
                  kinds: const ['remind', 'record', 'organize'],
                  title: PressAgent.orgTitle,
                  note: PressAgent.orgNote,
                  each: PressAgent.capEach,
                  save: (caps) async {
                    final kept = await w.core.setAgentCeiling(caps);
                    await w.changed();
                    return kept;
                  },
                ),
              ],
              ListTile(
                key: const ValueKey('sync-now'),
                contentPadding: EdgeInsets.zero,
                leading: const Icon(LucideIcons.refreshCw),
                title: Text(context.t(PressCommon.syncNow)),
                onTap: w.syncing ? null : w.sync,
              ),
              ListTile(
                key: const ValueKey('leave'),
                contentPadding: EdgeInsets.zero,
                leading: const Icon(LucideIcons.logOut),
                title: Text(context.t(PressCommon.leave)),
                onTap: _leave,
              ),
              if (w.active?.role == 'owner' && !(w.active?.closing ?? false))
                ListTile(
                  key: const ValueKey('close-organization'),
                  contentPadding: EdgeInsets.zero,
                  leading: const Icon(LucideIcons.trash2),
                  title: Text(context.t(PressCommon.closeOrganization)),
                  onTap: _closeOrganization,
                ),
              if (_error != null) FormError(context.t(_error!)),
              const SizedBox(height: Space.sm),
              Quiet(context.t(PressCommon.signOutNote)),
              Align(
                alignment: AlignmentDirectional.centerStart,
                child: TextButton(
                  key: const ValueKey('sign-out'),
                  onPressed: () async {
                    final navigator = Navigator.of(context);
                    await w.signOut();
                    navigator.popUntil((r) => r.isFirst);
                  },
                  child: Text(context.t(PressCommon.signOut)),
                ),
              ),
            ],
          ),
          TeamCard(workspace: w),
          NewsroomCard(workspace: w),
          PressCard(
            key: const ValueKey('data-and-account'),
            title: context.t(PressCommon.exportData),
            children: [
              Quiet(context.t(PressCommon.exportBody)),
              const SizedBox(height: Space.sm),
              Align(
                alignment: AlignmentDirectional.centerStart,
                child: FilledButton.tonal(
                  key: const ValueKey('export-data'),
                  onPressed: _export,
                  child: Text(context.t(PressCommon.exportNow)),
                ),
              ),
              const SizedBox(height: Space.lg),
              Text(context.t(PressCommon.deleteAccount)),
              Quiet(context.t(PressCommon.deleteAccountNote)),
              Align(
                alignment: AlignmentDirectional.centerStart,
                child: TextButton(
                  key: const ValueKey('delete-account'),
                  style: TextButton.styleFrom(foregroundColor: DutivaTokens.of(context).neg),
                  onPressed: _deleteAccount,
                  child: Text(context.t(PressCommon.deleteAccount)),
                ),
              ),
            ],
          ),
          PressCard(
            title: context.t(PressCommon.help),
            children: [
              Quiet(context.t(PressCommon.helpBody)),
              Align(
                alignment: AlignmentDirectional.centerStart,
                child: TextButton.icon(
                  key: const ValueKey('support-email'),
                  icon: const Icon(LucideIcons.mail),
                  onPressed: () => openLinkOrTell(context, Uri.parse('mailto:support@dutiva.ca')),
                  label: Text(context.t(PressCommon.emailSupport)),
                ),
              ),
            ],
          ),
          PressCard(
            title: context.t(PressCommon.language),
            children: [
              SegmentedButton<String>(
                showSelectedIcon: false,
                segments: [
                  ButtonSegment(value: 'system', label: Text(context.t(PressCommon.themeSystem))),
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
          PressCard(
            title: context.t(PressCommon.theme),
            children: [
              SegmentedButton<ThemeMode>(
                showSelectedIcon: false,
                segments: [
                  ButtonSegment(
                    value: ThemeMode.system,
                    label: Text(context.t(PressCommon.themeSystem)),
                  ),
                  ButtonSegment(
                    value: ThemeMode.light,
                    label: Text(context.t(PressCommon.themeLight)),
                  ),
                  ButtonSegment(
                    value: ThemeMode.dark,
                    label: Text(context.t(PressCommon.themeDark)),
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
          if (w.agent != null)
            PressCard(
              key: const ValueKey('agent-settings'),
              title: paigeLook(w).fill(context, AgentText.heading),
              children: [
                AgentSettingsSection(
                  host: w,
                  look: paigeLook(w),
                  heading: false,
                  about: PressAgent.what,
                ),
                BackgroundLookSwitches(app: 'press', assistant: PressPaige.name),
              ],
            ),
          PressCard(
            title: context.t(AccessText.title),
            children: [
              AccessPanel(
                settings: prefs.access,
                hints: const {
                  AccessSetting.lowStimulation: PressCommon.lowStimulationHint,
                  AccessSetting.reduceMotion: PressCommon.reduceMotionHint,
                  AccessSetting.largerText: AccessText.largerTextHint,
                  AccessSetting.readingType: AccessText.readingTypeHint,
                  AccessSetting.hideCounts: PressCommon.hideCountsHint,
                  AccessSetting.focusMode: PressCommon.focusModeHint,
                },
                onChanged: (s, on) {
                  Feel.selection();
                  prefs.setAccess(s, on);
                },
              ),
            ],
          ),
        ],
      ),
    );
  }
}

/// The organization's own website (owners and admins set it).
class WebsiteEditor extends StatefulWidget {
  const WebsiteEditor({super.key, required this.workspace});
  final Workspace workspace;

  @override
  State<WebsiteEditor> createState() => _WebsiteEditorState();
}

class _WebsiteEditorState extends State<WebsiteEditor> {
  final _website = TextEditingController();
  Msg? _note;
  bool _error = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _website.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    try {
      final website = await widget.workspace.core.organizationWebsite();
      if (mounted) setState(() => _website.text = website);
    } on Failure {
      // The organization card still carries the rest of settings.
    }
  }

  Future<void> _save() async {
    try {
      await widget.workspace.core.setOrganizationWebsite(_website.text);
      Feel.commit();
      setState(() {
        _note = PressNewsroom.saved;
        _error = false;
      });
    } on Failure catch (f) {
      setState(() {
        _note = failureWords(f);
        _error = true;
      });
    }
  }

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Field('organization-website', PressCommon.website, _website, type: TextInputType.url),
      Quiet(context.t(PressCommon.websiteNote)),
      Align(
        alignment: AlignmentDirectional.centerStart,
        child: TextButton(
          key: const ValueKey('website-save'),
          onPressed: _save,
          child: Text(context.t(PressCommon.save)),
        ),
      ),
      if (_note case final n?) _error ? FormError(context.t(n)) : Quiet(context.t(n)),
    ],
  );
}

/// The organization's team and waiting invitations.
class TeamCard extends StatefulWidget {
  const TeamCard({super.key, required this.workspace});
  final Workspace workspace;

  @override
  State<TeamCard> createState() => _TeamCardState();
}

class _TeamCardState extends State<TeamCard> {
  final _email = TextEditingController();
  String _role = 'member';
  List<PressTeamMember> _team = const [];
  List<PressInvitation> _invitations = const [];
  Msg? _error;
  bool _unavailable = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _email.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    final core = widget.workspace.core;
    try {
      final team = await core.team();
      var invitations = <PressInvitation>[];
      if (widget.workspace.active?.manages ?? false) {
        invitations = await core.invitations();
      }
      if (!mounted) return;
      setState(() {
        _team = team;
        _invitations = invitations;
        _error = null;
        _unavailable = false;
      });
    } on Failure catch (f) {
      if (!mounted) return;
      setState(() {
        _error = f.kind == FailureKind.offline ? PressCommon.teamOffline : failureWords(f);
        _unavailable = true;
      });
    }
  }

  Future<void> _act(Future<void> Function() action) async {
    try {
      await action();
      Feel.commit();
      await _load();
    } on Failure catch (f) {
      if (mounted) setState(() => _error = failureWords(f));
    }
  }

  Future<void> _invite() => _act(() async {
    await widget.workspace.core.invite(_email.text, _role);
    _email.clear();
  });

  Msg _roleName(String role) => switch (role) {
    'owner' => PressCommon.owner,
    'admin' => PressCommon.admin,
    _ => PressCommon.member,
  };

  @override
  Widget build(BuildContext context) {
    final manages = widget.workspace.active?.manages ?? false;
    return PressCard(
      key: const ValueKey('team'),
      title: context.t(PressCommon.team),
      children: [
        Quiet(context.t(PressCommon.teamIntro)),
        if (_unavailable) ...[
          const SizedBox(height: Space.sm),
          FormError(context.t(_error ?? PressCommon.teamOffline)),
        ] else ...[
          for (final m in _team)
            ListTile(
              key: ValueKey('team-${m.userId}'),
              contentPadding: EdgeInsets.zero,
              title: Text(m.email),
              subtitle: manages
                  ? DropdownButton<String>(
                      key: ValueKey('team-role-${m.userId}'),
                      value: m.role,
                      isDense: true,
                      items: [
                        for (final role in const ['owner', 'admin', 'member'])
                          DropdownMenuItem(value: role, child: Text(context.t(_roleName(role)))),
                      ],
                      onChanged: (role) {
                        if (role != null) _act(() => widget.workspace.core.setRole(m.userId, role));
                      },
                    )
                  : Text(context.t(_roleName(m.role))),
              trailing: manages && m.email != widget.workspace.email
                  ? IconButton(
                      key: ValueKey('team-remove-${m.userId}'),
                      tooltip: context.t(PressCommon.remove),
                      onPressed: () => _act(() => widget.workspace.core.removeMember(m.userId)),
                      icon: const Icon(LucideIcons.userMinus),
                    )
                  : null,
            ),
          for (final i in _invitations)
            ListTile(
              key: ValueKey('invitation-${i.id}'),
              contentPadding: EdgeInsets.zero,
              leading: const Icon(LucideIcons.mail),
              title: Text(i.email),
              subtitle: Text('${context.t(PressCommon.invited)} · ${context.t(_roleName(i.role))}'),
              trailing: TextButton(
                key: ValueKey('withdraw-${i.id}'),
                onPressed: () => _act(() => widget.workspace.core.withdrawInvitation(i.id)),
                child: Text(context.t(PressCommon.withdraw)),
              ),
            ),
          if (manages) ...[
            const SizedBox(height: Space.sm),
            Field(
              'invite-email',
              PressCommon.inviteEmail,
              _email,
              type: TextInputType.emailAddress,
            ),
            DropdownButtonFormField<String>(
              key: const ValueKey('invite-role'),
              initialValue: _role,
              decoration: InputDecoration(labelText: context.t(PressCommon.inviteRole)),
              items: [
                for (final role in const ['admin', 'member'])
                  DropdownMenuItem(value: role, child: Text(context.t(_roleName(role)))),
              ],
              onChanged: (role) => setState(() => _role = role ?? 'member'),
            ),
            Align(
              alignment: AlignmentDirectional.centerStart,
              child: FilledButton.tonal(
                key: const ValueKey('invite-send'),
                onPressed: _invite,
                child: Text(context.t(PressCommon.invite)),
              ),
            ),
          ],
        ],
        if (!_unavailable && _error != null) FormError(context.t(_error!)),
      ],
    );
  }
}

/// The organization's public newsroom: its address, and the press contact
/// it shows (owners and admins set it).
class NewsroomCard extends StatefulWidget {
  const NewsroomCard({super.key, required this.workspace});
  final Workspace workspace;

  @override
  State<NewsroomCard> createState() => _NewsroomCardState();
}

class _NewsroomCardState extends State<NewsroomCard> {
  final _email = TextEditingController();
  String? _url;
  Msg? _note;
  bool _error = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _load();
  }

  @override
  void dispose() {
    _email.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    final core = widget.workspace.core;
    final url = await core.newsroomUrl(context.isFrench ? 'fr' : 'en', null);
    final email = await core.newsroomEmail();
    if (!mounted) return;
    setState(() {
      _url = url;
      if (_email.text.isEmpty) _email.text = email;
    });
  }

  Future<void> _save() async {
    try {
      await widget.workspace.core.setNewsroomEmail(_email.text);
      Feel.commit();
      setState(() {
        _note = PressNewsroom.saved;
        _error = false;
      });
    } on Failure catch (f) {
      setState(() {
        _note = failureWords(f);
        _error = true;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final manages = widget.workspace.active?.manages ?? false;
    final url = _url;
    return PressCard(
      key: const ValueKey('newsroom'),
      title: context.t(PressNewsroom.title),
      children: [
        Quiet(context.t(PressNewsroom.intro)),
        if (url != null) ...[
          const SizedBox(height: Space.sm),
          CopyableText(url, textKey: const ValueKey('newsroom-url')),
          Align(
            alignment: AlignmentDirectional.centerStart,
            child: TextButton(
              key: const ValueKey('newsroom-open'),
              onPressed: () => openLinkOrTell(context, Uri.parse(url)),
              child: Text(context.t(PressNewsroom.open)),
            ),
          ),
        ],
        const SizedBox(height: Space.sm),
        if (manages) ...[
          Field('newsroom-email', PressNewsroom.contact, _email, type: TextInputType.emailAddress),
          Quiet(context.t(PressNewsroom.contactNote)),
          const SizedBox(height: Space.sm),
          Align(
            alignment: AlignmentDirectional.centerStart,
            child: FilledButton.tonal(
              key: const ValueKey('newsroom-save'),
              onPressed: _save,
              child: Text(context.t(PressCommon.save)),
            ),
          ),
          if (_note case final n?) _error ? FormError(context.t(n)) : Quiet(context.t(n)),
        ] else ...[
          Text(_email.text.isEmpty ? context.t(PressNewsroom.noContact) : _email.text),
          Quiet(context.t(PressNewsroom.onlyManagers)),
        ],
      ],
    );
  }
}

class _CloseOrganizationDialog extends StatefulWidget {
  const _CloseOrganizationDialog({required this.name});

  final String name;

  @override
  State<_CloseOrganizationDialog> createState() => _CloseOrganizationDialogState();
}

class _CloseOrganizationDialogState extends State<_CloseOrganizationDialog> {
  final typed = TextEditingController();

  @override
  void dispose() {
    typed.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog.adaptive(
      title: Text(context.tf(PressCommon.closeOrganizationAsk, {'name': widget.name})),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(context.t(PressCommon.closeOrganizationBody)),
          const SizedBox(height: Space.md),
          TextField(
            key: const ValueKey('close-org-name'),
            controller: typed,
            autofocus: true,
            decoration: InputDecoration(labelText: context.t(PressCommon.typeOrganizationName)),
          ),
        ],
      ),
      actions: [
        TextButton(
          key: const ValueKey('close-org-cancel'),
          onPressed: () => Navigator.of(context).pop(),
          child: Text(context.t(PressCommon.cancel)),
        ),
        TextButton(
          key: const ValueKey('close-org-confirm'),
          style: TextButton.styleFrom(foregroundColor: DutivaTokens.of(context).neg),
          onPressed: () => Navigator.of(context).pop(typed.text),
          child: Text(context.t(PressCommon.closeOrganization)),
        ),
      ],
    );
  }
}
