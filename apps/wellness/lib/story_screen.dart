// Story (ADR-0007; docs/specs/wellness-four-places.md): the member's
// history, only theirs. Said once at the top: only they see it, and Mira
// reads what they let her (the eye opens Your data's sharing). Then the
// shelves (what Mira knows, the field guide, Your record, the hard-day
// card, the library), the path in progress, the week at a glance, the
// twelve-week mood river, and their days, newest first. Story is the
// vault's: offline changes nothing.
// One filled Add asks what to add: a page in Your days, something for the
// record, or a line for the field guide.

import 'package:dutiva_design/wellness.dart';
import 'package:dutiva_l10n/dutiva_l10n.dart';
import 'package:dutiva_l10n/wellness.dart';
import 'package:material_ui/material_ui.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import 'adaptive.dart';

import 'brand_header.dart';
import 'days_cards.dart';
import 'guide_screen.dart';
import 'hard_day_screen.dart';
import 'journey_privacy.dart';
import 'knowledge_screen.dart';
import 'learn_links.dart';
import 'library_screen.dart';
import 'memories_screen.dart';
import 'milestones.dart';
import 'mood_chart.dart';
import 'paths_card.dart';
import 'record_screen.dart';
import 'sections.dart';
import 'settings.dart';
import 'social_shelves.dart';
import 'strings.dart';
import 'vault.dart';
import 'your_data.dart';

class StoryScreen extends StatefulWidget {
  const StoryScreen({super.key, required this.vault, this.now, this.onYou});
  final Vault vault;

  /// Opens You, from the header.
  final VoidCallback? onYou;

  /// The clock, for tests.
  final DateTime Function()? now;

  @override
  State<StoryScreen> createState() => _StoryScreenState();
}

/// Space under Story's last card while Add floats over it: the extended
/// button's height (56) and its margin from the edge (16), and a gap.
const _fabClearance = 56.0 + WellnessSpace.lg + WellnessSpace.lg;

class _StoryScreenState extends State<StoryScreen> {
  /// Asks Your days for a new page.
  final _write = ValueNotifier<int>(0);
  final _scroll = ScrollController();
  final _daysKey = GlobalKey();

  /// The paths card changed the member's paths: the milestones reload.
  final _pathsChanged = ValueNotifier<int>(0);

  @override
  void dispose() {
    _write.dispose();
    _pathsChanged.dispose();
    _scroll.dispose();
    super.dispose();
  }

  Future<void> _add(BuildContext context) async {
    final vault = widget.vault;
    final picked = await showModalBottomSheet<String>(
      context: context,
      sheetAnimationStyle: motionStyle(context),
      useRootNavigator: true,
      showDragHandle: true,
      builder: (c) {
        final t = WellnessTokens.of(c);
        Widget choice(String key, IconData icon, Msg label) => ListTile(
          key: ValueKey('story-add-$key'),
          minTileHeight: 56,
          leading: Icon(icon, color: t.accentStrong),
          title: Text(c.t(label)),
          onTap: () => Navigator.of(c).pop(key),
        );
        return SafeArea(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(
                  WellnessSpace.lg,
                  0,
                  WellnessSpace.lg,
                  WellnessSpace.sm,
                ),
                child: Text(c.t(S.storyAddWhat), style: Theme.of(c).textTheme.titleMedium),
              ),
              choice('page', LucideIcons.penLine, S.storyAddPage),
              choice('record', LucideIcons.clipboardList, S.storyAddRecord),
              choice('guide', LucideIcons.bookOpen, S.storyAddGuide),
              const SizedBox(height: WellnessSpace.sm),
            ],
          ),
        );
      },
    );
    if (!context.mounted || picked == null) return;
    switch (picked) {
      case 'page':
        // Your days sits at the end of a lazy list: bring it in first,
        // so it is there to open its composer. One jump lands short
        // while the list still has children it has not laid out (a tall
        // card makes the estimate worse), so jump again until it is in;
        // each jump lays out more, so a handful is plenty.
        var tries = 0;
        void bringIn() {
          if (_daysKey.currentContext case final c?) {
            Scrollable.ensureVisible(c, duration: Duration.zero);
            _write.value++;
            return;
          }
          if (tries++ >= 30 || !_scroll.hasClients) return;
          _scroll.jumpTo(_scroll.position.maxScrollExtent);
          WidgetsBinding.instance.addPostFrameCallback((_) => bringIn());
        }

        bringIn();
      case 'record':
        await openRecord(context, vault);
      case 'guide':
        await Navigator.of(context)
            .push(MaterialPageRoute<void>(builder: (_) => GuideScreen(vault: vault)));
    }
  }

  @override
  Widget build(BuildContext context) {
    final vault = widget.vault;
    final now = widget.now;
    // Focus mode (S5): Story narrows to one thing at a time — the
    // member's days, newest first. The shelves, the path, the glance,
    // the river and the milestones wait until the member leaves it.
    // The private line stays: it is the screen's safety information.
    final focus = PrefsScope.maybeOf(context)?.focusMode ?? false;
    final hideCounts = PrefsScope.maybeOf(context)?.hideCounts ?? false;
    return ListenableBuilder(
      listenable: vault,
      builder: (context, _) {
        final t = WellnessTokens.of(context);
        void open(Widget screen) =>
            Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => screen));
        final guideLine = guideCountLine(vault.guide.lines, hideCounts: hideCounts);
        final shelves = [
          _Shelf(
            key: const ValueKey('shelf-memories'),
            icon: LucideIcons.leaf,
            title: context.t(WellnessMemoryText.whatMiraKnows),
            line: vault.waiting == 0
                ? null
                : hideCounts
                ? context.t(S.waitingWords)
                : context.tf(S.waiting, {'n': '${vault.waiting}'}),
            onTap: () => open(MemoriesScreen(vault: vault)),
          ),
          _Shelf(
            key: const ValueKey('shelf-guide'),
            icon: LucideIcons.bookOpen,
            title: context.t(WellnessGuide.title),
            line: guideLine == null ? null : context.t(guideLine),
            onTap: () => open(GuideScreen(vault: vault)),
          ),
          _Shelf(
            key: const ValueKey('shelf-record'),
            icon: LucideIcons.clipboardList,
            title: context.t(WellnessRecord.title),
            onTap: () => openRecord(context, vault),
          ),
          if (vault.hasHardDayCard)
            _Shelf(
              key: const ValueKey('shelf-hard-day'),
              icon: LucideIcons.heartHandshake,
              title: context.t(WellnessGuide.hardDayLink),
              onTap: () => open(HardDayScreen(vault: vault)),
            ),
          _Shelf(
            key: const ValueKey('shelf-library'),
            icon: libraryIcon,
            title: context.t(WellnessLibrary.title),
            line: context.t(S.learnLibrary),
            onTap: () => open(LibraryScreen(vault: vault)),
          ),
          if (!vault.preview)
            _Shelf(
              key: const ValueKey('shelf-knowledge'),
              icon: knowledgeIcon,
              title: context.t(WellnessKnowledge.title),
              line: context.t(S.learnKnowledge),
              onTap: () => open(KnowledgeCentreScreen(vault: vault)),
            ),
          if (!vault.preview)
            _Shelf(
              key: const ValueKey('shelf-topics'),
              icon: LucideIcons.tags,
              title: context.t(S.topicsShelf),
              line: context.t(S.topicsEmptyHint),
              onTap: () => open(TopicsShelfScreen(core: vault.core)),
            ),
          if (!vault.preview)
            _Shelf(
              key: const ValueKey('shelf-saved'),
              icon: LucideIcons.bookmark,
              title: context.t(S.savedShelf),
              onTap: () => open(SavedShelfScreen(core: vault.core)),
            ),
        ];
        return Scaffold(
          backgroundColor: Colors.transparent,
          // Add stays in reach wherever the member has read to.
          floatingActionButton: vault.preview
              ? null
              : FloatingActionButton.extended(
                  key: const ValueKey('story-add'),
                  onPressed: () => _add(context),
                  icon: const Icon(LucideIcons.plus, size: 18),
                  label: Text(context.t(S.storyAdd)),
                ),
          body: SafeArea(
            child: ReadingColumn(
              ListView(
                controller: _scroll,
                // Room under the last card for Add, so it never covers it.
                padding: EdgeInsets.fromLTRB(
                  WellnessSpace.lg,
                  WellnessSpace.lg,
                  WellnessSpace.lg,
                  vault.preview ? WellnessSpace.lg : _fabClearance,
                ),
                children: [
                  BrandHeader(onYou: widget.onYou),
                  const SizedBox(height: WellnessSpace.lg),
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Expanded(
                        child: Semantics(
                          header: true,
                          child: Text(
                            context.t(S.journeyTitle),
                            style: wellnessDisplay(
                              size: WellnessTypeScale.titleLarge,
                              color: t.text,
                            ),
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: WellnessSpace.sm),
                  InkWell(
                    key: const ValueKey('story-private'),
                    borderRadius: BorderRadius.circular(WellnessRadii.control),
                    onTap: () => open(YourDataScreen(vault: vault)),
                    child: ConstrainedBox(
                      constraints: const BoxConstraints(minHeight: wellnessMinTarget),
                      child: Row(
                        children: [
                          Icon(LucideIcons.eye, size: 16, color: t.text2),
                          const SizedBox(width: WellnessSpace.sm),
                          Expanded(
                            child: Text(
                              context.t(S.storyPrivate),
                              style: TextStyle(color: t.text2, height: 1.5),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                  const SizedBox(height: WellnessSpace.md),
                  if (!focus) ...[
                    SectionLabel(context.t(S.needsYou)),
                    if (vault.waiting > 0)
                      Card(
                        clipBehavior: Clip.antiAlias,
                        child: ListTile(
                          key: const ValueKey('story-waiting'),
                          leading: Icon(LucideIcons.leaf, color: t.accentStrong),
                          title: Text(
                            hideCounts
                                ? context.t(S.waitingWords)
                                : context.tf(S.waiting, {'n': '${vault.waiting}'}),
                          ),
                          trailing: Icon(LucideIcons.chevronRight, size: 16, color: t.text3),
                          onTap: () => open(MemoriesScreen(vault: vault)),
                        ),
                      )
                    else
                      Padding(
                        padding: const EdgeInsets.only(bottom: WellnessSpace.sm),
                        child: Text(
                          context.t(S.nothingNeedsYou),
                          style: TextStyle(color: t.text2, height: 1.5),
                        ),
                      ),
                    const SizedBox(height: WellnessSpace.md),
                  ],
                  if (!focus)
                    LayoutBuilder(
                      builder: (context, box) {
                        // Two across on phones, three when there is room; the
                        // shelves in a row share its height.
                        final across = box.maxWidth >= 600 ? 3 : 2;
                        const gap = WellnessSpace.sm;
                        return Column(
                          children: [
                            for (var r = 0; r < shelves.length; r += across) ...[
                              if (r > 0) const SizedBox(height: gap),
                              IntrinsicHeight(
                                child: Row(
                                  crossAxisAlignment: CrossAxisAlignment.stretch,
                                  children: [
                                    for (var c = 0; c < across; c++) ...[
                                      if (c > 0) const SizedBox(width: gap),
                                      Expanded(
                                        child: r + c < shelves.length
                                            ? shelves[r + c]
                                            : const SizedBox.shrink(),
                                      ),
                                    ],
                                  ],
                                ),
                              ),
                            ],
                          ],
                        );
                      },
                    ),
                  const SizedBox(height: WellnessSpace.xl),
                  SizedBox(
                    key: _daysKey,
                    child: YourDays(vault: vault, write: _write),
                  ),
                  if (!focus) ...[
                    const SizedBox(height: WellnessSpace.xl),
                    Disclosure(
                      title: context.t(S.referenceSection),
                      count: scanCount(context, vault.preview ? 2 : 6),
                      toggleKey: 'story-reference-toggle',
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          const SizedBox(height: WellnessSpace.sm),
                          const ArtBanner('assets/art/journey_seedbed.webp', aspect: 2),
                          if (!vault.preview) ...[
                            const SizedBox(height: WellnessSpace.lg),
                            JourneyPrivacyCard(vault: vault),
                          ],
                          const SizedBox(height: WellnessSpace.lg),
                          GlanceCard(vault: vault),
                          const SizedBox(height: WellnessSpace.lg),
                          MoodChartCard(vault: vault),
                          if (!vault.preview) ...[
                            const SizedBox(height: WellnessSpace.lg),
                            _Patterns(vault: vault),
                            const SizedBox(height: WellnessSpace.lg),
                            MilestonesCard(vault: vault, pathsChanged: _pathsChanged),
                            Align(
                              alignment: AlignmentDirectional.centerStart,
                              child: TextButton.icon(
                                key: const ValueKey('milestone-mark'),
                                onPressed: () => openRecord(context, vault),
                                icon: Icon(LucideIcons.leaf, size: 14, color: t.gold),
                                label: Text(context.t(S.milestoneMark)),
                              ),
                            ),
                            const SizedBox(height: WellnessSpace.lg),
                            PathsCard(
                              vault: vault,
                              now: now ?? DateTime.now,
                              onChanged: () => _pathsChanged.value++,
                            ),
                          ],
                        ],
                      ),
                    ),
                  ],
                ],
              ),
            ),
          ),
        );
      },
    );
  }
}

/// "Patterns, noticed with Mira": the patterns the member has kept, in
/// their own list. Mira proposes; nothing is here until the member said
/// yes (a proposal waits in What Mira knows), and each can be talked over.
class _Patterns extends StatelessWidget {
  const _Patterns({required this.vault});
  final Vault vault;

  @override
  Widget build(BuildContext context) {
    final t = WellnessTokens.of(context);
    final kept = [
      for (final m in vault.kept)
        if (m.kind == 'pattern') m,
    ];
    return Card(
      key: const ValueKey('journey-patterns'),
      margin: EdgeInsets.zero,
      child: Padding(
        padding: const EdgeInsets.all(WellnessSpace.xl),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(
                  child: Semantics(
                    header: true,
                    child: Text(
                      context.t(S.patternsTitle),
                      style: Theme.of(context).textTheme.titleLarge,
                    ),
                  ),
                ),
                const SizedBox(width: WellnessSpace.md),
                CircleAvatar(
                  radius: 18,
                  backgroundColor: t.goldSoft,
                  child: Icon(LucideIcons.sparkles, size: 16, color: t.gold),
                ),
              ],
            ),
            const SizedBox(height: WellnessSpace.xs),
            Text(
              context.t(S.patternsHint),
              style: TextStyle(color: t.text2, fontSize: WellnessTypeScale.bodySmall, height: 1.6),
            ),
            const SizedBox(height: WellnessSpace.md),
            if (kept.isEmpty)
              Text(context.t(S.patternsNone), style: TextStyle(color: t.text3))
            else
              for (final m in kept.take(3))
                Padding(
                  padding: const EdgeInsets.only(bottom: WellnessSpace.sm),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Padding(
                        padding: const EdgeInsets.only(top: 3),
                        child: Icon(LucideIcons.leaf, size: 14, color: t.accentStrong),
                      ),
                      const SizedBox(width: WellnessSpace.sm),
                      Expanded(
                        child: Text(m.text, style: TextStyle(color: t.text, height: 1.5)),
                      ),
                    ],
                  ),
                ),
            const SizedBox(height: WellnessSpace.sm),
            Wrap(
              spacing: WellnessSpace.sm,
              children: [
                OutlinedButton(
                  key: const ValueKey('patterns-talk'),
                  onPressed: () => vault.mira.open(),
                  child: Text(context.t(S.patternsTalk)),
                ),
                TextButton(
                  key: const ValueKey('patterns-all'),
                  onPressed: () => Navigator.of(context)
                      .push(MaterialPageRoute<void>(builder: (_) => MemoriesScreen(vault: vault))),
                  child: Text(context.t(WellnessMemoryText.whatMiraKnows)),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

/// A shelf: one of the member's collections, a card that opens it.
class _Shelf extends StatelessWidget {
  const _Shelf({
    super.key,
    required this.icon,
    required this.title,
    this.line,
    required this.onTap,
  });
  final IconData icon;
  final String title;
  final String? line;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final t = WellnessTokens.of(context);
    return Card(
      margin: EdgeInsets.zero,
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.all(WellnessSpace.lg),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Icon(icon, size: 20, color: t.accentStrong),
              const SizedBox(height: WellnessSpace.sm),
              Text(title, style: Theme.of(context).textTheme.titleSmall),
              if (line case final l?) ...[
                const SizedBox(height: WellnessSpace.xs),
                Text(
                  l,
                  style: TextStyle(color: t.text2, fontSize: WellnessTypeScale.bodySmall),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}
