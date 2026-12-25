// Settings, opened from Watch (the specs' You; ADR-0024, decision 3): this
// device's choices (language, theme, sensory and access), which
// organization, the team, how far probes may go, export, leaving, deleting
// the organization, and signing out. Who may change what is the core's and
// the server's; the screen offers what the member's role allows.

import 'dart:convert';

import 'package:dutiva_access/dutiva_access.dart';
import 'package:dutiva_design/dutiva_design.dart';
import 'package:dutiva_files/dutiva_files.dart';
import 'package:dutiva_l10n/dutiva_l10n.dart';
import 'package:dutiva_l10n/sentinel.dart';
import 'package:file_selector/file_selector.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:material_ui/material_ui.dart';
import 'package:dutiva_web/install_card.dart';
import 'package:dutiva_notice/background.dart' show BackgroundLookSwitches;

import 'app.dart';
import 'assistant.dart';
import 'core_port.dart';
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
  List<SentinelTeamMember>? _team;
  List<SentinelInvite> _invites = const [];
  final _email = TextEditingController();
  final _typed = TextEditingController();
  final _memory = TextEditingController();
  String _memoryKind = 'context';
  String _role = 'member';
  bool _teamOffline = false;
  bool _managedAuditExporting = false;
  SentinelManagedExecutionStatus? _executionStatus;
  bool _executionStatusOffline = false;
  bool _executionPauseBusy = false;

  @override
  void initState() {
    super.initState();
    _readTeam();
    _readExecutionStatus();
  }

  @override
  void dispose() {
    _email.dispose();
    _typed.dispose();
    _memory.dispose();
    super.dispose();
  }

  Future<void> _readTeam() async {
    final w = widget.workspace;
    try {
      final team = await w.core.team();
      final invites = w.manages ? await w.core.invites() : const <SentinelInvite>[];
      if (mounted) {
        setState(() {
          _team = team;
          _invites = invites;
          _teamOffline = false;
        });
      }
    } on Failure {
      if (mounted) setState(() => _teamOffline = true);
    }
  }

  Future<void> _online(Future<void> Function() act) async {
    final ok = await attempt(context, widget.workspace, act);
    if (ok) await _readTeam();
  }

  Future<void> _readExecutionStatus() async {
    final w = widget.workspace;
    if (!w.manages) return;
    try {
      final status = await w.core.managedExecutionStatus();
      if (mounted) {
        setState(() {
          _executionStatus = status;
          _executionStatusOffline = false;
        });
      }
    } on Failure {
      if (mounted) setState(() => _executionStatusOffline = true);
    }
  }

  Future<void> _setManagedExecutionPaused(bool paused) async {
    final w = widget.workspace;
    final yes = await confirm(
      context,
      paused
          ? SentinelSettings.managedExecutionPauseAsk
          : SentinelSettings.managedExecutionResumeAsk,
      paused
          ? SentinelSettings.managedExecutionPauseAskBody
          : SentinelSettings.managedExecutionResumeAskBody,
      paused
          ? SentinelSettings.managedExecutionPauseAction
          : SentinelSettings.managedExecutionResumeAction,
      destructive: paused,
    );
    if (!yes || !mounted) return;
    setState(() => _executionPauseBusy = true);
    try {
      await w.core.setManagedExecutionPaused(paused);
      Feel.commit();
    } on Failure catch (f) {
      if (mounted) say(context, failureWords(f));
    } finally {
      await _readExecutionStatus();
      if (mounted) setState(() => _executionPauseBusy = false);
    }
  }

  Future<void> _export() async {
    final w = widget.workspace;
    final name = 'sentinel-${dayOf(w.clock)}.json';
    try {
      final json = await w.core.exportJson();
      final saved = await saveExport(name, json);
      if (saved && mounted) say(context, SentinelSettings.exported);
    } on Failure catch (f) {
      if (mounted) say(context, failureWords(f));
    } on Object {
      if (mounted) say(context, SentinelCommon.failed);
    }
  }

  Future<void> _exportManagedAudit() async {
    final w = widget.workspace;
    final name = 'sentinel-managed-audit-${dayOf(w.clock)}.json';
    setState(() => _managedAuditExporting = true);
    try {
      final json = await w.core.managedAuditExportJson();
      final saved = await saveExport(name, json);
      if (saved && mounted) say(context, SentinelSettings.exported);
    } on Failure catch (f) {
      if (mounted) say(context, failureWords(f));
    } on Object {
      if (mounted) say(context, SentinelCommon.failed);
    } finally {
      if (mounted) setState(() => _managedAuditExporting = false);
    }
  }

  Future<void> _leave() async {
    final w = widget.workspace;
    final yes = await showAdaptiveDialog<bool>(
      context: context,
      animationStyle: motionStyle(context),
      builder: (c) => AlertDialog.adaptive(
        title: Text(c.tf(SentinelSettings.leaveAsk, {'name': w.active?.name ?? ''})),
        content: Text(c.t(SentinelSettings.leaveBody)),
        actions: [
          TextButton(
            key: const ValueKey('leave-cancel'),
            onPressed: () => Navigator.of(c).pop(false),
            child: Text(c.t(SentinelCommon.cancel)),
          ),
          TextButton(
            key: const ValueKey('leave-confirm'),
            style: TextButton.styleFrom(foregroundColor: DutivaTokens.of(c).neg),
            onPressed: () => Navigator.of(c).pop(true),
            child: Text(c.t(SentinelSettings.leave)),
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
      if (mounted) say(context, failureWords(f));
    }
  }

  Future<void> _remember() async {
    final w = widget.workspace;
    final ok = await attempt(
      context,
      w,
      () => w.core.saveMemory(
        SentinelMemory(
          id: '',
          kind: _memoryKind,
          text: _memory.text,
          source: 'manual',
          pendingSync: false,
        ),
      ),
    );
    if (ok) _memory.clear();
  }

  Future<void> _deleteAccount() async {
    final yes = await showAdaptiveDialog<bool>(
      context: context,
      animationStyle: motionStyle(context),
      builder: (c) => AlertDialog.adaptive(
        title: Text(c.t(SentinelSettings.deleteAccountAsk)),
        content: Text(c.t(SentinelSettings.deleteAccountBody)),
        actions: [
          TextButton(
            key: const ValueKey('delete-account-cancel'),
            onPressed: () => Navigator.of(c).pop(false),
            child: Text(c.t(SentinelCommon.cancel)),
          ),
          TextButton(
            key: const ValueKey('delete-account-confirm'),
            style: TextButton.styleFrom(foregroundColor: DutivaTokens.of(c).neg),
            onPressed: () => Navigator.of(c).pop(true),
            child: Text(c.t(SentinelSettings.deleteAccount)),
          ),
        ],
      ),
    );
    if (yes != true || !mounted) return;
    final navigator = Navigator.of(context);
    try {
      await widget.workspace.deleteAccount();
      Feel.commit();
      navigator.popUntil((r) => r.isFirst);
    } on Failure catch (f) {
      if (mounted) say(context, failureWords(f));
    }
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: Listenable.merge([widget.workspace, widget.prefs]),
    builder: (context, _) {
      final w = widget.workspace;
      final prefs = widget.prefs;
      final m = w.active;
      final owner = m?.role == 'owner';
      return SentinelScreen(
        title: context.t(SentinelSettings.title),
        children: [
          // Installing it from the browser, where it isn't yet.
          InstallCard(
            offer: appInstallOffer,
            appName: SentinelCommon.appName,
            padding: const EdgeInsets.only(bottom: Space.md),
          ),
          SentinelCard(
            title: context.t(SentinelSettings.organization),
            children: [
              Text(m?.name ?? '', style: Theme.of(context).textTheme.titleMedium),
              if (m != null)
                Quiet(
                  context.tf(SentinelSettings.role, {
                    'role': context.t(SentinelSettings.roles[m.role] ?? SentinelCommon.none),
                  }),
                ),
              if (w.email case final e?) Quiet(e),
              if (w.memberships.length > 1)
                Choice<String>(
                  'switch-org',
                  SentinelSettings.switchOrg,
                  m?.organizationId,
                  {for (final o in w.memberships) o.organizationId: Msg(o.name, o.name)},
                  (v) {
                    if (v != null) w.switchTo(v);
                  },
                ),
              if (w.manages)
                AgentCeilingEditor(
                  host: w,
                  look: sentinelLook,
                  kinds: const ['record', 'organize', 'verdict'],
                  title: SentinelAgent.orgTitle,
                  note: SentinelAgent.orgNote,
                  each: SentinelAgent.capEach,
                  save: (caps) async {
                    final kept = await w.core.setAgentCeiling(caps);
                    await w.changed();
                    return kept;
                  },
                ),
              Align(
                alignment: AlignmentDirectional.centerStart,
                child: TextButton(
                  key: const ValueKey('sync-now'),
                  onPressed: w.syncing ? null : w.sync,
                  child: Text(context.t(SentinelCommon.syncNow)),
                ),
              ),
            ],
          ),
          SentinelCard(
            title: context.t(SentinelSettings.ceiling),
            children: [
              Quiet(context.t(SentinelSettings.ceilingIntro)),
              const SizedBox(height: Space.sm),
              if (m != null)
                RadioGroup<int>(
                  groupValue: m.scanMaxTier,
                  onChanged: (v) {
                    if (v != null && w.manages) {
                      _online(() async {
                        await w.core.setScanCeiling(v);
                        await w.refreshDoor();
                      });
                    }
                  },
                  child: Column(
                    children: [
                      for (final MapEntry(:key, :value) in SentinelSettings.tiers.entries)
                        RadioListTile<int>.adaptive(
                          key: ValueKey('ceiling-$key'),
                          contentPadding: EdgeInsets.zero,
                          value: key,
                          enabled: w.manages,
                          title: Text(context.t(value)),
                        ),
                    ],
                  ),
                ),
              if (!w.manages) Quiet(context.t(SentinelCommon.adminOnly)),
            ],
          ),
          if (w.manages)
            SentinelCard(
              title: context.t(SentinelSettings.managedExecutionPause),
              children: [
                Quiet(context.t(SentinelSettings.managedExecutionPauseBody)),
                const SizedBox(height: Space.sm),
                if (_executionStatusOffline)
                  Quiet(context.t(SentinelSettings.managedExecutionUnavailable))
                else if (_executionStatus case final status?) ...[
                  Text(
                    context.t(
                      status.paused
                          ? SentinelSettings.managedExecutionPausedState
                          : SentinelSettings.managedExecutionRunningState,
                    ),
                  ),
                  if (status.pausedAtEpochMicroseconds case final at?)
                    Quiet(
                      context.tf(SentinelSettings.managedExecutionPausedAt, {
                        'when': DateTime.fromMicrosecondsSinceEpoch(
                          at,
                          isUtc: true,
                        ).toIso8601String(),
                      }),
                    ),
                ],
                Align(
                  alignment: AlignmentDirectional.centerStart,
                  child: OutlinedButton(
                    key: const ValueKey('managed-execution-toggle'),
                    onPressed: _executionPauseBusy || _executionStatus == null
                        ? null
                        : () => _setManagedExecutionPaused(!_executionStatus!.paused),
                    child: Text(
                      context.t(
                        (_executionStatus?.paused ?? false)
                            ? SentinelSettings.managedExecutionResumeAction
                            : SentinelSettings.managedExecutionPauseAction,
                      ),
                    ),
                  ),
                ),
              ],
            ),
          SentinelCard(
            title: context.t(SentinelSettings.team),
            children: [
              if (_teamOffline) Quiet(context.t(SentinelSettings.teamOffline)),
              for (final t in _team ?? const <SentinelTeamMember>[])
                ListTile(
                  key: ValueKey('member-${t.email}'),
                  contentPadding: EdgeInsets.zero,
                  title: Text(t.email),
                  subtitle: Text(context.t(SentinelSettings.roles[t.role] ?? SentinelCommon.none)),
                  trailing: w.manages && t.email != w.email
                      ? IconButton(
                          tooltip: context.t(SentinelSettings.remove),
                          icon: const Icon(LucideIcons.userMinus),
                          onPressed: () => _online(() => w.core.removeMember(t.userId)),
                        )
                      : null,
                ),
              for (final i in _invites)
                ListTile(
                  contentPadding: EdgeInsets.zero,
                  title: Text(context.tf(SentinelSettings.invited, {'email': i.email})),
                  subtitle: Text(context.t(SentinelSettings.roles[i.role] ?? SentinelCommon.none)),
                  trailing: TextButton(
                    onPressed: () => _online(() => w.core.withdrawInvite(i.id)),
                    child: Text(context.t(SentinelSettings.withdraw)),
                  ),
                ),
              if (w.manages) ...[
                Field(
                  'invite-email',
                  SentinelSettings.inviteEmail,
                  _email,
                  type: TextInputType.emailAddress,
                ),
                Choice<String>('invite-role', SentinelSettings.inviteRole, _role, {
                  'member': SentinelSettings.roles['member']!,
                  'admin': SentinelSettings.roles['admin']!,
                }, (v) => setState(() => _role = v ?? _role)),
                Align(
                  alignment: AlignmentDirectional.centerStart,
                  child: FilledButton.tonal(
                    key: const ValueKey('invite'),
                    onPressed: () => _online(() async {
                      await w.core.invite(_email.text, _role);
                      _email.clear();
                    }),
                    child: Text(context.t(SentinelSettings.invite)),
                  ),
                ),
              ],
            ],
          ),
          SentinelCard(
            title: context.t(SentinelSettings.memories),
            children: [
              Quiet(context.t(SentinelSettings.memoriesIntro)),
              const SizedBox(height: Space.sm),
              if (w.memories.isEmpty) Quiet(context.t(SentinelSettings.memoriesEmpty)),
              for (final m in w.memories)
                RecordTile(
                  key: ValueKey('memory-${m.id}'),
                  title: m.text,
                  subtitle: [
                    context.t(SentinelSettings.memoryKinds[m.kind] ?? SentinelCommon.none),
                    if (w.asset(m.assetId) case final a?) a.identifier,
                  ].join(' · '),
                  pending: m.pendingSync,
                  error: m.syncError,
                  workspace: w,
                  kind: 'memory',
                  id: m.id,
                  trailing: DeleteButton(
                    onDelete: () => attempt(context, w, () => w.core.deleteMemory(m.id)),
                  ),
                  onTap: () {},
                ),
              Choice<String>(
                'memory-kind',
                SentinelEstate.kind,
                _memoryKind,
                SentinelSettings.memoryKinds,
                (v) => setState(() => _memoryKind = v ?? _memoryKind),
              ),
              Field('memory-text', SentinelSettings.memoryText, _memory, lines: 2),
              Align(
                alignment: AlignmentDirectional.centerStart,
                child: FilledButton.tonal(
                  key: const ValueKey('remember'),
                  onPressed: _remember,
                  child: Text(context.t(SentinelSettings.remember)),
                ),
              ),
            ],
          ),
          SentinelCard(
            title: context.t(SentinelSettings.language),
            children: [
              SegmentedButton<String>(
                key: const ValueKey('language'),
                showSelectedIcon: false,
                segments: [
                  ButtonSegment(
                    value: 'system',
                    label: Text(context.t(SentinelSettings.systemLanguage)),
                  ),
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
          SentinelCard(
            title: context.t(SentinelSettings.theme),
            children: [
              SegmentedButton<ThemeMode>(
                key: const ValueKey('theme'),
                showSelectedIcon: false,
                segments: [
                  ButtonSegment(
                    value: ThemeMode.system,
                    label: Text(context.t(SentinelSettings.themeSystem)),
                  ),
                  ButtonSegment(
                    value: ThemeMode.light,
                    label: Text(context.t(SentinelSettings.themeLight)),
                  ),
                  ButtonSegment(
                    value: ThemeMode.dark,
                    label: Text(context.t(SentinelSettings.themeDark)),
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
          SentinelCard(
            title: context.t(SentinelSettings.access),
            children: [
              AccessPanel(
                settings: prefs.access,
                hints: const {
                  AccessSetting.lowStimulation: SentinelSettings.lowStimulationHint,
                  AccessSetting.reduceMotion: SentinelSettings.reduceMotionHint,
                  AccessSetting.largerText: AccessText.largerTextHint,
                  AccessSetting.readingType: AccessText.readingTypeHint,
                  AccessSetting.hideCounts: SentinelSettings.hideCountsHint,
                  AccessSetting.focusMode: SentinelSettings.focusModeHint,
                },
                onChanged: prefs.setAccess,
              ),
            ],
          ),
          SentinelCard(
            title: sentinelLook.fill(context, AgentText.heading),
            children: [
              AgentSettingsSection(
                host: w,
                look: sentinelLook,
                heading: false,
                about: SentinelAgent.what,
              ),
              BackgroundLookSwitches(app: 'sentinel', assistant: sentinelLook.name),
            ],
          ),
          SentinelCard(
            title: context.t(SentinelSettings.exportData),
            children: [
              Quiet(context.t(SentinelSettings.exportBody)),
              Align(
                alignment: AlignmentDirectional.centerStart,
                child: TextButton(
                  key: const ValueKey('export'),
                  onPressed: _export,
                  child: Text(context.t(SentinelSettings.exportData)),
                ),
              ),
              if (w.manages) ...[
                const SizedBox(height: Space.md),
                Quiet(context.t(SentinelSettings.managedAuditExportBody)),
                Align(
                  alignment: AlignmentDirectional.centerStart,
                  child: TextButton(
                    key: const ValueKey('managed-audit-export'),
                    onPressed: _managedAuditExporting ? null : _exportManagedAudit,
                    child: Text(context.t(SentinelSettings.managedAuditExport)),
                  ),
                ),
              ],
            ],
          ),
          SentinelCard(
            children: [
              if (m?.deletionRequestedAt case final at?) ...[
                Text(
                  context.tf(SentinelSettings.deletionPending, {'when': when(context, at)}),
                  style: TextStyle(color: DutivaTokens.of(context).neg),
                ),
                if (owner)
                  TextButton(
                    key: const ValueKey('keep-org'),
                    onPressed: () => _online(() async {
                      await w.core.cancelDeletion();
                      await w.refreshDoor();
                    }),
                    child: Text(context.t(SentinelSettings.keep)),
                  ),
              ] else if (owner) ...[
                Text(
                  context.t(SentinelSettings.deleteOrg),
                  style: Theme.of(context).textTheme.titleSmall,
                ),
                Quiet(context.t(SentinelSettings.deleteOrgBody)),
                Field('delete-name', SentinelCommon.orgName, _typed),
                Align(
                  alignment: AlignmentDirectional.centerStart,
                  child: TextButton(
                    key: const ValueKey('delete-org'),
                    style: TextButton.styleFrom(foregroundColor: DutivaTokens.of(context).neg),
                    onPressed: () => _online(() async {
                      await w.core.requestDeletion(_typed.text);
                      await w.refreshDoor();
                    }),
                    child: Text(context.t(SentinelSettings.deleteOrg)),
                  ),
                ),
              ],
              Align(
                alignment: AlignmentDirectional.centerStart,
                child: TextButton(
                  key: const ValueKey('leave'),
                  onPressed: _leave,
                  child: Text(context.t(SentinelSettings.leave)),
                ),
              ),
              Align(
                alignment: AlignmentDirectional.centerStart,
                child: TextButton(
                  key: const ValueKey('delete-account'),
                  style: TextButton.styleFrom(foregroundColor: DutivaTokens.of(context).neg),
                  onPressed: _deleteAccount,
                  child: Text(context.t(SentinelSettings.deleteAccount)),
                ),
              ),
              Align(
                alignment: AlignmentDirectional.centerStart,
                child: TextButton(
                  key: const ValueKey('sign-out'),
                  onPressed: () async {
                    final navigator = Navigator.of(context);
                    await w.signOut();
                    navigator.popUntil((r) => r.isFirst);
                  },
                  child: Text(context.t(SentinelCommon.signOut)),
                ),
              ),
            ],
          ),
          Quiet(context.t(SentinelCommon.disclaimer)),
        ],
      );
    },
  );
}
