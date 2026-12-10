// HR's screens, phone first and widened after (AGENTS.md rules 7 and 8):
// Home, the Advisor's statutory estimates and All areas (People and Cases
// are in records.dart). A workspace starts empty on purpose: no sample
// person, case or number ships in any build (ADR-0019, decision 5). Areas
// the app does not draw yet say so plainly.

import 'package:dutiva_access/dutiva_access.dart';
import 'package:dutiva_design/frame.dart';
import 'package:dutiva_design/hr.dart';
import 'package:dutiva_design/places.dart';
import 'package:dutiva_l10n/dutiva_l10n.dart';
import 'package:dutiva_l10n/hr.dart';
import 'package:material_ui/material_ui.dart';
import 'package:dutiva_web/install_card.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:url_launcher/url_launcher.dart';
import 'package:dutiva_notice/background.dart' show BackgroundLookSwitches;

import 'adaptive.dart';
import 'app.dart';
import 'assistant.dart';
import 'compliance.dart';
import 'documents.dart';
import 'settings.dart';
import 'hr_places.dart';
import 'sections.dart';
import 'workspace.dart';

/// A destination's first page: a Lora title, then its cards, in the reading
/// column on a wide window (the shared frame, `frame.dart`: the page scrolls
/// from anywhere in the window and its text can be selected).
class HrPage extends StatelessWidget {
  const HrPage({
    super.key,
    required this.title,
    required this.children,
    this.width = PageWidth.reading,
  });

  final String title;
  final List<Widget> children;
  final PageWidth width;

  @override
  Widget build(BuildContext context) => DutivaPage(
    appBar: false,
    width: width,
    children: [
      HrHeading(title),
      const SizedBox(height: Space.md),
      ...children,
    ],
  );
}

/// A page's Lora title.
class HrHeading extends StatelessWidget {
  const HrHeading(this.title, {super.key});
  final String title;

  @override
  Widget build(BuildContext context) =>
      Semantics(header: true, child: Text(title, style: Theme.of(context).textTheme.headlineSmall));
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
    final waiting = <Widget>[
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
              onPressed: () => openArea(context, HrCompliance.notifications, workspace),
            ),
          ),
        ],
      ),
      const SizedBox(height: Space.sm),
      SyncNotice(workspace: workspace),
      if (!empty) SectionLabel(context.t(HrCommon.needsYou)),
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
                        plural(overdue, HrCompliance.overdueCount, HrCompliance.overdueCountOther),
                        {'n': '$overdue'},
                      ),
              ),
            if (dueSoon > 0)
              Text(
                words
                    ? context.t(HrCommon.dueSoonWords)
                    : context.tf(plural(dueSoon, HrCompliance.dueSoon, HrCompliance.dueSoonOther), {
                        'n': '$dueSoon',
                      }),
              ),
            TextButton(
              onPressed: () => openArea(context, HrCompliance.tasks, workspace),
              child: Text(context.t(HrCompliance.tasks)),
            ),
          ],
        ),
      if (focus && overdue == 0 && dueSoon == 0)
        HrCard(children: [Quiet(context.t(HrCommon.focusNothing))]),
      if (!focus &&
          !empty &&
          overdue == 0 &&
          dueSoon == 0 &&
          open == 0 &&
          unread == 0 &&
          workspace.proposals.isEmpty &&
          (workspace.agent?.chosen ?? true))
        HrCard(children: [Quiet(context.t(HrCommon.nothingNeedsYou))]),
      if (!focus) ...[
        if (workspace.score?.score != null) ScoreCard(score: workspace.score),
        if (empty)
          HrCard(children: [Quiet(context.t(HrCommon.homeEmpty))])
        else
          Disclosure(
            title: context.t(HrCommon.reference),
            count: words ? null : people + open,
            toggleKey: 'home-reference',
            open: words || open > 0 || (workspace.score?.openCritical ?? 0) > 0,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                HrCard(
                  children: [
                    ListTile(
                      key: const ValueKey('home-cases'),
                      contentPadding: EdgeInsets.zero,
                      leading: const Icon(LucideIcons.heartHandshake),
                      title: Text(
                        words
                            ? context.t(HrCommon.openCasesWords)
                            : context.tf(
                                plural(open, HrRecords.openCount, HrRecords.openCountOther),
                                {'n': '$open'},
                              ),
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
              ],
            ),
          ),
      ],
    ];
    final setup = focus ? const <Widget>[] : [_SetUp(workspace: workspace, openPeople: openPeople)];
    return HrPage(
      title: context.t(HrCommon.homeTitle),
      width: PageWidth.working,
      children: [SideBySide(main: waiting, aside: setup)],
    );
  }
}

/// On a window wide enough, [main] with [aside] beside it; on a phone,
/// one after the other.
class SideBySide extends StatelessWidget {
  const SideBySide({super.key, required this.main, required this.aside});
  final List<Widget> main;
  final List<Widget> aside;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, box) {
      if (box.maxWidth < 880 || aside.isEmpty) {
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [...main, ...aside],
        );
      }
      return Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Expanded(
            flex: 3,
            child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: main),
          ),
          const SizedBox(width: Space.lg),
          Expanded(
            flex: 2,
            child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: aside),
          ),
        ],
      );
    },
  );
}

/// Getting set up: each step with its own way in, and a mark once the
/// workspace shows it done.
class _SetUp extends StatelessWidget {
  const _SetUp({required this.workspace, required this.openPeople});
  final Workspace workspace;
  final VoidCallback openPeople;

  @override
  Widget build(BuildContext context) {
    final t = DutivaTokens.of(context);
    final w = workspace;
    // Setup leaves Home once its record-keeping milestones are complete;
    // the reference sections above then carry the healthy workspace.
    if (w.people.isNotEmpty && w.documents.isNotEmpty && w.policies.isNotEmpty) {
      return const SizedBox.shrink();
    }
    final steps = <(Msg, bool, VoidCallback)>[
      (
        HrCommon.setupProfile,
        true,
        () => Navigator.of(context).push(settingsPageRoute(HrSettingsPaths.organization, w)!),
      ),
      (
        HrCommon.setupDocuments,
        w.documents.isNotEmpty,
        () => Navigator.of(context).push(
          placeRoute(
            path: HrSettingsPaths.library,
            label: hrLabel(HrCommon.documents),
            builder: (_) => DocumentsScreen(workspace: w, library: true),
          ),
        ),
      ),
      (
        HrCommon.setupPolicies,
        w.policies.isNotEmpty,
        () => openArea(context, HrCommon.policies, w),
      ),
      (HrCommon.setupProcess, false, () => openArea(context, HrCommon.workflows, w)),
      (HrCommon.setupPeople, w.people.isNotEmpty, openPeople),
    ];
    return HrCard(
      title: context.t(HrCommon.setupTitle),
      children: [
        Quiet(context.t(HrCommon.setupIntro)),
        const SizedBox(height: Space.sm),
        for (var i = 0; i < steps.length; i++)
          ListTile(
            key: ValueKey('setup-$i'),
            contentPadding: EdgeInsets.zero,
            leading: Icon(
              steps[i].$2 ? LucideIcons.circleCheck : LucideIcons.circleDashed,
              color: steps[i].$2 ? t.pos : t.text3,
            ),
            title: Text(context.t(steps[i].$1)),
            subtitle: steps[i].$2 ? Text(context.t(HrCommon.setupDone)) : null,
            trailing: Icon(LucideIcons.chevronRight, color: t.text3),
            onTap: steps[i].$3,
          ),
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

  @override
  Widget build(BuildContext context) {
    final t = DutivaTokens.of(context);
    final groupCards = [
      for (final (group, areas) in groups)
        HrCard(
          title: context.t(group),
          children: [
            for (final area in areas)
              ListTile(
                contentPadding: EdgeInsets.zero,
                title: Text(context.t(area)),
                trailing: Icon(LucideIcons.chevronRight, color: t.text3),
                onTap: () => openArea(context, area, workspace),
              ),
          ],
        ),
    ];
    final crisis = [
      HrCard(
        care: true,
        children: [
          Text(context.t(HrCommon.crisisLine)),
          const SizedBox(height: Space.md),
          Align(
            alignment: Alignment.centerLeft,
            child: FilledButton.icon(
              key: const ValueKey('call-988'),
              onPressed: () => launchUrl(Uri(scheme: 'tel', path: '988')),
              icon: const Icon(LucideIcons.phone),
              label: Text(context.t(HrCommon.crisisCall)),
            ),
          ),
          const SizedBox(height: Space.md),
          Quiet(context.t(HrCommon.notScreening)),
        ],
      ),
      Quiet(context.t(HrCommon.disclaimer)),
    ];
    // A phone: every area, then the settings, as the prototype has them.
    if (!isWideWindow(context)) {
      return HrPage(
        title: context.t(HrCommon.allAreas),
        children: [
          ...groupCards,
          ...settingsCards(context, prefs: prefs, workspace: workspace),
          ...crisis,
        ],
      );
    }
    // A wide window: the areas side by side; the settings have a place of
    // their own, at the bottom of the rail and here.
    return HrPage(
      title: context.t(HrCommon.allAreas),
      width: PageWidth.working,
      children: [
        CardGrid(
          children: [
            ...groupCards,
            HrCard(
              title: context.t(HrCommon.settings),
              children: [
                Quiet(context.t(HrCommon.settingsSummary)),
                const SizedBox(height: Space.sm),
                ListTile(
                  key: const ValueKey('areas-settings'),
                  contentPadding: EdgeInsets.zero,
                  leading: const Icon(LucideIcons.settings),
                  title: Text(context.t(HrCommon.settings)),
                  trailing: Icon(LucideIcons.chevronRight, color: t.text3),
                  onTap: () => Navigator.of(context).push(settingsRoute(prefs, workspace)),
                ),
              ],
            ),
          ],
        ),
        ...crisis,
      ],
    );
  }
}

/// Cards side by side on a wide window: three across from 1000 pixels, two
/// below that, one on a phone.
class CardGrid extends StatelessWidget {
  const CardGrid({super.key, required this.children});
  final List<Widget> children;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, box) {
      final across = box.maxWidth >= 1000 ? 3 : (box.maxWidth >= 600 ? 2 : 1);
      if (across == 1) {
        return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: children);
      }
      final width = (box.maxWidth - Space.md * (across - 1)) / across;
      return Wrap(
        spacing: Space.md,
        children: [for (final c in children) SizedBox(width: width, child: c)],
      );
    },
  );
}

/// The settings: on a phone they follow the areas; on a wide window they
/// are a page of their own (the rail's gear).
class SettingsScreen extends StatelessWidget {
  const SettingsScreen({super.key, required this.prefs, required this.workspace});
  final Prefs prefs;
  final Workspace workspace;

  @override
  Widget build(BuildContext context) => DutivaPage(
    title: context.t(HrCommon.settings),
    children: settingsCards(context, prefs: prefs, workspace: workspace, titled: false),
  );
}

/// The settings' cards: language and theme, the lock, sensory and access,
/// the organization, and the Advisor.
List<Widget> settingsCards(
  BuildContext context, {
  required Prefs prefs,
  required Workspace workspace,
  bool titled = true,
}) => [
  // Installing it from the browser, where it isn't yet.
  InstallCard(
    offer: appInstallOffer,
    appName: HrCommon.appName,
    padding: const EdgeInsets.only(bottom: Space.md),
  ),
  HrCard(
    title: titled ? context.t(HrCommon.settings) : null,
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
            ButtonSegment(value: ThemeMode.system, label: Text(context.t(HrCommon.themeSystem))),
            ButtonSegment(value: ThemeMode.light, label: Text(context.t(HrCommon.themeLight))),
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
        AgentSettingsSection(host: workspace, look: hrLook, heading: false, about: HrAgent.what),
        BackgroundLookSwitches(app: 'hr', assistant: hrLook.name),
      ],
    ),
  ),
];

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

  Future<bool> _confirm(BuildContext context) => confirmComputerLock(
    context,
    title: context.t(LockText.beforeTitle),
    body: context.t(LockText.beforeBody),
    not: context.t(LockText.beforeNot),
    go: context.t(LockText.beforeGo),
  );

  @override
  Widget build(BuildContext context) => FutureBuilder<bool>(
    future: _supported,
    builder: (context, snap) => snap.data != true
        ? const SizedBox.shrink()
        : ListenableBuilder(
            listenable: widget.prefs,
            // Only the switch turns it on: a click elsewhere on the row
            // never starts the device's sign-in.
            builder: (context, _) => ListTile(
              contentPadding: EdgeInsets.zero,
              title: Text(context.t(onComputer ? LockText.switchComputer : HrCommon.lockSwitch)),
              subtitle: Text(context.t(onComputer ? LockText.hintComputer : HrCommon.lockHint)),
              trailing: Switch.adaptive(
                key: const ValueKey('lock-switch'),
                value: widget.prefs.lock,
                onChanged: (on) async {
                  if (on && !await _confirm(context)) return;
                  if (!context.mounted) return;
                  if (on && !await hrEnroll(context.t(HrCommon.unlockReason))) return;
                  Feel.selection();
                  await widget.prefs.setLock(on);
                },
              ),
            ),
          ),
  );
}
