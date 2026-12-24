// Your record (the web's RecordSection, on You): facts the member wants on
// file, a condition, a medication, a provider, a treatment, an event. Each
// has its own switch for Mira; the provider notes list them all. Removing
// is final, as on the web: a swipe or the remove button. The rules
// (kinds, lengths, dates) live in the core.

import 'package:dutiva_bridge/wellness.dart';
import 'package:dutiva_design/wellness.dart';
import 'package:dutiva_l10n/dutiva_l10n.dart';
import 'package:dutiva_l10n/wellness.dart';
import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:material_ui/material_ui.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import 'adaptive.dart';
import 'failures.dart';
import 'guide_screen.dart';
import 'mira.dart';
import 'sections.dart';
import 'strings.dart';
import 'sync_state_line.dart';
import 'vault.dart';

/// Opens Your record; [highlight] marks the item a guide line links to.
Future<void> openRecord(BuildContext context, Vault vault, {String? highlight}) =>
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => RecordScreen(vault: vault, highlight: highlight),
      ),
    );

String _key(DateTime d) {
  String two(int n) => n.toString().padLeft(2, '0');
  return '${d.year.toString().padLeft(4, '0')}-${two(d.month)}-${two(d.day)}';
}

DateTime _date(String key) {
  final p = key.split('-').map(int.parse).toList();
  return DateTime(p[0], p[1], p[2]);
}

class RecordScreen extends StatefulWidget {
  const RecordScreen({super.key, required this.vault, this.highlight});
  final Vault vault;
  final String? highlight;

  @override
  State<RecordScreen> createState() => _RecordScreenState();
}

class _RecordScreenState extends State<RecordScreen> {
  final _name = TextEditingController();
  final _note = TextEditingController();
  final _highlighted = GlobalKey();

  /// Swiped away: gone from the list at once, while the vault removes it.
  final _gone = <String>{};
  String _kind = 'condition';
  DateTime? _when;

  @override
  void initState() {
    super.initState();
    _name.addListener(() => setState(() {}));
    if (widget.highlight != null) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        final c = _highlighted.currentContext;
        if (c != null) Scrollable.ensureVisible(c, alignment: 0.3);
      });
    }
  }

  @override
  void dispose() {
    _name.dispose();
    _note.dispose();
    super.dispose();
  }

  Future<void> _pickDate() async {
    final now = widget.vault.now;
    final initial = _when ?? now;
    DateTime? picked;
    if (isCupertino(context)) {
      var chosen = initial;
      // Closing the wheel without turning it picks nothing.
      var changed = false;
      await showAccessibleCupertinoModalPopup<void>(
        context: context,
        builder: (c) => Container(
          height: 280,
          color: CupertinoColors.systemBackground.resolveFrom(c),
          child: SafeArea(
            top: false,
            child: CupertinoDatePicker(
              mode: CupertinoDatePickerMode.date,
              initialDateTime: initial,
              maximumDate: DateTime(now.year + 5),
              onDateTimeChanged: (d) {
                chosen = d;
                changed = true;
              },
            ),
          ),
        ),
      );
      picked = changed ? chosen : null;
    } else {
      picked = await showAccessibleDatePicker(
        context: context,
        initialDate: initial,
        firstDate: DateTime(1900),
        lastDate: DateTime(now.year + 5),
      );
    }
    if (picked != null && mounted) setState(() => _when = picked);
  }

  /// True while an item goes in: a second tap adds nothing.
  bool _adding = false;

  Future<void> _add() async {
    final title = _name.text.trim();
    if (title.isEmpty || _adding) return;
    setState(() => _adding = true);
    try {
      await widget.vault.addRecordItem(
        _kind,
        title,
        note: _note.text.trim().isEmpty ? null : _note.text.trim(),
        occurredOn: _when == null ? null : _key(_when!),
      );
      Feel.commit();
      if (!mounted) return;
      _name.clear();
      _note.clear();
      setState(() => _when = null);
    } on Failure catch (f) {
      if (mounted) showFailure(context, f);
    } finally {
      if (mounted) setState(() => _adding = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final vault = widget.vault;
    return Scaffold(
      appBar: AppBar(
        title: Text(context.t(WellnessRecord.title)),
        actions: [
          IconButton(
            key: const ValueKey('record-provider-note'),
            tooltip: context.t(WellnessProviderNote.title),
            icon: const Icon(LucideIcons.fileText),
            onPressed: () => Navigator.of(context)
                .push(MaterialPageRoute<void>(builder: (_) => ProviderNoteScreen(vault: vault))),
          ),
        ],
      ),
      body: SafeArea(
        child: ListenableBuilder(
          listenable: vault,
          builder: (context, _) {
            final shown = [
              for (final r in vault.record)
                if (!_gone.contains(r.id)) r,
            ];
            return ReadingColumn(
              ListView(
                padding: const EdgeInsets.all(WellnessSpace.lg),
                children: [
                  Text(
                    context.t(WellnessRecord.intro),
                    style: TextStyle(color: WellnessTokens.of(context).text2, height: 1.6),
                  ),
                  const SizedBox(height: WellnessSpace.lg),
                  _form(context),
                  const SizedBox(height: WellnessSpace.lg),
                  if (shown.isEmpty)
                    Text(
                      context.t(WellnessRecord.none),
                      key: const ValueKey('record-none'),
                      style: TextStyle(color: WellnessTokens.of(context).text2),
                    )
                  else
                    CappedList(
                      count: shown.length,
                      cap: 3,
                      toggleKey: 'record-cap',
                      row: (i) => _item(context, shown[i]),
                      showAllLabel: () => cappedShowAll(context, shown.length),
                      showFewerLabel: context.t(S.showFewer),
                    ),
                ],
              ),
            );
          },
        ),
      ),
    );
  }

  Widget _form(BuildContext context) {
    final t = WellnessTokens.of(context);
    final loc = MaterialLocalizations.of(context);
    final preview = widget.vault.preview;
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(WellnessSpace.lg),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(context.t(WellnessRecord.kind), style: TextStyle(color: t.text2)),
            const SizedBox(height: WellnessSpace.xs),
            Wrap(
              spacing: WellnessSpace.xs,
              runSpacing: WellnessSpace.xs,
              children: [
                for (final MapEntry(key: kind, value: label) in WellnessRecord.kinds.entries)
                  ChoiceChip(
                    key: ValueKey('record-kind-$kind'),
                    label: Text(context.t(label)),
                    selected: _kind == kind,
                    onSelected: (_) {
                      Feel.selection();
                      setState(() => _kind = kind);
                    },
                  ),
              ],
            ),
            const SizedBox(height: WellnessSpace.md),
            TextField(
              key: const ValueKey('record-name'),
              controller: _name,
              maxLength: 300,
              buildCounter: (_, {required currentLength, required isFocused, required maxLength}) =>
                  null,
              textCapitalization: TextCapitalization.sentences,
              decoration: InputDecoration(
                labelText: context.t(WellnessRecord.name),
                hintText: context.t(WellnessRecord.namePlaceholder),
              ),
            ),
            const SizedBox(height: WellnessSpace.sm),
            TextField(
              key: const ValueKey('record-note'),
              controller: _note,
              maxLength: 2000,
              buildCounter: (_, {required currentLength, required isFocused, required maxLength}) =>
                  null,
              minLines: 1,
              maxLines: 4,
              textCapitalization: TextCapitalization.sentences,
              decoration: InputDecoration(
                labelText: context.t(WellnessRecord.note),
                hintText: context.t(WellnessRecord.notePlaceholder),
              ),
            ),
            const SizedBox(height: WellnessSpace.sm),
            Wrap(
              crossAxisAlignment: WrapCrossAlignment.center,
              spacing: WellnessSpace.xs,
              children: [
                OutlinedButton.icon(
                  key: const ValueKey('record-date'),
                  onPressed: _pickDate,
                  icon: const Icon(LucideIcons.calendar, size: 16),
                  label: Text(
                    _when == null
                        ? context.t(WellnessRecord.dateAdd)
                        : '${context.t(WellnessRecord.date)}: ${loc.formatMediumDate(_when!)}',
                  ),
                ),
                if (_when != null)
                  IconButton(
                    key: const ValueKey('record-date-clear'),
                    tooltip: context.t(WellnessRecord.dateClear),
                    icon: const Icon(LucideIcons.x, size: 16),
                    onPressed: () => setState(() => _when = null),
                  ),
              ],
            ),
            const SizedBox(height: WellnessSpace.md),
            FilledButton(
              key: const ValueKey('record-add'),
              onPressed: _name.text.trim().isEmpty || preview || _adding ? null : _add,
              child: Text(context.t(WellnessRecord.add)),
            ),
          ],
        ),
      ),
    );
  }

  Widget _item(BuildContext context, RecordItem r) {
    final t = WellnessTokens.of(context);
    final loc = MaterialLocalizations.of(context);
    final kind = WellnessRecord.kinds[r.kind];
    final details = [
      ?r.note,
      if (r.occurredOn case final d?) loc.formatMediumDate(_date(d)),
    ].join(' · ');
    final highlighted = r.id == widget.highlight;
    final shareLabel = context.t(r.miraShared ? WellnessRecord.shared : WellnessRecord.share);
    // Gone from the list at once; back in it, with why, if the vault
    // could not remove it.
    Future<void> remove() async {
      if (_gone.contains(r.id)) return;
      Feel.warning();
      setState(() => _gone.add(r.id));
      try {
        await widget.vault.removeRecordItem(r.id);
      } on Failure catch (f) {
        if (!mounted) return;
        setState(() => _gone.remove(r.id));
        showFailure(this.context, f);
      }
    }

    return Dismissible(
      key: ValueKey('record-${r.id}'),
      direction: DismissDirection.endToStart,
      onDismissed: (_) => remove(),
      background: Container(
        alignment: AlignmentDirectional.centerEnd,
        padding: const EdgeInsets.symmetric(horizontal: WellnessSpace.lg),
        color: t.clay.withValues(alpha: 0.16),
        child: Icon(LucideIcons.trash2, color: t.clay),
      ),
      child: Card(
        key: highlighted ? _highlighted : null,
        shape: highlighted
            ? RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(WellnessRadii.panel),
                side: BorderSide(color: t.signal, width: 1.5),
              )
            : null,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(
            WellnessSpace.lg,
            WellnessSpace.md,
            WellnessSpace.xs,
            WellnessSpace.md,
          ),
          child: Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Wrap(
                      spacing: WellnessSpace.sm,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: [
                        Text(
                          r.title,
                          style: TextStyle(color: t.text1, fontWeight: FontWeight.w600),
                        ),
                        if (kind != null)
                          Container(
                            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                            decoration: BoxDecoration(
                              color: t.signalSoft,
                              borderRadius: BorderRadius.circular(WellnessRadii.pill),
                            ),
                            child: Text(
                              context.t(kind),
                              style: TextStyle(
                                color: t.signal,
                                fontSize: WellnessTypeScale.label,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                          ),
                      ],
                    ),
                    if (details.isNotEmpty)
                      Padding(
                        padding: const EdgeInsets.only(top: WellnessSpace.xs),
                        child: Text(details, style: TextStyle(color: t.text2, height: 1.5)),
                      ),
                    SyncStateLine(
                      stateKey: ValueKey('record-sync-state-${r.id}'),
                      pendingSync: r.pendingSync,
                      syncError: r.syncError,
                      pendingMessage: WellnessRecord.syncPending,
                      conflictMessage: WellnessRecord.syncConflict,
                      refusedMessage: WellnessRecord.syncRefused,
                    ),
                  ],
                ),
              ),
              IconButton(
                key: ValueKey('record-share-${r.id}'),
                tooltip: shareLabel,
                isSelected: r.miraShared,
                icon: Icon(LucideIcons.eyeOff, color: t.text3),
                selectedIcon: Icon(LucideIcons.eye, color: t.signal),
                onPressed: () async {
                  Feel.selection();
                  try {
                    await widget.vault.shareRecordItem(r.id, !r.miraShared);
                  } on Failure catch (f) {
                    if (context.mounted) showFailure(context, f);
                  }
                },
              ),
              IconButton(
                key: ValueKey('record-discuss-${r.id}'),
                tooltip: context.t(WellnessMira.discuss),
                icon: Icon(LucideIcons.messagesSquare, color: t.text3),
                onPressed: () {
                  Feel.selection();
                  widget.vault.mira.open(
                    context.tf(WellnessMira.discussRecordSeed, {'quote': recordSeedQuote(r)}),
                  );
                },
              ),
              IconButton(
                key: ValueKey('record-remove-${r.id}'),
                tooltip: context.t(WellnessRecord.remove),
                icon: Icon(LucideIcons.trash2, color: t.text3),
                onPressed: remove,
              ),
            ],
          ),
        ),
      ),
    );
  }
}
