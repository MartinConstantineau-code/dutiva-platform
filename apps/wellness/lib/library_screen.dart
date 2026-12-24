// The library (the web's PortalLibraryPage): short things that help,
// practices to do and reads to sit with. Arriving shows only the pauses,
// search and "What would help right now?" (the web's growth rule: no
// shelf until the member chooses); a theme or a search opens its exercises
// and reads. A read opens in place, plain text, with its attribution, the
// way to talk it over with Mira and its paired exercise. The footnote says
// what the shelf is not, with 9-8-8.
//
// Arriving also shows one exercise for the time of day (the web's
// PICK_BY_PHASE, rotating daily among equals) and the way into the
// Knowledge Centre; a search also finds its topics.
//
// "Or see the whole shelf." opens every theme at once; "From the library"
// on Today opens one read here.

import 'package:dutiva_bridge/wellness.dart';
import 'package:dutiva_design/copy_text.dart';
import 'package:dutiva_design/wellness.dart';
import 'package:dutiva_l10n/dutiva_l10n.dart';
import 'package:dutiva_l10n/wellness.dart';
import 'package:material_ui/material_ui.dart';
import 'package:url_launcher/url_launcher.dart';

import 'adaptive.dart';
import 'atmosphere.dart';
import 'knowledge_screen.dart';
import 'pause_screen.dart';
import 'practices_screen.dart';
import 'reach_988.dart';
import 'sections.dart';
import 'strings.dart';
import 'vault.dart';

/// The web's theme order; unknown themes sort before "other".
const _themeOrder = ['worry', 'sleep', 'motivation', 'emotions', 'habits', 'connection', 'other'];

/// An exercise's theme when no read points at it (the web's EXERCISE_THEME).
String _exerciseTheme(Exercise e, List<LibraryRead> reads) =>
    reads.where((r) => r.exerciseSlug == e.slug).firstOrNull?.theme ??
    switch (e.category) {
      'cognitive' || 'grounding' => 'worry',
      'behavioral' => 'motivation',
      'sleep' => 'sleep',
      'reflective' => 'emotions',
      'relational' => 'connection',
      _ => 'other',
    };

/// Accent-folded lower case, for matching as the web does.
String _fold(String s) => s
    .toLowerCase()
    .replaceAll(RegExp('[àâä]'), 'a')
    .replaceAll(RegExp('[éèêë]'), 'e')
    .replaceAll(RegExp('[îï]'), 'i')
    .replaceAll(RegExp('[ôö]'), 'o')
    .replaceAll(RegExp('[ùûü]'), 'u')
    .replaceAll('ç', 'c');

/// The exercise for this part of the day: the first kind that suits it,
/// rotating daily among exercises of that kind; else the first one.
Exercise? pickFor(DayPhase phase, List<Exercise> exercises, DateTime now) {
  for (final kind in WellnessLibraryPick.kinds[phase.name]!) {
    final fits = exercises.where((e) => e.category == kind).toList();
    if (fits.isNotEmpty) {
      return fits[(now.toUtc().millisecondsSinceEpoch ~/ 86400000) % fits.length];
    }
  }
  return exercises.firstOrNull;
}

class LibraryScreen extends StatefulWidget {
  const LibraryScreen({super.key, required this.vault, this.openRead});
  final Vault vault;

  /// A read to open on arrival (the Knowledge Centre's related read).
  final String? openRead;

  @override
  State<LibraryScreen> createState() => _LibraryScreenState();
}

class _LibraryScreenState extends State<LibraryScreen> {
  List<LibraryRead>? _reads;
  List<Exercise>? _exercises;
  List<KnowledgeTopic> _topics = const [];
  String? _theme;
  String? _open;
  bool _wholeShelf = false;
  final _search = TextEditingController();
  String? _lang;

  @override
  void initState() {
    super.initState();
    _search.addListener(() => setState(() {}));
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final lang = context.isFrench ? 'fr' : 'en';
    if (lang != _lang) {
      _lang = lang;
      _load(lang);
    }
  }

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  /// A failure reads as an empty shelf, as on the web.
  Future<void> _load(String lang) async {
    final core = widget.vault.core;
    final reads = await core.libraryReads(lang).catchError((_) => <LibraryRead>[]);
    final exercises = await core.exercises().catchError((_) => <Exercise>[]);
    final topics = await core.knowledgeTopics().catchError((_) => <KnowledgeTopic>[]);
    if (mounted) {
      setState(() {
        _reads = reads;
        _exercises = exercises;
        _topics = topics;
        final want = widget.openRead;
        if (want != null && _open == null) {
          final read = reads.where((r) => r.slug == want).firstOrNull;
          if (read != null) {
            _open = read.slug;
            _theme = read.theme ?? 'other';
          }
        }
      });
    }
  }

  Future<void> _start(Exercise e) => startExerciseFlow(context, widget.vault, e);

  @override
  Widget build(BuildContext context) {
    final t = WellnessTokens.of(context);
    final text = Theme.of(context).textTheme;
    final fr = context.isFrench;
    final reads = _reads;
    final exercises = _exercises;
    final q = _fold(_search.text.trim());
    bool hit(String s) => q.isEmpty || _fold(s).contains(q);
    final shownReads = (reads ?? const <LibraryRead>[])
        .where((r) => hit('${r.title} ${r.body}'))
        .toList();
    final shownEx = (exercises ?? const <Exercise>[])
        .where(
          (e) => hit('${e.slug} ${fr ? e.titleFr : e.titleEn} ${fr ? e.summaryFr : e.summaryEn}'),
        )
        .toList();
    String themeOf(LibraryRead r) => r.theme ?? 'other';
    final themes =
        {
          ...shownReads.map(themeOf),
          ...shownEx.map((e) => _exerciseTheme(e, reads ?? const [])),
        }.toList()..sort((a, b) {
          int rank(String x) {
            final i = _themeOrder.indexOf(x);
            return i < 0 ? _themeOrder.length - 1 : i;
          }

          return rank(a).compareTo(rank(b));
        });
    final browsing = q.isEmpty && _theme == null && !_wholeShelf;
    final foundTopics = q.isEmpty
        ? const <KnowledgeTopic>[]
        : _topics
              .where(
                (x) => hit(
                  fr
                      ? '${x.titleFr} ${x.summaryFr} ${x.bodyFr}'
                      : '${x.titleEn} ${x.summaryEn} ${x.bodyEn}',
                ),
              )
              .toList();
    final now = widget.vault.now;
    final phase = dayPhase(now);
    final picked = browsing ? pickFor(phase, exercises ?? const [], now) : null;
    final open = browsing ? const <String>[] : (_theme == null ? themes : [_theme!]);

    Msg themeLabel(String key) =>
        WellnessLibrary.themes[key] ??
        Msg(key.replaceAll(RegExp('[-_]'), ' '), key.replaceAll(RegExp('[-_]'), ' '));

    List<Widget> themeSection(String th) {
      final themeExercises = shownEx
          .where((e) => _exerciseTheme(e, reads ?? const <LibraryRead>[]) == th)
          .toList();
      final themeReads = shownReads.where((r) => themeOf(r) == th).toList();
      return [
        const SizedBox(height: WellnessSpace.md),
        Text(context.t(themeLabel(th)), style: text.titleMedium),
        if (themeExercises.isNotEmpty)
          CappedList(
            count: themeExercises.length,
            cap: 3,
            toggleKey: 'library-exercises-$th-cap',
            row: (i) {
              final e = themeExercises[i];
              return Card(
                key: ValueKey('lib-exercise-${e.slug}'),
                child: ListTile(
                  title: Text(fr ? e.titleFr : e.titleEn),
                  subtitle: Text(
                    '${fr ? e.summaryFr : e.summaryEn}\n'
                    '${context.tf(WellnessLibrary.aboutMinutes, {'n': '${e.stepsEn.length < 2 ? 2 : e.stepsEn.length}'})}',
                  ),
                  isThreeLine: true,
                  trailing: FilledButton(
                    onPressed: () => _start(e),
                    child: Text(context.t(WellnessPaths.start)),
                  ),
                ),
              );
            },
            showAllLabel: () => cappedShowAll(context, themeExercises.length),
            showFewerLabel: context.t(S.showFewer),
          ),
        if (themeReads.isNotEmpty)
          CappedList(
            count: themeReads.length,
            cap: 3,
            toggleKey: 'library-reads-$th-cap',
            row: (i) {
              final r = themeReads[i];
              return _ReadCard(
                read: r,
                open: _open == r.slug,
                exercise: (exercises ?? const <Exercise>[])
                    .where((e) => e.slug == r.exerciseSlug)
                    .firstOrNull,
                onToggle: () => setState(() => _open = _open == r.slug ? null : r.slug),
                onMira: widget.vault.preview
                    ? null
                    : () => widget.vault.mira.open(
                        context.tf(WellnessLibrary.talkSeed, {'title': r.title}),
                      ),
                onExercise: _start,
              );
            },
            showAllLabel: () => cappedShowAll(context, themeReads.length),
            showFewerLabel: context.t(S.showFewer),
          ),
      ];
    }

    return Scaffold(
      appBar: AppBar(title: Text(context.t(WellnessLibrary.title))),
      body: ReadingColumn(
        SafeArea(
          child: ListView(
            padding: const EdgeInsets.all(WellnessSpace.lg),
            children: [
              Text(context.t(WellnessLibrary.intro), style: TextStyle(color: t.text2, height: 1.5)),
              const SizedBox(height: WellnessSpace.md),
              Text(
                context.t(WellnessLibrary.pauseFirst),
                style: TextStyle(color: t.text3, fontSize: WellnessTypeScale.label),
              ),
              Wrap(
                spacing: WellnessSpace.sm,
                children: [
                  for (final id in ['breathe', 'ground', 'soften'])
                    ActionChip(
                      label: Text(context.t(WellnessPause.titles[id]!)),
                      onPressed: () => openPause(context, widget.vault, practice: id),
                    ),
                ],
              ),
              const SizedBox(height: WellnessSpace.md),
              if (reads == null || exercises == null)
                const Center(child: CircularProgressIndicator.adaptive())
              else ...[
                TextField(
                  key: const ValueKey('library-search'),
                  controller: _search,
                  decoration: InputDecoration(hintText: context.t(WellnessLibrary.search)),
                ),
                const SizedBox(height: WellnessSpace.lg),
                Text(context.t(WellnessLibrary.needTitle), style: text.titleMedium),
                const SizedBox(height: WellnessSpace.sm),
                Wrap(
                  spacing: WellnessSpace.sm,
                  runSpacing: WellnessSpace.sm,
                  children: [
                    if (_theme != null)
                      ActionChip(
                        label: Text(context.t(WellnessLibrary.allThemes)),
                        onPressed: () => setState(() => _theme = null),
                      ),
                    for (final th in themes)
                      ChoiceChip(
                        key: ValueKey('theme-$th'),
                        showCheckmark: false,
                        selected: _theme == th,
                        label: Text(context.t(WellnessLibrary.needs[th] ?? themeLabel(th))),
                        onSelected: (on) => setState(() => _theme = on ? th : null),
                      ),
                  ],
                ),
                const SizedBox(height: WellnessSpace.md),
                if (browsing)
                  Text.rich(
                    TextSpan(
                      children: [
                        TextSpan(text: '${context.t(WellnessLibrary.chooseHint)} '),
                        WidgetSpan(
                          alignment: PlaceholderAlignment.baseline,
                          baseline: TextBaseline.alphabetic,
                          child: InkWell(
                            key: const ValueKey('whole-shelf'),
                            onTap: () => setState(() => _wholeShelf = true),
                            child: Text(
                              context.t(WellnessLibrary.wholeShelf),
                              style: TextStyle(
                                color: t.signal,
                                fontWeight: FontWeight.w600,
                                decoration: TextDecoration.underline,
                              ),
                            ),
                          ),
                        ),
                      ],
                    ),
                    style: TextStyle(color: t.text2),
                  )
                else if (open.isEmpty && foundTopics.isEmpty)
                  Text(context.t(WellnessLibrary.emptySearch), style: TextStyle(color: t.text2)),
                if (picked case final e?) ...[
                  const SizedBox(height: WellnessSpace.lg),
                  Text(
                    context.t(WellnessLibraryPick.headings[phase.name]!),
                    style: TextStyle(color: t.text3, fontSize: WellnessTypeScale.label),
                  ),
                  Card(
                    key: ValueKey('library-pick-${e.slug}'),
                    child: ListTile(
                      title: Text(fr ? e.titleFr : e.titleEn),
                      subtitle: Text(fr ? e.summaryFr : e.summaryEn),
                      trailing: FilledButton(
                        onPressed: () => _start(e),
                        child: Text(context.t(WellnessPaths.start)),
                      ),
                    ),
                  ),
                ],
                if (browsing && _topics.isNotEmpty)
                  Card(
                    key: const ValueKey('library-knowledge'),
                    margin: const EdgeInsets.only(top: WellnessSpace.md),
                    clipBehavior: Clip.antiAlias,
                    child: ListTile(
                      title: Text(context.t(WellnessKnowledge.title)),
                      subtitle: Text(context.t(WellnessKnowledge.card)),
                      trailing: const Icon(Icons.chevron_right),
                      onTap: () => Navigator.of(context).push(
                        MaterialPageRoute<void>(
                          builder: (_) => KnowledgeCentreScreen(vault: widget.vault),
                        ),
                      ),
                    ),
                  ),
                if (foundTopics.isNotEmpty) ...[
                  const SizedBox(height: WellnessSpace.md),
                  Text(context.t(WellnessKnowledge.searchTitle), style: text.titleMedium),
                  CappedList(
                    count: foundTopics.length,
                    cap: 3,
                    toggleKey: 'library-found-topics-cap',
                    row: (i) {
                      final x = foundTopics[i];
                      return Card(
                        key: ValueKey('found-topic-${x.slug}'),
                        clipBehavior: Clip.antiAlias,
                        child: ListTile(
                          title: Text(fr ? x.titleFr : x.titleEn),
                          onTap: () => openTopic(context, widget.vault, x),
                        ),
                      );
                    },
                    showAllLabel: () => cappedShowAll(context, foundTopics.length),
                    showFewerLabel: context.t(S.showFewer),
                  ),
                ],
                for (final th in open) ...themeSection(th),
              ],
              const SizedBox(height: WellnessSpace.xl),
              Text988(
                context.t(WellnessLibrary.footnote),
                key: const ValueKey('library-footnote'),
                style: TextStyle(color: t.text3, fontSize: WellnessTypeScale.label, height: 1.6),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _ReadCard extends StatelessWidget {
  const _ReadCard({
    required this.read,
    required this.open,
    required this.exercise,
    required this.onToggle,
    required this.onMira,
    required this.onExercise,
  });
  final LibraryRead read;
  final bool open;
  final Exercise? exercise;
  final VoidCallback onToggle;
  final VoidCallback? onMira;
  final void Function(Exercise) onExercise;

  @override
  Widget build(BuildContext context) {
    final t = WellnessTokens.of(context);
    final fr = context.isFrench;
    final r = read;
    return Card(
      key: ValueKey('read-${r.slug}'),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onToggle,
        child: Padding(
          padding: const EdgeInsets.all(WellnessSpace.lg),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(r.title, style: Theme.of(context).textTheme.titleSmall),
              Text(
                r.minutes < 2
                    ? context.t(WellnessLibrary.shortRead)
                    : context.tf(WellnessLibrary.readMinutes, {'n': '${r.minutes}'}),
                style: TextStyle(color: t.text3, fontSize: WellnessTypeScale.label),
              ),
              if (!open)
                Text(
                  r.body,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(color: t.text2),
                )
              else ...[
                const SizedBox(height: WellnessSpace.sm),
                CopyableText(r.body, style: TextStyle(color: t.text1, height: 1.6)),
                const SizedBox(height: WellnessSpace.sm),
                Wrap(
                  spacing: WellnessSpace.sm,
                  children: [
                    if (onMira != null)
                      TextButton(
                        onPressed: onMira,
                        child: Text(context.t(WellnessLibrary.talkMira)),
                      ),
                    if (exercise case final e?)
                      TextButton(
                        onPressed: () => onExercise(e),
                        child: Text(
                          '${context.t(WellnessLibrary.tryExercise)} · ${fr ? e.titleFr : e.titleEn}',
                        ),
                      ),
                  ],
                ),
                if (r.sourceLabel case final label?)
                  r.sourceUrl == null
                      ? Text(
                          label,
                          style: TextStyle(color: t.text3, fontSize: WellnessTypeScale.label),
                        )
                      : InkWell(
                          onTap: () => launchUrl(Uri.parse(r.sourceUrl!)),
                          child: Text(
                            label,
                            style: TextStyle(
                              color: t.signal,
                              fontSize: WellnessTypeScale.label,
                              decoration: TextDecoration.underline,
                            ),
                          ),
                        ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}
