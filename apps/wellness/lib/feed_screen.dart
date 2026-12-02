// The feed (ADR-0009; docs/specs/wellness-social-feed.md, sections 2, 3
// and 7): For you and Following as a segmented control, the composer
// card, post cards with the private moments woven in, and a clear end
// to each tab. For you is ranked on the device by the core, never by
// engagement; Following is posting order. Nothing here counts at the
// member: no numbers beside the actions, no badges, no autoplay. The
// check-in row above the tabs is phase 4; profiles open in phase 4 too.

import 'package:dutiva_bridge/dutiva_bridge.dart';
import 'package:dutiva_design/wellness.dart';
import 'package:dutiva_l10n/dutiva_l10n.dart';
import 'package:material_ui/material_ui.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import 'adaptive.dart';
import 'checkin_card.dart';
import 'community_screen.dart';
import 'community_stream.dart' show CaughtUp;
import 'habits_card.dart';
import 'pause_screen.dart';
import 'strings.dart';
import 'vault.dart';

class WellnessFeed extends StatefulWidget {
  const WellnessFeed({super.key, required this.vault, this.now, required this.onOpenStory});
  final Vault vault;

  /// The clock, for tests; the device's otherwise.
  final DateTime Function()? now;

  /// Opens Story, for a moment's "Open the day" and the check-in link.
  final VoidCallback onOpenStory;

  @override
  State<WellnessFeed> createState() => WellnessFeedState();
}

class WellnessFeedState extends State<WellnessFeed> {
  int _tab = 0;
  CommunityMe? _me;
  List<CommunitySpace> _spaces = const [];
  List<FeedItemView>? _forYou;
  List<FeedItemView>? _following;
  bool _away = false;
  bool _offlineNote = false;

  /// Moments the member hid this session ("Hide" in a moment's
  /// overflow): hidden here only — nothing is written anywhere.
  final _hiddenMoments = <int>{};

  /// The room each chip filters by, on Following.
  String? _room;

  String get _today {
    final d = (widget.now ?? DateTime.now)();
    return '${d.year.toString().padLeft(4, '0')}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';
  }

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() => _away = false);
    try {
      final me = await widget.vault.core.communityMe();
      final spaces = await widget.vault.core.spaces();
      List<FeedItemView>? forYou;
      List<FeedItemView>? following;
      try {
        forYou = await widget.vault.core.forYouFeed(_today);
        following = await widget.vault.core.followingFeed(_today);
      } on Failure catch (f) {
        // Offline keeps what was loaded and says so; the moments still
        // show, they're the vault's (spec section 10).
        if (f.kind == FailureKind.offline && (_forYou != null || _following != null)) {
          if (mounted) setState(() => _offlineNote = true);
        } else {
          rethrow;
        }
      }
      if (!mounted) return;
      setState(() {
        _me = me;
        _spaces = spaces;
        if (forYou != null) _forYou = forYou;
        if (following != null) _following = following;
      });
    } on Failure {
      if (mounted) setState(() => _away = true);
    }
  }

  String _name(CommunitySpace s) => context.isFrench ? s.nameFr : s.nameEn;

  /// Where the composer writes: the square, as the spec's default
  /// audience; the sheet says where the post goes before Send.
  CommunitySpace? get _square {
    for (final s in _spaces) {
      if (s.kind == 'square') return s;
    }
    return _spaces.isEmpty ? null : _spaces.first;
  }

  Future<void> _compose({String? initial}) async {
    final me = _me;
    final room = _square;
    if (me == null || room == null) return;
    await showModalBottomSheet<void>(
      context: context,
      sheetAnimationStyle: motionStyle(context),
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
        child: SingleChildScrollView(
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
                initial: initial,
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
      ),
    );
    await _load();
  }

  void _openThread(CommunityPost p, Map<String, String> rooms) {
    final me = _me;
    if (me == null) return;
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => ThreadScreen(
          core: widget.vault.core,
          postId: p.id,
          roomName: rooms[p.spaceId] ?? '',
          me: me,
          onMira: () => widget.vault.mira.open(),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final rooms = {for (final s in _spaces) s.id: _name(s)};
    // Everything is inside each tab's own scroll — the tabs and the
    // composer scroll with the feed, so no fixed strip can crowd the
    // list out at large text sizes, and each tab keeps its own place.
    if (_away) {
      return Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              context.t(S.streamAway),
              style: TextStyle(color: WellnessTokens.of(context).text2, height: 1.5),
            ),
            TextButton(
              key: const ValueKey('feed-retry'),
              onPressed: _load,
              child: Text(context.t(WellnessCommon.tryAgain)),
            ),
          ],
        ),
      );
    }
    return IndexedStack(
      index: _tab,
      children: [
        _FeedList(
          key: const ValueKey('feed-for-you'),
          items: _forYou,
          rooms: rooms,
          feed: this,
          emptyHint: context.t(S.topicsEmptyHint),
          end: _ForYouEnd(onSwitch: () => setState(() => _tab = 1), vault: widget.vault),
        ),
        _FollowingList(
          key: const ValueKey('feed-following'),
          items: _following,
          rooms: rooms,
          feed: this,
          spaces: _spaces,
          room: _room,
          onRoom: (r) {
            Feel.selection();
            setState(() => _room = r);
          },
        ),
      ],
    );
  }

  /// The strip every tab opens with: the segmented control, the
  /// composer card, and the offline note when there is one.
  List<Widget> _header() {
    final t = WellnessTokens.of(context);
    final me = _me;
    final active = me != null && me.handle != null && me.handleStatus == 'active';
    return [
      AdaptiveChoice<int>(
        key: const ValueKey('feed-tabs'),
        options: {0: context.t(S.feedForYou), 1: context.t(S.feedFollowing)},
        selected: _tab,
        onChanged: (v) => setState(() => _tab = v),
      ),
      const SizedBox(height: WellnessSpace.md),
      // The composer card: "What's on your mind?", opening the sheet on
      // the square. Without a handle yet it asks for one, as now.
      active
          ? _ComposeCard(onTap: () => _compose())
          : Card(
              child: ListTile(
                key: const ValueKey('feed-handle'),
                leading: Icon(LucideIcons.userRound, color: t.accentStrong),
                title: Text(context.t(S.streamNoHandle)),
                subtitle: Text(
                  context.t(S.streamNoHandleHint),
                  style: TextStyle(color: t.text2, height: 1.5),
                ),
              ),
            ),
      if (_offlineNote)
        Padding(
          padding: const EdgeInsets.only(top: WellnessSpace.sm),
          child: Text(
            context.t(S.offlineFeed),
            key: const ValueKey('feed-offline'),
            style: TextStyle(color: t.text2, height: 1.5),
          ),
        ),
      const SizedBox(height: WellnessSpace.sm),
    ];
  }

  /// One item of either tab: a post card as spec section 3 grows it, or
  /// a private moment, never mistaken for a post.
  Widget _item(FeedItemView item, Map<String, String> rooms, int index) {
    if (item.kind == 'moment') {
      final moment = item.moment;
      if (moment == null || _hiddenMoments.contains(index)) return const SizedBox.shrink();
      return Padding(
        padding: const EdgeInsets.only(bottom: WellnessSpace.sm),
        child: _MomentCard(
          moment: moment,
          vault: widget.vault,
          now: widget.now,
          onOpenStory: widget.onOpenStory,
          onMira: () => widget.vault.mira.open(),
          onShareMilestone: (text, id) => _compose(initial: text),
          onHide: () => setState(() => _hiddenMoments.add(index)),
        ),
      );
    }
    if (item.kind == 'checkin_link') {
      return Padding(
        padding: const EdgeInsets.only(bottom: WellnessSpace.sm),
        child: _MomentShell(
          onHide: () => setState(() => _hiddenMoments.add(index)),
          child: InkWell(
            key: const ValueKey('checkin-link'),
            onTap: widget.onOpenStory,
            child: Row(
              children: [
                Expanded(child: Text(context.t(S.checkinLinkLine))),
                Icon(LucideIcons.chevronRight, size: 16, color: WellnessTokens.of(context).text3),
              ],
            ),
          ),
        ),
      );
    }
    final p = item.post;
    if (p == null) return const SizedBox.shrink();
    return Padding(
      padding: const EdgeInsets.only(bottom: WellnessSpace.sm),
      child: PostCard(
        core: widget.vault.core,
        post: p,
        me: _me,
        room: rooms[p.spaceId],
        reason: item.reason,
        onMira: () => widget.vault.mira.open(),
        onChange: _load,
        onOpen: () => _openThread(p, rooms),
      ),
    );
  }
}

/// For you, one tab's list: pull to refresh, placeholder cards while
/// loading (no shimmer), the end when there is one.
class _FeedList extends StatelessWidget {
  const _FeedList({
    super.key,
    required this.items,
    required this.rooms,
    required this.feed,
    required this.emptyHint,
    required this.end,
  });
  final List<FeedItemView>? items;
  final Map<String, String> rooms;
  final WellnessFeedState feed;
  final String emptyHint;
  final Widget end;

  @override
  Widget build(BuildContext context) {
    final quiet = TextStyle(color: WellnessTokens.of(context).text2, height: 1.5);
    return RefreshIndicator(
      onRefresh: feed._load,
      child: ListView(
        padding: const EdgeInsets.fromLTRB(
          WellnessSpace.lg,
          WellnessSpace.sm,
          WellnessSpace.lg,
          WellnessSpace.xl,
        ),
        children: [
          ...feed._header(),
          if (items == null) ...[
            for (var i = 0; i < 3; i++)
              Card(child: SizedBox(height: 96, key: ValueKey('feed-placeholder-$i'))),
          ] else ...[
            if (items!.isEmpty)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: WellnessSpace.md),
                child: Text(emptyHint, style: quiet),
              ),
            for (var i = 0; i < items!.length; i++) feed._item(items![i], rooms, i),
            end,
          ],
          const SizedBox(height: WellnessSpace.xl),
          Text(
            context.t(WellnessCommon.disclaimer),
            style: TextStyle(
              color: WellnessTokens.of(context).text3,
              fontSize: WellnessTypeScale.label,
              height: 1.6,
            ),
          ),
        ],
      ),
    );
  }
}

/// Following: the same, with the rooms' chips under the tabs and the
/// member's own end.
class _FollowingList extends StatelessWidget {
  const _FollowingList({
    super.key,
    required this.items,
    required this.rooms,
    required this.feed,
    required this.spaces,
    required this.room,
    required this.onRoom,
  });
  final List<FeedItemView>? items;
  final Map<String, String> rooms;
  final WellnessFeedState feed;
  final List<CommunitySpace> spaces;
  final String? room;
  final ValueChanged<String?> onRoom;

  @override
  Widget build(BuildContext context) {
    final shown = room == null
        ? items
        : items?.where((i) => i.kind != 'post' || i.post?.spaceId == room).toList();
    final joined = spaces.where((s) => s.kind != 'square').toList();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (joined.isNotEmpty)
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            padding: const EdgeInsets.symmetric(horizontal: WellnessSpace.lg),
            child: Row(
              children: [
                Padding(
                  padding: const EdgeInsets.only(right: WellnessSpace.sm),
                  child: ChoiceChip(
                    key: const ValueKey('feed-room-all'),
                    label: Text(context.t(S.streamAll)),
                    selected: room == null,
                    showCheckmark: false,
                    onSelected: (_) => onRoom(null),
                  ),
                ),
                for (final s in joined)
                  Padding(
                    padding: const EdgeInsets.only(right: WellnessSpace.sm),
                    child: ChoiceChip(
                      key: ValueKey('feed-room-${s.slug}'),
                      label: Text(feed._name(s)),
                      selected: room == s.id,
                      showCheckmark: false,
                      onSelected: (_) => onRoom(s.id),
                    ),
                  ),
              ],
            ),
          ),
        Expanded(
          child: _FeedList(
            items: shown,
            rooms: rooms,
            feed: feed,
            emptyHint: context.t(S.followPeopleHint),
            end: const CaughtUp(),
          ),
        ),
      ],
    );
  }
}

/// For you's end (spec section 7): the leaf and "You're caught up", one
/// way on — a pause or Mira — then "Switch to Following".
class _ForYouEnd extends StatelessWidget {
  const _ForYouEnd({required this.onSwitch, required this.vault});
  final VoidCallback onSwitch;
  final Vault vault;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        CaughtUp(
          onward: Wrap(
            spacing: WellnessSpace.sm,
            alignment: WrapAlignment.center,
            children: [
              TextButton.icon(
                key: const ValueKey('end-pause'),
                onPressed: () => openPause(context, vault),
                icon: const Icon(LucideIcons.wind, size: 14),
                label: Text(context.t(WellnessArrival.takePause)),
              ),
              TextButton.icon(
                key: const ValueKey('end-mira'),
                onPressed: () => vault.mira.open(),
                icon: const Icon(LucideIcons.sparkles, size: 14),
                label: Text(context.t(WellnessArrival.talkWithMira)),
              ),
            ],
          ),
        ),
        Center(
          child: TextButton(
            key: const ValueKey('end-switch'),
            onPressed: onSwitch,
            child: Text(context.t(S.switchToFollowing)),
          ),
        ),
      ],
    );
  }
}

/// The composer card: "What's on your mind?" in a field's shape; the
/// whole card is the target.
class _ComposeCard extends StatelessWidget {
  const _ComposeCard({required this.onTap});
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final t = WellnessTokens.of(context);
    return Card(
      clipBehavior: Clip.antiAlias,
      child: Semantics(
        button: true,
        child: InkWell(
          key: const ValueKey('feed-compose'),
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.all(WellnessSpace.md),
            child: Row(
              children: [
                Icon(LucideIcons.penLine, size: 16, color: t.text3),
                const SizedBox(width: WellnessSpace.sm),
                Expanded(
                  child: Text(context.t(S.feedComposePrompt), style: TextStyle(color: t.text3)),
                ),
                Icon(LucideIcons.image, size: 16, color: t.text3),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// A private moment's shell (spec section 3): the card on `accentSoft`,
/// no PersonMark, the lock and "Only you" first in `text2`, "Hide" in
/// its overflow.
class _MomentShell extends StatelessWidget {
  const _MomentShell({required this.child, required this.onHide});
  final Widget child;
  final VoidCallback onHide;

  @override
  Widget build(BuildContext context) {
    final t = WellnessTokens.of(context);
    return Container(
      decoration: BoxDecoration(
        color: t.accentSoft,
        borderRadius: BorderRadius.circular(WellnessRadii.panel),
        border: Border.all(color: t.border),
      ),
      padding: const EdgeInsets.all(WellnessSpace.lg),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(LucideIcons.lock, size: 12, color: t.text2),
              const SizedBox(width: WellnessSpace.xs),
              Expanded(
                child: Text(
                  context.t(S.onlyYou),
                  style: TextStyle(color: t.text2, fontSize: WellnessTypeScale.bodySmall),
                ),
              ),
              PopupMenuButton<String>(
                key: const ValueKey('moment-overflow'),
                icon: Icon(LucideIcons.ellipsis, size: 16, color: t.text2),
                tooltip: '',
                onSelected: (_) => onHide(),
                itemBuilder: (c) => [
                  PopupMenuItem(
                    value: 'hide',
                    key: const ValueKey('moment-hide'),
                    child: Text(c.t(S.momentHide)),
                  ),
                ],
              ),
            ],
          ),
          const SizedBox(height: WellnessSpace.sm),
          child,
        ],
      ),
    );
  }
}

/// Today's check-in once done: the one-line summary the spec asks for,
/// tappable — the day stays the member's to update, and the line opens
/// the card again, filled in.
class _CheckinDone extends StatefulWidget {
  const _CheckinDone({required this.vault, required this.now});
  final Vault vault;
  final DateTime Function() now;

  @override
  State<_CheckinDone> createState() => _CheckinDoneState();
}

class _CheckinDoneState extends State<_CheckinDone> {
  bool _open = false;

  @override
  Widget build(BuildContext context) {
    if (_open) return CheckinCard(vault: widget.vault, now: widget.now);
    final t = WellnessTokens.of(context);
    return InkWell(
      key: const ValueKey('checkin-done'),
      borderRadius: BorderRadius.circular(WellnessRadii.control),
      onTap: () => setState(() => _open = true),
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: WellnessSpace.sm),
        child: Row(
          children: [
            Expanded(
              child: Text(
                context.t(S.checkinDoneLine),
                style: TextStyle(color: t.text2, height: 1.5),
              ),
            ),
            Icon(LucideIcons.chevronRight, size: 16, color: t.text3),
          ],
        ),
      ),
    );
  }
}

/// One private moment, drawn from the vault on the device (ADR-0009,
/// decision 3): today's check-in inline, a day exactly 7, 30 or 365
/// back, a milestone to share, Mira's line, or today's small kindnesses.
class _MomentCard extends StatelessWidget {
  const _MomentCard({
    required this.moment,
    required this.vault,
    required this.now,
    required this.onOpenStory,
    required this.onMira,
    required this.onShareMilestone,
    required this.onHide,
  });
  final PrivateMomentView moment;
  final Vault vault;
  final DateTime Function()? now;
  final VoidCallback onOpenStory;
  final VoidCallback onMira;
  final void Function(String text, String milestoneId) onShareMilestone;
  final VoidCallback onHide;

  @override
  Widget build(BuildContext context) {
    final t = WellnessTokens.of(context);
    final body = switch (moment.kind) {
      // Today's check-in, inline as today's card is now — or, once
      // done, the one-line summary.
      'checkin_today' =>
        moment.checkinDone
            ? _CheckinDone(vault: vault, now: now ?? DateTime.now)
            : CheckinCard(vault: vault, now: now ?? DateTime.now),
      'week_ago' => Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            context.t(switch (moment.daysAgo.toInt()) {
              30 => S.monthAgoLine,
              365 => S.yearAgoLine,
              _ => S.weekAgoLine,
            }),
            style: TextStyle(height: 1.5, color: t.text),
          ),
          Align(
            alignment: AlignmentDirectional.centerEnd,
            child: TextButton(
              key: const ValueKey('moment-open-day'),
              onPressed: onOpenStory,
              child: Text(context.t(S.openTheDay)),
            ),
          ),
        ],
      ),
      // A milestone to share: the member's words in the display face;
      // the sheet shows them in full before anything can go.
      'milestone_share' => Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            moment.text ?? '',
            style: wellnessDisplay(size: WellnessTypeScale.titleLarge, color: t.text),
          ),
          Align(
            alignment: AlignmentDirectional.centerEnd,
            child: TextButton(
              key: const ValueKey('moment-share'),
              onPressed: () => onShareMilestone(moment.text ?? '', moment.milestoneId ?? ''),
              child: Text(context.t(S.shareAsPost)),
            ),
          ),
        ],
      ),
      'mira_line' => Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(moment.text ?? '', style: TextStyle(height: 1.5, color: t.text)),
          Align(
            alignment: AlignmentDirectional.centerEnd,
            child: TextButton.icon(
              key: const ValueKey('moment-mira'),
              onPressed: onMira,
              icon: const Icon(LucideIcons.sparkles, size: 14),
              label: Text(context.t(WellnessArrival.talkWithMira)),
            ),
          ),
        ],
      ),
      'habits' => HabitsCard(vault: vault),
      _ => const SizedBox.shrink(),
    };
    return _MomentShell(onHide: onHide, child: body);
  }
}
