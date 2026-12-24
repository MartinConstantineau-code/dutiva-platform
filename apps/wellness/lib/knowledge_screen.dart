// The Knowledge Centre (the web's KnowledgeCentrePage and
// KnowledgeTopicPage): for when the member wants to understand something,
// not just get through today. Topics come from the server's
// `list_knowledge_topics` (members see published ones; staff also see
// drafts, marked as such), grouped by area in the web's order. A topic
// shows its summary and paragraphs, a way to talk it over with Mira, its
// related read, how sure it is, where sources differ or stop short, and the
// sources themselves. Nothing here is applied to the member.

import 'package:dutiva_bridge/wellness.dart';
import 'package:dutiva_design/copy_text.dart';
import 'package:dutiva_design/wellness.dart';
import 'package:dutiva_l10n/dutiva_l10n.dart';
import 'package:dutiva_l10n/wellness.dart';
import 'package:material_ui/material_ui.dart';
import 'package:url_launcher/url_launcher.dart';

import 'adaptive.dart';
import 'library_screen.dart';
import 'reach_988.dart';
import 'review_desk.dart';
import 'sections.dart';
import 'strings.dart';
import 'vault.dart';

/// The web's area order; areas it does not know follow, as they come.
const areaOrder = [
  'mind_mood',
  'body_sleep',
  'life_stages',
  'relationships',
  'rights_care',
  'reading_research',
];

Msg _area(String key) =>
    WellnessKnowledge.areas[key] ?? Msg(key.replaceAll('_', ' '), key.replaceAll('_', ' '));

String topicTitle(BuildContext context, KnowledgeTopic t) =>
    context.isFrench ? t.titleFr : t.titleEn;

/// Opens one topic.
Future<void> openTopic(BuildContext context, Vault vault, KnowledgeTopic topic) =>
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => KnowledgeTopicScreen(vault: vault, topic: topic),
      ),
    );

class _Draft extends StatelessWidget {
  const _Draft();

  @override
  Widget build(BuildContext context) {
    final t = WellnessTokens.of(context);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: WellnessSpace.sm, vertical: 2),
      decoration: BoxDecoration(
        color: t.claySoft,
        borderRadius: BorderRadius.circular(WellnessRadii.pill),
      ),
      child: Text(
        context.t(WellnessKnowledge.draft),
        style: TextStyle(color: t.text1, fontSize: WellnessTypeScale.label),
      ),
    );
  }
}

class _Footnote extends StatelessWidget {
  const _Footnote();

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(top: WellnessSpace.xl),
    child: Text988(
      context.t(WellnessLibrary.footnote),
      style: TextStyle(
        color: WellnessTokens.of(context).text3,
        fontSize: WellnessTypeScale.label,
        height: 1.6,
      ),
    ),
  );
}

class KnowledgeCentreScreen extends StatefulWidget {
  const KnowledgeCentreScreen({super.key, required this.vault});
  final Vault vault;

  @override
  State<KnowledgeCentreScreen> createState() => _KnowledgeCentreScreenState();
}

class _KnowledgeCentreScreenState extends State<KnowledgeCentreScreen> {
  List<KnowledgeTopic>? _topics;
  bool _failed = false;
  bool _staff = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      final topics = await widget.vault.core.knowledgeTopics();
      if (mounted) setState(() => _topics = topics);
      // Only decides whether to show the way to the desk; the server
      // decides what the desk allows.
      final staff = await widget.vault.core.knowledgeStaff().catchError((_) => false);
      if (mounted) setState(() => _staff = staff);
    } on Object {
      if (mounted) setState(() => _failed = true);
    }
  }

  @override
  Widget build(BuildContext context) {
    final t = WellnessTokens.of(context);
    final text = Theme.of(context).textTheme;
    final fr = context.isFrench;
    final topics = _topics;
    final areas = [
      ...areaOrder.where((a) => topics?.any((x) => x.area == a) ?? false),
      ...{...?topics?.map((x) => x.area)}.where((a) => !areaOrder.contains(a)),
    ];
    return Scaffold(
      appBar: AppBar(
        title: Text(context.t(WellnessKnowledge.title)),
        actions: [
          if (_staff)
            TextButton(
              key: const ValueKey('review-desk'),
              onPressed: () => Navigator.of(context).push(
                MaterialPageRoute<void>(builder: (_) => ReviewDeskScreen(core: widget.vault.core)),
              ),
              child: Text(context.t(WellnessReview.title)),
            ),
        ],
      ),
      body: ReadingColumn(
        SafeArea(
          child: ListView(
            padding: const EdgeInsets.all(WellnessSpace.lg),
            children: [
              Text(
                context.t(WellnessKnowledge.intro),
                style: TextStyle(color: t.text2, height: 1.6),
              ),
              const SizedBox(height: WellnessSpace.lg),
              if (_failed)
                Text(context.t(WellnessKnowledge.error), style: TextStyle(color: t.text3))
              else if (topics == null)
                const Center(child: CircularProgressIndicator.adaptive())
              else if (topics.isEmpty)
                Text(context.t(WellnessKnowledge.empty), style: TextStyle(color: t.text3))
              else
                for (final area in areas) ...[
                  const SizedBox(height: WellnessSpace.md),
                  Text(context.t(_area(area)), style: text.titleMedium),
                  const SizedBox(height: WellnessSpace.sm),
                  Builder(
                    builder: (context) {
                      final areaTopics = topics.where((x) => x.area == area).toList();
                      return CappedList(
                        count: areaTopics.length,
                        cap: 3,
                        toggleKey: 'knowledge-$area-cap',
                        row: (i) {
                          final x = areaTopics[i];
                          return Card(
                            key: ValueKey('topic-${x.slug}'),
                            clipBehavior: Clip.antiAlias,
                            child: ListTile(
                              title: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  if (x.draft)
                                    const Padding(
                                      padding: EdgeInsets.only(bottom: WellnessSpace.xs),
                                      child: _Draft(),
                                    ),
                                  Text(fr ? x.titleFr : x.titleEn),
                                ],
                              ),
                              subtitle: Text(fr ? x.summaryFr : x.summaryEn),
                              trailing: const Icon(Icons.chevron_right),
                              onTap: () => openTopic(context, widget.vault, x),
                            ),
                          );
                        },
                        showAllLabel: () => cappedShowAll(context, areaTopics.length),
                        showFewerLabel: context.t(S.showFewer),
                      );
                    },
                  ),
                ],
              const _Footnote(),
            ],
          ),
        ),
      ),
    );
  }
}

class KnowledgeTopicScreen extends StatelessWidget {
  const KnowledgeTopicScreen({super.key, required this.vault, required this.topic});
  final Vault vault;
  final KnowledgeTopic topic;

  @override
  Widget build(BuildContext context) {
    final t = WellnessTokens.of(context);
    final text = Theme.of(context).textTheme;
    final fr = context.isFrench;
    final x = topic;
    final title = fr ? x.titleFr : x.titleEn;
    final differences = fr ? x.differencesFr : x.differencesEn;

    Widget block(Msg heading, List<Widget> children) => Padding(
      padding: const EdgeInsets.only(top: WellnessSpace.lg),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Divider(),
          Text(context.t(heading), style: text.titleMedium),
          const SizedBox(height: WellnessSpace.sm),
          ...children,
        ],
      ),
    );

    return Scaffold(
      appBar: AppBar(title: Text(context.t(WellnessKnowledge.title))),
      body: ReadingColumn(
        SafeArea(
          child: ListView(
            key: const ValueKey('topic-page'),
            padding: const EdgeInsets.all(WellnessSpace.lg),
            children: [
              Text(context.t(_area(x.area)), style: TextStyle(color: t.text3)),
              if (x.draft)
                Padding(
                  padding: const EdgeInsets.only(top: WellnessSpace.sm),
                  child: Wrap(
                    spacing: WellnessSpace.sm,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: [
                      const _Draft(),
                      Text(
                        context.t(WellnessKnowledge.draftNote),
                        style: TextStyle(color: t.text2),
                      ),
                    ],
                  ),
                ),
              const SizedBox(height: WellnessSpace.sm),
              Text(
                title,
                style: wellnessDisplay(size: WellnessTypeScale.page, color: t.text1),
              ),
              const SizedBox(height: WellnessSpace.sm),
              Text(fr ? x.summaryFr : x.summaryEn, style: TextStyle(color: t.text2, height: 1.6)),
              for (final para in (fr ? x.bodyFr : x.bodyEn).split(RegExp(r'\n\s*\n')))
                if (para.trim().isNotEmpty)
                  Padding(
                    padding: const EdgeInsets.only(top: WellnessSpace.md),
                    child: CopyableText(
                      para.trim(),
                      style: TextStyle(color: t.text1, height: 1.75),
                    ),
                  ),
              const SizedBox(height: WellnessSpace.md),
              Wrap(
                spacing: WellnessSpace.sm,
                runSpacing: WellnessSpace.sm,
                children: [
                  if (!vault.preview)
                    OutlinedButton(
                      onPressed: () =>
                          vault.mira.open(context.tf(WellnessLibrary.talkSeed, {'title': title})),
                      child: Text(context.t(WellnessLibrary.talkMira)),
                    ),
                  if (x.readSlug case final slug?)
                    OutlinedButton(
                      key: const ValueKey('topic-read'),
                      onPressed: () => Navigator.of(context).push(
                        MaterialPageRoute<void>(
                          builder: (_) =>
                              LibraryScreen(vault: vault, openRead: fr ? '$slug-fr' : slug),
                        ),
                      ),
                      child: Text(context.t(WellnessKnowledge.relatedRead)),
                    ),
                ],
              ),
              block(WellnessKnowledge.sureness, [
                Text(
                  fr ? x.surenessFr : x.surenessEn,
                  style: TextStyle(color: t.text2, height: 1.6),
                ),
              ]),
              if (differences case final d? when d.isNotEmpty)
                block(WellnessKnowledge.differences, [
                  Text(d, style: TextStyle(color: t.text2, height: 1.6)),
                ]),
              block(WellnessKnowledge.sources, [for (final s in x.sources) _SourceRow(source: s)]),
              const _Footnote(),
            ],
          ),
        ),
      ),
    );
  }
}

class _SourceRow extends StatelessWidget {
  const _SourceRow({required this.source});
  final KnowledgeSource source;

  @override
  Widget build(BuildContext context) {
    final t = WellnessTokens.of(context);
    final fr = context.isFrench;
    final s = source;
    final facts = [
      ?(fr ? s.publishedFr : s.publishedEn),
      ?(fr ? s.jurisdictionFr : s.jurisdictionEn),
      if (fr && s.lang == 'en') context.t(WellnessKnowledge.sourceEnOnly),
    ].where((f) => f.isNotEmpty).toList();
    final limits = fr ? s.limitsFr : s.limitsEn;
    final small = TextStyle(color: t.text2, height: 1.55);
    final label = TextStyle(color: t.text2, height: 1.55, fontWeight: FontWeight.w600);
    return Padding(
      padding: const EdgeInsets.only(bottom: WellnessSpace.md),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (s.url case final url?)
            InkWell(
              onTap: () => launchUrl(Uri.parse(url)),
              child: Text(
                s.title,
                style: TextStyle(
                  color: t.signal,
                  fontWeight: FontWeight.w600,
                  decoration: TextDecoration.underline,
                ),
              ),
            )
          else
            Text(s.title, style: const TextStyle(fontWeight: FontWeight.w600)),
          if (facts.isNotEmpty)
            Text(
              facts.join(' · '),
              style: TextStyle(color: t.text3, fontSize: WellnessTypeScale.label),
            ),
          Text.rich(
            TextSpan(
              children: [
                TextSpan(text: '${context.t(WellnessKnowledge.usedFor)} ', style: label),
                TextSpan(text: fr ? s.usedForFr : s.usedForEn),
              ],
            ),
            style: small,
          ),
          if (limits case final l? when l.isNotEmpty)
            Text.rich(
              TextSpan(
                children: [
                  TextSpan(text: '${context.t(WellnessKnowledge.limits)} ', style: label),
                  TextSpan(text: l),
                ],
              ),
              style: small,
            ),
        ],
      ),
    );
  }
}
