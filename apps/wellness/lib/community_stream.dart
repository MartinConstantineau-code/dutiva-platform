// Home's community stream (ADR-0007; docs/specs/wellness-four-places.md,
// Home): the member's joined rooms and the square, newest first, in
// posting order. Never ranked, no counts, no autoplay, and a clear end:
// "You're caught up". Room chips filter it; the composer card writes to
// the chosen room (the square under "All"). Everything shown has been
// through the server's moderation, as in the rooms themselves.

import 'package:dutiva_bridge/dutiva_bridge.dart';
import 'package:dutiva_design/wellness.dart';
import 'package:dutiva_l10n/dutiva_l10n.dart';
import 'package:flutter/material.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import 'adaptive.dart';
import 'community_screen.dart';
import 'strings.dart';
import 'vault.dart';

class CommunityStream extends StatefulWidget {
  const CommunityStream({super.key, required this.vault});
  final Vault vault;

  /// How many posts the stream holds before its end.
  static const reach = 20;

  @override
  State<CommunityStream> createState() => _CommunityStreamState();
}

class _CommunityStreamState extends State<CommunityStream> {
  CommunityMe? _me;
  List<CommunitySpace> _spaces = const [];
  List<CommunityPost>? _posts;
  String? _room;
  bool _away = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  /// The rooms the stream reads: the public ones and those joined.
  List<CommunitySpace> get _reading {
    final joined = _me?.joined ?? const <String>[];
    return [
      for (final s in _spaces)
        if (s.isPublic || joined.contains(s.id)) s,
    ];
  }

  /// Where the composer writes: the chosen room, else the square.
  CommunitySpace? get _target {
    final reading = _reading;
    if (reading.isEmpty) return null;
    return reading.firstWhere(
      (s) => s.id == _room,
      orElse: () => reading.firstWhere((s) => s.isPublic, orElse: () => reading.first),
    );
  }

  Future<void> _load() async {
    final core = widget.vault.core;
    try {
      final me = await core.communityMe();
      final spaces = await core.spaces();
      _me = me;
      _spaces = spaces;
      final rooms = [
        for (final s in _reading)
          if (_room == null || s.id == _room) s,
      ];
      final pages = await Future.wait([for (final s in rooms) core.threads(s.id)]);
      final posts = [
        for (final page in pages)
          for (final p in page)
            if (p.parentId == null) p,
      ]..sort((a, b) => b.createdAt.compareTo(a.createdAt));
      if (!mounted) return;
      setState(() {
        _posts = posts.take(CommunityStream.reach).toList();
        _away = false;
      });
    } on Failure {
      if (mounted) setState(() => _away = true);
    }
  }

  String _name(CommunitySpace s) => context.isFrench ? s.nameFr : s.nameEn;

  Future<void> _push(Widget screen) async {
    await Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => screen));
    await _load();
  }

  void _openRooms() => _push(CommunityScreen(vault: widget.vault));

  void _choose(String? room) {
    Feel.selection();
    setState(() => _room = room);
    _load();
  }

  Future<void> _compose(CommunityMe me, CommunitySpace room) async {
    await showModalBottomSheet<void>(
      context: context,
      // Above the bar, so the whole sheet shows.
      useRootNavigator: true,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (c) => Padding(
        padding: EdgeInsets.fromLTRB(
          WellnessSpace.lg,
          0,
          WellnessSpace.lg,
          MediaQuery.viewInsetsOf(c).bottom + WellnessSpace.lg,
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              c.tf(S.streamShareIn, {'room': _name(room)}),
              style: Theme.of(c).textTheme.titleMedium,
            ),
            const SizedBox(height: WellnessSpace.md),
            Composer(
              core: widget.vault.core,
              me: me,
              spaceId: room.id,
              placeholder: WellnessCommunity.composerThread,
              onPosted: () async => Navigator.of(c).pop(),
              onMira: () {
                Navigator.of(c).pop();
                widget.vault.mira.open();
              },
            ),
          ],
        ),
      ),
    );
    await _load();
  }

  @override
  Widget build(BuildContext context) {
    final t = WellnessTokens.of(context);
    final text = Theme.of(context).textTheme;
    final me = _me;
    final posts = _posts;
    final quiet = TextStyle(color: t.text2, height: 1.5);
    final rooms = {for (final s in _spaces) s.id: _name(s)};

    final header = Row(
      children: [
        Expanded(child: Text(context.t(S.streamTitle), style: text.titleLarge)),
        TextButton(
          key: const ValueKey('all-rooms'),
          onPressed: _openRooms,
          child: Text(context.t(S.streamRooms)),
        ),
      ],
    );

    if (_away) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          header,
          Text(context.t(S.streamAway), key: const ValueKey('stream-away'), style: quiet),
        ],
      );
    }
    if (me == null || posts == null) {
      // Still placeholders: nothing shimmers.
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          header,
          for (var i = 0; i < 2; i++)
            Card(child: SizedBox(height: 96, key: ValueKey('stream-placeholder-$i'))),
        ],
      );
    }

    final active = me.handle != null && me.handleStatus == 'active';
    final target = _target;
    return Column(
      key: const ValueKey('community-stream'),
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        header,
        if (_reading.length > 1) ...[
          Wrap(
            spacing: WellnessSpace.sm,
            runSpacing: WellnessSpace.xs,
            children: [
              ChoiceChip(
                key: const ValueKey('stream-all'),
                label: Text(context.t(S.streamAll)),
                selected: _room == null,
                onSelected: (_) => _choose(null),
              ),
              for (final s in _reading)
                ChoiceChip(
                  key: ValueKey('stream-room-${s.slug}'),
                  label: Text(_name(s)),
                  selected: _room == s.id,
                  onSelected: (_) => _choose(s.id),
                ),
            ],
          ),
          const SizedBox(height: WellnessSpace.md),
        ],
        if (!active)
          Card(
            clipBehavior: Clip.antiAlias,
            child: ListTile(
              key: const ValueKey('stream-handle'),
              minTileHeight: 72,
              contentPadding: const EdgeInsets.symmetric(horizontal: WellnessSpace.lg),
              leading: Icon(LucideIcons.userRound, color: t.accentStrong),
              title: Text(context.t(S.streamNoHandle)),
              subtitle: Text(context.t(S.streamNoHandleHint), style: TextStyle(color: t.text2)),
              trailing: Icon(LucideIcons.chevronRight, color: t.text3),
              onTap: _openRooms,
            ),
          )
        else if (me.suspended || me.mutedUntil != null)
          Padding(
            padding: const EdgeInsets.only(bottom: WellnessSpace.sm),
            child: Text(
              context.t(me.suspended ? WellnessCommunity.suspended : WellnessCommunity.muted),
              style: quiet,
            ),
          )
        else if (target != null)
          Card(
            clipBehavior: Clip.antiAlias,
            child: ListTile(
              key: const ValueKey('stream-compose'),
              minTileHeight: 64,
              contentPadding: const EdgeInsets.symmetric(horizontal: WellnessSpace.lg),
              leading: Icon(LucideIcons.penLine, color: t.accentStrong),
              title: Text(
                context.tf(S.streamShareIn, {'room': _name(target)}),
                style: TextStyle(color: t.text2),
              ),
              onTap: () => _compose(me, target),
            ),
          ),
        const SizedBox(height: WellnessSpace.sm),
        if (posts.isEmpty)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: WellnessSpace.md),
            child: Text(
              context.t(S.streamQuiet),
              key: const ValueKey('stream-quiet'),
              style: quiet,
            ),
          ),
        for (final p in posts)
          Padding(
            padding: const EdgeInsets.only(bottom: WellnessSpace.sm),
            child: PostCard(
              core: widget.vault.core,
              post: p,
              me: me,
              room: rooms[p.spaceId],
              onMira: () => widget.vault.mira.open(),
              onChange: _load,
              onOpen: () => _push(
                ThreadScreen(
                  core: widget.vault.core,
                  postId: p.id,
                  roomName: rooms[p.spaceId] ?? '',
                  me: me,
                  onMira: () => widget.vault.mira.open(),
                ),
              ),
            ),
          ),
      ],
    );
  }
}

/// The end of Home: the member has seen what there is. One sentence and
/// one way on, never more loading.
class CaughtUp extends StatelessWidget {
  const CaughtUp({super.key, required this.onward});
  final Widget onward;

  @override
  Widget build(BuildContext context) {
    final t = WellnessTokens.of(context);
    return Column(
      key: const ValueKey('caught-up'),
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const SizedBox(height: WellnessSpace.lg),
        Divider(color: t.border),
        const SizedBox(height: WellnessSpace.lg),
        Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Icon(LucideIcons.leaf, size: 16, color: t.accentStrong),
            const SizedBox(width: WellnessSpace.sm),
            Text(context.t(S.caughtUp), style: TextStyle(color: t.text2)),
          ],
        ),
        const SizedBox(height: WellnessSpace.lg),
        onward,
      ],
    );
  }
}
