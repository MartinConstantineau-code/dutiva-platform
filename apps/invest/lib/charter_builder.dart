// Writing the Charter (phase 8 of docs/archive/plans/invest-native.md): the
// draft's ten articles, as the web's builder has them. Every edit goes
// through the core (`Book.editDraft`), which keeps each field's rule, the
// lint, the figures under the fields and what each answer becomes; the
// app only draws them and collects the holder's words. Edits land on the
// device at once and are sent a moment after the last one.
//
// On a phone the articles are a list, each opening its own page; on a
// wide window the list sits beside the article being written. Each
// article ends with what it becomes, what is left in it, and Tally's
// interview on it.

import 'dart:convert';

import 'package:dutiva_bridge/invest.dart';
import 'package:dutiva_design/dutiva_design.dart';
import 'package:dutiva_l10n/dutiva_l10n.dart';
import 'package:dutiva_l10n/invest.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:material_ui/material_ui.dart';

import 'adaptive.dart';
import 'book.dart';
import 'failures.dart';
import 'tally_screen.dart' show openChat;

typedef _A = InvestCharterArticles;

/// The ten articles: title and the question each answers.
const articleTitles = <String, (Msg, Msg)>{
  'a1': (_A.a1, _A.a1q),
  'a2': (_A.a2, _A.a2q),
  'a3': (_A.a3, _A.a3q),
  'a4': (_A.a4, _A.a4q),
  'a5': (_A.a5, _A.a5q),
  'a6': (_A.a6, _A.a6q),
  'a7': (_A.a7, _A.a7q),
  'a8': (_A.a8, _A.a8q),
  'a9': (_A.a9, _A.a9q),
  'a10': (_A.a10, _A.a10q),
};

const accountLabels = <String, Msg>{
  'tfsa': _A.tfsa,
  'rrsp': _A.rrsp,
  'fhsa': _A.fhsa,
  'lira': _A.lira,
  'nonreg': _A.nonreg,
};

const sleeveLabels = <String, Msg>{
  'core': _A.sleeveCore,
  'conviction': _A.sleeveConviction,
  'speculation': _A.sleeveSpeculation,
};

const profileLabels = <String, Msg>{
  'conservative': _A.profConservative,
  'balanced': _A.profBalanced,
  'growth': _A.profGrowth,
  'aggressive': _A.profAggressive,
};

void _say(BuildContext context, String text) =>
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(text)));

void _explain(BuildContext context, Failure f) => _say(
  context,
  context.t(f.kind == FailureKind.offline ? InvestCharter.offline : failureMessage(f)),
);

String _pct(BuildContext context, String? p) => formatPct(p ?? '', french: context.isFrench);

String _money(BuildContext context, Book book, String? v) =>
    formatMoney(v ?? '0', book.draft?.currency ?? 'CAD', french: context.isFrench);

/// A number from the body as the holder would type it: `5000`, `6,6`.
String _numText(BuildContext context, Object? v) {
  if (v is! num) return '';
  final s = v == v.roundToDouble() ? v.toInt().toString() : v.toString();
  return context.isFrench ? s.replaceAll('.', ',') : s;
}

/// One finding as a fix-it line (the web's `lintLine`): never a rule id.
String lintLine(BuildContext context, CharterFinding f) {
  final lines = InvestCharterChecks.lines;
  final ref = f.subject ?? '';
  final n = '${f.count ?? 0}';
  Msg pick(String key) => lines[key] ?? Msg(key, key);
  switch (f.id) {
    case 'CH2':
      if (f.article == 'a1') return context.t(pick('CH2_a1'));
      if (f.count == 0) return context.t(pick('CH2_none'));
      return ref.isEmpty
          ? context.t(pick('CH2_goalUnnamed'))
          : context.tf(pick('CH2_goal'), {'ref': ref});
    case 'CH3':
      return f.article == 'a5'
          ? context.tf(pick('CH3_sleeves'), {'n': n})
          : context.tf(pick('CH3_rule'), {'ref': ref});
    case 'CH4':
      return f.article == 'a8' ? context.t(pick('CH4_words')) : context.tf(pick('CH4'), {'n': n});
    case 'CH12':
      final account = accountLabels[ref];
      return context.tf(pick('CH12'), {'ref': account == null ? ref : context.t(account)});
    case 'CH1' || 'CH7' || 'CH16' || 'CH25':
      return context.tf(pick(f.id), {'ref': ref});
    case 'CH18' || 'CH20':
      return context.tf(pick(f.id), {'n': n});
    default:
      return context.t(pick(f.id));
  }
}

/// What one answer became, in words.
String compiledText(BuildContext context, Book book, CompiledLine l) {
  final a = l.args;
  String arg(int i) => i < a.length ? a[i] : '';
  String label(Map<String, Msg> m, String k) => m[k] == null ? k : context.t(m[k]!);
  String pct(int i) => _pct(context, arg(i));
  String money(int i) => _money(context, book, arg(i));
  String day(int i) => formatDay(arg(i), french: context.isFrench);
  if (l.key == 'reason' || l.key == 'text') return arg(0);
  final msg = InvestCharterBuilder.compiled[l.key];
  if (msg == null) return a.join(' ');
  final values = switch (l.key) {
    'goal' => [arg(0), arg(1).isEmpty ? '—' : money(1), arg(2).isEmpty ? '' : ' · ${day(2)}'],
    'goal_monthly' => [arg(0), money(1)],
    'base_case' || 'tolerance' || 'capacity' || 'precommit' || 'fee_budget' => [pct(0)],
    'binding' => [label(profileLabels, arg(0)), pct(1)],
    'account_job' => [label(accountLabels, arg(0)), arg(1)],
    'account_room' => [label(accountLabels, arg(0)), money(1)],
    'sleeve' => [label(sleeveLabels, arg(0)), pct(1)],
    'sleeve_band' => [label(sleeveLabels, arg(0)), pct(1), pct(2)],
    'theme_cap' => [arg(0), pct(1)],
    'tier' => [arg(0), pct(1), pct(2)],
    'trim' => [arg(0), pct(1), pct(2)],
    'monthly_in' => [money(0)],
    'momentum' => [arg(0), pct(1)],
    'annual_review' => [day(0)],
    _ => a,
  };
  return context.tf(msg, {for (final (i, v) in values.indexed) '$i': v});
}

/// Opens the builder, on [article] when given.
Future<void> openCharterBuilder(BuildContext context, Book book, {String? article}) =>
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => CharterBuilderScreen(book: book, article: article),
      ),
    );

class CharterBuilderScreen extends StatefulWidget {
  const CharterBuilderScreen({super.key, required this.book, this.article});
  final Book book;
  final String? article;

  @override
  State<CharterBuilderScreen> createState() => _CharterBuilderScreenState();
}

class _CharterBuilderScreenState extends State<CharterBuilderScreen> {
  late String _open = widget.article ?? 'a1';

  Book get book => widget.book;

  @override
  void dispose() {
    // Leaving the builder keeps what was typed: it goes out now.
    book.saveDraft();
    super.dispose();
  }

  void _pick(String article) {
    Feel.selection();
    if (MediaQuery.sizeOf(context).width >= wideBreakpoint) {
      setState(() => _open = article);
    } else {
      Navigator.of(context).push(
        MaterialPageRoute<void>(
          builder: (_) => _ArticleScreen(book: book, article: article),
        ),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: book,
      builder: (context, _) {
        final draft = book.draft;
        final wide = MediaQuery.sizeOf(context).width >= wideBreakpoint;
        return Scaffold(
          appBar: AppBar(title: Text(context.t(InvestCharterBuilder.builderTitle))),
          body: draft == null
              ? const Center(child: CircularProgressIndicator.adaptive())
              : wide
              ? Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    SizedBox(
                      width: 340,
                      child: _ArticleList(book: book, open: _open, onPick: _pick),
                    ),
                    const VerticalDivider(width: 1),
                    Expanded(
                      child: Align(
                        alignment: Alignment.topCenter,
                        child: ConstrainedBox(
                          constraints: const BoxConstraints(maxWidth: 720),
                          child: ArticleBody(key: ValueKey(_open), book: book, article: _open),
                        ),
                      ),
                    ),
                  ],
                )
              : _ArticleList(book: book, open: null, onPick: _pick),
        );
      },
    );
  }
}

Future<void> _useServerDraft(BuildContext context, Book book) async {
  final ok = await confirm(
    context,
    title: context.t(InvestCharterBuilder.useServerTitle),
    body: context.t(InvestCharterBuilder.useServerBody),
    confirmLabel: context.t(InvestCharterBuilder.useServer),
    cancelLabel: context.t(InvestCommon.cancel),
    destructive: true,
  );
  if (!ok || !context.mounted) return;
  try {
    await book.acceptServerCharterDraft();
    Feel.commit();
    if (context.mounted) _say(context, context.t(InvestCharterBuilder.serverVersionUsed));
  } on Failure catch (f) {
    if (context.mounted) _explain(context, f);
  }
}

/// The conflicted draft's explanation and explicit server-version choice.
class _ConflictNotice extends StatelessWidget {
  const _ConflictNotice({required this.book});
  final Book book;

  @override
  Widget build(BuildContext context) {
    final t = DutivaTokens.of(context);
    return Container(
      key: const ValueKey('draft-conflict'),
      padding: const EdgeInsets.all(Space.md),
      decoration: BoxDecoration(
        border: Border.all(color: t.warn),
        borderRadius: BorderRadius.circular(Radii.panel),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(context.t(InvestCharterBuilder.conflictBody)),
          const SizedBox(height: Space.sm),
          OutlinedButton(
            key: const ValueKey('draft-use-server'),
            onPressed: () => _useServerDraft(context, book),
            child: Text(context.t(InvestCharterBuilder.useServer)),
          ),
        ],
      ),
    );
  }
}

/// Where the draft stands: what is left, and whether it is saved.
class _DraftStatus extends StatelessWidget {
  const _DraftStatus({required this.book});
  final Book book;

  @override
  Widget build(BuildContext context) {
    final t = DutivaTokens.of(context);
    final d = book.draft!;
    final errors = d.findings.where((f) => f.severity == 'error').length;
    final failed = book.draftSaveFailure;
    final conflicted = d.conflicted;
    return Semantics(
      liveRegion: true,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            d.ready
                ? context.t(InvestCharterBuilder.sumDraftReady)
                : errors == 1
                ? context.t(InvestCharterBuilder.sumDraftOne)
                : context.tf(InvestCharterBuilder.sumDraft, {'n': '$errors'}),
            key: const ValueKey('draft-summary'),
            style: const TextStyle(fontWeight: FontWeight.w600),
          ),
          const SizedBox(height: Space.xs),
          Text(
            conflicted
                ? context.t(InvestCharterBuilder.conflictTitle)
                : failed != null
                ? context.t(
                    failed.kind == FailureKind.offline
                        ? InvestCharter.offline
                        : failureMessage(failed),
                  )
                : d.unsent
                ? context.t(InvestCharterBuilder.saving)
                : context.t(InvestCharterBuilder.saved),
            key: const ValueKey('draft-saved'),
            style: TextStyle(
              color: failed != null ? t.warn : t.text3,
              fontSize: TypeScale.bodySmall,
            ),
          ),
          if (conflicted) ...[const SizedBox(height: Space.sm), _ConflictNotice(book: book)],
        ],
      ),
    );
  }
}

class _ArticleList extends StatelessWidget {
  const _ArticleList({required this.book, required this.open, required this.onPick});
  final Book book;
  final String? open;
  final ValueChanged<String> onPick;

  @override
  Widget build(BuildContext context) {
    final t = DutivaTokens.of(context);
    final d = book.draft!;
    return ListView(
      key: const ValueKey('builder-articles'),
      padding: const EdgeInsets.all(Space.lg),
      children: [
        _DraftStatus(book: book),
        const SizedBox(height: Space.md),
        for (final (i, art) in d.articles.indexed)
          Card(
            margin: const EdgeInsets.only(bottom: Space.sm),
            clipBehavior: Clip.antiAlias,
            child: ListTile(
              key: ValueKey('article-${art.id}'),
              selected: open == art.id,
              leading: Text(
                '${i + 1}',
                style: TextStyle(
                  color: t.text3,
                  fontFeatures: const [FontFeature.tabularFigures()],
                ),
              ),
              title: Text(context.t(articleTitles[art.id]!.$1)),
              subtitle: Text(context.t(articleTitles[art.id]!.$2)),
              trailing: art.errors > 0
                  ? Text(
                      '${art.errors}',
                      semanticsLabel: context.t(InvestCharterChecks.lines['toFinish']!),
                      style: TextStyle(color: t.warn, fontWeight: FontWeight.w600),
                    )
                  : Icon(LucideIcons.check, color: t.pos, size: 18),
              onTap: () => onPick(art.id),
            ),
          ),
        const SizedBox(height: Space.md),
        Text(
          context.t(InvestCharterBuilder.disclaimer),
          style: TextStyle(color: t.text3, fontSize: TypeScale.label),
        ),
      ],
    );
  }
}

class _ArticleScreen extends StatelessWidget {
  const _ArticleScreen({required this.book, required this.article});
  final Book book;
  final String article;

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: Text(context.t(articleTitles[article]!.$1))),
    body: ListenableBuilder(
      listenable: book,
      builder: (context, _) =>
          book.draft == null ? const SizedBox.shrink() : ArticleBody(book: book, article: article),
    ),
  );
}

/// One article: its question, its fields, the figures under them, what it
/// becomes, what is left in it, and Tally's interview on it.
class ArticleBody extends StatelessWidget {
  const ArticleBody({super.key, required this.book, required this.article});
  final Book book;
  final String article;

  Future<void> _interview(BuildContext context) async {
    final opening = context.tf(InvestCharterBuilder.interviewAsk, {
      'article': article.toUpperCase(),
    });
    await book.saveDraft();
    if (!context.mounted) return;
    await openChat(context, book, null, interview: article, opening: opening);
  }

  @override
  Widget build(BuildContext context) {
    final t = DutivaTokens.of(context);
    final d = book.draft!;
    final body = jsonDecode(d.body) as Map<String, dynamic>;
    final art = d.articles.firstWhere((a) => a.id == article);
    final mine = d.findings.where((f) => f.article == article).toList();
    final f = _Fields(book: book, body: body);
    return ListView(
      key: ValueKey('article-body-$article'),
      padding: const EdgeInsets.all(Space.lg),
      children: [
        Text(
          context.t(articleTitles[article]!.$2),
          style: const TextStyle(fontSize: TypeScale.title, fontWeight: FontWeight.w600),
        ),
        if (MediaQuery.sizeOf(context).width < wideBreakpoint && d.conflicted) ...[
          const SizedBox(height: Space.sm),
          Text(
            context.t(InvestCharterBuilder.conflictTitle),
            style: TextStyle(color: t.warn, fontWeight: FontWeight.w600),
          ),
          const SizedBox(height: Space.xs),
          _ConflictNotice(book: book),
        ],
        const SizedBox(height: Space.md),
        ...switch (article) {
          'a1' => _a1(context, f, d),
          'a2' => _a2(context, f, d),
          'a3' => _a3(context, f, d),
          'a4' => _a4(context, f, d),
          'a5' => _a5(context, f, d),
          'a6' => _a6(context, f, d),
          'a7' => _a7(context, f, d),
          'a8' => _a8(context, f, d),
          'a9' => _a9(context, f, d),
          _ => _a10(context, f, d),
        },
        const SizedBox(height: Space.lg),
        Card(
          key: const ValueKey('compiled'),
          child: Padding(
            padding: const EdgeInsets.all(Space.lg),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  context.t(InvestCharterBuilder.compiledTitle),
                  style: const TextStyle(fontWeight: FontWeight.w600),
                ),
                Text(
                  context.t(InvestCharterBuilder.compiledHint),
                  style: TextStyle(color: t.text3, fontSize: TypeScale.label),
                ),
                const SizedBox(height: Space.sm),
                if (art.compiled.isEmpty)
                  Text(
                    context.t(InvestCharterBuilder.compiledNone),
                    style: TextStyle(color: t.text3),
                  ),
                for (final l in art.compiled)
                  Padding(
                    padding: const EdgeInsets.only(top: Space.xs),
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Container(
                          padding: const EdgeInsets.symmetric(horizontal: Space.sm, vertical: 1),
                          decoration: BoxDecoration(
                            borderRadius: BorderRadius.circular(Radii.pill),
                            border: Border.all(color: t.line),
                          ),
                          child: Text(
                            context.t(switch (l.kind) {
                              'number' => InvestCharterBuilder.kindNumber,
                              'rule' => InvestCharterBuilder.kindRule,
                              _ => InvestCharterBuilder.kindReason,
                            }),
                            style: TextStyle(color: t.text2, fontSize: TypeScale.label),
                          ),
                        ),
                        const SizedBox(width: Space.sm),
                        Expanded(
                          child: Text(
                            compiledText(context, book, l),
                            style: TextStyle(
                              color: l.kind == 'reason' ? t.text2 : t.text1,
                              fontStyle: l.kind == 'reason' ? FontStyle.italic : null,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
              ],
            ),
          ),
        ),
        if (mine.isNotEmpty) ...[const SizedBox(height: Space.md), _Findings(findings: mine)],
        const SizedBox(height: Space.md),
        OutlinedButton.icon(
          key: const ValueKey('ask-tally'),
          onPressed: () => _interview(context),
          icon: const Icon(LucideIcons.messageCircle, size: 18),
          label: Text(context.t(InvestCharterBuilder.askTally)),
        ),
      ],
    );
  }
}

/// What is left: what blocks signing first, then what is worth improving.
class _Findings extends StatelessWidget {
  const _Findings({required this.findings});
  final List<CharterFinding> findings;

  @override
  Widget build(BuildContext context) {
    final t = DutivaTokens.of(context);
    final errors = findings.where((f) => f.severity == 'error').toList();
    final warns = findings.where((f) => f.severity != 'error').toList();
    Widget group(String key, List<CharterFinding> list, Color color, IconData icon) => Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          context.t(InvestCharterChecks.lines[key]!),
          style: const TextStyle(fontWeight: FontWeight.w600),
        ),
        for (final f in list)
          Padding(
            padding: const EdgeInsets.only(top: Space.xs),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Icon(icon, size: 16, color: color),
                const SizedBox(width: Space.sm),
                Expanded(child: Text(lintLine(context, f))),
              ],
            ),
          ),
        const SizedBox(height: Space.sm),
      ],
    );
    return Column(
      key: const ValueKey('findings'),
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (errors.isNotEmpty) group('toFinish', errors, t.text3, LucideIcons.circleDashed),
        if (warns.isNotEmpty) group('toImprove', warns, t.warn, LucideIcons.triangleAlert),
      ],
    );
  }
}

// ── the fields ─────────────────────────────────────────────────────────

/// Reads the body by path and sends each change through the core.
class _Fields {
  _Fields({required this.book, required this.body});
  final Book book;
  final Map<String, dynamic> body;

  Object? at(String path) {
    Object? v = body;
    for (final seg in path.split('.')) {
      if (v is List) {
        final i = int.tryParse(seg);
        v = i == null || i >= v.length ? null : v[i];
      } else if (v is Map) {
        v = v[seg];
      } else {
        return null;
      }
    }
    return v;
  }

  List<Map<String, dynamic>> list(String path) =>
      ((at(path) as List?) ?? const []).cast<Map<String, dynamic>>();

  Future<void> edit(BuildContext context, String op, String path, [String value = '']) async {
    try {
      await book.editDraft(op, path, value);
    } on Failure catch (f) {
      if (context.mounted) _explain(context, f);
    }
  }

  Widget number(BuildContext context, String path, Msg label, {Msg? hint}) => _TextField(
    key: ValueKey('f-$path'),
    initial: _numText(context, at(path)),
    label: context.t(label),
    hint: hint == null ? null : context.t(hint),
    number: true,
    onChanged: (v) => edit(context, 'set', path, v),
  );

  Widget text(
    BuildContext context,
    String path,
    Msg label, {
    Msg? hint,
    Msg? example,
    int lines = 1,
  }) => _TextField(
    key: ValueKey('f-$path'),
    initial: (at(path) as String?) ?? '',
    label: context.t(label),
    hint: hint == null ? null : context.t(hint),
    example: example == null ? null : context.t(example),
    lines: lines,
    onChanged: (v) => edit(context, 'set', path, v),
  );

  Widget toggle(BuildContext context, String path, Msg label, {String? hint}) =>
      SwitchListTile.adaptive(
        key: ValueKey('f-$path'),
        contentPadding: EdgeInsets.zero,
        value: at(path) == true,
        title: Text(context.t(label)),
        subtitle: hint == null ? null : Text(hint),
        onChanged: (v) {
          Feel.selection();
          edit(context, 'set', path, '$v');
        },
      );

  Widget choice(
    BuildContext context,
    String path,
    Msg label,
    Map<String, Msg> options, {
    bool clearable = false,
  }) {
    final value = at(path) as String?;
    return _Labelled(
      label: context.t(label),
      child: Wrap(
        spacing: Space.sm,
        runSpacing: Space.xs,
        children: [
          for (final MapEntry(:key, value: msg) in options.entries)
            ChoiceChip(
              key: ValueKey('f-$path-$key'),
              label: Text(context.t(msg)),
              selected: value == key,
              onSelected: (on) {
                Feel.selection();
                edit(context, 'set', path, on ? key : (clearable ? '' : key));
              },
            ),
        ],
      ),
    );
  }

  Widget accounts(BuildContext context, String path, Msg label, {Msg? hint}) {
    final chosen = ((at(path) as List?) ?? const []).cast<String>();
    return _Labelled(
      label: context.t(label),
      hint: hint == null ? null : context.t(hint),
      child: Wrap(
        spacing: Space.sm,
        runSpacing: Space.xs,
        children: [
          for (final MapEntry(:key, value: msg) in accountLabels.entries)
            FilterChip(
              key: ValueKey('f-$path-$key'),
              label: Text(context.t(msg)),
              selected: chosen.contains(key),
              onSelected: (on) {
                Feel.selection();
                final next = [
                  for (final k in accountLabels.keys)
                    if (k == key ? on : chosen.contains(k)) k,
                ];
                edit(context, 'set', path, next.join(','));
              },
            ),
        ],
      ),
    );
  }

  Widget date(BuildContext context, String path, Msg label, {Msg? hint}) {
    final value = at(path) as String?;
    return _Labelled(
      label: context.t(label),
      hint: hint == null ? null : context.t(hint),
      child: Wrap(
        spacing: Space.sm,
        crossAxisAlignment: WrapCrossAlignment.center,
        children: [
          OutlinedButton.icon(
            key: ValueKey('f-$path'),
            icon: const Icon(LucideIcons.calendar, size: 16),
            label: Text(
              value == null || value.isEmpty ? '—' : formatDay(value, french: context.isFrench),
            ),
            onPressed: () async {
              final now = DateTime.now();
              final picked = await showAccessibleDatePicker(
                context: context,
                initialDate: DateTime.tryParse(value ?? '') ?? now,
                firstDate: DateTime(now.year - 5),
                lastDate: DateTime(now.year + 80),
              );
              if (picked == null || !context.mounted) return;
              String two(int n) => n.toString().padLeft(2, '0');
              await edit(
                context,
                'set',
                path,
                '${picked.year}-${two(picked.month)}-${two(picked.day)}',
              );
            },
          ),
          if (value != null && value.isNotEmpty)
            IconButton(
              tooltip: context.t(InvestCommon.remove),
              icon: const Icon(LucideIcons.x, size: 16),
              onPressed: () => edit(context, 'set', path, ''),
            ),
        ],
      ),
    );
  }

  Widget time(BuildContext context, String path, Msg label) {
    final value = (at(path) as String?) ?? '00:00';
    return OutlinedButton.icon(
      key: ValueKey('f-$path'),
      icon: const Icon(LucideIcons.clock, size: 16),
      label: Text('${context.t(label)} $value'),
      onPressed: () async {
        final parts = value.split(':');
        final picked = await showAccessibleTimePicker(
          context: context,
          initialTime: TimeOfDay(
            hour: int.tryParse(parts.first) ?? 0,
            minute: int.tryParse(parts.last) ?? 0,
          ),
        );
        if (picked == null || !context.mounted) return;
        String two(int n) => n.toString().padLeft(2, '0');
        await edit(context, 'set', path, '${two(picked.hour)}:${two(picked.minute)}');
      },
    );
  }

  /// A list the holder adds to and takes from, one card per row.
  Widget rows(
    BuildContext context,
    String path,
    Msg addLabel,
    String Function(Map<String, dynamic> row) rowLabel,
    List<Widget> Function(int i, Map<String, dynamic> row) fields,
  ) {
    final t = DutivaTokens.of(context);
    final items = list(path);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        for (final (i, row) in items.indexed)
          Card(
            key: ValueKey('row-$path-${row['id'] ?? i}'),
            margin: const EdgeInsets.only(bottom: Space.sm),
            child: Padding(
              padding: const EdgeInsets.fromLTRB(Space.lg, Space.sm, Space.sm, Space.lg),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Row(
                    children: [
                      Expanded(
                        child: Text(
                          rowLabel(row),
                          style: TextStyle(color: t.text2, fontWeight: FontWeight.w600),
                        ),
                      ),
                      IconButton(
                        key: ValueKey('remove-$path-$i'),
                        tooltip: context.t(InvestCommon.delete),
                        icon: const Icon(LucideIcons.trash2, size: 18),
                        onPressed: () async {
                          Feel.commit();
                          await edit(context, 'remove', '$path.$i');
                        },
                      ),
                    ],
                  ),
                  ...fields(i, row),
                ],
              ),
            ),
          ),
        Align(
          alignment: AlignmentDirectional.centerStart,
          child: TextButton.icon(
            key: ValueKey('add-$path'),
            onPressed: () {
              Feel.selection();
              edit(context, 'add', path);
            },
            icon: const Icon(LucideIcons.plus, size: 16),
            label: Text(context.t(addLabel)),
          ),
        ),
      ],
    );
  }
}

class _Labelled extends StatelessWidget {
  const _Labelled({required this.label, required this.child, this.hint});
  final String label;
  final String? hint;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final t = DutivaTokens.of(context);
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: Space.sm),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(label, style: TextStyle(color: t.text2)),
          if (hint != null)
            Text(
              hint!,
              style: TextStyle(color: t.text3, fontSize: TypeScale.label),
            ),
          const SizedBox(height: Space.xs),
          child,
        ],
      ),
    );
  }
}

/// A text or number field that keeps what the holder types: the core's
/// copy fills it once, and every change goes back through the core.
class _TextField extends StatefulWidget {
  const _TextField({
    super.key,
    required this.initial,
    required this.label,
    required this.onChanged,
    this.hint,
    this.example,
    this.number = false,
    this.lines = 1,
  });
  final String initial;
  final String label;
  final String? hint;
  final String? example;
  final bool number;
  final int lines;
  final ValueChanged<String> onChanged;

  @override
  State<_TextField> createState() => _TextFieldState();
}

class _TextFieldState extends State<_TextField> {
  late final _c = TextEditingController(text: widget.initial);

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.symmetric(vertical: Space.sm),
    child: TextField(
      controller: _c,
      minLines: widget.lines,
      maxLines: widget.lines == 1 ? 1 : widget.lines + 3,
      keyboardType: widget.number
          ? const TextInputType.numberWithOptions(decimal: true, signed: true)
          : (widget.lines > 1 ? TextInputType.multiline : TextInputType.text),
      style: widget.number ? const TextStyle(fontFeatures: [FontFeature.tabularFigures()]) : null,
      decoration: InputDecoration(
        labelText: widget.label,
        helperText: widget.hint,
        helperMaxLines: 4,
        hintText: widget.example,
      ),
      onChanged: widget.onChanged,
    ),
  );
}

class _Derived extends StatelessWidget {
  const _Derived(this.text, {this.warn = false});
  final String text;
  final bool warn;

  @override
  Widget build(BuildContext context) {
    final t = DutivaTokens.of(context);
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: Space.xs),
      child: Text(text, style: TextStyle(color: warn ? t.warn : t.text2, height: 1.4)),
    );
  }
}

Widget _group(BuildContext context, {Msg? title, Msg? hint, required List<Widget> children}) {
  final t = DutivaTokens.of(context);
  return Card(
    margin: const EdgeInsets.only(bottom: Space.md),
    child: Padding(
      padding: const EdgeInsets.all(Space.lg),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (title != null)
            Semantics(
              header: true,
              child: Text(context.t(title), style: const TextStyle(fontWeight: FontWeight.w600)),
            ),
          if (hint != null)
            Text(
              context.t(hint),
              style: TextStyle(color: t.text3, fontSize: TypeScale.label),
            ),
          ...children,
        ],
      ),
    ),
  );
}

// ── the articles (the web's articles/*.tsx) ────────────────────────────

List<Widget> _a1(BuildContext context, _Fields f, CharterDraft d) {
  final m = d.math;
  return [
    _group(
      context,
      children: [
        f.number(context, 'position.takeHomeMonthly', _A.takeHome),
        f.number(context, 'position.essentialSpendMonthly', _A.essential, hint: _A.essentialHint),
        f.number(context, 'position.otherIncomeMonthly', _A.otherIncome),
        f.number(context, 'position.netWorth', _A.netWorth),
        f.choice(context, 'position.employment', _A.employment, {
          'salaried': _A.empSalaried,
          'hourly': _A.empHourly,
          'self_employed': _A.empSelf,
          'variable': _A.empVariable,
        }),
      ],
    ),
    _group(
      context,
      title: _A.emergencyCash,
      hint: _A.emergencyHint,
      children: [
        f.number(context, 'position.emergencyCash', _A.emergencyCash),
        f.number(context, 'position.emergencyFloorMonths', _A.floor, hint: _A.floorHint),
        if (m.runwayMonths case final r?)
          _Derived(context.tf(_A.runwayIs, {'n': context.isFrench ? r.replaceAll('.', ',') : r})),
        if (m.savingsRatePct case final s?)
          _Derived(context.tf(_A.savingsIs, {'pct': _pct(context, s)})),
      ],
    ),
    _group(
      context,
      title: _A.debts,
      children: [
        f.rows(
          context,
          'position.debts',
          _A.addDebt,
          (r) => (r['name'] as String?)?.isNotEmpty == true
              ? r['name'] as String
              : context.t(_A.debtName),
          (i, _) => [
            f.text(context, 'position.debts.$i.name', _A.debtName),
            f.number(context, 'position.debts.$i.ratePct', _A.debtRate),
            f.number(context, 'position.debts.$i.balance', _A.debtBalance),
          ],
        ),
        f.number(context, 'position.debtRateThresholdPct', _A.debtThreshold),
      ],
    ),
    _group(
      context,
      title: _A.insurance,
      children: [
        f.toggle(context, 'position.insurance.life', _A.insLife),
        f.toggle(context, 'position.insurance.disability', _A.insDisability),
        f.toggle(context, 'position.insurance.criticalIllness', _A.insCritical),
        f.number(context, 'position.dependants', _A.dependants),
      ],
    ),
  ];
}

List<Widget> _a2(BuildContext context, _Fields f, CharterDraft d) {
  final book = f.book;
  String money(String? v) => _money(context, book, v);
  return [
    _group(
      context,
      hint: _A.goalsHint,
      children: [
        f.rows(
          context,
          'goals',
          _A.addGoal,
          (r) => (r['name'] as String?)?.isNotEmpty == true
              ? r['name'] as String
              : context.t(_A.goalName),
          (i, row) {
            final math = d.math.goals.where((g) => g.id == row['id']).firstOrNull;
            return [
              f.text(context, 'goals.$i.name', _A.goalName, example: _A.goalNameExample),
              f.number(context, 'goals.$i.targetReal', _A.goalAmount),
              f.date(context, 'goals.$i.targetDate', _A.goalDate),
              f.number(context, 'goals.$i.assignedBalance', _A.goalBalance),
              f.number(context, 'goals.$i.monthlyContribution', _A.goalMonthly),
              f.choice(context, 'goals.$i.priority', _A.goalPriority, {
                'essential': _A.prEssential,
                'important': _A.prImportant,
                'aspirational': _A.prAspirational,
              }),
              f.choice(context, 'goals.$i.flexibility', _A.goalFlex, {
                'fixed': _A.flexFixed,
                'date_flexible': _A.flexDate,
                'amount_flexible': _A.flexAmount,
              }),
              f.accounts(context, 'goals.$i.accounts', _A.goalAccounts),
              if (math != null && math.required_ != 'unknown') ...[
                _Derived(switch (math.required_) {
                  'funded' => context.t(_A.funded),
                  'unreachable' => context.t(_A.unreachable),
                  _ => context.tf(_A.needsRate, {'pct': _pct(context, math.requiredPct)}),
                }),
                if (math.fundedPct case final p?)
                  _Derived(
                    context.tf(_A.fundedRatio, {
                      'pct': _pct(context, p),
                      'rate': _pct(context, math.basePct),
                    }),
                  ),
                if (math.addMonthly case final add?) ...[
                  _Derived(
                    context.tf(_A.levers, {
                      'add': money(add),
                      'months': math.delayMonths == null ? '600+' : '${math.delayMonths}',
                      'cut': money(math.reduceTarget),
                    }),
                  ),
                  _Derived(context.t(_A.leversNote)),
                ],
              ],
            ];
          },
        ),
      ],
    ),
    _group(
      context,
      title: _A.assumptions,
      hint: _A.assumptionsHint,
      children: [
        for (final (key, label) in [
          ('cash', _A.mixCash),
          ('fixedIncome', _A.mixFixed),
          ('equity', _A.mixEquity),
        ])
          Padding(
            padding: const EdgeInsets.only(top: Space.sm),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(context.t(label), style: const TextStyle(fontWeight: FontWeight.w500)),
                Row(
                  children: [
                    for (final (s, sl) in [('low', _A.low), ('base', _A.base), ('high', _A.high)])
                      Expanded(
                        child: Padding(
                          padding: const EdgeInsetsDirectional.only(end: Space.sm),
                          child: f.number(context, 'assumptions.rows.$key.$s', sl),
                        ),
                      ),
                  ],
                ),
              ],
            ),
          ),
        f.text(context, 'assumptions.source', _A.assumptionsSource),
      ],
    ),
  ];
}

List<Widget> _a3(BuildContext context, _Fields f, CharterDraft d) {
  final m = d.math;
  final r = m.risk;
  String money(String? v) => _money(context, f.book, v);
  const factorLabels = <String, Msg>{
    'horizon': _A.factorHorizon,
    'runway': _A.factorRunway,
    'income': _A.factorIncome,
    'dependants': _A.factorDependants,
    'debt': _A.factorDebt,
    'share': _A.factorShare,
  };
  return [
    _group(
      context,
      title: _A.rehearsalTitle,
      hint: _A.rehearsalHint,
      children: [
        const SizedBox(height: Space.sm),
        Text(
          m.rehearsalHasValue
              ? context.tf(_A.rehearsalValue, {'value': money(m.rehearsalValue)})
              : context.t(_A.rehearsalNoValue),
        ),
        for (final drop in m.rehearsal)
          Card(
            key: ValueKey('drop-${drop.level}'),
            margin: const EdgeInsets.only(top: Space.sm),
            child: Padding(
              padding: const EdgeInsets.all(Space.md),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    context.tf(drop.months == null ? _A.rehearsalDropNoPay : _A.rehearsalDrop, {
                      'pct': _pct(context, '${drop.level}'),
                      'after': money(drop.after),
                      'loss': '−${money(drop.loss)}',
                      'months': context.isFrench
                          ? (drop.months ?? '0').replaceAll('.', ',')
                          : drop.months ?? '0',
                    }),
                    style: const TextStyle(fontWeight: FontWeight.w500),
                  ),
                  if (drop.level == 35) _Derived(context.t(_A.rehearsalHistory)),
                  f.choice(context, 'rehearsal.answers.${drop.level}', _A.rehearsalAsk, const {
                    'add': _A.ansAdd,
                    'hold': _A.ansHold,
                    'trim': _A.ansTrim,
                    'sell': _A.ansSell,
                  }),
                ],
              ),
            ),
          ),
        if (m.speculationValue case final v?)
          _Derived(
            context.tf(_A.sleeveRehearsal, {'value': money(v), 'loss': money(m.speculationLoss)}),
          ),
        f.text(
          context,
          'rehearsal.reason',
          _A.rehearsalReason,
          example: _A.rehearsalReasonExample,
          lines: 3,
        ),
      ],
    ),
    _group(
      context,
      title: _A.riskRead,
      children: [
        if (r.tolerancePct case final p?)
          _Derived(context.tf(_A.toleranceIs, {'pct': _pct(context, p)})),
        _Derived(
          context.tf(_A.capacityIs, {
            'pct': _pct(context, r.capacityPct),
            'score': '${r.capacityScore}',
          }),
        ),
        for (final factor in r.factors)
          Row(
            children: [
              Expanded(
                child: Text(context.t(factorLabels[factor.id] ?? Msg(factor.id, factor.id))),
              ),
              Text(
                context.tf(_A.factorPoints, {'n': '${factor.points}', 'max': '${factor.max}'}),
                style: const TextStyle(fontFeatures: [FontFeature.tabularFigures()]),
              ),
            ],
          ),
        if (r.profile case final p?)
          Padding(
            padding: const EdgeInsets.only(top: Space.sm),
            child: Text(
              context.tf(_A.bindingIs, {
                'profile': context.t(profileLabels[p] ?? Msg(p, p)),
                'pct': _pct(context, r.bindingPct),
              }),
              key: const ValueKey('binding'),
              style: const TextStyle(fontWeight: FontWeight.w600),
            ),
          ),
        if (r.needPct != null && r.profileReturnPct != null)
          _Derived(
            context.tf(_A.needIs, {
              'pct': _pct(context, r.needPct),
              'expected': _pct(context, r.profileReturnPct),
            }),
          ),
        for (final mm in r.mismatches)
          _Derived(
            context.t(switch (mm) {
              'need_above' => _A.mmNeedAbove,
              'tolerance_above' => _A.mmToleranceAbove,
              _ => _A.mmProfileAbove,
            }),
            warn: mm != 'profile_above',
          ),
      ],
    ),
  ];
}

List<Widget> _a4(BuildContext context, _Fields f, CharterDraft d) {
  final pack = d.math.pack;
  String money(String v) => _money(context, f.book, v);
  String day(String v) => formatDay(v, french: context.isFrench);
  const jobs = <String, Msg>{
    'tfsa': _A.jobTfsa,
    'rrsp': _A.jobRrsp,
    'fhsa': _A.jobFhsa,
    'lira': _A.jobLira,
    'nonreg': _A.jobNonreg,
  };
  final rules = <String, String>{
    'tfsa': context.tf(_A.ruleTfsa, {'limit': money(pack.tfsaLimit)}),
    'rrsp': context.tf(_A.ruleRrsp, {
      'pct': _pct(context, pack.rrspPct),
      'limit': money(pack.rrspLimit),
      'day': day(pack.rrspDeadline),
    }),
    'fhsa': context.tf(_A.ruleFhsa, {
      'annual': money(pack.fhsaAnnual),
      'lifetime': money(pack.fhsaLifetime),
    }),
    'lira': context.t(_A.ruleLira),
    'nonreg': context.tf(_A.ruleNonreg, {'limit': money(pack.foreignThreshold)}),
  };
  final t = DutivaTokens.of(context);
  return [
    Padding(
      padding: const EdgeInsets.only(bottom: Space.md),
      child: Text(
        context.tf(_A.accountsHint, {'v': pack.version, 'day': day(pack.retrieved)}),
        style: TextStyle(color: t.text2),
      ),
    ),
    for (final (i, acc) in f.list('accounts').indexed)
      Card(
        margin: const EdgeInsets.only(bottom: Space.md),
        child: Padding(
          padding: const EdgeInsets.all(Space.lg),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                context.t(accountLabels[acc['type']] ?? Msg('${acc['type']}', '${acc['type']}')),
                style: const TextStyle(fontWeight: FontWeight.w600),
              ),
              Text(
                rules[acc['type']] ?? '',
                style: TextStyle(color: t.text3, fontSize: TypeScale.label),
              ),
              SwitchListTile.adaptive(
                key: ValueKey('f-accounts.$i.held'),
                contentPadding: EdgeInsets.zero,
                value: acc['held'] == true,
                title: Text(context.t(_A.accHeld)),
                onChanged: (v) async {
                  Feel.selection();
                  await f.edit(context, 'set', 'accounts.$i.held', '$v');
                  // A new account starts with the web's job sentence.
                  final job = jobs[acc['type']];
                  if (v &&
                      (acc['job'] as String? ?? '').isEmpty &&
                      job != null &&
                      context.mounted) {
                    await f.edit(context, 'set', 'accounts.$i.job', context.t(job));
                  }
                },
              ),
              if (acc['held'] == true) ...[
                f.text(context, 'accounts.$i.job', _A.accJob),
                if (acc['type'] != 'nonreg' && acc['type'] != 'lira') ...[
                  f.number(context, 'accounts.$i.roomAvailable', _A.accRoom),
                  f.number(context, 'accounts.$i.contributedThisYear', _A.accContributed),
                ],
                if (acc['type'] == 'nonreg') ...[
                  f.number(context, 'accounts.$i.foreignCost', _A.accForeign),
                  f.toggle(context, 'accounts.$i.t1135Reminder', _A.accT1135),
                ],
              ],
            ],
          ),
        ),
      ),
    _group(
      context,
      title: _A.placementTitle,
      children: [
        for (final p in [_A.pl1, _A.pl2, _A.pl3, _A.pl4, _A.pl5, _A.pl6])
          Padding(
            padding: const EdgeInsets.only(top: Space.xs),
            child: Text('• ${context.t(p)}', style: TextStyle(color: t.text2)),
          ),
      ],
    ),
  ];
}

List<Widget> _a5(BuildContext context, _Fields f, CharterDraft d) {
  final m = d.math;
  const hints = <String, Msg>{
    'core': _A.sleeveCoreHint,
    'conviction': _A.sleeveConvictionHint,
    'speculation': _A.sleeveSpeculationHint,
  };
  const assets = <String, Msg>{
    'cash': _A.acCash,
    'fixed_income': _A.acFixed,
    'canadian_equity': _A.acCa,
    'us_equity': _A.acUs,
    'intl_equity': _A.acIntl,
    'crypto': _A.acCrypto,
    'other': _A.acOther,
  };
  return [
    _group(
      context,
      hint: _A.sleevesHint,
      children: [
        for (final s in sleeveLabels.keys)
          Padding(
            padding: const EdgeInsets.only(top: Space.md),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(
                  context.t(sleeveLabels[s]!),
                  style: const TextStyle(fontWeight: FontWeight.w600),
                ),
                Text(context.t(hints[s]!), style: TextStyle(color: DutivaTokens.of(context).text3)),
                f.number(context, 'allocation.sleeves.$s.targetPct', _A.sleeveTarget),
                f.choice(context, 'allocation.sleeves.$s.band.type', _A.bandType, const {
                  'abs': _A.bandAbs,
                  'rel': _A.bandRel,
                }),
                f.number(
                  context,
                  'allocation.sleeves.$s.band.width',
                  f.at('allocation.sleeves.$s.band.type') == 'rel' ? _A.bandRel : _A.bandAbs,
                ),
                f.text(context, 'allocation.sleeves.$s.reason', _A.reason, hint: _A.reasonHint),
              ],
            ),
          ),
        if (m.sleeveSumOff)
          _Derived(context.tf(_A.sleeveSum, {'pct': _pct(context, m.sleeveSumPct)}), warn: true),
        f.accounts(
          context,
          'allocation.speculationAccounts',
          _A.specAccounts,
          hint: _A.specAccountsHint,
        ),
      ],
    ),
    _group(
      context,
      title: _A.assetTitle,
      children: [
        for (final MapEntry(:key, value: label) in assets.entries)
          f.number(context, 'allocation.assetClasses.$key', label),
        _Derived(context.tf(_A.equityIs, {'pct': _pct(context, m.equityPct)})),
      ],
    ),
    _group(
      context,
      title: _A.themesTitle,
      hint: _A.themesHint,
      children: [
        f.rows(
          context,
          'allocation.themes',
          _A.addTheme,
          (r) => (r['name'] as String?)?.isNotEmpty == true
              ? r['name'] as String
              : context.t(_A.themeName),
          (i, row) => [
            f.text(
              context,
              'allocation.themes.$i.name',
              _A.themeName,
              example: _A.themeNameExample,
            ),
            f.number(context, 'allocation.themes.$i.capPct', _A.themeCap),
            _TextField(
              key: ValueKey('f-allocation.themes.$i.symbols'),
              initial: ((row['symbols'] as List?) ?? const []).join(', '),
              label: context.t(_A.themeSymbols),
              example: 'AMAT, AMD, ARM',
              onChanged: (v) => f.edit(context, 'set', 'allocation.themes.$i.symbols', v),
            ),
            _TextField(
              key: ValueKey('f-allocation.themes.$i.partial'),
              initial: [
                for (final MapEntry(:key, :value) in ((row['partial'] as Map?) ?? const {}).entries)
                  '$key:${((value as num) * 100).round()}',
              ].join(', '),
              label: context.t(_A.themePartial),
              example: 'MSFT:40',
              onChanged: (v) => f.edit(context, 'set', 'allocation.themes.$i.partial', v),
            ),
            f.text(context, 'allocation.themes.$i.reason', _A.reason),
          ],
        ),
        f.number(context, 'allocation.otherThemeCapPct', _A.otherThemeCap),
      ],
    ),
  ];
}

List<Widget> _a6(BuildContext context, _Fields f, CharterDraft d) {
  const tiers = <String, Msg>{'t1': _A.t1, 't2': _A.t2, 't3': _A.t3, 't4': _A.t4};
  return [
    _group(
      context,
      hint: _A.tiersHint,
      children: [
        for (final MapEntry(:key, value: label) in tiers.entries)
          Padding(
            padding: const EdgeInsets.only(top: Space.sm),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(context.t(label), style: const TextStyle(fontWeight: FontWeight.w500)),
                Row(
                  children: [
                    Expanded(
                      child: f.number(context, 'positions.tiers.$key.costCapPct', _A.costCap),
                    ),
                    const SizedBox(width: Space.sm),
                    Expanded(
                      child: f.number(context, 'positions.tiers.$key.marketCapPct', _A.marketCap),
                    ),
                  ],
                ),
              ],
            ),
          ),
        _Derived(context.t(_A.tierRule)),
      ],
    ),
    _group(
      context,
      title: _A.letRunTitle,
      hint: _A.letRunHint,
      children: [
        f.rows(
          context,
          'positions.letRun',
          _A.addLetRun,
          (r) => (r['symbol'] as String?)?.isNotEmpty == true
              ? r['symbol'] as String
              : context.t(_A.symbol),
          (i, _) => [
            f.text(context, 'positions.letRun.$i.symbol', _A.symbol),
            f.text(context, 'positions.letRun.$i.reason', _A.reason),
            f.date(context, 'positions.letRun.$i.until', _A.letRunUntil),
          ],
        ),
      ],
    ),
    _group(
      context,
      title: _A.trimTitle,
      hint: _A.trimHint,
      children: [
        f.rows(
          context,
          'positions.trimLadders',
          _A.addTrim,
          (r) => (r['symbol'] as String?)?.isNotEmpty == true
              ? r['symbol'] as String
              : context.t(_A.symbol),
          (i, _) => [
            f.text(context, 'positions.trimLadders.$i.symbol', _A.symbol),
            f.number(context, 'positions.trimLadders.$i.abovePct', _A.trimAbove),
            f.number(context, 'positions.trimLadders.$i.trimToPct', _A.trimTo),
          ],
        ),
      ],
    ),
    _group(
      context,
      title: _A.ownTitle,
      hint: _A.ownHint,
      children: [
        f.rows(
          context,
          'positions.ownRules',
          _A.addOwn,
          (r) => (r['text'] as String?)?.isNotEmpty == true
              ? r['text'] as String
              : context.t(_A.ownTitle),
          (i, row) {
            final missing = d.math.ownRules.where((o) => o.id == row['id']).firstOrNull?.missing;
            return [
              f.text(context, 'positions.ownRules.$i.text', _A.ownTitle, example: _A.ownExample),
              if (missing != null)
                _Derived(
                  context.t(switch (missing) {
                    'number' => _A.ownMissingNumber,
                    'unit' => _A.ownMissingUnit,
                    _ => _A.ownMissingSubject,
                  }),
                  warn: true,
                ),
              f.text(context, 'positions.ownRules.$i.reason', _A.reason),
            ];
          },
        ),
      ],
    ),
  ];
}

List<Widget> _a7(BuildContext context, _Fields f, CharterDraft d) {
  const steps = <String, Msg>{
    'emergency': _A.wfEmergency,
    'debt': _A.wfDebt,
    'fhsa': _A.wfFhsa,
    'rrsp': _A.wfRrsp,
    'tfsa': _A.wfTfsa,
    'nonreg': _A.wfNonreg,
  };
  final waterfall = ((f.at('cashFlow.waterfall') as List?) ?? const []).cast<String>();
  final m = d.math;
  return [
    _group(
      context,
      children: [
        f.number(context, 'cashFlow.amount', _A.contribution),
        f.text(context, 'cashFlow.source', _A.source, example: _A.sourceExample),
        f.choice(context, 'cashFlow.frequency', _A.frequency, const {
          'weekly': _A.freqWeekly,
          'biweekly': _A.freqBiweekly,
          'semimonthly': _A.freqSemimonthly,
          'monthly': _A.freqMonthly,
        }),
        if (m.plannedMonthly case final p?)
          _Derived(
            context.tf(_A.goalsSum, {
              'planned': _money(context, f.book, p),
              'goals': _money(context, f.book, m.goalsMonthly),
            }),
          ),
      ],
    ),
    _group(
      context,
      title: _A.waterfall,
      hint: _A.waterfallHint,
      children: [
        for (final (i, step) in waterfall.indexed)
          ListTile(
            key: ValueKey('step-$step'),
            contentPadding: EdgeInsets.zero,
            leading: Text('${i + 1}'),
            title: Text(context.t(steps[step] ?? Msg(step, step))),
            trailing: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                IconButton(
                  tooltip: '${context.t(_A.moveUp)} — ${context.t(steps[step] ?? Msg(step, step))}',
                  icon: const Icon(LucideIcons.arrowUp, size: 18),
                  onPressed: i == 0 ? null : () => f.edit(context, 'up', 'cashFlow.waterfall.$i'),
                ),
                IconButton(
                  tooltip:
                      '${context.t(_A.moveDown)} — ${context.t(steps[step] ?? Msg(step, step))}',
                  icon: const Icon(LucideIcons.arrowDown, size: 18),
                  onPressed: i == waterfall.length - 1
                      ? null
                      : () => f.edit(context, 'down', 'cashFlow.waterfall.$i'),
                ),
              ],
            ),
          ),
      ],
    ),
    _group(
      context,
      title: _A.deployment,
      children: [
        f.choice(context, 'cashFlow.deployment', _A.deployment, const {
          'recurring': _A.depRecurring,
          'lump_sum': _A.depLump,
          'split': _A.depSplit,
        }),
        f.number(context, 'cashFlow.windfallMonths', _A.windfall),
        f.text(context, 'cashFlow.broker', _A.broker),
        f.text(context, 'cashFlow.orderTypeRule', _A.orderRule, example: _A.orderRuleExample),
      ],
    ),
  ];
}

List<Widget> _a8(BuildContext context, _Fields f, CharterDraft d) {
  final momentumOn = f.at('behaviour.guardrails.momentum.on') == true;
  final quietOn = f.at('behaviour.guardrails.quietHours.on') == true;
  return [
    _group(
      context,
      title: _A.precommitTitle,
      hint: _A.precommitHint,
      children: [
        f.rows(
          context,
          'behaviour.precommitments',
          _A.addPrecommit,
          (r) => _pct(context, _numText(context, r['drawdownPct']).replaceAll(',', '.')),
          (i, _) => [
            f.number(context, 'behaviour.precommitments.$i.drawdownPct', _A.precommitAt),
            f.text(
              context,
              'behaviour.precommitments.$i.myWords',
              _A.precommitWords,
              example: _A.rehearsalReasonExample,
              lines: 2,
            ),
          ],
        ),
      ],
    ),
    _group(
      context,
      title: _A.coolingOff,
      hint: _A.coolingOffHint,
      children: [f.number(context, 'behaviour.coolingOffHours', _A.coolingOff)],
    ),
    _group(
      context,
      title: _A.guardrails,
      hint: _A.breakGlass,
      children: [
        f.number(context, 'behaviour.guardrails.maxOutOfPlanPerMonth', _A.grMaxOut),
        f.toggle(context, 'behaviour.guardrails.margin', _A.grMargin),
        f.toggle(
          context,
          'behaviour.guardrails.momentum.on',
          _A.grMomentumOn,
          hint: context.tf(_A.grMomentum, {
            'days': _numText(context, f.at('behaviour.guardrails.momentum.days')),
            'pct': _pct(
              context,
              _numText(context, f.at('behaviour.guardrails.momentum.risePct')).replaceAll(',', '.'),
            ),
          }),
        ),
        if (momentumOn) ...[
          f.number(context, 'behaviour.guardrails.momentum.days', _A.grMomentumDays),
          f.number(context, 'behaviour.guardrails.momentum.risePct', _A.grMomentumRise),
        ],
        f.number(context, 'behaviour.guardrails.headlineHours', _A.grHeadline),
        f.toggle(context, 'behaviour.guardrails.quietHours.on', _A.grQuiet),
        if (quietOn)
          Wrap(
            spacing: Space.sm,
            runSpacing: Space.sm,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              f.time(context, 'behaviour.guardrails.quietHours.from', _A.grFrom),
              f.time(context, 'behaviour.guardrails.quietHours.to', _A.grTo),
              Text(
                context.tf(_A.grQuietZone, {
                  'tz':
                      (f.at('behaviour.guardrails.quietHours.tz') as String?) ?? 'America/Toronto',
                }),
                style: TextStyle(color: DutivaTokens.of(context).text3, fontSize: TypeScale.label),
              ),
            ],
          ),
      ],
    ),
  ];
}

List<Widget> _a9(BuildContext context, _Fields f, CharterDraft d) {
  final m = d.math;
  const risks = <String, Msg>{
    'market': _A.rkMarket,
    'inflation': _A.rkInflation,
    'cash_needed': _A.rkCashNeeded,
    'job_loss': _A.rkJobLoss,
    'disability': _A.rkDisability,
    'death': _A.rkDeath,
    'concentration': _A.rkConcentration,
    'platform': _A.rkPlatform,
  };
  const playbooks = <String, (Msg, Msg)>{
    'income_drop': (_A.pbIncomeDrop, _A.pbIncomeDropEx),
    'windfall': (_A.pbWindfall, _A.pbWindfallEx),
    'goal_miss': (_A.pbGoalMiss, _A.pbGoalMissEx),
    'life_event': (_A.pbLifeEvent, _A.pbLifeEventEx),
  };
  String money(String? v) => _money(context, f.book, v);
  return [
    _group(
      context,
      children: [
        f.number(context, 'costsRisks.feeBudgetPct', _A.feeBudget),
        f.number(context, 'costsRisks.weightedMerPct', _A.merNow),
        f.number(context, 'costsRisks.fxCostPct', _A.fxNow),
        if (m.feeValue case final v?)
          _Derived(
            context.tf(_A.feeDollars, {
              'value': money(v),
              'pct': _pct(context, m.feePct),
              'dollars': money(m.feeDollars),
              'drag': money(m.feeDrag),
            }),
          ),
        if (m.feeOver) _Derived(context.t(_A.feeOver), warn: true),
      ],
    ),
    _group(
      context,
      title: _A.risksTitle,
      hint: _A.risksHint,
      children: [
        for (final (i, r) in f.list('costsRisks.risks').indexed) ...[
          f.toggle(
            context,
            'costsRisks.risks.$i.covered',
            risks[r['id']] ?? Msg('${r['id']}', '${r['id']}'),
            hint: context.t(_A.riskCovered),
          ),
          f.text(context, 'costsRisks.risks.$i.note', _A.reason),
        ],
      ],
    ),
    _group(
      context,
      title: _A.playbooksTitle,
      children: [
        for (final MapEntry(:key, value: (label, example)) in playbooks.entries)
          f.text(context, 'costsRisks.playbooks.$key', label, example: example, lines: 2),
      ],
    ),
  ];
}

List<Widget> _a10(BuildContext context, _Fields f, CharterDraft d) => [
  _group(
    context,
    children: [
      f.date(context, 'governance.annualReview', _A.annualReview, hint: _A.annualReviewHint),
      f.toggle(context, 'governance.quarterly', _A.quarterly),
      _Derived(context.t(_A.reviewTriggers)),
      _Derived(context.t(_A.stressRule)),
    ],
  ),
  _group(
    context,
    title: _A.falsifyTitle,
    hint: _A.falsifyHint,
    children: [
      f.rows(
        context,
        'governance.falsification',
        _A.addFalsify,
        (r) {
          final text = (r['text'] as String?) ?? '';
          return text.isEmpty
              ? context.t(_A.falsifyTitle)
              : (text.length > 30 ? '${text.substring(0, 30)}…' : text);
        },
        (i, _) => [
          f.text(
            context,
            'governance.falsification.$i.text',
            _A.falsifyTitle,
            example: _A.falsifyExample,
            lines: 2,
          ),
        ],
      ),
    ],
  ),
];
