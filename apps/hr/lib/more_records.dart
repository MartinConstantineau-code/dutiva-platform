// The rest of HR's records (ADR-0020): one list and one form for every
// kind the core describes with a schema (`hr_more`): a person's notes,
// leaves, onboarding, reviews, expiries and pay; job postings and
// candidates; wellbeing initiatives; the message log. The core checks every
// save against the schema; the app draws what it is told, with labels from
// the catalogue (`HrFields`).

import 'package:dutiva_design/frame.dart';
import 'package:dutiva_design/hr.dart';
import 'package:dutiva_l10n/dutiva_l10n.dart';
import 'package:dutiva_l10n/hr.dart';
import 'package:material_ui/material_ui.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import 'adaptive.dart';
import 'applications.dart';
import 'assessment.dart';
import 'care.dart' show MemoryScreen;
import 'core_port.dart';
import 'records.dart' show ChoiceField, DateField, SaveBar, SyncLine, resolveConflict;
import 'screens.dart';
import 'sections.dart';
import 'sign_in.dart' show FormError;
import 'workspace.dart';

HrRecordSpec? specFor(CorePort core, String kind) =>
    core.recordSpecs().where((s) => s.kind == kind).firstOrNull;

String _value(HrGenericRecord r, String key) =>
    r.values.where((v) => v.key == key).firstOrNull?.value ?? '';

/// A value as the member reads it: a choice's label, money as money, a
/// person's name, yes or no.
String shownValue(BuildContext context, Workspace w, HrRecordSpec spec, HrFieldSpec f, String v) {
  if (v.isEmpty) return '';
  return switch (f.kind) {
    'choice' => context.t(HrFields.label('${spec.kind}.${f.key}.$v')),
    'money' => formatMoney(v, 'CAD', french: context.isFrench),
    'flag' => context.t(v == 'true' ? HrFields.yes : HrFields.no),
    'person' => w.person(v)?.name ?? '',
    'lines' => v.split('\n').join(' · '),
    _ => v,
  };
}

/// One kind's records, for one person when [personId] is given.
class RecordsScreen extends StatefulWidget {
  const RecordsScreen({super.key, required this.workspace, required this.kind, this.personId});
  final Workspace workspace;
  final String kind;
  final String? personId;

  @override
  State<RecordsScreen> createState() => _RecordsScreenState();
}

class _RecordsScreenState extends State<RecordsScreen> {
  List<HrGenericRecord> _records = const [];

  @override
  void initState() {
    super.initState();
    widget.workspace.addListener(_load);
    _load();
  }

  @override
  void dispose() {
    widget.workspace.removeListener(_load);
    super.dispose();
  }

  Future<void> _load() async {
    final r = await widget.workspace.core.records(widget.kind, widget.personId);
    if (mounted) setState(() => _records = r);
  }

  Future<void> _open(HrRecordSpec spec, HrGenericRecord? r) => Navigator.of(context).push(
    MaterialPageRoute<void>(
      builder: (_) => RecordForm(
        workspace: widget.workspace,
        spec: spec,
        record: r,
        personId: widget.personId ?? r?.personId,
      ),
    ),
  );

  @override
  Widget build(BuildContext context) {
    final w = widget.workspace;
    final spec = specFor(w.core, widget.kind);
    final t = DutivaTokens.of(context);
    if (spec == null) return const Scaffold();
    final person = w.person(widget.personId);
    final title = context.t(HrFields.label(spec.kind));
    // The second line: the first dated or chosen field after the title.
    final second = spec.fields.where(
      (f) => f.key != spec.title && (f.kind == 'date' || f.kind == 'choice' || f.kind == 'money'),
    );
    return DutivaPage(
      title: person == null ? title : '$title · ${person.name}',
      padding: const EdgeInsets.all(Space.lg),
      children: [
        if (w.writes && (!spec.ofPerson || widget.personId != null))
          Align(
            alignment: Alignment.centerLeft,
            child: FilledButton.icon(
              key: ValueKey('add-${spec.kind}'),
              onPressed: () => _open(spec, null),
              icon: const Icon(LucideIcons.plus),
              label: Text(context.t(HrFields.label('${spec.kind}.add'))),
            ),
          )
        else if (!w.writes)
          Quiet(context.t(HrAccess.readOnly)),
        const SizedBox(height: Space.md),
        if (_records.isEmpty)
          HrCard(children: [Quiet(context.t(HrFields.empty))])
        else
          HrCard(
            children: [
              CappedList(
                count: _records.length,
                cap: 3,
                toggleKey: 'records-${spec.kind}-cap',
                row: (i) {
                  final r = _records[i];
                  return ListTile(
                    contentPadding: EdgeInsets.zero,
                    title: Text(
                      shownValue(
                        context,
                        w,
                        spec,
                        spec.fields.firstWhere((f) => f.key == spec.title),
                        _value(r, spec.title),
                      ),
                      maxLines: 3,
                      overflow: TextOverflow.ellipsis,
                    ),
                    subtitle: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          [
                            if (widget.personId == null)
                              if (w.person(r.personId) case final p?) p.name,
                            for (final f in second.take(2))
                              if (_value(r, f.key).isNotEmpty)
                                shownValue(context, w, spec, f, _value(r, f.key)),
                          ].join(' · '),
                          style: TextStyle(color: t.text2),
                        ),
                        SyncLine(
                          pending: r.pendingSync,
                          error: r.syncError,
                          workspace: widget.workspace,
                          kind: spec.kind,
                          id: r.id,
                        ),
                      ],
                    ),
                    trailing: Icon(LucideIcons.chevronRight, color: t.text3),
                    onTap: () => _open(spec, r),
                  );
                },
                showAllLabel: () => context.tf(HrCommon.showAll, {'n': '${_records.length}'}),
                showFewerLabel: context.t(HrCommon.showFewer),
              ),
            ],
          ),
      ],
    );
  }
}

/// A record's form, drawn from its kind's schema.
class RecordForm extends StatefulWidget {
  const RecordForm({
    super.key,
    required this.workspace,
    required this.spec,
    this.record,
    this.personId,
  });
  final Workspace workspace;
  final HrRecordSpec spec;
  final HrGenericRecord? record;
  final String? personId;

  @override
  State<RecordForm> createState() => _RecordFormState();
}

class _RecordFormState extends State<RecordForm> {
  late final Map<String, String> _values = {
    for (final v in widget.record?.values ?? const <HrFieldValue>[]) v.key: v.value,
  };
  final _controllers = <String, TextEditingController>{};
  Msg? _error;

  @override
  void dispose() {
    for (final c in _controllers.values) {
      c.dispose();
    }
    super.dispose();
  }

  bool get _locked => !widget.workspace.writes || (widget.spec.insertOnly && widget.record != null);

  Future<void> _save() async {
    try {
      await widget.workspace.core.saveRecord(
        widget.spec.kind,
        widget.record?.id ?? '',
        widget.personId,
        [for (final e in _values.entries) HrFieldValue(key: e.key, value: e.value)],
      );
      Feel.commit();
      widget.workspace.changed();
      if (mounted) Navigator.of(context).pop();
    } on Failure catch (f) {
      setState(
        () => _error = switch (f.code) {
          'missing_answers' => HrDocuments.missing,
          'bad_number' => HrFlows.badNumber,
          _ => ruleMessage(f),
        },
      );
    }
  }

  Widget _field(BuildContext context, HrFieldSpec f) {
    final kind = widget.spec.kind;
    final label = context.t(HrFields.label('$kind.${f.key}')) + (f.required_ ? ' *' : '');
    final lbl = Msg(label, label);
    void set(String? v) => setState(() {
      if (v == null || v.isEmpty) {
        _values.remove(f.key);
      } else {
        _values[f.key] = v;
      }
    });
    final enabled = !_locked;
    return Padding(
      padding: const EdgeInsets.only(bottom: Space.md),
      child: switch (f.kind) {
        'date' => DateField(label: lbl, value: _values[f.key], onChanged: set, enabled: enabled),
        'choice' => ChoiceField(
          label: lbl,
          value: _values[f.key],
          options: [if (!f.required_) null, ...f.options],
          name: (v) => v == null ? const Msg('—', '—') : HrFields.label('$kind.${f.key}.$v'),
          onChanged: set,
          enabled: enabled,
        ),
        'person' => ChoiceField(
          label: lbl,
          value: _values[f.key],
          options: [null, for (final p in widget.workspace.people) p.id],
          name: (v) {
            final n = widget.workspace.person(v)?.name;
            return n == null ? const Msg('—', '—') : Msg(n, n);
          },
          onChanged: set,
          enabled: enabled,
        ),
        'flag' => SwitchListTile.adaptive(
          key: ValueKey('field-${f.key}'),
          contentPadding: EdgeInsets.zero,
          title: Text(label),
          value: _values[f.key] == 'true',
          onChanged: enabled ? (v) => set(v ? 'true' : 'false') : null,
        ),
        _ => TextField(
          key: ValueKey('field-${f.key}'),
          controller: _controllers.putIfAbsent(
            f.key,
            () => TextEditingController(text: _values[f.key]),
          ),
          enabled: enabled,
          minLines: f.kind == 'para' || f.kind == 'lines' ? 2 : 1,
          maxLines: f.kind == 'para' || f.kind == 'lines' ? 10 : 1,
          maxLength: f.max,
          keyboardType: switch (f.kind) {
            'whole' => TextInputType.number,
            'money' => const TextInputType.numberWithOptions(decimal: true),
            _ => null,
          },
          onChanged: set,
          decoration: InputDecoration(
            labelText: label,
            helperText: f.kind == 'lines' ? context.t(HrFields.linesHint) : null,
            prefixText: f.kind == 'money' && !context.isFrench ? 'CA\$ ' : null,
            suffixText: f.kind == 'money' && context.isFrench ? ' \$ CA' : null,
          ),
        ),
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    final spec = widget.spec;
    final r = widget.record;
    // On a wide window, Save stays in view under a long form.
    final wide = isWideWindow(context);
    return DutivaPage(
      title: context.t(HrFields.label(r == null ? '${spec.kind}.add' : spec.kind)),
      padding: const EdgeInsets.all(Space.lg),
      footer: wide && !_locked
          ? SaveBar(saveKey: const ValueKey('save-record'), onSave: _save)
          : null,
      children: [
        if (r != null)
          SyncLine(
            pending: r.pendingSync,
            error: r.syncError,
            workspace: widget.workspace,
            kind: spec.kind,
            id: r.id,
            onUseServer: () async {
              if (await resolveConflict(
                    context,
                    widget.workspace,
                    spec.kind,
                    r.id,
                    useServer: true,
                  ) &&
                  context.mounted) {
                Navigator.of(context).pop();
              }
            },
            onTryDevice: () async {
              if (await resolveConflict(
                    context,
                    widget.workspace,
                    spec.kind,
                    r.id,
                    useServer: false,
                  ) &&
                  context.mounted) {
                Navigator.of(context).pop();
              }
            },
          ),
        if (!widget.workspace.writes)
          Quiet(context.t(HrAccess.readOnly))
        else if (spec.insertOnly && r != null)
          Quiet(context.t(HrFields.fixed)),
        const SizedBox(height: Space.sm),
        for (final f in spec.fields) _field(context, f),
        if (spec.kind == 'candidate' && r != null && widget.workspace.writes)
          ListTile(
            key: const ValueKey('open-assessment'),
            contentPadding: EdgeInsets.zero,
            leading: const Icon(LucideIcons.scanSearch),
            title: Text(context.t(HrHiring.assessment)),
            trailing: Icon(LucideIcons.chevronRight, color: DutivaTokens.of(context).text3),
            onTap: () => Navigator.of(context).push(
              MaterialPageRoute<void>(
                builder: (_) => AssessmentScreen(
                  workspace: widget.workspace,
                  candidateId: r.id,
                  name: _values[spec.title] ?? '',
                ),
              ),
            ),
          ),
        if (_error != null) FormError(context.t(_error!)),
        if (!_locked && !wide) ...[
          const SizedBox(height: Space.md),
          FilledButton(
            key: const ValueKey('save-record'),
            onPressed: _save,
            child: Text(context.t(HrAccess.save)),
          ),
        ],
      ],
    );
  }
}

/// Hiring: the postings, the candidates, and the applications sent through
/// the careers portal.
class HiringScreen extends StatelessWidget {
  const HiringScreen({super.key, required this.workspace});
  final Workspace workspace;

  @override
  Widget build(BuildContext context) {
    final t = DutivaTokens.of(context);
    Widget tile(String kind, Msg name, IconData icon) => ListTile(
      key: ValueKey('open-$kind'),
      contentPadding: EdgeInsets.zero,
      leading: Icon(icon),
      title: Text(context.t(name)),
      trailing: Icon(LucideIcons.chevronRight, color: t.text3),
      onTap: () => Navigator.of(context).push(
        MaterialPageRoute<void>(
          builder: (_) => RecordsScreen(workspace: workspace, kind: kind),
        ),
      ),
    );
    return DutivaPage(
      title: context.t(HrCommon.hiring),
      padding: const EdgeInsets.all(Space.lg),
      children: [
        HrCard(
          children: [
            tile('job_posting', HrFields.postings, LucideIcons.megaphone),
            tile('candidate', HrFields.candidates, LucideIcons.userSearch),
            ListTile(
              key: const ValueKey('open-applications'),
              contentPadding: EdgeInsets.zero,
              leading: const Icon(LucideIcons.inbox),
              title: Text(context.t(HrHiring.applications)),
              trailing: Icon(LucideIcons.chevronRight, color: t.text3),
              onTap: () => Navigator.of(context).push(
                MaterialPageRoute<void>(builder: (_) => ApplicationsScreen(workspace: workspace)),
              ),
            ),
          ],
        ),
      ],
    );
  }
}

/// The kinds that belong to a person, as links on their page.
class PersonRecords extends StatelessWidget {
  const PersonRecords({super.key, required this.workspace, required this.personId});
  final Workspace workspace;
  final String personId;

  static const kinds = [
    ('employee_note', LucideIcons.notebookPen),
    ('leave', LucideIcons.calendarOff),
    ('onboarding_task', LucideIcons.listChecks),
    ('review', LucideIcons.chartLine),
    ('expiry', LucideIcons.badgeCheck),
    ('compensation', LucideIcons.wallet),
  ];

  @override
  Widget build(BuildContext context) {
    final t = DutivaTokens.of(context);
    final specs = workspace.core.recordSpecs();
    return HrCard(
      children: [
        for (final (kind, icon) in kinds)
          if (specs.where((s) => s.kind == kind).firstOrNull case final s?)
            if (workspace.opens(s.module))
              ListTile(
                key: ValueKey('person-$kind'),
                contentPadding: EdgeInsets.zero,
                leading: Icon(icon),
                title: Text(context.t(HrFields.label(kind))),
                trailing: Icon(LucideIcons.chevronRight, color: t.text3),
                onTap: () => Navigator.of(context).push(
                  MaterialPageRoute<void>(
                    builder: (_) =>
                        RecordsScreen(workspace: workspace, kind: kind, personId: personId),
                  ),
                ),
              ),
        if (workspace.opens('advisor'))
          ListTile(
            key: const ValueKey('person-memory'),
            contentPadding: EdgeInsets.zero,
            leading: const Icon(LucideIcons.brain),
            title: Text(context.t(HrCare.memory)),
            trailing: Icon(LucideIcons.chevronRight, color: t.text3),
            onTap: () => Navigator.of(context).push(
              MaterialPageRoute<void>(
                builder: (_) =>
                    MemoryScreen(workspace: workspace, scope: 'person', entityId: personId),
              ),
            ),
          ),
      ],
    );
  }
}
