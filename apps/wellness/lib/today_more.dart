// Today, below the check-in (the web's PortalHomePage): the pause row, a
// read from the library, and the community's pulse. Each is quiet: it
// fails silent, asks for nothing, and leads somewhere the member chooses.

import 'package:dutiva_bridge/dutiva_bridge.dart';
import 'package:dutiva_design/wellness.dart';
import 'package:dutiva_l10n/dutiva_l10n.dart';
import 'package:dutiva_l10n/wellness.dart';
import 'package:flutter/material.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import 'community_screen.dart';
import 'library_screen.dart';
import 'pause_screen.dart';
import 'vault.dart';

/// Three pauses, one tap away (the web's PAUSE_TILES).
class PauseTiles extends StatelessWidget {
  const PauseTiles({super.key, required this.vault});
  final Vault vault;

  static const _icons = {
    'breathe': LucideIcons.wind,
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
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            for (final MapEntry(key: id, value: icon) in _icons.entries) ...[
              if (id != 'breathe') const SizedBox(width: WellnessSpace.sm),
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

class _LibraryFromCardState extends State<LibraryFromCard> {
  LibraryRead? _read;
  String? _lang;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final lang = context.isFrench ? 'fr' : 'en';
    if (lang == _lang) return;
    _lang = lang;
    widget.vault.core
        .libraryReads(lang)
        .then((list) {
          if (!mounted || list.isEmpty) return;
          final day = widget.vault.now.toUtc().millisecondsSinceEpoch ~/ 86400000;
          setState(() => _read = list[day % list.length]);
        })
        .catchError((Object _) {});
  }

  @override
  Widget build(BuildContext context) {
    final r = _read;
    if (r == null) return const SizedBox.shrink();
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

/// The community's presence on Today: the square's newest posts by people,
/// the week's count, the member's rooms, and ways to be here. Nothing shows
/// without a square or a connection.
class PulseCard extends StatefulWidget {
  const PulseCard({super.key, required this.vault});
  final Vault vault;

  @override
  State<PulseCard> createState() => _PulseCardState();
}

class _PulseCardState extends State<PulseCard> {
  CommunityPulse? _pulse;
  CommunityMe? _me;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      final core = widget.vault.core;
      final pulse = await core.communityPulse();
      final me = await core.communityMe();
      if (mounted) {
        setState(() {
          _pulse = pulse;
          _me = me;
        });
      }
    } on Object {
      // Quiet: Today never shows a community error.
    }
  }

  void _openThread(CommunityPost p, String roomName) {
    final me = _me;
    if (me == null) return;
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => ThreadScreen(
          core: widget.vault.core,
          postId: p.id,
          roomName: roomName,
          me: me,
          onMira: () => widget.vault.mira.open(),
        ),
      ),
    );
  }

  void _openRoom(CommunitySpace s) {
    final me = _me;
    if (me == null) return;
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => RoomScreen(
          core: widget.vault.core,
          space: s,
          me: me,
          onMira: () => widget.vault.mira.open(),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final p = _pulse;
    final me = _me;
    final square = p?.square;
    if (p == null || me == null || square == null) return const SizedBox.shrink();
    final t = WellnessTokens.of(context);
    final fr = context.isFrench;
    String name(CommunitySpace s) => fr ? s.nameFr : s.nameEn;
    final standing = me.suspended
        ? WellnessCommunity.suspended
        : me.mutedUntil != null
        ? WellnessCommunity.muted
        : me.tier == 'restricted'
        ? WellnessCommunity.pulseRestricted
        : null;
    final small = TextStyle(color: t.text3, fontSize: WellnessTypeScale.label);
    return Card(
      key: const ValueKey('pulse'),
      child: Padding(
        padding: const EdgeInsets.all(WellnessSpace.xl),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(context.t(WellnessCommunity.pulseEyebrow), style: small),
                      const SizedBox(height: WellnessSpace.xs),
                      Text(name(square), style: wellnessDisplay(size: 20, color: t.text)),
                    ],
                  ),
                ),
                TextButton(
                  key: const ValueKey('pulse-visit'),
                  onPressed: () => _openRoom(square),
                  child: Text(context.t(WellnessCommunity.pulseVisit)),
                ),
              ],
            ),
            const SizedBox(height: WellnessSpace.xs),
            Text(
              me.handle != null && me.handleStatus == 'active'
                  ? context.tf(WellnessCommunity.pulseKnownAs, {'handle': me.handle!})
                  : me.handle != null
                  ? context.t(WellnessCommunity.pulseHandlePending)
                  : context.t(WellnessCommunity.pulseInviteRead),
              style: small,
            ),
            if (standing != null)
              Container(
                margin: const EdgeInsets.only(top: WellnessSpace.sm),
                padding: const EdgeInsets.all(WellnessSpace.md),
                decoration: BoxDecoration(
                  color: t.claySoft,
                  borderRadius: BorderRadius.circular(WellnessRadii.control),
                ),
                child: Text(context.t(standing), style: TextStyle(color: t.text2)),
              ),
            if (p.weekCount > 0)
              Padding(
                padding: const EdgeInsets.only(top: WellnessSpace.xs),
                child: Text(
                  p.weekCount == 1
                      ? context.t(WellnessCommunity.pulseWeekOne)
                      : context.tf(WellnessCommunity.pulseWeekMany, {'n': '${p.weekCount}'}),
                  style: small,
                ),
              ),
            const SizedBox(height: WellnessSpace.md),
            if (p.posts.isEmpty)
              Text(context.t(WellnessCommunity.roomEmpty), style: TextStyle(color: t.text2)),
            for (final post in p.posts)
              Padding(
                padding: const EdgeInsets.only(bottom: WellnessSpace.sm),
                child: OutlinedButton(
                  key: ValueKey('pulse-post-${post.id}'),
                  style: OutlinedButton.styleFrom(
                    alignment: AlignmentDirectional.centerStart,
                    padding: const EdgeInsets.all(WellnessSpace.md),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(WellnessRadii.control),
                    ),
                    side: BorderSide(color: t.border),
                  ),
                  onPressed: () => _openThread(post, name(square)),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        post.handleText,
                        style: TextStyle(
                          color: t.text,
                          fontWeight: FontWeight.w600,
                          fontSize: WellnessTypeScale.label,
                        ),
                      ),
                      const SizedBox(height: WellnessSpace.xs),
                      Text(pulseSnippet(post.body), style: TextStyle(color: t.text2, height: 1.55)),
                    ],
                  ),
                ),
              ),
            if (p.rooms.isNotEmpty) ...[
              const Divider(),
              Text(context.t(WellnessCommunity.pulseRooms), style: small),
              for (final r in p.rooms)
                TextButton(
                  style: TextButton.styleFrom(alignment: AlignmentDirectional.centerStart),
                  onPressed: () => _openThread(r.post, name(r.space)),
                  child: Text.rich(
                    TextSpan(
                      children: [
                        TextSpan(
                          text: name(r.space),
                          style: TextStyle(color: t.text, fontWeight: FontWeight.w600),
                        ),
                        TextSpan(
                          text: ' · ${r.post.handleText}: ',
                          style: TextStyle(color: t.text3),
                        ),
                        TextSpan(
                          text: pulseSnippet(r.post.body),
                          style: TextStyle(color: t.text2),
                        ),
                      ],
                    ),
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
            ],
            const Divider(),
            Text(context.t(WellnessCommunity.pulseWays), style: small),
            Wrap(
              spacing: WellnessSpace.sm,
              children: [
                TextButton.icon(
                  onPressed: () => widget.vault.mira.open(),
                  icon: Icon(LucideIcons.sparkles, size: 14, color: t.accentStrong),
                  label: Text(context.t(WellnessCommunity.pulseMira)),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}
