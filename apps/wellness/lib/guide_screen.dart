// The field guide: the member's own notes on how they work, nine sections
// in a fixed order, one scroll (the web's GuidePage). Nothing here is ever
// complete or due: counts only, and an empty section is a fine place to
// start. Each section but the hard-day card can be shared with Mira; the
// hard-day card stays the member's alone. The core holds the rules (which
// kinds a section takes, the day modes, what Mira may touch).
//
// Not native yet: earlier versions, gentle checks, links and sign pairs,
// provider notes, and markers (off on the web too).

import 'package:dutiva_bridge/dutiva_bridge.dart';
import 'package:dutiva_design/wellness.dart';
import 'package:dutiva_l10n/dutiva_l10n.dart';
import 'package:dutiva_l10n/wellness.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import 'adaptive.dart';
import 'guide_links.dart';
import 'vault.dart';

/// "3 lines across 2 sections", as the web counts them.
Msg guideCountLine(List<GuideLine> lines) {
  if (lines.isEmpty) return WellnessGuide.emptyCount;
  if (lines.length == 1) return WellnessGuide.countOne;
  final sections = lines.map((l) => l.section).toSet().length;
  return Msg(
    WellnessGuide.count.en
        .replaceAll('{lines}', '${lines.length}')
        .replaceAll('{sections}', '$sections'),
    WellnessGuide.count.fr
        .replaceAll('{lines}', '${lines.length}')
        .replaceAll('{sections}', '$sections'),
  );
}

class GuideScreen extends StatelessWidget {
  const GuideScreen({super.key, required this.vault});
  final Vault vault;

  @override
  Widget build(BuildContext context) {
    final t = WellnessTokens.of(context);
    final text = Theme.of(context).textTheme;
    return ListenableBuilder(
      listenable: vault,
      builder: (context, _) => Scaffold(
        appBar: AppBar(title: Text(context.t(WellnessGuide.title))),
        body: SafeArea(
          child: Align(
            alignment: Alignment.topCenter,
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: wellnessReadingColumn),
              child: ListView(
                padding: const EdgeInsets.all(WellnessSpace.lg),
                children: [
                  Text(context.t(WellnessGuide.intro), style: text.bodyLarge),
                  const SizedBox(height: WellnessSpace.sm),
                  Text(
                    '${context.t(guideCountLine(vault.guide.lines))} · '
                    '${context.t(WellnessGuide.private)}',
                    style: TextStyle(color: t.text3, fontSize: WellnessTypeScale.bodySmall),
                  ),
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

  Future<void> _add() async {
    final body = _body.text;
    final vault = widget.vault;
    final id = await vault.addGuideLine(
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
      style: TextStyle(color: t.accentStrong, fontWeight: FontWeight.w600),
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
            style: TextStyle(color: t.text, fontStyle: FontStyle.italic),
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
        final label = linkLabel(context, cat, c.linkType, c.linkRef) ?? c.label;
        offers.add((
          'fg5',
          [
            TextSpan(text: '${context.tf(WellnessGuide.fg5, {'label': label})} '),
            action(WellnessGuide.fg5Link, () => setState(() => _link = c)),
          ],
        ));
      }
    }
    if (g.namesLabel && !_dismissed.contains('fg7')) {
      offers.add(('fg7', [TextSpan(text: context.t(WellnessGuide.fg7))]));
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
                child: Icon(LucideIcons.feather, size: 12, color: t.accentStrong),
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
            ..._lines(context, lines),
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
                  '→ ${linkLabel(context, _cat, l.linkType, l.linkRef) ?? l.label}',
                  key: const ValueKey('draft-link'),
                  style: TextStyle(color: t.accentStrong, fontSize: WellnessTypeScale.label),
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
                  onPressed: _body.text.trim().isEmpty ? null : _add,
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
                    icon: Icon(LucideIcons.sparkles, size: 14, color: t.accentStrong),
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
  List<Widget> _lines(BuildContext context, List<GuideLine> lines) {
    final t = WellnessTokens.of(context);
    Widget item(GuideLine l) => _LineItem(vault: widget.vault, line: l, kinds: _kinds, cat: _cat);
    if (section == 's5') {
      // Each sign with the moves that answer it, then the rest.
      final paired = {for (final l in lines) l.pairId};
      return [
        for (final sign in lines.where((l) => l.kind == 'sign' && paired.contains(l.id))) ...[
          item(sign),
          for (final m in lines.where((l) => l.pairId == sign.id))
            Padding(
              key: ValueKey('paired-${m.id}'),
              padding: const EdgeInsetsDirectional.only(start: WellnessSpace.lg),
              child: item(m),
            ),
        ],
        for (final l in lines.where((l) => l.pairId == null && !paired.contains(l.id))) item(l),
      ];
    }
    if (section != 's4') {
      return [for (final l in lines) item(l)];
    }
    return [
      for (final m in ['full', 'steady', 'low'])
        if (lines.any((l) => (l.mode ?? 'steady') == m)) ...[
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
          for (final l in lines.where((l) => (l.mode ?? 'steady') == m)) item(l),
        ],
    ];
  }
}

class _LineItem extends StatelessWidget {
  const _LineItem({required this.vault, required this.line, required this.kinds, this.cat});
  final Vault vault;
  final GuideLine line;
  final List<String> kinds;
  final GuideCatalog? cat;

  Future<void> _link(BuildContext context) async {
    final picked = await pickLink(context, cat, linked: line.linkType != null);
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
    body.dispose();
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
          Text(line.body, style: TextStyle(color: t.text, height: 1.55)),
          if ((line.linkType, line.linkRef) case (final type?, final ref?))
            if (linkLabel(context, cat, type, ref) case final label?)
              TextButton.icon(
                key: ValueKey('open-link-${line.id}'),
                style: TextButton.styleFrom(padding: EdgeInsets.zero),
                onPressed: () => openLink(context, vault, cat, type, ref),
                icon: Icon(LucideIcons.link, size: 14, color: t.accentStrong),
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
                  style: TextStyle(color: t.accentStrong, fontSize: WellnessTypeScale.label),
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
