// HR's screens, phone first and widened after (AGENTS.md rules 7 and 8):
// Home, the Advisor's statutory estimates and All areas (People and Cases
// are in records.dart). A workspace starts empty on purpose: no sample
// person, case or number ships in any build (ADR-0019, decision 5). Areas
// the app does not draw yet say so plainly.

import 'package:dutiva_access/dutiva_access.dart';
import 'package:dutiva_design/hr.dart';
import 'package:dutiva_l10n/dutiva_l10n.dart';
import 'package:dutiva_l10n/hr.dart';
import 'package:material_ui/material_ui.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:url_launcher/url_launcher.dart';
import 'package:dutiva_notice/background.dart' show BackgroundLookSwitches;

import 'adaptive.dart';
import 'analytics.dart';
import 'app.dart';
import 'assistant.dart';
import 'calendar.dart';
import 'compliance.dart';
import 'documents.dart';
import 'flows.dart';
import 'more_records.dart';
import 'settings.dart';
import 'workspace.dart';

/// The widest a page of prose grows on a wide window.
const _readingColumn = 720.0;

/// One page: a Lora title, then its cards, in one reading column, scrolling
/// clear of the system bars and the keyboard.
class HrPage extends StatelessWidget {
  const HrPage({super.key, required this.title, required this.children});

  final String title;
  final List<Widget> children;

  @override
  Widget build(BuildContext context) => Scaffold(
    body: SafeArea(
      bottom: false,
      child: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: _readingColumn),
          child: ListView(
            keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
            padding: const EdgeInsets.fromLTRB(Space.lg, Space.lg, Space.lg, Space.xxl),
            children: [
              Semantics(
                header: true,
                child: Text(title, style: Theme.of(context).textTheme.headlineSmall),
              ),
              const SizedBox(height: Space.md),
              ...children,
            ],
          ),
        ),
      ),
    ),
  );
}

/// A card with an optional Lora title.
class HrCard extends StatelessWidget {
  const HrCard({super.key, this.title, required this.children, this.care = false});

  final String? title;
  final List<Widget> children;

  /// A care moment (a decision about a person): the shared gold edge.
  final bool care;

  @override
  Widget build(BuildContext context) {
    final t = DutivaTokens.of(context);
    return Card(
      margin: const EdgeInsets.only(bottom: Space.md),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(Radii.panel),
        side: BorderSide(color: care ? t.gold : t.line, width: care ? 2 : 1),
      ),
      child: Padding(
        padding: const EdgeInsets.all(Space.lg),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            if (title != null) ...[
              Semantics(
                header: true,
                child: Text(title!, style: hrDisplay(color: t.text1)),
              ),
              const SizedBox(height: Space.sm),
            ],
            ...children,
          ],
        ),
      ),
    );
  }
}

/// Secondary prose.
class Quiet extends StatelessWidget {
  const Quiet(this.text, {super.key});
  final String text;

  @override
  Widget build(BuildContext context) => Text(
    text,
    style: Theme.of(context).textTheme.bodyMedium?.copyWith(color: DutivaTokens.of(context).text2),
  );
}

/// The last sync's problem, quietly, with a way to try again.
class SyncNotice extends StatelessWidget {
  const SyncNotice({super.key, required this.workspace});
  final Workspace workspace;

  @override
  Widget build(BuildContext context) {
    final notice = workspace.notice;
    if (notice == null) return const SizedBox.shrink();
    return HrCard(
      children: [
        Semantics(liveRegion: true, child: Text(context.t(notice))),
        const SizedBox(height: Space.sm),
        TextButton(
          onPressed: workspace.syncing ? null : workspace.sync,
          child: Text(context.t(HrAccess.retry)),
        ),
      ],
    );
  }
}

class HomeScreen extends StatelessWidget {
  const HomeScreen({
    super.key,
    required this.workspace,
    required this.openAdvisor,
    required this.openPeople,
    required this.openCases,
  });
  final Workspace workspace;
  final VoidCallback openAdvisor;
  final VoidCallback openPeople;
  final VoidCallback openCases;

  @override
  Widget build(BuildContext context) =>
      ListenableBuilder(listenable: workspace, builder: (context, _) => _build(context));

  Widget _build(BuildContext context) {
    final people = workspace.people.length;
    final open = workspace.cases.where((c) => c.status != 'resolved').length;
    final empty = people == 0 && workspace.cases.isEmpty;
    final now = DateTime.now();
    final overdue = overdueTasks(workspace.tasks, today(now));
    final dueSoon = tasksDueThisWeek(workspace.tasks, now);
    final unread = workspace.unread;
    final access = AccessScope.of(context);
    final words = access.hideCounts;
    // Focus: only the tasks that are due; the rest waits in its tabs.
    final focus = access.focusMode;
    return HrPage(
      title: context.t(HrCommon.homeTitle),
      children: [
        Row(
          children: [
            if (workspace.active case final m?) Expanded(child: Quiet(m.organizationName)),
            Badge(
              label: words ? null : Text('$unread'),
              isLabelVisible: unread > 0,
              child: IconButton(
                key: const ValueKey('open-notifications'),
                tooltip: context.t(HrCompliance.notifications),
                icon: const Icon(LucideIcons.bell),
                onPressed: () => Navigator.of(context).push(
                  MaterialPageRoute<void>(
                    builder: (_) => NotificationsScreen(workspace: workspace),
                  ),
                ),
              ),
            ),
          ],
        ),
        const SizedBox(height: Space.sm),
        SyncNotice(workspace: workspace),
        // The Advisor's help (ADR-0034): asked once the workspace has
        // something in it (not in focus, which keeps Home to what is due),
        // then what it prepared, waiting for the member.
        if (!empty && !focus && workspace.agent?.chosen == false) ...[
          AgentQuestion(host: workspace, look: hrLook),
          const SizedBox(height: Space.md),
        ],
        if (workspace.proposals.isNotEmpty) ...[
          AgentSuggestions(host: workspace, look: hrLook),
          const SizedBox(height: Space.md),
        ],
        if (overdue > 0 || dueSoon > 0)
          HrCard(
            care: overdue > 0,
            children: [
              if (overdue > 0)
                Text(
                  words
                      ? context.t(HrCommon.overdueWords)
                      : context.tf(
                          plural(
                            overdue,
                            HrCompliance.overdueCount,
                            HrCompliance.overdueCountOther,
                          ),
                          {'n': '$overdue'},
                        ),
                ),
              if (dueSoon > 0)
                Text(
                  words
                      ? context.t(HrCommon.dueSoonWords)
                      : context.tf(
                          plural(dueSoon, HrCompliance.dueSoon, HrCompliance.dueSoonOther),
                          {'n': '$dueSoon'},
                        ),
                ),
              TextButton(
                onPressed: () => Navigator.of(
                  context,
                ).push(MaterialPageRoute<void>(builder: (_) => TasksScreen(workspace: workspace))),
                child: Text(context.t(HrCompliance.tasks)),
              ),
            ],
          ),
        if (focus && overdue == 0 && dueSoon == 0)
          HrCard(children: [Quiet(context.t(HrCommon.focusNothing))]),
        if (!focus) ...[
          if (workspace.score?.score != null) ScoreCard(score: workspace.score),
          if (empty)
            HrCard(children: [Quiet(context.t(HrCommon.homeEmpty))])
          else
            HrCard(
              children: [
                ListTile(
                  key: const ValueKey('home-cases'),
                  contentPadding: EdgeInsets.zero,
                  leading: const Icon(LucideIcons.heartHandshake),
                  title: Text(
                    words
                        ? context.t(HrCommon.openCasesWords)
                        : context.tf(plural(open, HrRecords.openCount, HrRecords.openCountOther), {
                            'n': '$open',
                          }),
                  ),
                  onTap: openCases,
                ),
                ListTile(
                  key: const ValueKey('home-people'),
                  contentPadding: EdgeInsets.zero,
                  leading: const Icon(LucideIcons.users),
                  title: Text(
                    words
                        ? context.t(HrCommon.people)
                        : context.tf(
                            plural(people, HrRecords.peopleCount, HrRecords.peopleCountOther),
                            {'n': '$people'},
                          ),
                  ),
                  onTap: openPeople,
                ),
              ],
            ),
          HrCard(
            title: context.t(HrCommon.setupTitle),
            children: [
              Quiet(context.t(HrCommon.setupPath)),
              const SizedBox(height: Space.md),
              FilledButton.icon(
                onPressed: openAdvisor,
                icon: const Icon(LucideIcons.calculator),
                label: Text(context.t(HrEstimates.noticeTitle)),
              ),
            ],
          ),
        ],
      ],
    );
  }
}

/// Every area, grouped as the prototype groups them, then the settings and
/// the crisis line. Navigation lives here as a destination of its own,
/// never hidden in a settings sheet.
class AreasScreen extends StatelessWidget {
  const AreasScreen({super.key, required this.prefs, required this.workspace});
  final Prefs prefs;
  final Workspace workspace;

  static const groups = [
    (HrCommon.groupWorkspace, [HrCompliance.tasks, HrCalendar.title, HrCompliance.notifications]),
    (
      HrCommon.groupPeople,
      [HrCommon.workflows, HrCommon.hiring, HrCommon.wellbeing, HrCommon.messages],
    ),
    (HrCommon.groupLaw, [HrCommon.documents, HrCommon.knowledge, HrCommon.policies]),
    (HrCommon.groupPay, [HrCommon.compensation, HrCommon.compliance]),
    (HrCommon.groupWhole, [HrCommon.analytics]),
  ];

  /// The area's screen; every area in [groups] has one.
  Widget _page(Msg area) => switch (area) {
    HrCompliance.tasks => TasksScreen(workspace: workspace),
    HrCalendar.title => CalendarScreen(workspace: workspace),
    HrCompliance.notifications => NotificationsScreen(workspace: workspace),
    HrCommon.policies => PoliciesScreen(workspace: workspace),
    HrCommon.compliance => ComplianceScreen(workspace: workspace),
    HrCommon.documents => DocumentsScreen(workspace: workspace),
    HrCommon.workflows => WorkflowsScreen(workspace: workspace),
    HrCommon.knowledge => KnowledgeScreen(workspace: workspace),
    HrCommon.hiring => HiringScreen(workspace: workspace),
    HrCommon.wellbeing => RecordsScreen(workspace: workspace, kind: 'wellbeing'),
    HrCommon.messages => RecordsScreen(workspace: workspace, kind: 'communication'),
    HrCommon.compensation => RecordsScreen(workspace: workspace, kind: 'compensation'),
    HrCommon.analytics => AnalyticsScreen(workspace: workspace),
    _ => throw ArgumentError.value(area.en, 'area', 'no screen'),
  };

  @override
  Widget build(BuildContext context) {
    final t = DutivaTokens.of(context);
    return HrPage(
      title: context.t(HrCommon.allAreas),
      children: [
        for (final (group, areas) in groups)
          HrCard(
            title: context.t(group),
            children: [
              for (final area in areas)
                ListTile(
                  contentPadding: EdgeInsets.zero,
                  title: Text(context.t(area)),
                  trailing: Icon(LucideIcons.chevronRight, color: t.text3),
                  onTap: () =>
                      Navigator.of(context)
                          .push(MaterialPageRoute<void>(builder: (_) => _page(area))),
                ),
            ],
          ),
        HrCard(
          title: context.t(HrCommon.settings),
          children: [
            Text(context.t(HrCommon.language), style: Theme.of(context).textTheme.titleSmall),
            const SizedBox(height: Space.sm),
            ListenableBuilder(
              listenable: prefs,
              builder: (context, _) => SegmentedButton<String>(
                showSelectedIcon: false,
                segments: [
                  ButtonSegment(value: 'system', label: Text(context.t(HrCommon.themeSystem))),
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
            ),
            const SizedBox(height: Space.lg),
            Text(context.t(HrCommon.theme), style: Theme.of(context).textTheme.titleSmall),
            const SizedBox(height: Space.sm),
            ListenableBuilder(
              listenable: prefs,
              builder: (context, _) => SegmentedButton<ThemeMode>(
                showSelectedIcon: false,
                segments: [
                  ButtonSegment(
                    value: ThemeMode.system,
                    label: Text(context.t(HrCommon.themeSystem)),
                  ),
                  ButtonSegment(
                    value: ThemeMode.light,
                    label: Text(context.t(HrCommon.themeLight)),
                  ),
                  ButtonSegment(value: ThemeMode.dark, label: Text(context.t(HrCommon.themeDark))),
                ],
                selected: {prefs.themeMode},
                onSelectionChanged: (s) {
                  Feel.selection();
                  prefs.setThemeMode(s.single);
                },
              ),
            ),
            const SizedBox(height: Space.md),
            LockSwitch(prefs: prefs),
          ],
        ),
        HrCard(
          title: context.t(AccessText.title),
          children: [
            ListenableBuilder(
              listenable: prefs,
              builder: (context, _) => AccessPanel(
                settings: prefs.access,
                hints: const {
                  AccessSetting.lowStimulation: HrCommon.lowStimulationHint,
                  AccessSetting.reduceMotion: HrCommon.reduceMotionHint,
                  AccessSetting.largerText: AccessText.largerTextHint,
                  AccessSetting.readingType: AccessText.readingTypeHint,
                  AccessSetting.hideCounts: HrCommon.hideCountsHint,
                  AccessSetting.focusMode: HrCommon.focusModeHint,
                },
                onChanged: (s, on) {
                  Feel.selection();
                  prefs.setAccess(s, on);
                },
              ),
            ),
          ],
        ),
        ListenableBuilder(
          listenable: workspace,
          builder: (context, _) => HrCard(
            title: context.t(HrAccess.organization),
            children: [
              if (workspace.active case final m?) Text(m.organizationName),
              if (workspace.email case final e?) Quiet(e),
              SettingsLinks(workspace: workspace),
              for (final m in workspace.memberships)
                if (m.organizationId != workspace.active?.organizationId)
                  ListTile(
                    contentPadding: EdgeInsets.zero,
                    leading: const Icon(LucideIcons.arrowLeftRight),
                    title: Text(m.organizationName),
                    subtitle: Text(context.t(HrAccess.switchOrg)),
                    onTap: () => workspace.switchTo(m.organizationId),
                  ),
              const SizedBox(height: Space.sm),
              TextButton.icon(
                onPressed: workspace.syncing ? null : workspace.sync,
                icon: const Icon(LucideIcons.refreshCw),
                label: Text(context.t(HrAccess.syncNow)),
              ),
              const SizedBox(height: Space.sm),
              Quiet(context.t(HrAccess.signOutNote)),
              TextButton.icon(
                key: const ValueKey('sign-out'),
                onPressed: workspace.signOut,
                icon: const Icon(LucideIcons.logOut),
                label: Text(context.t(HrAccess.signOut)),
              ),
            ],
          ),
        ),
        ListenableBuilder(
          listenable: workspace,
          builder: (context, _) => HrCard(
            title: hrLook.fill(context, AgentText.heading),
            children: [
              AgentSettingsSection(
                host: workspace,
                look: hrLook,
                heading: false,
                about: HrAgent.what,
              ),
              BackgroundLookSwitches(app: 'hr', assistant: hrLook.name),
            ],
          ),
        ),
        HrCard(
          care: true,
          children: [
            Text(context.t(HrCommon.crisisLine)),
            const SizedBox(height: Space.md),
            FilledButton.icon(
              key: const ValueKey('call-988'),
              onPressed: () => launchUrl(Uri(scheme: 'tel', path: '988')),
              icon: const Icon(LucideIcons.phone),
              label: Text(context.t(HrCommon.crisisCall)),
            ),
            const SizedBox(height: Space.md),
            Quiet(context.t(HrCommon.notScreening)),
          ],
        ),
        Quiet(context.t(HrCommon.disclaimer)),
      ],
    );
  }
}

/// The app lock's switch: shown only where the device can verify the
/// member (a passkey on this device in the browser). Turning it on asks
/// once, so a device that cannot open the lock never locks anyone out.
class LockSwitch extends StatefulWidget {
  const LockSwitch({super.key, required this.prefs});
  final Prefs prefs;

  @override
  State<LockSwitch> createState() => _LockSwitchState();
}

class _LockSwitchState extends State<LockSwitch> {
  late final Future<bool> _supported = hrLockSupported();

  @override
  Widget build(BuildContext context) => FutureBuilder<bool>(
    future: _supported,
    builder: (context, snap) => snap.data != true
        ? const SizedBox.shrink()
        : ListenableBuilder(
            listenable: widget.prefs,
            builder: (context, _) => SwitchListTile.adaptive(
              key: const ValueKey('lock-switch'),
              contentPadding: EdgeInsets.zero,
              title: Text(context.t(HrCommon.lockSwitch)),
              subtitle: Text(context.t(HrCommon.lockHint)),
              value: widget.prefs.lock,
              onChanged: (on) async {
                if (on && !await hrEnroll(context.t(HrCommon.unlockReason))) return;
                Feel.selection();
                await widget.prefs.setLock(on);
              },
            ),
          ),
  );
}
