// Settings: which organization's desk, this device's choices (language,
// theme, sensory and access), syncing, leaving and signing out.

import 'package:dutiva_access/dutiva_access.dart';
import 'package:dutiva_design/dutiva_design.dart';
import 'package:dutiva_l10n/dutiva_l10n.dart';
import 'package:dutiva_l10n/press.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:material_ui/material_ui.dart';
import 'package:dutiva_web/install_card.dart';
import 'package:dutiva_notice/background.dart' show BackgroundLookSwitches;

import 'app.dart';
import 'assistant.dart';
import 'core_port.dart';
import 'media.dart' show openLink;
import 'ui.dart';
import 'workspace.dart';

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
              for (final m in w.memberships)
                if (m.organizationId != w.active?.organizationId)
                  ListTile(
                    contentPadding: EdgeInsets.zero,
                    leading: const Icon(LucideIcons.arrowLeftRight),
                    title: Text(m.name),
                    subtitle: Text(context.t(PressCommon.switchOrg)),
                    onTap: () => w.switchTo(m.organizationId),
                  ),
              if (w.active?.manages ?? false)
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
          NewsroomCard(workspace: w),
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
                BackgroundLookSwitches(
                  app: 'press',
                  assistant: PressPaige.name,
                  available: !w.standIn,
                  unavailable: PressCommon.testingUnavailable,
                ),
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
          SelectableText(url, key: const ValueKey('newsroom-url')),
          Align(
            alignment: AlignmentDirectional.centerStart,
            child: TextButton(
              key: const ValueKey('newsroom-open'),
              onPressed: () => openLink(Uri.parse(url)),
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
