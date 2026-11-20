// The hard-day card (the web's HardDayCard): what the member wrote for
// themselves on a steadier day, gathered for a hard one. Letters first (the
// newest shown, the rest on request), then what helps, what is worth
// remembering, and their people and places. The 9-8-8 line and the standing
// disclaimer are fixed at the bottom: not editable, not hideable. Mira never
// reads this card.

import 'package:dutiva_design/wellness.dart';
import 'package:dutiva_l10n/dutiva_l10n.dart';
import 'package:dutiva_l10n/wellness.dart';
import 'package:material_ui/material_ui.dart';

import 'guide_screen.dart';
import 'reach_988.dart';
import 'vault.dart';

class HardDayScreen extends StatefulWidget {
  const HardDayScreen({super.key, required this.vault});
  final Vault vault;

  @override
  State<HardDayScreen> createState() => _HardDayScreenState();
}

class _HardDayScreenState extends State<HardDayScreen> {
  bool _allLetters = false;

  // The card follows the vault: a line edited in the guide (opened from
  // here) or synced from another device shows on return.
  @override
  Widget build(BuildContext context) =>
      ListenableBuilder(listenable: widget.vault, builder: (context, _) => _card(context));

  Widget _card(BuildContext context) {
    final t = WellnessTokens.of(context);
    final text = Theme.of(context).textTheme;
    final vault = widget.vault;
    final card = vault.linesIn('s6');
    // Newest letter first, as the web shows them.
    final letters = card.where((l) => l.kind == 'letter').toList().reversed.toList();
    final helps = card.where((l) => l.kind == 'move').toList();
    final notes = card.where((l) => l.kind == 'note').toList();
    final people = vault.linesIn('s7');

    Widget group(Msg title, List<String> bodies) => Padding(
      padding: const EdgeInsets.only(bottom: WellnessSpace.xl),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            context.t(title),
            style: TextStyle(
              color: t.text3,
              fontSize: WellnessTypeScale.label,
              fontWeight: FontWeight.w600,
            ),
          ),
          const SizedBox(height: WellnessSpace.sm),
          for (final b in bodies)
            Padding(
              padding: const EdgeInsets.only(bottom: WellnessSpace.sm),
              child: Text(b, style: text.bodyLarge?.copyWith(height: 1.6)),
            ),
        ],
      ),
    );

    return Scaffold(
      appBar: AppBar(title: Text(context.t(WellnessGuide.hardDayTitle))),
      body: SafeArea(
        child: Align(
          alignment: Alignment.topCenter,
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: wellnessReadingColumn),
            child: ListView(
              padding: const EdgeInsets.all(WellnessSpace.xl),
              children: [
                if (letters.isNotEmpty) ...[
                  group(WellnessGuide.hardDayFromYou, [
                    for (final l in _allLetters ? letters : letters.take(1)) l.body,
                  ]),
                  if (!_allLetters && letters.length > 1)
                    Align(
                      alignment: AlignmentDirectional.centerStart,
                      child: TextButton(
                        onPressed: () => setState(() => _allLetters = true),
                        child: Text(
                          context.tf(WellnessGuide.hardDayMoreLetters, {
                            'n': '${letters.length - 1}',
                          }),
                        ),
                      ),
                    ),
                ],
                if (helps.isNotEmpty)
                  group(WellnessGuide.hardDayHelps, [for (final l in helps) l.body]),
                if (notes.isNotEmpty)
                  group(WellnessGuide.hardDayNotes, [for (final l in notes) l.body]),
                if (people.isNotEmpty)
                  group(WellnessGuide.hardDayPeople, [for (final l in people) l.body]),
                Align(
                  alignment: AlignmentDirectional.centerStart,
                  child: TextButton(
                    onPressed: () => Navigator.of(context)
                        .push(MaterialPageRoute<void>(builder: (_) => GuideScreen(vault: vault))),
                    child: Text(context.t(WellnessGuide.hardDayEdit)),
                  ),
                ),
                const SizedBox(height: WellnessSpace.xl),
                // Fixed: the member cannot edit or hide these.
                Text988(
                  context.t(WellnessGuide.footerCare),
                  key: const ValueKey('hard-day-care'),
                  style: TextStyle(color: t.text, height: 1.6),
                ),
                const SizedBox(height: WellnessSpace.md),
                Text(
                  context.t(WellnessCommon.disclaimer),
                  style: TextStyle(color: t.text3, fontSize: WellnessTypeScale.label, height: 1.6),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
