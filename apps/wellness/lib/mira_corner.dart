// Mira's corner (ADR-0010): the first screen of her place. Who she is and
// is not, said plainly; the way into her conversation, with a few lines to
// start from; and the ways on from her: today's check-in, the journey,
// reading, and people. Her conversation opens over this, so Back returns
// here.

import 'package:dutiva_design/wellness.dart';
import 'package:dutiva_l10n/dutiva_l10n.dart';
import 'package:material_ui/material_ui.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import 'adaptive.dart';

import 'brand_header.dart';
import 'learn_links.dart';
import 'reach_988.dart';
import 'sections.dart';
import 'strings.dart';
import 'vault.dart';

class MiraCorner extends StatelessWidget {
  const MiraCorner({
    super.key,
    required this.vault,
    required this.onYou,
    required this.onHome,
    required this.onJourney,
    required this.onPeople,
  });
  final Vault vault;
  final VoidCallback onYou;
  final VoidCallback onHome;
  final VoidCallback onJourney;
  final VoidCallback onPeople;

  @override
  Widget build(BuildContext context) {
    final t = WellnessTokens.of(context);
    final text = Theme.of(context).textTheme;
    Widget fact(Msg label, Msg body, {bool gold = false}) => Padding(
      padding: const EdgeInsets.only(top: WellnessSpace.md),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(
            padding: const EdgeInsets.symmetric(horizontal: WellnessSpace.sm, vertical: 2),
            decoration: ShapeDecoration(
              color: gold ? t.goldSoft : t.signalSoft,
              shape: const StadiumBorder(),
            ),
            child: Text(
              context.t(label),
              style: TextStyle(
                color: t.text1,
                fontSize: WellnessTypeScale.label,
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
          const SizedBox(height: WellnessSpace.xs),
          Text(context.t(body), style: TextStyle(color: t.text2, height: 1.55)),
        ],
      ),
    );
    Widget way(String key, IconData icon, Msg title, Msg hint, VoidCallback onTap) => Card(
      clipBehavior: Clip.antiAlias,
      child: ListTile(
        key: ValueKey('corner-$key'),
        minTileHeight: 72,
        contentPadding: const EdgeInsets.symmetric(
          horizontal: WellnessSpace.lg,
          vertical: WellnessSpace.xs,
        ),
        leading: CircleAvatar(
          radius: 18,
          backgroundColor: t.signalSoft,
          child: Icon(icon, size: 16, color: t.signal),
        ),
        title: Text(context.t(title), style: text.titleMedium),
        subtitle: Text(context.t(hint), style: TextStyle(color: t.text2, height: 1.45)),
        trailing: Icon(LucideIcons.chevronRight, size: 16, color: t.text3),
        onTap: onTap,
      ),
    );
    return Scaffold(
      backgroundColor: Colors.transparent,
      body: SafeArea(
        child: ReadingColumn(
          ListView(
            key: const ValueKey('mira-corner'),
            padding: const EdgeInsets.all(WellnessSpace.lg),
            children: [
              BrandHeader(onYou: onYou),
              const SizedBox(height: WellnessSpace.lg),
              Semantics(
                header: true,
                child: Text(
                  context.t(S.cornerTitle),
                  style: wellnessDisplay(size: WellnessTypeScale.titleLarge, color: t.text1),
                ),
              ),
              const SizedBox(height: WellnessSpace.xs),
              Text(context.t(S.cornerLine), style: TextStyle(color: t.text2, height: 1.55)),
              const SizedBox(height: WellnessSpace.lg),
              // Her conversation, and a few lines to start from: each
              // waits in her composer for the member to send.
              Card(
                margin: EdgeInsets.zero,
                color: Color.alphaBlend(t.goldSoft.withValues(alpha: 0.5), t.panel),
                child: Padding(
                  padding: const EdgeInsets.all(WellnessSpace.lg),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      FilledButton.icon(
                        key: const ValueKey('corner-talk'),
                        onPressed: () => vault.mira.open(),
                        icon: const Icon(LucideIcons.sparkles),
                        label: Text(context.t(WellnessArrival.talkWithMira)),
                      ),
                      const SizedBox(height: WellnessSpace.md),
                      Wrap(
                        spacing: WellnessSpace.sm,
                        runSpacing: WellnessSpace.sm,
                        children: [
                          for (final (i, line) in S.cornerStarters.indexed)
                            ActionChip(
                              key: ValueKey('corner-starter-$i'),
                              label: Text(context.t(line)),
                              onPressed: () => vault.mira.open(context.t(line)),
                            ),
                        ],
                      ),
                    ],
                  ),
                ),
              ),
              const SizedBox(height: WellnessSpace.lg),
              Disclosure(
                title: context.t(S.cornerAbout),
                count: scanCount(context, 3),
                toggleKey: 'corner-about-toggle',
                child: Card(
                  margin: EdgeInsets.zero,
                  child: Padding(
                    padding: const EdgeInsets.all(WellnessSpace.xl),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        fact(S.cornerIs, S.cornerIsBody),
                        fact(S.cornerIsNot, S.cornerIsNotBody),
                        fact(S.cornerPrivacy, S.cornerPrivacyBody, gold: true),
                      ],
                    ),
                  ),
                ),
              ),
              const SizedBox(height: WellnessSpace.md),
              Disclosure(
                title: context.t(S.waysOnward),
                count: scanCount(context, 3),
                toggleKey: 'corner-ways-toggle',
                child: Column(
                  children: [
                    way('checkin', LucideIcons.house, S.cornerCheckin, S.cornerCheckinHint, onHome),
                    way(
                      'journey',
                      LucideIcons.sprout,
                      S.cornerJourney,
                      S.cornerJourneyHint,
                      onJourney,
                    ),
                    way(
                      'people',
                      LucideIcons.headphones,
                      S.cornerPeople,
                      S.cornerPeopleHint,
                      onPeople,
                    ),
                  ],
                ),
              ),
              LearnLinks(vault: vault, id: 'mira-learn'),
              const SizedBox(height: WellnessSpace.lg),
              Text988(
                context.t(WellnessCommon.miraDisclaimer),
                textAlign: TextAlign.center,
                style: TextStyle(color: t.text3, fontSize: WellnessTypeScale.label, height: 1.6),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
