// Where HR's pages live in the browser (the desktop audit, 2026-11-30):
// each destination, each area, each person, case, template and document
// has an address under /app, and the tab's title names it. The pages are
// the same on every window; a phone simply never shows the address.

import 'package:dutiva_design/places.dart';
import 'package:dutiva_l10n/dutiva_l10n.dart';
import 'package:dutiva_l10n/hr.dart';
import 'package:material_ui/material_ui.dart';

import 'analytics.dart';
import 'app.dart';
import 'calendar.dart';
import 'care.dart';
import 'close.dart';
import 'compliance.dart';
import 'core_port.dart';
import 'documents.dart';
import 'flows.dart';
import 'models.dart';
import 'more_records.dart';
import 'records.dart';
import 'screens.dart';
import 'settings.dart';
import 'workspace.dart';

/// HR's destinations, in the rail's order: Home, Hart, People, Cases,
/// All areas. (Hart was the Advisor at `/advisor`; those links still land.)
const hrDestinationPaths = ['/', '/hart', '/people', '/cases', '/areas'];
const hrDestinationNames = [
  HrCommon.home,
  HrCommon.advisor,
  HrCommon.people,
  HrCommon.cases,
  HrCommon.allAreasTab,
];

/// All areas is the fifth destination; every area opens on it.
const hrAreasDestination = 4;

/// A page's name in the person's language.
PlaceLabel hrLabel(Msg m) => PlaceLabel((context) => context.t(m));

/// A page named by what it holds (a person's name).
PlaceLabel hrNamed(String name) => PlaceLabel((_) => name);

/// The areas All areas lists, with their addresses.
const hrAreas = <(Msg, String)>[
  (HrCompliance.tasks, '/tasks'),
  (HrCalendar.title, '/calendar'),
  (HrCompliance.notifications, '/notifications'),
  (HrCommon.workflows, '/workflows'),
  (HrCommon.hiring, '/hiring'),
  (HrCommon.wellbeing, '/wellbeing'),
  (HrCommon.messages, '/messages'),
  (HrCommon.documents, '/documents'),
  (HrCommon.knowledge, '/knowledge'),
  (HrCommon.policies, '/policies'),
  (HrCommon.compensation, '/compensation'),
  (HrCommon.compliance, '/compliance'),
  (HrCommon.analytics, '/analytics'),
];

/// The address of an area, by its name.
String hrAreaPath(Msg area) => hrAreas.firstWhere((a) => a.$1 == area).$2;

/// The settings and the pages they open.
abstract final class HrSettingsPaths {
  static const settings = '/settings';
  static const organization = '/settings/organization';
  static const memory = '/settings/memory';
  static const export = '/settings/export';
  static const help = '/settings/help';
  static const models = '/settings/models';
  static const team = '/settings/team';
  static const billing = '/settings/billing';
  static const close = '/settings/close';
  static const library = '/documents/library';
}

/// An area's page.
Widget hrAreaPage(String path, Workspace w) => switch (path) {
  '/tasks' => TasksScreen(workspace: w),
  '/calendar' => CalendarScreen(workspace: w),
  '/notifications' => NotificationsScreen(workspace: w),
  '/workflows' => WorkflowsScreen(workspace: w),
  '/hiring' => HiringScreen(workspace: w),
  '/wellbeing' => RecordsScreen(workspace: w, kind: 'wellbeing'),
  '/messages' => RecordsScreen(workspace: w, kind: 'communication'),
  '/documents' => DocumentsScreen(workspace: w),
  HrSettingsPaths.library => DocumentsScreen(workspace: w, library: true),
  '/knowledge' => KnowledgeScreen(workspace: w),
  '/policies' => PoliciesScreen(workspace: w),
  '/compensation' => RecordsScreen(workspace: w, kind: 'compensation'),
  '/compliance' => ComplianceScreen(workspace: w),
  '/analytics' => AnalyticsScreen(workspace: w),
  _ => throw ArgumentError.value(path, 'path', 'no area'),
};

/// An area's page, with its address.
Route<void> hrAreaRoute(Msg area, Workspace w) {
  final path = hrAreaPath(area);
  return placeRoute(path: path, label: hrLabel(area), builder: (_) => hrAreaPage(path, w));
}

/// Opens an area on the current destination's stack.
Future<void> openArea(BuildContext context, Msg area, Workspace w) =>
    Navigator.of(context).push(hrAreaRoute(area, w));

/// A person's page. [instant] when it replaces another beside the list.
Route<void> personRoute(Workspace w, HrPerson p, {bool instant = false}) => placeRoute(
  path: '/people/${Uri.encodeComponent(p.id)}',
  label: hrNamed(p.name),
  instant: instant,
  builder: (_) => PersonForm(workspace: w, person: p),
);

/// A case's page.
Route<void> caseRoute(Workspace w, HrCase c, {bool instant = false}) => placeRoute(
  path: '/cases/${Uri.encodeComponent(c.id)}',
  label: hrNamed(c.title),
  instant: instant,
  builder: (_) => CaseScreen(workspace: w, caseId: c.id),
);

/// A template's questions and preview.
Route<void> templateRoute(Workspace w, HrTemplateSummary x) => placeRoute(
  path: '${HrSettingsPaths.library}/${Uri.encodeComponent(x.tid)}',
  label: hrNamed(x.name),
  builder: (_) => GenerateScreen(workspace: w, template: x),
);

/// A document's page.
Route<void> documentRoute(Workspace w, String id, String title) => placeRoute(
  path: '/documents/${Uri.encodeComponent(id)}',
  label: hrNamed(title),
  builder: (_) => DocumentScreen(workspace: w, id: id),
);

/// The settings: language, theme, sensory and access, the organization and
/// the Advisor.
Route<void> settingsRoute(Prefs prefs, Workspace w) => placeRoute(
  path: HrSettingsPaths.settings,
  label: hrLabel(HrCommon.settings),
  builder: (_) => SettingsScreen(prefs: prefs, workspace: w),
);

/// A settings page, by its address.
Route<void>? settingsPageRoute(String path, Workspace w) {
  final (Msg, Widget Function())? page = switch (path) {
    HrSettingsPaths.organization => (
      HrSettings.organization,
      () => OrganizationScreen(workspace: w),
    ),
    HrSettingsPaths.memory => (HrCare.memory, () => MemoryScreen(workspace: w)),
    HrSettingsPaths.export => (HrCare.export, () => ExportScreen(workspace: w)),
    HrSettingsPaths.help => (HrCare.help, () => HelpScreen(workspace: w)),
    HrSettingsPaths.models => (HrModels.title, () => ModelsScreen(core: w.core)),
    HrSettingsPaths.team => (HrSettings.team, () => TeamScreen(workspace: w)),
    HrSettingsPaths.billing => (HrSettings.billing, () => BillingScreen(workspace: w)),
    HrSettingsPaths.close => (HrClose.link, () => CloseOrganizationScreen(workspace: w)),
    _ => null,
  };
  if (page == null) return null;
  return placeRoute(path: path, label: hrLabel(page.$1), builder: (_) => page.$2());
}

/// Where an address lives when no stack holds it: a link, a reload, the
/// browser's Forward. An unknown address, or a record no longer there,
/// leaves the person where they are.
PlaceTarget? hrPlace(
  Uri uri, {
  required Workspace workspace,
  required Prefs prefs,
  required String lang,
}) {
  final path = uri.path;
  final segments = uri.pathSegments;
  for (final (area, areaPath) in hrAreas) {
    if (path == areaPath) return PlaceTarget(hrAreasDestination, [hrAreaRoute(area, workspace)]);
  }
  if (path == HrSettingsPaths.library) {
    return PlaceTarget(hrAreasDestination, [
      placeRoute(
        path: path,
        label: hrLabel(HrCommon.documents),
        builder: (_) => hrAreaPage(path, workspace),
      ),
    ]);
  }
  if (path == HrSettingsPaths.settings) {
    return PlaceTarget(hrAreasDestination, [settingsRoute(prefs, workspace)]);
  }
  if (segments.length == 2 && segments.first == 'settings') {
    final page = settingsPageRoute(path, workspace);
    if (page == null) return null;
    return PlaceTarget(hrAreasDestination, [settingsRoute(prefs, workspace), page]);
  }
  if (segments.length == 2 && segments.first == 'people') {
    final p = workspace.person(segments.last);
    return p == null ? null : PlaceTarget(2, [personRoute(workspace, p)]);
  }
  if (segments.length == 2 && segments.first == 'cases') {
    final c = workspace.cases.where((c) => c.id == segments.last).firstOrNull;
    return c == null ? null : PlaceTarget(3, [caseRoute(workspace, c)]);
  }
  if (segments.length == 3 && segments[0] == 'documents' && segments[1] == 'library') {
    final x = workspace.core
        .templates(lang, workspace.headcount, false)
        .where((t) => t.tid == segments[2])
        .firstOrNull;
    if (x == null) return null;
    return PlaceTarget(hrAreasDestination, [
      hrAreaRoute(HrCommon.documents, workspace),
      templateRoute(workspace, x),
    ]);
  }
  if (segments.length == 2 && segments.first == 'documents') {
    final d = workspace.documents.where((d) => d.id == segments.last).firstOrNull;
    if (d == null) return null;
    return PlaceTarget(hrAreasDestination, [
      hrAreaRoute(HrCommon.documents, workspace),
      documentRoute(workspace, d.id, d.title),
    ]);
  }
  return null;
}
