// People and cases (ADR-0020): lists read from the device's copy, forms
// that save through the core (its rules refuse what is wrong, by code), and
// a case's notes. Writers (owner, admin) see the add and edit controls;
// everyone else reads, and is told why. A case is about a person: its page
// carries the care edge and a reminder to write with them in mind.

import 'package:dutiva_design/date_input.dart';
import 'package:dutiva_design/frame.dart';
import 'package:dutiva_design/hr.dart';
import 'package:dutiva_l10n/dutiva_l10n.dart';
import 'package:dutiva_l10n/hr.dart';
import 'package:material_ui/material_ui.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import 'adaptive.dart';
import 'core_port.dart';
import 'hr_places.dart';
import 'screens.dart';
import 'sections.dart';
import 'more_records.dart' show PersonRecords;
import 'sign_in.dart' show FormError;
import 'workspace.dart';

const _jurisdictions = [
  'Ontario',
  'Quebec',
  'British Columbia',
  'Alberta',
  'Federal',
  'Remote Federal',
];

Msg _jurisdictionName(String j) => switch (j) {
  'Quebec' => const Msg('Québec', 'Québec'),
  'British Columbia' => const Msg('British Columbia', 'Colombie-Britannique'),
  'Alberta' => const Msg('Alberta', 'Alberta'),
  'Federal' => const Msg('Federal', 'Fédéral'),
  'Remote Federal' => const Msg('Federal, remote', 'Fédéral, à distance'),
  _ => const Msg('Ontario', 'Ontario'),
};

Msg _personStatus(String s) => switch (s) {
  'on_leave' => HrRecords.onLeave,
  'terminated' => HrRecords.terminated,
  _ => HrRecords.active,
};

Msg _employmentName(String t) => switch (t) {
  'part_time' => HrRecords.partTime,
  'contract' => HrRecords.contract,
  'intern' => HrRecords.intern,
  _ => HrRecords.fullTime,
};

Msg _caseType(String t) => switch (t) {
  'Termination' => HrRecords.termination,
  'Accommodation' => HrRecords.accommodation,
  'Onboarding' => HrRecords.onboarding,
  _ => HrRecords.performance,
};

Msg _caseStatus(String s) => switch (s) {
  'in_review' => HrRecords.caseInReview,
  'resolved' => HrRecords.caseResolved,
  _ => HrRecords.caseOpen,
};

/// The server's refusal code (Postgres or PostgREST) as a reason a person
/// can act on; the code itself is never shown.
Msg refusalWords(String code) => switch (code) {
  '42501' || 'PGRST301' || 'not_allowed' => HrAccess.refusedRole,
  '23505' || 'duplicate' => HrAccess.refusedExists,
  '23503' || 'not_found' => HrAccess.refusedMissing,
  '23502' ||
  '23514' ||
  '22P02' ||
  '22007' ||
  '22008' ||
  '22001' ||
  'PGRST204' => HrAccess.refusedInvalid,
  _ => HrAccess.refusedOther,
};

/// Runs one explicit conflict resolution through the workspace; a refusal is
/// said plainly instead of disappearing into the row.
Future<bool> resolveConflict(
  BuildContext context,
  Workspace workspace,
  String kind,
  String id, {
  required bool useServer,
}) async {
  final messenger = ScaffoldMessenger.of(context);
  final words = context.t;
  try {
    await workspace.resolveConflict(kind, id, useServer: useServer);
    Feel.commit();
    return true;
  } on Failure catch (f) {
    messenger
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(words(ruleMessage(f)))));
    return false;
  }
}

/// Asks before a conflict resolution; true when confirmed.
Future<bool> confirmResolution(BuildContext context, Msg title, Msg body, Msg yes) async =>
    await showAdaptiveDialog<bool>(
      context: context,
      animationStyle: motionStyle(context),
      builder: (c) => AlertDialog.adaptive(
        title: Text(c.t(title)),
        content: Text(c.t(body)),
        actions: [
          TextButton(
            key: const ValueKey('confirm-cancel'),
            onPressed: () => Navigator.of(c).pop(false),
            child: Text(c.t(HrAccess.cancel)),
          ),
          TextButton(
            key: const ValueKey('confirm-yes'),
            style: TextButton.styleFrom(foregroundColor: DutivaTokens.of(c).neg),
            onPressed: () => Navigator.of(c).pop(true),
            child: Text(c.t(yes)),
          ),
        ],
      ),
    ) ==
    true;

/// "Waiting to sync", the server's refusal, or an explicit choice when the
/// server has a newer version of the record.
class SyncLine extends StatelessWidget {
  const SyncLine({
    super.key,
    required this.pending,
    this.error,
    this.workspace,
    this.kind,
    this.id,
    this.onUseServer,
    this.onTryDevice,
    this.useServerKey = const ValueKey('use-server-row'),
    this.tryDeviceKey = const ValueKey('try-device-change'),
  });
  final bool pending;
  final String? error;
  final Workspace? workspace;
  final String? kind;
  final String? id;
  final Future<void> Function()? onUseServer;
  final Future<void> Function()? onTryDevice;
  final Key useServerKey;
  final Key tryDeviceKey;

  @override
  Widget build(BuildContext context) {
    final t = DutivaTokens.of(context);
    final w = workspace;
    final k = kind;
    final rowId = id;
    final useServer =
        onUseServer ??
        (w != null && k != null && rowId != null
            ? () => resolveConflict(context, w, k, rowId, useServer: true)
            : null);
    final tryDevice =
        onTryDevice ??
        (w != null && k != null && rowId != null
            ? () => resolveConflict(context, w, k, rowId, useServer: false)
            : null);
    if (error != null) {
      final conflicted =
          (error == 'sync_conflict' || error == 'key_conflict') &&
          useServer != null &&
          tryDevice != null;
      if (conflicted) {
        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(context.t(HrAccess.conflict), style: TextStyle(color: t.neg)),
            Wrap(
              spacing: Space.sm,
              runSpacing: Space.xs,
              children: [
                TextButton(
                  key: useServerKey,
                  onPressed: () async {
                    if (!await confirmResolution(
                      context,
                      HrAccess.useServerVersion,
                      HrAccess.useServerVersionBody,
                      HrAccess.useServerVersion,
                    )) {
                      return;
                    }
                    if (!context.mounted) return;
                    await useServer();
                  },
                  child: Text(context.t(HrAccess.useServerVersion)),
                ),
                TextButton(
                  key: tryDeviceKey,
                  onPressed: () async {
                    if (!await confirmResolution(
                      context,
                      HrAccess.tryDeviceChange,
                      HrAccess.tryDeviceChangeBody,
                      HrAccess.tryDeviceChange,
                    )) {
                      return;
                    }
                    if (!context.mounted) return;
                    await tryDevice();
                  },
                  child: Text(context.t(HrAccess.tryDeviceChange)),
                ),
              ],
            ),
          ],
        );
      }
      return Text(
        context.tf(HrAccess.refused, {'reason': context.t(refusalWords(error!))}),
        style: TextStyle(color: t.neg),
      );
    }
    if (!pending) return const SizedBox.shrink();
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Icon(LucideIcons.cloudUpload, size: 14, color: t.text3),
        const SizedBox(width: Space.xs),
        Flexible(
          child: Text(context.t(HrAccess.pending), style: TextStyle(color: t.text3, fontSize: 13)),
        ),
      ],
    );
  }
}

/// A date typed (`YYYY-MM-DD`) or picked from the platform's calendar,
/// read back in words under the field; kept as `YYYY-MM-DD`, which the core
/// checks (the shared [DateInput]).
class DateField extends StatelessWidget {
  const DateField({
    super.key,
    required this.label,
    required this.value,
    required this.onChanged,
    this.enabled = true,
  });

  final Msg label;
  final String? value;
  final ValueChanged<String?> onChanged;
  final bool enabled;

  @override
  Widget build(BuildContext context) => DateInput(
    label: context.t(label),
    value: value,
    onChanged: onChanged,
    enabled: enabled,
    readable: (iso) => formatDay(iso, french: context.isFrench),
    text: DateInputText(
      hint: context.t(FrameText.dateHint),
      pick: context.t(FrameText.datePick),
      clear: context.t(FrameText.dateClear),
      invalid: context.t(FrameText.dateInvalid),
    ),
  );
}

/// A form's fields two across where there is room (a laptop), one under
/// the other on a phone.
class FieldGrid extends StatelessWidget {
  const FieldGrid({super.key, required this.children});
  final List<Widget> children;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, box) {
      final padded = [
        for (final c in children)
          Padding(
            padding: const EdgeInsets.only(bottom: Space.md),
            child: c,
          ),
      ];
      if (box.maxWidth < 640) {
        return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: padded);
      }
      final width = (box.maxWidth - Space.md) / 2;
      return Wrap(
        spacing: Space.md,
        children: [for (final c in padded) SizedBox(width: width, child: c)],
      );
    },
  );
}

/// A form's Save, kept in view under the page on a wide window, with a way
/// to drop changes once there are some.
class SaveBar extends StatelessWidget {
  const SaveBar({super.key, required this.saveKey, required this.onSave, this.onDiscard});

  final Key saveKey;
  final VoidCallback? onSave;

  /// Shown once something changed.
  final VoidCallback? onDiscard;

  @override
  Widget build(BuildContext context) => Row(
    mainAxisAlignment: MainAxisAlignment.end,
    children: [
      if (onDiscard != null)
        TextButton(onPressed: onDiscard, child: Text(context.t(HrCommon.discard))),
      const SizedBox(width: Space.sm),
      FilledButton(key: saveKey, onPressed: onSave, child: Text(context.t(HrAccess.save))),
    ],
  );
}

/// A choice among the server's words, shown in the member's language.
class ChoiceField extends StatelessWidget {
  const ChoiceField({
    super.key,
    required this.label,
    required this.value,
    required this.options,
    required this.name,
    required this.onChanged,
    this.enabled = true,
  });

  final Msg label;
  final String? value;
  final List<String?> options;
  final Msg Function(String? v) name;
  final ValueChanged<String?> onChanged;
  final bool enabled;

  @override
  Widget build(BuildContext context) => DropdownButtonFormField<String?>(
    initialValue: value,
    // Long labels (French ones) fit a phone's width instead of overflowing.
    isExpanded: true,
    decoration: InputDecoration(labelText: context.t(label)),
    items: [for (final o in options) DropdownMenuItem(value: o, child: Text(context.t(name(o))))],
    onChanged: enabled ? onChanged : null,
  );
}

// ------------------------------------------------------------------ people

/// The people, with a search: the People page on a phone; on a window wide
/// enough, the list beside the person open ([selected]).
class PeoplePane extends StatefulWidget {
  const PeoplePane({
    super.key,
    required this.workspace,
    required this.onOpen,
    this.selected,
    this.header = const [],
    this.scrolls = false,
  });

  final Workspace workspace;
  final ValueChanged<HrPerson> onOpen;
  final String? selected;

  /// Above the list: the page's title and the add button.
  final List<Widget> header;

  /// A pane of its own (it scrolls), not part of a page.
  final bool scrolls;

  @override
  State<PeoplePane> createState() => _PeoplePaneState();
}

class _PeoplePaneState extends State<PeoplePane> {
  String _query = '';

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: widget.workspace,
    builder: (context, _) {
      final w = widget.workspace;
      final t = DutivaTokens.of(context);
      final shown = w.people
          .where((p) => p.name.toLowerCase().contains(_query.toLowerCase()))
          .toList();
      final count = w.people.length;
      final children = <Widget>[
        ...widget.header,
        if (count == 0)
          HrCard(children: [Quiet(context.t(HrCommon.peopleEmpty))])
        else ...[
          TextField(
            decoration: InputDecoration(
              prefixIcon: const Icon(LucideIcons.search),
              labelText: context.t(HrRecords.search),
            ),
            onChanged: (q) => setState(() => _query = q),
          ),
          const SizedBox(height: Space.sm),
          Quiet(
            context.tf(plural(count, HrRecords.peopleCount, HrRecords.peopleCountOther), {
              'n': '$count',
            }),
          ),
          const SizedBox(height: Space.sm),
          HrCard(
            children: [
              Builder(
                builder: (context) {
                  Widget row(HrPerson p) => ListTile(
                    // Beside a detail, the chosen row stands out on its own wash.
                    contentPadding: EdgeInsets.symmetric(horizontal: widget.scrolls ? Space.sm : 0),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(Radii.control),
                    ),
                    selected: p.id == widget.selected,
                    selectedColor: t.text1,
                    selectedTileColor: t.signalSoft,
                    title: Text(p.name),
                    subtitle: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          [
                            if (p.title != null) p.title!,
                            context.t(_personStatus(p.status)),
                          ].join(' · '),
                          style: TextStyle(color: t.text2),
                        ),
                        SyncLine(
                          pending: p.pendingSync,
                          error: p.syncError,
                          workspace: w,
                          kind: 'person',
                          id: p.id,
                        ),
                      ],
                    ),
                    trailing: Icon(LucideIcons.chevronRight, color: t.text3),
                    onTap: () => widget.onOpen(p),
                  );
                  final active = [
                    for (final p in shown)
                      if (p.status != 'terminated') p,
                  ];
                  final former = [
                    for (final p in shown)
                      if (p.status == 'terminated') p,
                  ];
                  Widget capped(List<HrPerson> people, String key) => CappedList(
                    count: people.length,
                    cap: 3,
                    toggleKey: key,
                    row: (i) => row(people[i]),
                    showAllLabel: () => context.tf(HrCommon.showAll, {'n': '${people.length}'}),
                    showFewerLabel: context.t(HrCommon.showFewer),
                  );
                  return Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      if (active.isNotEmpty) ...[
                        SectionLabel(context.t(HrCommon.active)),
                        capped(active, 'people-active-cap'),
                      ],
                      if (former.isNotEmpty)
                        Disclosure(
                          title: context.t(HrCommon.former),
                          count: former.length,
                          toggleKey: 'people-former',
                          child: capped(former, 'people-former-cap'),
                        ),
                    ],
                  );
                },
              ),
            ],
          ),
        ],
      ];
      if (!widget.scrolls) {
        return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: children);
      }
      return ListView(primary: false, padding: const EdgeInsets.all(Space.lg), children: children);
    },
  );
}

class PeopleScreen extends StatelessWidget {
  const PeopleScreen({super.key, required this.workspace});
  final Workspace workspace;

  List<Widget> _header(BuildContext context, {bool heading = false}) => [
    if (heading) ...[HrHeading(context.t(HrCommon.peopleTitle)), const SizedBox(height: Space.md)],
    if (workspace.writes)
      Align(
        alignment: Alignment.centerLeft,
        child: FilledButton.icon(
          key: const ValueKey('add-person'),
          onPressed: () =>
              Navigator.of(context)
                  .push(MaterialPageRoute<void>(builder: (_) => PersonForm(workspace: workspace))),
          icon: const Icon(LucideIcons.userPlus),
          label: Text(context.t(HrRecords.addPerson)),
        ),
      )
    else
      Quiet(context.t(HrAccess.readOnly)),
    const SizedBox(height: Space.md),
  ];

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: workspace,
    builder: (context, _) {
      // A person opens beside the list, without a slide, on a wide window.
      if (showsTwoPanes(context)) {
        return DutivaPage(
          appBar: false,
          width: PageWidth.working,
          body: TwoPanes(
            list: PeoplePane(
              workspace: workspace,
              scrolls: true,
              header: _header(context, heading: true),
              onOpen: (p) => Navigator.of(context).push(personRoute(workspace, p, instant: true)),
            ),
            detail: _Pick(HrCommon.pickPerson),
          ),
        );
      }
      return HrPage(
        title: context.t(HrCommon.peopleTitle),
        children: [
          ..._header(context),
          PeoplePane(
            workspace: workspace,
            onOpen: (p) => Navigator.of(context).push(personRoute(workspace, p)),
          ),
        ],
      );
    },
  );
}

/// The side a list's choice opens in, before anything is chosen.
class _Pick extends StatelessWidget {
  const _Pick(this.words);
  final Msg words;

  @override
  Widget build(BuildContext context) => Center(
    child: Padding(padding: const EdgeInsets.all(Space.xl), child: Quiet(context.t(words))),
  );
}

class PersonForm extends StatefulWidget {
  const PersonForm({super.key, required this.workspace, this.person});
  final Workspace workspace;
  final HrPerson? person;

  @override
  State<PersonForm> createState() => _PersonFormState();
}

class _PersonFormState extends State<PersonForm> {
  late final _name = TextEditingController(text: widget.person?.name);
  late final _title = TextEditingController(text: widget.person?.title);
  late final _email = TextEditingController(text: widget.person?.email);
  late final _phone = TextEditingController(text: widget.person?.phone);
  late final _department = TextEditingController(text: widget.person?.department);
  late String? _employment = widget.person?.employmentType;
  late String _jurisdiction = widget.person?.jurisdiction ?? 'Ontario';
  late String _status = widget.person?.status ?? 'active';
  late String? _start = widget.person?.startDate;
  late String? _probation = widget.person?.probationEndDate;
  late String? _end = widget.person?.terminationDate;
  late String? _manager = widget.person?.managerId;
  // Who may manage this person, from the core; null until read.
  List<HrPerson>? _managers;
  Msg? _error;

  /// What the form held when it opened, or when it last saved.
  late HrPerson? _kept = widget.person;

  /// Bumped to draw the fields again from [_kept] (Discard).
  int _round = 0;

  @override
  void initState() {
    super.initState();
    for (final c in _controllers) {
      c.addListener(_changed);
    }
    widget.workspace.core
        .managerChoices(widget.person?.id ?? '')
        .then((m) {
          if (mounted) setState(() => _managers = m);
        })
        .catchError((Object _) {
          if (mounted) setState(() => _managers = const []);
        });
  }

  List<TextEditingController> get _controllers => [_name, _title, _email, _phone, _department];

  void _changed() => setState(() {});

  /// The manager's name: a choice, or anyone on the team (one no longer
  /// offered, kept as it is).
  Msg _managerName(String? id) {
    if (id == null) return HrRecords.managerUnset;
    final all = [...?_managers, ...widget.workspace.people];
    final name = all.where((p) => p.id == id).firstOrNull?.name ?? '—';
    return Msg(name, name);
  }

  bool _busy = false;

  @override
  void dispose() {
    for (final c in _controllers) {
      c.dispose();
    }
    super.dispose();
  }

  String? _text(TextEditingController c) => c.text.trim().isEmpty ? null : c.text.trim();

  HrPerson _draft() {
    final p = widget.person;
    return HrPerson(
      id: p?.id ?? '',
      name: _name.text,
      title: _text(_title),
      email: _text(_email),
      phone: _text(_phone),
      department: _text(_department),
      employmentType: _employment,
      jurisdiction: _jurisdiction,
      startDate: _start,
      probationEndDate: _probation,
      terminationDate: _end,
      status: _status,
      managerId: _manager,
      createdAt: p?.createdAt,
      pendingSync: false,
    );
  }

  /// Something differs from what was kept.
  bool get _dirty {
    final k = _kept;
    final d = _draft();
    if (k == null) return true;
    return d.name != k.name ||
        d.title != k.title ||
        d.email != k.email ||
        d.phone != k.phone ||
        d.department != k.department ||
        d.employmentType != k.employmentType ||
        d.jurisdiction != k.jurisdiction ||
        d.startDate != k.startDate ||
        d.probationEndDate != k.probationEndDate ||
        d.terminationDate != k.terminationDate ||
        d.status != k.status ||
        d.managerId != k.managerId;
  }

  void _discard() {
    final k = _kept;
    if (k == null) return;
    setState(() {
      _name.text = k.name;
      _title.text = k.title ?? '';
      _email.text = k.email ?? '';
      _phone.text = k.phone ?? '';
      _department.text = k.department ?? '';
      _employment = k.employmentType;
      _jurisdiction = k.jurisdiction;
      _status = k.status;
      _start = k.startDate;
      _probation = k.probationEndDate;
      _end = k.terminationDate;
      _manager = k.managerId;
      _error = null;
      _round++;
    });
  }

  /// On a wide window a person's page stays open after a save (the list
  /// is beside it); on a phone the save goes back to the list.
  bool get _stays => widget.person != null && isWideWindow(context);

  Future<void> _save() async {
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final draft = _draft();
      await widget.workspace.savePerson(draft);
      Feel.commit();
      if (!mounted) return;
      if (_stays) {
        setState(() => _kept = draft);
        ScaffoldMessenger.maybeOf(context)
            ?.showSnackBar(SnackBar(content: Text(context.t(HrCommon.saved))));
      } else {
        Navigator.of(context).pop();
      }
    } on Failure catch (f) {
      if (mounted) setState(() => _error = ruleMessage(f));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final writes = widget.workspace.writes;
    final p = widget.person;
    final wide = isWideWindow(context);
    Widget field(Msg label, TextEditingController c, {TextInputType? type, Key? key}) => TextField(
      key: key,
      controller: c,
      enabled: writes,
      keyboardType: type,
      decoration: InputDecoration(labelText: context.t(label)),
    );
    final fields = KeyedSubtree(
      key: ValueKey(_round),
      child: FieldGrid(
        children: [
          field(HrRecords.name, _name, key: const ValueKey('person-name')),
          field(HrRecords.jobTitle, _title),
          field(HrRecords.email, _email, type: TextInputType.emailAddress),
          field(HrRecords.phone, _phone, type: TextInputType.phone),
          field(HrRecords.department, _department),
          ChoiceField(
            label: HrRecords.employmentType,
            value: _employment,
            options: const [null, 'full_time', 'part_time', 'contract', 'intern'],
            name: (v) => v == null ? const Msg('—', '—') : _employmentName(v),
            onChanged: (v) => setState(() => _employment = v),
            enabled: writes,
          ),
          ChoiceField(
            label: HrRecords.jurisdiction,
            value: _jurisdiction,
            options: _jurisdictions,
            name: (v) => _jurisdictionName(v!),
            onChanged: (v) => setState(() => _jurisdiction = v!),
            enabled: writes,
          ),
          ChoiceField(
            label: HrRecords.status,
            value: _status,
            options: const ['active', 'on_leave', 'terminated'],
            name: (v) => _personStatus(v!),
            onChanged: (v) => setState(() => _status = v!),
            enabled: writes,
          ),
          DateField(
            label: HrRecords.startDate,
            value: _start,
            onChanged: (v) => setState(() => _start = v),
            enabled: writes,
          ),
          DateField(
            label: HrRecords.probationEnd,
            value: _probation,
            onChanged: (v) => setState(() => _probation = v),
            enabled: writes,
          ),
          DateField(
            label: HrRecords.terminationDate,
            value: _end,
            onChanged: (v) => setState(() => _end = v),
            enabled: writes,
          ),
          if (_managers case final managers?)
            ChoiceField(
              key: const ValueKey('person-manager'),
              label: HrRecords.manager,
              value: _manager,
              options: [
                null,
                for (final m in managers) m.id,
                if (_manager != null && !managers.any((m) => m.id == _manager)) _manager,
              ],
              name: _managerName,
              onChanged: (v) => setState(() => _manager = v),
              enabled: writes,
            ),
        ],
      ),
    );
    final form = <Widget>[
      if (p != null) ...[
        SyncLine(
          pending: p.pendingSync,
          error: p.syncError,
          workspace: widget.workspace,
          kind: 'person',
          id: p.id,
          onUseServer: () async {
            if (await resolveConflict(context, widget.workspace, 'person', p.id, useServer: true) &&
                context.mounted) {
              Navigator.of(context).pop();
            }
          },
          onTryDevice: () async {
            if (await resolveConflict(
                  context,
                  widget.workspace,
                  'person',
                  p.id,
                  useServer: false,
                ) &&
                context.mounted) {
              Navigator.of(context).pop();
            }
          },
        ),
        PersonRecords(workspace: widget.workspace, personId: p.id),
      ],
      if (!writes) Quiet(context.t(HrAccess.readOnly)),
      const SizedBox(height: Space.sm),
      fields,
      if (_error != null) FormError(context.t(_error!)),
      // On a phone, Save closes the form, as before.
      if (writes && !wide) ...[
        const SizedBox(height: Space.lg),
        FilledButton(
          key: const ValueKey('save-person'),
          onPressed: _busy ? null : _save,
          child: Text(context.t(HrAccess.save)),
        ),
      ],
    ];
    // On a wide window, Save stays in view under the form.
    final footer = writes && wide
        ? SaveBar(
            saveKey: const ValueKey('save-person'),
            onSave: _busy ? null : _save,
            onDiscard: p != null && _dirty ? _discard : null,
          )
        : null;
    final title = p?.name ?? context.t(HrRecords.addPerson);
    if (p != null && showsTwoPanes(context)) {
      return DutivaPage(
        title: title,
        width: PageWidth.working,
        footer: footer,
        body: TwoPanes(
          list: PeoplePane(
            workspace: widget.workspace,
            scrolls: true,
            selected: p.id,
            onOpen: (other) {
              if (other.id == p.id) return;
              Navigator.of(context)
                  .pushReplacement(personRoute(widget.workspace, other, instant: true));
            },
          ),
          detail: SelectionArea(
            child: ListView(
              primary: true,
              keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
              padding: const EdgeInsets.all(Space.lg),
              children: form,
            ),
          ),
        ),
      );
    }
    return DutivaPage(
      title: title,
      footer: footer,
      padding: const EdgeInsets.all(Space.lg),
      children: form,
    );
  }
}

// ------------------------------------------------------------------- cases

/// The cases: the Cases page on a phone; on a window wide enough, the list
/// beside the case open ([selected]).
class CasesPane extends StatelessWidget {
  const CasesPane({
    super.key,
    required this.workspace,
    required this.onOpen,
    this.selected,
    this.header = const [],
    this.scrolls = false,
  });

  final Workspace workspace;
  final ValueChanged<HrCase> onOpen;
  final String? selected;
  final List<Widget> header;
  final bool scrolls;

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: workspace,
    builder: (context, _) {
      final t = DutivaTokens.of(context);
      final open = workspace.cases.where((c) => c.status != 'resolved').length;
      final fr = context.isFrench;
      final children = <Widget>[
        ...header,
        if (workspace.cases.isEmpty)
          HrCard(children: [Quiet(context.t(HrCommon.casesEmpty))])
        else ...[
          Quiet(
            context.tf(plural(open, HrRecords.openCount, HrRecords.openCountOther), {'n': '$open'}),
          ),
          const SizedBox(height: Space.sm),
          HrCard(
            children: [
              Builder(
                builder: (context) {
                  Widget row(HrCase c) => ListTile(
                    // Beside a detail, the chosen row stands out on its own wash.
                    contentPadding: EdgeInsets.symmetric(horizontal: scrolls ? Space.sm : 0),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(Radii.control),
                    ),
                    selected: c.id == selected,
                    selectedColor: t.text1,
                    selectedTileColor: t.signalSoft,
                    title: Text(c.title),
                    subtitle: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          [
                            context.t(_caseType(c.caseType)),
                            context.t(_caseStatus(c.status)),
                            if (workspace.person(c.employeeId) case final p?) p.name,
                            if (c.dueDate != null)
                              '${context.t(HrRecords.dueDate)} ${formatDay(c.dueDate!, french: fr)}',
                          ].join(' · '),
                          style: TextStyle(color: t.text2),
                        ),
                        SyncLine(
                          pending: c.pendingSync,
                          error: c.syncError,
                          workspace: workspace,
                          kind: 'case',
                          id: c.id,
                        ),
                      ],
                    ),
                    trailing: Icon(LucideIcons.chevronRight, color: t.text3),
                    onTap: () => onOpen(c),
                  );
                  final active = [
                    for (final c in workspace.cases)
                      if (c.status != 'resolved') c,
                  ];
                  final resolved = [
                    for (final c in workspace.cases)
                      if (c.status == 'resolved') c,
                  ];
                  Widget capped(List<HrCase> cases, String key) => CappedList(
                    count: cases.length,
                    cap: 3,
                    toggleKey: key,
                    row: (i) => row(cases[i]),
                    showAllLabel: () => context.tf(HrCommon.showAll, {'n': '${cases.length}'}),
                    showFewerLabel: context.t(HrCommon.showFewer),
                  );
                  return Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      if (active.isNotEmpty) ...[
                        SectionLabel(context.t(HrCommon.openNow)),
                        capped(active, 'cases-open-cap'),
                      ],
                      if (resolved.isNotEmpty)
                        Disclosure(
                          title: context.t(HrRecords.caseResolved),
                          count: resolved.length,
                          toggleKey: 'cases-resolved',
                          child: capped(resolved, 'cases-resolved-cap'),
                        ),
                    ],
                  );
                },
              ),
            ],
          ),
        ],
      ];
      if (!scrolls) {
        return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: children);
      }
      return ListView(primary: false, padding: const EdgeInsets.all(Space.lg), children: children);
    },
  );
}

class CasesScreen extends StatelessWidget {
  const CasesScreen({super.key, required this.workspace});
  final Workspace workspace;

  List<Widget> _header(BuildContext context, {bool heading = false}) => [
    if (heading) ...[HrHeading(context.t(HrCommon.casesTitle)), const SizedBox(height: Space.md)],
    if (workspace.writes)
      Align(
        alignment: Alignment.centerLeft,
        child: FilledButton.icon(
          key: const ValueKey('open-case'),
          onPressed: () =>
              Navigator.of(context)
                  .push(MaterialPageRoute<void>(builder: (_) => CaseForm(workspace: workspace))),
          icon: const Icon(LucideIcons.folderPlus),
          label: Text(context.t(HrRecords.openCase)),
        ),
      )
    else
      Quiet(context.t(HrAccess.readOnly)),
    const SizedBox(height: Space.md),
  ];

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: workspace,
    builder: (context, _) {
      if (showsTwoPanes(context)) {
        return DutivaPage(
          appBar: false,
          width: PageWidth.working,
          body: TwoPanes(
            list: CasesPane(
              workspace: workspace,
              scrolls: true,
              header: _header(context, heading: true),
              onOpen: (c) => Navigator.of(context).push(caseRoute(workspace, c, instant: true)),
            ),
            detail: _Pick(HrCommon.pickCase),
          ),
        );
      }
      return HrPage(
        title: context.t(HrCommon.casesTitle),
        children: [
          ..._header(context),
          CasesPane(
            workspace: workspace,
            onOpen: (c) => Navigator.of(context).push(caseRoute(workspace, c)),
          ),
        ],
      );
    },
  );
}

class CaseForm extends StatefulWidget {
  const CaseForm({super.key, required this.workspace, this.existing});
  final Workspace workspace;
  final HrCase? existing;

  @override
  State<CaseForm> createState() => _CaseFormState();
}

class _CaseFormState extends State<CaseForm> {
  late final _title = TextEditingController(text: widget.existing?.title);
  late String _type = widget.existing?.caseType ?? 'Performance';
  late String _status = widget.existing?.status ?? 'open';
  late String _jurisdiction = widget.existing?.jurisdiction ?? 'Ontario';
  late String? _person = widget.existing?.employeeId;
  late String? _due = widget.existing?.dueDate;
  Msg? _error;
  bool _busy = false;

  @override
  void dispose() {
    _title.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    setState(() {
      _busy = true;
      _error = null;
    });
    final e = widget.existing;
    try {
      await widget.workspace.saveCase(
        HrCase(
          id: e?.id ?? '',
          title: _title.text,
          caseType: _type,
          employeeId: _person,
          jurisdiction: _jurisdiction,
          status: _status,
          dueDate: _due,
          createdAt: e?.createdAt,
          pendingSync: false,
        ),
      );
      Feel.commit();
      if (mounted) Navigator.of(context).pop();
    } on Failure catch (f) {
      if (mounted) setState(() => _error = ruleMessage(f));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final people = widget.workspace.people;
    final wide = isWideWindow(context);
    return DutivaPage(
      title: widget.existing?.title ?? context.t(HrRecords.openCase),
      padding: const EdgeInsets.all(Space.lg),
      footer: wide
          ? SaveBar(saveKey: const ValueKey('save-case'), onSave: _busy ? null : _save)
          : null,
      children: [
        Quiet(context.t(HrRecords.careNote)),
        const SizedBox(height: Space.md),
        FieldGrid(
          children: [
            TextField(
              key: const ValueKey('case-title'),
              controller: _title,
              decoration: InputDecoration(labelText: context.t(HrRecords.caseTitle)),
            ),
            ChoiceField(
              label: HrRecords.caseType,
              value: _type,
              options: const ['Performance', 'Accommodation', 'Onboarding', 'Termination'],
              name: (v) => _caseType(v!),
              onChanged: (v) => setState(() => _type = v!),
            ),
            ChoiceField(
              label: HrRecords.about,
              value: _person,
              options: [null, for (final p in people) p.id],
              name: (v) => v == null
                  ? HrRecords.nobody
                  : Msg(
                      widget.workspace.person(v)?.name ?? '',
                      widget.workspace.person(v)?.name ?? '',
                    ),
              onChanged: (v) => setState(() => _person = v),
            ),
            ChoiceField(
              label: HrRecords.jurisdiction,
              value: _jurisdiction,
              options: _jurisdictions,
              name: (v) => _jurisdictionName(v!),
              onChanged: (v) => setState(() => _jurisdiction = v!),
            ),
            ChoiceField(
              label: HrRecords.status,
              value: _status,
              options: const ['open', 'in_review', 'resolved'],
              name: (v) => _caseStatus(v!),
              onChanged: (v) => setState(() => _status = v!),
            ),
            DateField(
              label: HrRecords.dueDate,
              value: _due,
              onChanged: (v) => setState(() => _due = v),
            ),
          ],
        ),
        if (_error != null) FormError(context.t(_error!)),
        if (!wide) ...[
          const SizedBox(height: Space.lg),
          FilledButton(
            key: const ValueKey('save-case'),
            onPressed: _busy ? null : _save,
            child: Text(context.t(HrAccess.save)),
          ),
        ],
      ],
    );
  }
}

class CaseScreen extends StatefulWidget {
  const CaseScreen({super.key, required this.workspace, required this.caseId});
  final Workspace workspace;
  final String caseId;

  @override
  State<CaseScreen> createState() => _CaseScreenState();
}

class _CaseScreenState extends State<CaseScreen> {
  final _note = TextEditingController();
  List<HrCaseNote> _notes = const [];
  Msg? _error;

  @override
  void initState() {
    super.initState();
    _reload();
  }

  @override
  void dispose() {
    _note.dispose();
    super.dispose();
  }

  Future<void> _reload() async {
    final notes = await widget.workspace.caseNotes(widget.caseId);
    if (mounted) setState(() => _notes = notes);
  }

  Future<void> _add() async {
    setState(() => _error = null);
    try {
      await widget.workspace.addCaseNote(widget.caseId, _note.text);
      Feel.commit();
      _note.clear();
      await _reload();
    } on Failure catch (f) {
      if (mounted) setState(() => _error = ruleMessage(f));
    }
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: widget.workspace,
    builder: (context, _) {
      final w = widget.workspace;
      final c = w.cases.where((x) => x.id == widget.caseId).firstOrNull;
      final t = DutivaTokens.of(context);
      if (c == null) return const Scaffold();
      final edit = [
        if (w.writes)
          IconButton(
            tooltip: context.t(HrRecords.editPerson),
            icon: const Icon(LucideIcons.pencil),
            onPressed: () => Navigator.of(context).push(
              MaterialPageRoute<void>(
                builder: (_) => CaseForm(workspace: w, existing: c),
              ),
            ),
          ),
      ];
      final page = <Widget>[
        HrCard(
          care: true,
          children: [
            Text(
              [
                context.t(_caseType(c.caseType)),
                context.t(_caseStatus(c.status)),
                context.t(_jurisdictionName(c.jurisdiction)),
              ].join(' · '),
            ),
            if (w.person(c.employeeId) case final p?) ...[
              const SizedBox(height: Space.xs),
              Text('${context.t(HrRecords.about)}: ${p.name}', style: TextStyle(color: t.text2)),
            ],
            if (c.dueDate != null)
              Text(
                '${context.t(HrRecords.dueDate)} ${formatDay(c.dueDate!, french: context.isFrench)}',
                style: TextStyle(color: t.text2),
              ),
            SyncLine(
              pending: c.pendingSync,
              error: c.syncError,
              workspace: w,
              kind: 'case',
              id: c.id,
            ),
          ],
        ),
        HrCard(
          title: context.t(HrRecords.notes),
          children: [
            if (w.writes) ...[
              Quiet(context.t(HrRecords.careNote)),
              const SizedBox(height: Space.sm),
              TextField(
                key: const ValueKey('note'),
                controller: _note,
                minLines: 2,
                maxLines: 6,
                decoration: InputDecoration(
                  labelText: context.t(HrRecords.addNote),
                  hintText: context.t(HrRecords.notePlaceholder),
                ),
              ),
              if (_error != null) FormError(context.t(_error!)),
              const SizedBox(height: Space.sm),
              Align(
                alignment: AlignmentDirectional.centerEnd,
                child: FilledButton(
                  key: const ValueKey('add-note'),
                  onPressed: _add,
                  child: Text(context.t(HrRecords.addNote)),
                ),
              ),
              const SizedBox(height: Space.md),
            ],
            if (_notes.isEmpty)
              Quiet(context.t(HrRecords.noNotes))
            else ...[
              SectionLabel(context.t(HrCommon.newest)),
              CappedList(
                count: _notes.length,
                cap: 3,
                toggleKey: 'case-notes-cap',
                row: (i) {
                  final n = _notes[i];
                  return Padding(
                    padding: const EdgeInsets.only(bottom: Space.md),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(n.body),
                        if (n.createdAt != null)
                          Text(
                            formatDay(n.createdAt!.substring(0, 10), french: context.isFrench),
                            style: TextStyle(color: t.text3, fontSize: 13),
                          ),
                        SyncLine(pending: n.pendingSync, error: n.syncError),
                      ],
                    ),
                  );
                },
                showAllLabel: () => context.tf(HrCommon.showAll, {'n': '${_notes.length}'}),
                showFewerLabel: context.t(HrCommon.showFewer),
              ),
            ],
          ],
        ),
      ];
      if (showsTwoPanes(context)) {
        return DutivaPage(
          title: c.title,
          actions: edit,
          width: PageWidth.working,
          body: TwoPanes(
            list: CasesPane(
              workspace: w,
              scrolls: true,
              selected: c.id,
              onOpen: (other) {
                if (other.id == c.id) return;
                Navigator.of(context).pushReplacement(caseRoute(w, other, instant: true));
              },
            ),
            detail: SelectionArea(
              child: ListView(
                primary: true,
                keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
                padding: const EdgeInsets.all(Space.lg),
                children: page,
              ),
            ),
          ),
        );
      }
      return DutivaPage(
        title: c.title,
        actions: edit,
        padding: const EdgeInsets.all(Space.lg),
        children: page,
      );
    },
  );
}
