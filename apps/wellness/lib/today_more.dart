// Home's end (the web's PortalHomePage): the pause row and a read from the
// library. ("You're caught up" ends the grove, on Circles, since 2026-11-29.) Each is quiet: it fails silent, asks for
// nothing, and leads somewhere the member chooses.

import 'package:dutiva_bridge/dutiva_bridge.dart';
import 'package:dutiva_design/wellness.dart';
import 'package:dutiva_l10n/dutiva_l10n.dart';
import 'package:dutiva_l10n/wellness.dart';
import 'package:material_ui/material_ui.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import 'library_screen.dart';
import 'pause_screen.dart';
import 'vault.dart';

/// Four pauses, one tap away (the web's PAUSE_TILES).
class PauseTiles extends StatelessWidget {
  const PauseTiles({super.key, required this.vault});
  final Vault vault;

  static const _icons = {
    'breathe': LucideIcons.wind,
    'box': LucideIcons.timer, // as on the pause itself: a bare square read as an unticked box
    'ground': LucideIcons.ear,
    'soften': LucideIcons.feather,
  };

  @override
  Widget build(BuildContext context) {
    final t = WellnessTokens.of(context);
    final wide = MediaQuery.sizeOf(context).width >= 600;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          context.t(WellnessPause.row),
          style: TextStyle(color: t.text3, fontSize: WellnessTypeScale.label),
        ),
        const SizedBox(height: WellnessSpace.sm),
        // Four across needs room for the longest title ("Box breathing"
        // broke mid-word on a phone): two rows of two below 600.
        for (final row
            in wide
                ? [_icons.entries.toList()]
                : [_icons.entries.take(2).toList(), _icons.entries.skip(2).toList()])
          Padding(
            padding: const EdgeInsets.only(bottom: WellnessSpace.sm),
            child: IntrinsicHeight(
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  for (final MapEntry(key: id, value: icon) in row) ...[
                    if (id != row.first.key) const SizedBox(width: WellnessSpace.sm),
                    Expanded(
                      child: Card(
                        key: ValueKey('pause-tile-$id'),
                        margin: EdgeInsets.zero,
                        clipBehavior: Clip.antiAlias,
                        child: InkWell(
                          onTap: () => openPause(context, vault, practice: id),
                          child: Padding(
                            padding: const EdgeInsets.all(WellnessSpace.md),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                CircleAvatar(
                                  radius: 18,
                                  backgroundColor: t.accentSoft,
                                  child: Icon(icon, size: 16, color: t.accentStrong),
                                ),
                                const SizedBox(height: WellnessSpace.sm),
                                Text(
                                  context.t(WellnessPause.titles[id]!),
                                  style: wellnessDisplay(size: 17, color: t.text),
                                ),
                                if (wide) ...[
                                  const SizedBox(height: WellnessSpace.xs),
                                  Text(
                                    context.t(WellnessPause.hints[id]!),
                                    style: TextStyle(
                                      color: t.text3,
                                      fontSize: WellnessTypeScale.label,
                                      height: 1.5,
                                    ),
                                  ),
                                ],
                              ],
                            ),
                          ),
                        ),
                      ),
                    ),
                  ],
                ],
              ),
            ),
          ),
      ],
    );
  }
}

/// "From the library": one read, the same all day, a new one tomorrow.
/// Nothing shows when the shelf is empty or out of reach.
class LibraryFromCard extends StatefulWidget {
  const LibraryFromCard({super.key, required this.vault});
  final Vault vault;

  @override
  State<LibraryFromCard> createState() => _LibraryFromCardState();
}

class _LibraryFromCardState extends State<LibraryFromCard> with AutomaticKeepAliveClientMixin {
  /// The shelf in the member's language; the day's pick is made from it
  /// at each build, so it turns over at local midnight.
  List<LibraryRead> _reads = const [];
  String? _lang;

  // Kept while Home scrolls it away, so the shelf is not asked for again.
  @override
  bool get wantKeepAlive => true;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final lang = context.isFrench ? 'fr' : 'en';
    if (lang == _lang) return;
    _lang = lang;
    widget.vault.core
        .libraryReads(lang)
        .then((list) {
          if (mounted) setState(() => _reads = list);
        })
        .catchError((Object _) {});
  }

  @override
  Widget build(BuildContext context) {
    super.build(context);
    if (_reads.isEmpty) return const SizedBox.shrink();
    // The member's own day, as the check-in's prompt picks it.
    final r = _reads[dailyIndex(_reads.length, widget.vault.now)];
    final t = WellnessTokens.of(context);
    return Card(
      key: const ValueKey('from-library'),
      clipBehavior: Clip.antiAlias,
      child: ListTile(
        leading: CircleAvatar(
          radius: 18,
          backgroundColor: t.accentSoft,
          child: Icon(LucideIcons.bookOpen, size: 15, color: t.accentStrong),
        ),
        title: Text(
          context.t(WellnessLibrary.fromLibrary),
          style: TextStyle(color: t.text3, fontSize: WellnessTypeScale.label),
        ),
        subtitle: Text(
          r.title,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: TextStyle(color: t.text, fontWeight: FontWeight.w500),
        ),
        onTap: () => Navigator.of(context).push(
          MaterialPageRoute<void>(
            builder: (_) => LibraryScreen(vault: widget.vault, openRead: r.slug),
          ),
        ),
      ),
    );
  }
}

/// A post's body as one line of at most 180 characters, cut at a word.
String pulseSnippet(String body) {
  const max = 180;
  final flat = body.replaceAll(RegExp(r'\s+'), ' ').trim();
  if (flat.length <= max) return flat;
  final cut = flat.substring(0, max).replaceFirst(RegExp(r'\s+\S*$'), '').trimRight();
  return '${cut.isEmpty ? flat.substring(0, max).trimRight() : cut}…';
}
