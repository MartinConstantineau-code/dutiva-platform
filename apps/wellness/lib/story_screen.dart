// Story (ADR-0007; docs/specs/wellness-four-places.md): the member's
// history, only theirs. Said once at the top: only they see it, and Mira
// reads what they let her (the eye opens Your data's sharing). Then the
// shelves (what Mira knows, the field guide, Your record, the hard-day
// card, the library), the path in progress, the week at a glance, and
// their days, newest first. Story is the vault's: offline changes nothing.

import 'package:dutiva_design/wellness.dart';
import 'package:dutiva_l10n/dutiva_l10n.dart';
import 'package:dutiva_l10n/wellness.dart';
import 'package:flutter/material.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import 'days_cards.dart';
import 'guide_screen.dart';
import 'hard_day_screen.dart';
import 'library_screen.dart';
import 'memories_screen.dart';
import 'paths_card.dart';
import 'record_screen.dart';
import 'strings.dart';
import 'vault.dart';
import 'your_data.dart';

class StoryScreen extends StatelessWidget {
  const StoryScreen({super.key, required this.vault, this.now});
  final Vault vault;

  /// The clock, for tests.
  final DateTime Function()? now;

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: vault,
      builder: (context, _) {
        final t = WellnessTokens.of(context);
        void open(Widget screen) =>
            Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => screen));
        final shelves = [
          _Shelf(
            key: const ValueKey('shelf-memories'),
            icon: LucideIcons.leaf,
            title: context.t(WellnessMemoryText.whatMiraKnows),
            line: vault.waiting == 0 ? null : context.tf(S.waiting, {'n': '${vault.waiting}'}),
            onTap: () => open(MemoriesScreen(vault: vault)),
          ),
          _Shelf(
            key: const ValueKey('shelf-guide'),
            icon: LucideIcons.bookOpen,
            title: context.t(WellnessGuide.title),
            line: context.t(guideCountLine(vault.guide.lines)),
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
            icon: LucideIcons.library,
            title: context.t(WellnessLibrary.title),
            onTap: () => open(LibraryScreen(vault: vault)),
          ),
        ];
        return Scaffold(
          backgroundColor: Colors.transparent,
          appBar: AppBar(backgroundColor: Colors.transparent, title: Text(context.t(S.placeStory))),
          body: SafeArea(
            top: false,
            child: Align(
              alignment: Alignment.topCenter,
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: wellnessReadingColumn),
                child: ListView(
                  padding: const EdgeInsets.all(WellnessSpace.lg),
                  children: [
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
                    if (!vault.preview) ...[
                      const SizedBox(height: WellnessSpace.lg),
                      PathsCard(vault: vault, now: now ?? DateTime.now),
                    ],
                    const SizedBox(height: WellnessSpace.lg),
                    GlanceCard(vault: vault),
                    const SizedBox(height: WellnessSpace.xl),
                    YourDays(vault: vault),
                  ],
                ),
              ),
            ),
          ),
        );
      },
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
