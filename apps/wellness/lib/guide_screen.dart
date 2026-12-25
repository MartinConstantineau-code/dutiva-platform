// The field guide: the member's own notes on how they work, nine sections
// in a fixed order, one scroll (the web's GuidePage). Nothing here is ever
// complete or due: counts only, and an empty section is a fine place to
// start. Each section but the hard-day card can be shared with Mira; the
// hard-day card stays the member's alone. The core holds the rules (which
// kinds a section takes, the day modes, what Mira may touch).
//
// Not native yet: earlier versions, gentle checks, links and sign pairs,
// provider notes, and markers (off on the web too).

import 'package:dutiva_bridge/wellness.dart';
import 'package:dutiva_design/copy_text.dart';
import 'package:dutiva_design/wellness.dart';
import 'package:dutiva_l10n/dutiva_l10n.dart';
import 'package:dutiva_l10n/wellness.dart';
import 'package:flutter/gestures.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import 'adaptive.dart';
import 'failures.dart';
import 'guide_links.dart';
import 'record_screen.dart';
import 'habits_card.dart';
import 'sections.dart';
import 'settings.dart';
import 'strings.dart';
import 'sync_state_line.dart';
import 'vault.dart';

/// "3 lines across 2 sections", as the web counts them. With counts
/// hidden (S5) there is no line to show: null, and the callers show
/// only what is left.
Msg? guideCountLine(List<GuideLine> lines, {bool hideCounts = false}) {
  if (hideCounts) return null;
  if (lines.isEmpty) return WellnessGuide.emptyCount;
  if (lines.length == 1) return WellnessGuide.countOne;
  final sections = lines.map((l) => l.section).toSet().length;
  final count = sections == 1 ? S.guideCountOneSection : WellnessGuide.count;
  return Msg(
    count.en.replaceAll('{lines}', '${lines.length}').replaceAll('{sections}', '$sections'),
    count.fr.replaceAll('{lines}', '${lines.length}').replaceAll('{sections}', '$sections'),
  );
}

class GuideScreen extends StatefulWidget {
  const GuideScreen({super.key, required this.vault});
  final Vault vault;

  @override
  State<GuideScreen> createState() => _GuideScreenState();
}

class _GuideScreenState extends State<GuideScreen> {
  Vault get vault => widget.vault;

  @override
  void dispose() {
    // One version per editing session, kept on leaving (as the web).
    vault.keepGuideVersion();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final t = WellnessTokens.of(context);
    final text = Theme.of(context).textTheme;
    return ListenableBuilder(
      listenable: vault,
      builder: (context, _) => Scaffold(
        appBar: AppBar(
          title: Text(context.t(WellnessGuide.title)),
          actions: [
            if (!vault.preview)
              IconButton(
                key: const ValueKey('guide-versions'),
                tooltip: context.t(WellnessGuide.versions),
                icon: const Icon(LucideIcons.history),
                onPressed: () => showModalBottomSheet<void>(
                  context: context,
                  sheetAnimationStyle: motionStyle(context),
                  useRootNavigator: true,
                  isScrollControlled: true,
                  showDragHandle: true,
                  builder: (_) => _Versions(vault: vault),
                ),
              ),
            IconButton(
              key: const ValueKey('provider-note'),
              tooltip: context.t(WellnessProviderNote.title),
              icon: const Icon(LucideIcons.fileText),
              onPressed: () => Navigator.of(context)
                  .push(MaterialPageRoute<void>(builder: (_) => ProviderNoteScreen(vault: vault))),
            ),
          ],
        ),
        body: SafeArea(
          child: ReadingColumn(
            ListView(
              padding: const EdgeInsets.all(WellnessSpace.lg),
              children: [
                Text(context.t(WellnessGuide.intro), style: text.bodyLarge),
                const SizedBox(height: WellnessSpace.sm),
                Text(switch (guideCountLine(
                  vault.guide.lines,
                  hideCounts: PrefsScope.maybeOf(context)?.hideCounts ?? false,
                )) {
                  null => context.t(WellnessGuide.private),
                  final count => '${context.t(count)} · ${context.t(WellnessGuide.private)}',
                }, style: TextStyle(color: t.text3, fontSize: WellnessTypeScale.bodySmall)),
                const SizedBox(height: WellnessSpace.lg),
                for (final s in guideSections) ...[
                  _SectionCard(vault: vault, section: s),
                  const SizedBox(height: WellnessSpace.md),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _SectionCard extends StatefulWidget {
  const _SectionCard({required this.vault, required this.section});
  final Vault vault;
  final String section;

  @override
  State<_SectionCard> createState() => _SectionCardState();
}

class _SectionCardState extends State<_SectionCard> {
  final _body = TextEditingController();
  late final List<String> _kinds = widget.vault.sectionKinds(widget.section);
  late String _kind = _kinds.first;
  String _mode = 'steady';
  bool? _startersOpen;

  /// Gentle checks dismissed for this draft; a new draft brings them back.
  final _dismissed = <String>{};

  /// What the guide's lines can link to (loaded once).
  GuideCatalog? _cat;
  String? _catLang;

  /// FG5's link, taken for the line being written.
  LinkCandidate? _link;

  /// In s5, the sign the move being written answers.
  String? _pairId;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final lang = context.isFrench ? 'fr' : 'en';
    if (lang == _catLang) return;
    _catLang = lang;
    GuideCatalog.of(widget.vault, lang).then((c) {
      if (mounted) setState(() => _cat = c);
    });
  }

  String get section => widget.section;
  bool get hardDay => section == 's6';

  @override
  void initState() {
    super.initState();
    _body.addListener(() => setState(() {}));
  }

  @override
  void dispose() {
    _body.dispose();
    super.dispose();
  }

  /// True while a line goes in: a second tap adds nothing.
  bool _adding = false;

  Future<void> _add() async {
    final body = _body.text;
    if (_adding || body.trim().isEmpty) return;
    final vault = widget.vault;
    setState(() => _adding = true);
    String? id;
    try {
      id = await vault.addGuideLine(
        section,
        body,
        kind: _kind,
        mode: section == 's4' ? _mode : null,
      );
      if (_link case final l?) await vault.setGuideLineLink(id, l.linkType, l.linkRef);
      if (section == 's5' && _kind == 'move' && _pairId != null) {
        await vault.pairGuideLine(id, _pairId);
      }
      Feel.commit();
    } on Failure catch (f) {
      if (mounted) showFailure(context, f);
    } finally {
      if (mounted) setState(() => _adding = false);
    }
    // Once the line is in, the draft goes, even if its link did not take.
    if (id == null || !mounted) return;
    _body.clear();
    _dismissed.clear();
    setState(() {
      _link = null;
      _pairId = null;
    });
  }

  /// The core's gentle checks for the draft, each with what it offers and
  /// "Keep as is". None blocks adding the line.
  List<Widget> _gentle(BuildContext context) {
    final t = WellnessTokens.of(context);
    final g = widget.vault.gentleChecks(_body.text, _kind);
    final offers = <(String, List<InlineSpan>)>[];
    TextSpan action(Msg label, VoidCallback onTap) => TextSpan(
      text: context.t(label),
      style: TextStyle(color: t.signal, fontWeight: FontWeight.w600),
      recognizer: TapGestureRecognizer()..onTap = onTap,
    );
    if (g.tooLong && _kinds.contains('note') && !_dismissed.contains('fg1')) {
      offers.add((
        'fg1',
        [
          TextSpan(text: '${context.t(WellnessGuide.fg1)} '),
          action(WellnessGuide.fg1Note, () => setState(() => _kind = 'note')),
        ],
      ));
    }
    if (g.kinder case final kinder? when !_dismissed.contains('fg4')) {
      offers.add((
        'fg4',
        [
          TextSpan(text: '${context.t(WellnessGuide.fg4)} '),
          TextSpan(
            text: '“$kinder” ',
            style: TextStyle(color: t.text1, fontStyle: FontStyle.italic),
          ),
          action(WellnessGuide.fg4Use, () {
            _body.text = kinder;
            _body.selection = TextSelection.collapsed(offset: kinder.length);
          }),
        ],
      ));
    }
    final cat = _cat;
    if (_kind == 'move' && _link == null && !_dismissed.contains('fg5') && cat != null) {
      final c = widget.vault.suggestLink(
        _body.text,
        [for (final e in cat.exercises) e.slug],
        [for (final e in cat.exercises) context.isFrench ? e.titleFr : e.titleEn],
      );
      if (c != null) {
        final label =
            linkLabel(context, cat, c.linkType, c.linkRef, vault: widget.vault) ?? c.label;
        offers.add((
          'fg5',
          [
            TextSpan(text: '${context.tf(WellnessGuide.fg5, {'label': label})} '),
            action(WellnessGuide.fg5Link, () => setState(() => _link = c)),
          ],
        ));
      }
    }
    final linkedHabit = _link?.linkType == 'habit'
        ? widget.vault.habits.where((h) => h.id == _link!.linkRef).firstOrNull
        : null;
    if (g.needsFullDay && linkedHabit != null && !_dismissed.contains('fg3')) {
      offers.add((
        'fg3',
        [
          TextSpan(text: '${context.t(WellnessGuide.fg3)} '),
          action(
            WellnessGuide.fg3Add,
            () => editHabitSmallVersion(context, widget.vault, linkedHabit),
          ),
        ],
      ));
    }
    if (g.namesLabel && !_dismissed.contains('fg7')) {
      offers.add((
        'fg7',
        [
          TextSpan(text: '${context.t(WellnessGuide.fg7)} '),
          action(WellnessGuide.fg7Open, () => openRecord(context, widget.vault)),
        ],
      ));
    }
    return [
      for (final (id, spans) in offers)
        Padding(
          key: ValueKey('gentle-$id'),
          padding: const EdgeInsets.only(top: WellnessSpace.xs),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Padding(
                padding: const EdgeInsets.only(top: 2),
                child: Icon(LucideIcons.feather, size: 12, color: t.signal),
              ),
              const SizedBox(width: WellnessSpace.xs),
              Expanded(
                child: Text.rich(
                  TextSpan(
                    style: TextStyle(
                      color: t.text3,
                      fontSize: WellnessTypeScale.label,
                      height: 1.55,
                    ),
                    children: [
                      ...spans,
                      const TextSpan(text: ' '),
                      TextSpan(
                        text: context.t(WellnessGuide.dismiss),
                        style: TextStyle(decoration: TextDecoration.underline, color: t.text3),
                        recognizer: TapGestureRecognizer()
                          ..onTap = () => setState(() => _dismissed.add(id)),
                      ),
                    ],
                  ),
                ),
              ),
            ],
          ),
        ),
    ];
  }

  Msg get _placeholder {
    if (_kind == 'letter') return WellnessGuide.letterPlaceholder;
    if (section == 's4' && _mode == 'low') return WellnessGuide.smallPlaceholder;
    return WellnessGuide.addPlaceholder;
  }

  @override
  Widget build(BuildContext context) {
    final t = WellnessTokens.of(context);
    final text = Theme.of(context).textTheme;
    final vault = widget.vault;
    final lines = vault.linesIn(section);
    final shared = vault.guide.shared.contains(section);
    final title = WellnessGuide.sectionTitles[section]!;
    final existing = {for (final l in lines) l.body};
    final starters = WellnessGuide.startLines
        .where((s) => s.section == section && !existing.contains(context.t(s.text)))
        .toList();
    final startersOpen = _startersOpen ?? lines.isEmpty;
    return Card(
      key: ValueKey('guide-$section'),
      child: Padding(
        padding: const EdgeInsets.all(WellnessSpace.lg),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Semantics(header: true, child: Text(context.t(title), style: text.titleMedium)),
            const SizedBox(height: WellnessSpace.xs),
            Text(
              context.t(WellnessGuide.sectionHints[section]!),
              style: TextStyle(color: t.text2, fontSize: WellnessTypeScale.bodySmall, height: 1.5),
            ),
            const SizedBox(height: WellnessSpace.sm),
            if (hardDay)
              Row(
                children: [
                  Icon(LucideIcons.lock, size: 14, color: t.text3),
                  const SizedBox(width: WellnessSpace.xs + 2),
                  Flexible(
                    child: Text(
                      context.t(WellnessGuide.hardDayUnshared),
                      style: TextStyle(color: t.text3, fontSize: WellnessTypeScale.label),
                    ),
                  ),
                ],
              )
            else
              SwitchListTile.adaptive(
                contentPadding: EdgeInsets.zero,
                dense: true,
                title: Text(
                  context.t(shared ? WellnessGuide.shared : WellnessGuide.share),
                  style: const TextStyle(fontSize: WellnessTypeScale.bodySmall),
                ),
                value: shared,
                onChanged: vault.preview
                    ? null
                    : (on) {
                        Feel.selection();
                        vault.setSectionShared(section, on);
                      },
              ),
            const SizedBox(height: WellnessSpace.sm),
            _lines(context, lines),
            const SizedBox(height: WellnessSpace.sm),
            if (_kinds.length > 1)
              Semantics(
                label: context.t(WellnessGuide.kindLabel),
                child: Wrap(
                  spacing: WellnessSpace.sm,
                  children: [
                    for (final k in _kinds)
                      ChoiceChip(
                        label: Text(context.t(WellnessGuide.kinds[k]!)),
                        selected: _kind == k,
                        showCheckmark: false,
                        onSelected: (_) => setState(() => _kind = k),
                      ),
                  ],
                ),
              ),
            if (section == 's4')
              Padding(
                padding: const EdgeInsets.only(top: WellnessSpace.sm),
                child: Semantics(
                  label: context.t(WellnessGuide.modeLineLabel),
                  child: Wrap(
                    spacing: WellnessSpace.sm,
                    children: [
                      for (final m in ['full', 'steady', 'low'])
                        ChoiceChip(
                          label: Text(context.t(WellnessGuide.modes[m]!)),
                          selected: _mode == m,
                          showCheckmark: false,
                          onSelected: (_) => setState(() => _mode = m),
                        ),
                    ],
                  ),
                ),
              ),
            const SizedBox(height: WellnessSpace.sm),
            Semantics(
              label: '${context.t(title)} — ${context.t(WellnessGuide.addPlaceholder)}',
              child: TextField(
                key: ValueKey('guide-add-$section'),
                controller: _body,
                minLines: _kind == 'letter' ? 5 : 1,
                maxLines: null,
                textCapitalization: TextCapitalization.sentences,
                decoration: InputDecoration(hintText: context.t(_placeholder)),
              ),
            ),
            ..._gentle(context),
            if (_link case final l?)
              Padding(
                padding: const EdgeInsets.only(top: WellnessSpace.xs),
                child: Text(
                  '→ ${linkLabel(context, _cat, l.linkType, l.linkRef, vault: widget.vault) ?? l.label}',
                  key: const ValueKey('draft-link'),
                  style: TextStyle(color: t.signal, fontSize: WellnessTypeScale.label),
                ),
              ),
            if (section == 's5' && _kind == 'move' && lines.any((l) => l.kind == 'sign'))
              Row(
                children: [
                  Text(context.t(WellnessGuide.pairWhen), style: TextStyle(color: t.text2)),
                  const SizedBox(width: WellnessSpace.sm),
                  Expanded(
                    child: Semantics(
                      label: context.t(WellnessGuide.pairAria),
                      child: DropdownButton<String?>(
                        key: const ValueKey('pair-pick'),
                        isExpanded: true,
                        value: _pairId,
                        items: [
                          DropdownMenuItem(
                            value: null,
                            child: Text(context.t(WellnessGuide.pairNone)),
                          ),
                          for (final sign in lines.where((l) => l.kind == 'sign'))
                            DropdownMenuItem(
                              value: sign.id,
                              child: Text(sign.body, overflow: TextOverflow.ellipsis),
                            ),
                        ],
                        onChanged: (v) => setState(() => _pairId = v),
                      ),
                    ),
                  ),
                ],
              ),
            const SizedBox(height: WellnessSpace.sm),
            Wrap(
              spacing: WellnessSpace.sm,
              runSpacing: WellnessSpace.xs,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                FilledButton(
                  onPressed: _body.text.trim().isEmpty || _adding ? null : _add,
                  child: Text(context.t(WellnessGuide.add)),
                ),
                if (starters.isNotEmpty)
                  TextButton(
                    onPressed: () => setState(() => _startersOpen = !startersOpen),
                    child: Text(context.t(WellnessGuide.starters)),
                  ),
                if (!hardDay && !vault.preview)
                  TextButton.icon(
                    onPressed: () => vault.mira.open(
                      context.tf(WellnessGuide.miraSeed, {'section': context.t(title)}),
                    ),
                    icon: Icon(LucideIcons.sparkles, size: 14, color: t.signal),
                    label: Text(context.t(WellnessGuide.withMira)),
                  ),
              ],
            ),
            if (startersOpen && starters.isNotEmpty) ...[
              const SizedBox(height: WellnessSpace.sm),
              Text(
                context.t(WellnessGuide.startersHint),
                style: TextStyle(color: t.text3, fontSize: WellnessTypeScale.label),
              ),
              const SizedBox(height: WellnessSpace.xs),
              Wrap(
                spacing: WellnessSpace.sm,
                runSpacing: WellnessSpace.sm,
                children: [
                  // A starter fills the field with its kind and mode; it
                  // never saves.
                  for (final s in starters)
                    ActionChip(
                      label: Text(context.t(s.text)),
                      onPressed: () => setState(() {
                        _body.text = context.t(s.text);
                        if (_kinds.contains(s.kind)) _kind = s.kind;
                        if (s.mode != null) _mode = s.mode!;
                      }),
                    ),
                ],
              ),
            ],
          ],
        ),
      ),
    );
  }

  /// Day modes are grouped by mode (full, steady, low); everything else in
  /// the member's order.
  Widget _lines(BuildContext context, List<GuideLine> lines) {
    final t = WellnessTokens.of(context);
    Widget item(GuideLine l) => _LineItem(vault: widget.vault, line: l, kinds: _kinds, cat: _cat);
    final units = <List<Widget>>[];
    if (section == 's5') {
      // Each sign with the moves that answer it is one unit, so a cap
      // never separates a move from the sign it answers.
      final paired = {for (final l in lines) l.pairId};
      for (final sign in lines.where((l) => l.kind == 'sign' && paired.contains(l.id))) {
        units.add([
          item(sign),
          for (final m in lines.where((l) => l.pairId == sign.id))
            Padding(
              key: ValueKey('paired-${m.id}'),
              padding: const EdgeInsetsDirectional.only(start: WellnessSpace.lg),
              child: item(m),
            ),
        ]);
      }
      for (final l in lines.where((l) => l.pairId == null && !paired.contains(l.id))) {
        units.add([item(l)]);
      }
    } else if (section == 's4') {
      for (final m in ['full', 'steady', 'low']) {
        final modeLines = lines.where((l) => (l.mode ?? 'steady') == m).toList();
        if (modeLines.isNotEmpty) {
          units.add([
            Padding(
              padding: const EdgeInsets.only(top: WellnessSpace.xs),
              child: Text(
                context.t(WellnessGuide.modes[m]!),
                style: TextStyle(
                  color: t.text3,
                  fontSize: WellnessTypeScale.label,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
            for (final l in modeLines) item(l),
          ]);
        }
      }
    } else {
      for (final l in lines) {
        units.add([item(l)]);
      }
    }
    return CappedList(
      count: units.length,
      cap: 3,
      toggleKey: 'guide-$section-cap',
      row: (i) => Column(crossAxisAlignment: CrossAxisAlignment.start, children: units[i]),
      showAllLabel: () => cappedShowAll(context, units.length),
      showFewerLabel: context.t(S.showFewer),
    );
  }
}

class _LineItem extends StatelessWidget {
  const _LineItem({required this.vault, required this.line, required this.kinds, this.cat});
  final Vault vault;
  final GuideLine line;
  final List<String> kinds;
  final GuideCatalog? cat;

  Future<void> _link(BuildContext context) async {
    final picked = await pickLink(
      context,
      cat,
      linked: line.linkType != null,
      habits: vault.habits,
      record: vault.record,
    );
    if (picked == null) return;
    final (type, ref) = picked;
    Feel.selection();
    await vault.setGuideLineLink(line.id, type.isEmpty ? null : type, ref.isEmpty ? null : ref);
  }

  Future<void> _edit(BuildContext context) async {
    final body = TextEditingController(text: line.body);
    var kind = line.kind;
    final save = await showAdaptiveDialog<bool>(
      context: context,
      animationStyle: motionStyle(context),
      builder: (c) => StatefulBuilder(
        builder: (c, setKind) => AlertDialog.adaptive(
          title: Text(c.t(WellnessGuide.edit)),
          content: Material(
            type: MaterialType.transparency,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                TextField(
                  key: const ValueKey('guide-edit-field'),
                  controller: body,
                  autofocus: true,
                  minLines: 1,
                  maxLines: 8,
                ),
                if (kinds.length > 1)
                  Wrap(
                    spacing: WellnessSpace.sm,
                    children: [
                      for (final k in kinds)
                        ChoiceChip(
                          label: Text(c.t(WellnessGuide.kinds[k]!)),
                          selected: kind == k,
                          showCheckmark: false,
                          onSelected: (_) => setKind(() => kind = k),
                        ),
                    ],
                  ),
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(c, false),
              child: Text(c.t(WellnessGuide.cancel)),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(c, true),
              child: Text(c.t(WellnessGuide.save)),
            ),
          ],
        ),
      ),
    );
    if (save == true && body.text.trim().isNotEmpty) {
      await vault.editGuideLine(line.id, body.text, kind);
      Feel.commit();
    }
    // After the dialog has finished closing.
    Future<void>.delayed(const Duration(seconds: 1), body.dispose);
  }

  Future<void> _remove(BuildContext context) async {
    final yes = await confirm(
      context,
      title: context.t(WellnessGuide.remove),
      body: line.body,
      confirmLabel: context.t(WellnessGuide.remove),
      cancelLabel: context.t(WellnessGuide.cancel),
      destructive: true,
    );
    if (yes) {
      Feel.warning();
      await vault.removeGuideLine(line.id);
    }
  }

  @override
  Widget build(BuildContext context) {
    final t = WellnessTokens.of(context);
    final meta = [
      if (kinds.length > 1) context.t(WellnessGuide.kinds[line.kind]!),
      if (line.source == 'mira_proposed') context.t(WellnessGuide.fromMira),
    ];
    return Padding(
      key: ValueKey('guide-line-${line.id}'),
      padding: const EdgeInsets.symmetric(vertical: WellnessSpace.xs + 2),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(line.body, style: TextStyle(color: t.text1, height: 1.55)),
          SyncStateLine(
            stateKey: ValueKey('guide-sync-state-${line.id}'),
            pendingSync: line.pendingSync,
            syncError: line.syncError,
            pendingMessage: WellnessGuide.syncPending,
            conflictMessage: WellnessGuide.syncConflict,
            refusedMessage: WellnessGuide.syncRefused,
          ),
          if ((line.linkType, line.linkRef) case (final type?, final ref?))
            if (linkLabel(context, cat, type, ref, vault: vault) case final label?)
              TextButton.icon(
                key: ValueKey('open-link-${line.id}'),
                style: TextButton.styleFrom(padding: EdgeInsets.zero),
                onPressed: () => openLink(context, vault, cat, type, ref),
                icon: Icon(LucideIcons.link, size: 14, color: t.signal),
                label: Text(label),
              ),
          Wrap(
            spacing: WellnessSpace.xs,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              if (meta.isNotEmpty)
                Text(
                  meta.join(' · '),
                  style: TextStyle(color: t.text3, fontSize: WellnessTypeScale.label),
                ),
              if (line.stillTrueDue) ...[
                Text(
                  context.t(WellnessGuide.stillTrue),
                  style: TextStyle(color: t.signal, fontSize: WellnessTypeScale.label),
                ),
                TextButton(
                  onPressed: () {
                    Feel.commit();
                    vault.affirmGuideLine(line.id);
                  },
                  child: Text(context.t(WellnessGuide.stillTrueYes)),
                ),
              ],
              TextButton(
                onPressed: () => _edit(context),
                child: Text(context.t(WellnessGuide.edit)),
              ),
              if (const {'s9', 's5', 's8'}.contains(line.section))
                FilterChip(
                  key: ValueKey('provider-${line.id}'),
                  label: Text(context.t(WellnessGuide.providerInclude)),
                  selected: line.providerInclude,
                  showCheckmark: true,
                  onSelected: (on) {
                    Feel.selection();
                    vault.setGuideLineProvider(line.id, on);
                  },
                ),
              TextButton(
                key: ValueKey('link-${line.id}'),
                onPressed: () => _link(context),
                child: Text(context.t(WellnessGuide.fg5Link)),
              ),
              TextButton(
                onPressed: () => _remove(context),
                child: Text(context.t(WellnessGuide.remove)),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

/// Earlier versions: each kept save, newest first, and "Bring back".
class _Versions extends StatefulWidget {
  const _Versions({required this.vault});
  final Vault vault;

  @override
  State<_Versions> createState() => _VersionsState();
}

String _when(MaterialLocalizations loc, String iso) {
  final at = DateTime.tryParse(iso)?.toLocal();
  if (at == null) return iso;
  return '${loc.formatMediumDate(at)} ${loc.formatTimeOfDay(TimeOfDay.fromDateTime(at))}';
}

class _VersionsState extends State<_Versions> {
  List<GuideVersion>? _list;
  bool _failed = false;
  String? _brought;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    // A pending session is kept first, so it is in the list too.
    await widget.vault.keepGuideVersion();
    try {
      final list = await widget.vault.core.guideVersions();
      if (mounted) setState(() => _list = list);
    } on Object {
      if (mounted) setState(() => _failed = true);
    }
  }

  @override
  Widget build(BuildContext context) {
    final t = WellnessTokens.of(context);
    final loc = MaterialLocalizations.of(context);
    final list = _list;
    return SafeArea(
      child: ConstrainedBox(
        constraints: BoxConstraints(maxHeight: MediaQuery.sizeOf(context).height * 0.8),
        child: ListView(
          shrinkWrap: true,
          padding: const EdgeInsets.fromLTRB(
            WellnessSpace.lg,
            0,
            WellnessSpace.lg,
            WellnessSpace.lg,
          ),
          children: [
            Text(context.t(WellnessGuide.versions), style: Theme.of(context).textTheme.titleLarge),
            const SizedBox(height: WellnessSpace.xs),
            Text(context.t(WellnessGuide.versionsHint), style: TextStyle(color: t.text2)),
            const SizedBox(height: WellnessSpace.md),
            if (_failed)
              Text(context.t(WellnessCommon.saveFailed), style: TextStyle(color: t.clay))
            else if (list == null)
              const Center(child: CircularProgressIndicator.adaptive())
            else if (list.isEmpty)
              Text(context.t(WellnessGuide.versionsEmpty), style: TextStyle(color: t.text3))
            else
              CappedList(
                count: list.length,
                cap: 3,
                toggleKey: 'guide-versions-cap',
                row: (i) {
                  final v = list[i];
                  return ListTile(
                    key: ValueKey('version-${v.id}'),
                    contentPadding: EdgeInsets.zero,
                    title: Text(_when(loc, v.createdAt)),
                    subtitle: (PrefsScope.maybeOf(context)?.hideCounts ?? false)
                        ? null
                        : Text(context.tf(WellnessGuide.versionLines, {'n': '${v.lineCount}'})),
                    trailing: _brought == v.id
                        ? Text(
                            context.t(WellnessGuide.versionRestored),
                            style: TextStyle(color: t.signal),
                          )
                        : TextButton(
                            key: ValueKey('restore-${v.id}'),
                            onPressed: () async {
                              Feel.commit();
                              await widget.vault.restoreGuideVersion(v.id);
                              if (mounted) setState(() => _brought = v.id);
                            },
                            child: Text(context.t(WellnessGuide.versionRestore)),
                          ),
                  );
                },
                showAllLabel: () => cappedShowAll(context, list.length),
                showFewerLabel: context.t(S.showFewer),
              ),
          ],
        ),
      ),
    );
  }
}

/// Notes for my provider: the member's own words and counts for the last
/// 30 days, to copy and hand over. The core picks what goes in.
class ProviderNoteScreen extends StatefulWidget {
  const ProviderNoteScreen({super.key, required this.vault});
  final Vault vault;

  @override
  State<ProviderNoteScreen> createState() => _ProviderNoteScreenState();
}

class _ProviderNoteScreenState extends State<ProviderNoteScreen> {
  ProviderNote? _note;
  Failure? _failure;
  bool _copied = false;

  void _loadNote() {
    widget.vault.core
        .providerNote(widget.vault.todayKey, 30)
        .then(
          (n) {
            if (mounted) {
              setState(() {
                _note = n;
                _failure = null;
              });
            }
          },
          onError: (Object e) {
            if (!mounted) return;
            setState(
              () => _failure = e is Failure ? e : const Failure(kind: FailureKind.store, code: ''),
            );
          },
        );
  }

  @override
  void initState() {
    super.initState();
    _loadNote();
    // The name on the account, as the web puts it first; none offline.
    if (!widget.vault.preview) {
      widget.vault.core.memberName().then((n) {
        if (mounted) setState(() => _name = n);
      }, onError: (_) {});
    }
  }

  String? _name;

  String _avg(BuildContext context, int? tenths) {
    if (tenths == null) return '—';
    final s = (tenths / 10).toStringAsFixed(1);
    return context.isFrench ? s.replaceAll('.', ',') : s;
  }

  /// The document, in the member's language (the web's composeProviderNote).
  String _compose(BuildContext context, ProviderNote n) {
    String t(Msg m) => context.t(m);
    final lines = <String>[
      t(WellnessProviderNote.heading).toUpperCase(),
      [
        ?_name,
        '${t(WellnessProviderNote.period)}: ${n.days} ${t(WellnessProviderNote.days)}',
      ].join(' — '),
      '',
      '${t(WellnessProviderNote.checkins)}: ${n.checkins}',
      '  ${t(WellnessProviderNote.moodAvg)} ${_avg(context, n.moodAvgTenths)}/5 · '
          '${t(WellnessProviderNote.energyAvg)} ${_avg(context, n.energyAvgTenths)}/5',
    ];
    if (n.guideLines.isNotEmpty) {
      lines
        ..add('')
        ..add('${t(WellnessProviderNote.words)}:')
        ..addAll(n.guideLines.map((g) => '  - $g'));
    }
    if (n.notes.isNotEmpty) {
      lines
        ..add('')
        ..add('${t(WellnessProviderNote.notes)}:')
        ..addAll(n.notes.map((c) => '  ${c.day} — "${c.note}"'));
    }
    if (n.record.isNotEmpty) {
      lines
        ..add('')
        ..add('${t(WellnessProviderNote.items)}:');
      for (final MapEntry(key: kind, value: label) in WellnessProviderNote.kinds.entries) {
        final items = n.record.where((r) => r.kind == kind).toList();
        if (items.isEmpty) continue;
        lines.add('  ${t(label)}:');
        for (final r in items) {
          final when = r.occurredOn == null ? '' : ' (${r.occurredOn})';
          final note = r.note == null ? '' : ' — ${r.note}';
          lines.add('    - ${r.title}$when$note');
        }
      }
    }
    if (n.habits.isNotEmpty) {
      lines
        ..add('')
        ..add('${t(WellnessProviderNote.habits)}:')
        ..addAll(n.habits.map((h) => '  - ${h.name}: ${h.days} ${t(WellnessProviderNote.days)}'));
    }
    lines
      ..add('')
      ..add(t(WellnessProviderNote.footer));
    return lines.join('\n');
  }

  @override
  Widget build(BuildContext context) {
    final t = WellnessTokens.of(context);
    final n = _note;
    final doc = n == null ? null : _compose(context, n);
    return Scaffold(
      appBar: AppBar(
        title: Text(context.t(WellnessProviderNote.title)),
        actions: [
          if (doc != null)
            TextButton.icon(
              key: const ValueKey('provider-copy'),
              onPressed: () async {
                await Clipboard.setData(ClipboardData(text: doc));
                Feel.commit();
                if (mounted) setState(() => _copied = true);
              },
              icon: const Icon(LucideIcons.copy, size: 16),
              label: Text(
                context.t(_copied ? WellnessProviderNote.copied : WellnessProviderNote.copy),
              ),
            ),
        ],
      ),
      body: SafeArea(
        child: doc == null
            ? Center(
                child: switch (_failure) {
                  null => const CircularProgressIndicator.adaptive(),
                  final f => Padding(
                    padding: const EdgeInsets.all(WellnessSpace.lg),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(
                          context.t(failureMessage(f)),
                          key: const ValueKey('provider-failure'),
                          textAlign: TextAlign.center,
                          style: TextStyle(color: t.text2),
                        ),
                        TextButton(
                          key: const ValueKey('provider-retry'),
                          onPressed: () {
                            setState(() => _failure = null);
                            _loadNote();
                          },
                          child: Text(context.t(WellnessCommon.tryAgain)),
                        ),
                      ],
                    ),
                  ),
                },
              )
            : ListView(
                padding: const EdgeInsets.all(WellnessSpace.lg),
                children: [
                  CopyableText(
                    doc,
                    textKey: const ValueKey('provider-doc'),
                    style: TextStyle(color: t.text1, height: 1.6),
                  ),
                ],
              ),
      ),
    );
  }
}
