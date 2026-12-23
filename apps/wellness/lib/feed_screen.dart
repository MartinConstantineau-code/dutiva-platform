// The feed (ADR-0009; docs/specs/wellness-social-feed.md, sections 2, 3
// and 7): For you and Following as a segmented control, the composer
// card, post cards with the private moments woven in, and a clear end
// to each tab. For you is ranked on the device by the core, never by
// engagement; Following is posting order. Nothing here counts at the
// member: no numbers beside the actions, no badges, no autoplay. The
// check-in row above the tabs is phase 4; profiles open in phase 4 too.

import 'package:dutiva_bridge/wellness.dart';
import 'package:dutiva_design/wellness.dart';
import 'package:dutiva_l10n/dutiva_l10n.dart';
import 'package:material_ui/material_ui.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import 'adaptive.dart';
import 'checkin_card.dart';
import 'checkin_row.dart';
import 'community_screen.dart';
import 'community_stream.dart' show CaughtUp;
import 'failures.dart';
import 'live.dart';
import 'habits_card.dart';
import 'pause_screen.dart';
import 'profile_screen.dart';
import 'sections.dart';
import 'settings.dart';
import 'strings.dart';
import 'sync_state_line.dart';
import 'vault.dart';

class WellnessFeed extends StatefulWidget {
  const WellnessFeed({
    super.key,
    required this.vault,
    this.now,
    required this.onOpenStory,
    this.leading,
  });
  final Vault vault;

  /// What belongs at the top of the feed but must scroll away with it.
  final Widget? leading;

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
  bool _followingMore = true;
  bool _loadingOlder = false;
  bool _away = false;
  bool _offlineNote = false;

  /// Moments the member hid this session ("Hide" in a moment's
  /// overflow): hidden here only — nothing is written anywhere.
  final _hiddenMoments = <int>{};

  /// The room each chip filters by, on Following.
  String? _room;
  final GlobalKey _checkinKey = GlobalKey();

  /// Live channels for the rooms Following reads; newer posts wait as a
  /// quiet line while the member is reading further down.
  final _lives = <String, LiveRefresh>{};
  List<FeedItemView>? _held;
  final _fresh = <String>{};
  final _top = GlobalKey();
  final _followingScroll = ScrollController();
  final _newLine = OverlayPortalController();

  void _syncNewLine() {
    if (_held != null) {
      _newLine.show();
    } else if (_newLine.isShowing) {
      _newLine.hide();
    }
  }

  String get _today {
    final d = (widget.now ?? DateTime.now)();
    return '${d.year.toString().padLeft(4, '0')}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';
  }

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    for (final live in _lives.values) {
      live.dispose();
    }
    _followingScroll.dispose();
    super.dispose();
  }

  List<CommunitySpace> get _reading {
    final joined = _me?.joined ?? const <String>[];
    return [
      for (final space in _spaces)
        if (space.isPublic || joined.contains(space.id)) space,
    ];
  }

  void _watch() {
    final ids = {for (final room in _reading) room.id};
    for (final gone in _lives.keys.where((id) => !ids.contains(id)).toList()) {
      _lives.remove(gone)!.dispose();
    }
    for (final id in ids) {
      _lives.putIfAbsent(
        id,
        () => LiveRefresh(
          core: widget.vault.core,
          topic: 'space',
          id: id,
          onChange: () {
            if (mounted) _arrive();
          },
          visible: () => mounted && _tab == 1 && TickerMode.valuesOf(context).enabled,
        ),
      );
    }
  }

  bool get _readingBelow =>
      _followingScroll.hasClients && _followingScroll.position.pixels > WellnessSpace.lg;

  /// What the core put first because it asks for the member today:
  /// check-in, today's kindnesses, and a milestone waiting to be shared.
  /// Those lead before either social list, so a busy feed never buries them.
  bool _attentionItem(FeedItemView item) {
    if (item.kind == 'checkin_link') return true;
    if (item.kind != 'moment') return false;
    return const {'checkin_today', 'habits', 'milestone_share'}.contains(item.moment?.kind);
  }

  bool _hiddenItem(FeedItemView item, int index) =>
      (item.kind == 'moment' || item.kind == 'checkin_link') && _hiddenMoments.contains(index);

  List<(int, FeedItemView)> _entries(List<FeedItemView> items, {required bool attention}) => [
    for (final (i, item) in items.indexed)
      if (!_hiddenItem(item, i) && _attentionItem(item) == attention) (i, item),
  ];

  List<(int, FeedItemView)> get _attention => _entries(_forYou ?? const [], attention: true);

  List<FeedItemView> _mergedFollowing(List<FeedItemView> latest) {
    final current = _following ?? const <FeedItemView>[];
    final incoming = {for (final item in latest) item.post?.id}.nonNulls.toSet();
    return [
      ...latest,
      for (final item in current)
        if (item.post case final post?)
          if (!incoming.contains(post.id)) item,
    ];
  }

  Future<void> _arrive() async {
    final List<FeedItemView> items;
    try {
      items = await widget.vault.core.followingFeed(_today);
    } on Failure {
      return;
    }
    if (!mounted) return;
    final current = _following ?? const <FeedItemView>[];
    final known = {for (final item in current) item.post?.id}.nonNulls.toSet();
    final newer = [
      for (final item in items)
        if (item.post case final post?)
          if (!known.contains(post.id)) post.id,
    ];
    if (newer.isNotEmpty && _readingBelow) {
      setState(() => _held = items);
      _syncNewLine();
      return;
    }
    setState(() {
      _fresh
        ..clear()
        ..addAll(newer);
      _following = _mergedFollowing(items);
      _held = null;
    });
    _syncNewLine();
  }

  void _showHeld() {
    final held = _held;
    if (held == null) return;
    final current = _following ?? const <FeedItemView>[];
    final known = {for (final item in current) item.post?.id}.nonNulls.toSet();
    setState(() {
      _fresh
        ..clear()
        ..addAll([
          for (final item in held)
            if (item.post case final post?)
              if (!known.contains(post.id)) post.id,
        ]);
      _following = _mergedFollowing(held);
      _held = null;
    });
    _syncNewLine();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final c = _top.currentContext;
      if (!mounted || c == null) return;
      final still = MediaQuery.disableAnimationsOf(context);
      Scrollable.ensureVisible(
        c,
        duration: still ? Duration.zero : WellnessMotion.fast,
        curve: Curves.easeOutCubic,
      );
    });
  }

  Future<void> _load() async {
    setState(() {
      _away = false;
      _followingMore = true;
    });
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
      _watch();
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

  Future<void> _compose({String? initial, String? milestoneId}) async {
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
                allowAudience: true,
                core: widget.vault.core,
                me: me,
                spaceId: room.id,
                initial: initial,
                milestoneId: milestoneId,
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
    return OverlayPortal(
      controller: _newLine,
      overlayChildBuilder: (c) => Positioned(
        top: MediaQuery.paddingOf(c).top + WellnessSpace.md,
        left: 0,
        right: 0,
        child: Center(
          child: FilledButton.tonalIcon(
            key: const ValueKey('feed-new'),
            onPressed: _showHeld,
            icon: const Icon(LucideIcons.arrowUp, size: 16),
            label: Text(c.t(S.streamNew)),
          ),
        ),
      ),
      child: _CrossFadeTabs(
        index: _tab,
        children: [
          _FeedList(
            key: const ValueKey('feed-for-you'),
            items: _forYou,
            rooms: rooms,
            feed: this,
            emptyHint: context.t(S.topicsEmptyHint),
            end: _ForYouEnd(onSwitch: () => setState(() => _tab = 1), vault: widget.vault),
            skipAttention: true,
            primaryAttention: true,
            capKey: 'feed-for-you-cap',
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
      ),
    );
  }

  Future<void> _loadOlder() async {
    if (_loadingOlder || !_followingMore) return;
    final current = _following ?? const <FeedItemView>[];
    final posts = [for (final item in current) ?item.post];
    if (posts.isEmpty) return;
    var oldest = posts.first;
    var oldestAt = DateTime.tryParse(oldest.publishedAt ?? oldest.createdAt) ?? DateTime(2100);
    for (final post in posts.skip(1)) {
      final at = DateTime.tryParse(post.publishedAt ?? post.createdAt);
      if (at != null && at.isBefore(oldestAt)) {
        oldest = post;
        oldestAt = at;
      }
    }
    setState(() => _loadingOlder = true);
    try {
      final page = await widget.vault.core.followingFeedPage(
        _today,
        oldest.publishedAt ?? oldest.createdAt,
      );
      if (!mounted) return;
      final seen = {for (final item in current) item.post?.id}.nonNulls.toSet();
      final fresh = [
        for (final item in page)
          if (item.post case final post?)
            if (!seen.contains(post.id)) item,
      ];
      setState(() {
        _following = [...?_following, ...fresh];
        _followingMore = fresh.isNotEmpty;
      });
    } on Failure catch (f) {
      if (mounted) showFailure(context, f);
    } finally {
      if (mounted) setState(() => _loadingOlder = false);
    }
  }

  Widget _followingEnd() => (PrefsScope.maybeOf(context)?.focusMode ?? false)
      ? const SizedBox.shrink()
      : Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const CaughtUp(),
            if (_followingMore)
              Center(
                child: TextButton(
                  key: const ValueKey('feed-older'),
                  onPressed: _loadingOlder ? null : _loadOlder,
                  child: Text(context.t(S.showOlder)),
                ),
              ),
          ],
        );

  void _showCheckin() {
    // The check-in card leads For you; from Following first come back
    // there, then bring the card into view once that tab is in place.
    if (_tab != 0) setState(() => _tab = 0);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      final c = _checkinKey.currentContext;
      if (c == null) return;
      Scrollable.ensureVisible(
        c,
        duration: MediaQuery.disableAnimationsOf(c) ? Duration.zero : WellnessMotion.fast,
        alignment: 0.05,
      );
    });
  }

  /// What every tab opens with: what needs the member, the check-in row,
  /// the segmented control, the composer card, and the offline note.
  List<Widget> _header({required bool attentionItems, required bool primaryAttention}) {
    final t = WellnessTokens.of(context);
    final me = _me;
    final active = me != null && me.handle != null && me.handleStatus == 'active';
    final mutedUntil = me?.mutedUntil;
    final mutedDay = mutedUntil == null ? null : DateTime.tryParse(mutedUntil);
    final mutedWhen = mutedUntil == null
        ? null
        : mutedDay == null
        ? mutedUntil
        : MaterialLocalizations.of(context).formatMediumDate(mutedDay);
    final attention = _attention;
    return [
      if (widget.leading case final leading?) ...[
        leading,
        const SizedBox(height: WellnessSpace.md),
      ],
      SectionLabel(context.t(S.needsYou)),
      if (_forYou != null && attention.isEmpty && widget.vault.waiting == 0)
        Padding(
          padding: const EdgeInsets.only(bottom: WellnessSpace.sm),
          child: Text(context.t(S.nothingNeedsYou), style: TextStyle(color: t.text2, height: 1.5)),
        ),
      if (attentionItems)
        for (final (index, item) in attention)
          _item(item, const {}, index, useCheckinKey: primaryAttention),
      if (attention.isNotEmpty) const SizedBox(height: WellnessSpace.xs),
      CheckinRow(
        core: widget.vault.core,
        onCheckin: _showCheckin,
        onChanged: _load,
        onMira: () => widget.vault.mira.open(),
      ),
      const SizedBox(height: WellnessSpace.md),
      AdaptiveChoice<int>(
        key: const ValueKey('feed-tabs'),
        options: {0: context.t(S.feedForYou), 1: context.t(S.feedFollowing)},
        selected: _tab,
        onChanged: (v) => setState(() => _tab = v),
      ),
      const SizedBox(height: WellnessSpace.md),
      // The composer card: "What's on your mind?", opening the sheet on
      // the square. Without a handle yet it asks for one, as now.
      active && (me.suspended || me.mutedUntil != null)
          ? Card(
              child: ListTile(
                key: const ValueKey('feed-posting-paused'),
                leading: Icon(LucideIcons.pause, color: t.text2),
                title: Text(
                  me.suspended
                      ? context.t(WellnessCommunity.suspended)
                      : me.mutedUntil == null
                      ? context.t(WellnessCommunity.muted)
                      : context.tf(S.postingPausedUntil, {'when': mutedWhen ?? me.mutedUntil!}),
                  style: TextStyle(color: t.text2, height: 1.5),
                ),
              ),
            )
          : active
          ? _ComposeCard(onTap: () => _compose())
          : Card(
              child: ListTile(
                key: const ValueKey('feed-handle'),
                leading: Icon(LucideIcons.userRound, color: t.signal),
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
  Widget _item(
    FeedItemView item,
    Map<String, String> rooms,
    int index, {
    bool useCheckinKey = false,
  }) {
    if (item.kind == 'moment') {
      final moment = item.moment;
      if (moment == null || _hiddenMoments.contains(index)) return const SizedBox.shrink();
      return Padding(
        key: useCheckinKey && moment.kind == 'checkin_today' ? _checkinKey : null,
        padding: const EdgeInsets.only(bottom: WellnessSpace.sm),
        child: _MomentCard(
          moment: moment,
          vault: widget.vault,
          now: widget.now,
          onOpenStory: widget.onOpenStory,
          onMira: () => widget.vault.mira.open(),
          onShareMilestone: (text, id) => _compose(initial: text, milestoneId: id),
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
      child: _FeedArrive(
        fresh: _fresh.contains(p.id),
        child: PostCard(
          core: widget.vault.core,
          post: p,
          me: _me,
          room: rooms[p.spaceId],
          reason: item.reason,
          onMira: () => widget.vault.mira.open(),
          onChange: _load,
          onOpen: () => _openThread(p, rooms),
          onProfile: p.isPrompt || p.isBot
              ? null
              : () => Navigator.of(context).push(
                  MaterialPageRoute<void>(
                    builder: (_) => ProfileScreen(
                      core: widget.vault.core,
                      handle: p.handleText,
                      onMira: () => widget.vault.mira.open(),
                    ),
                  ),
                ),
        ),
      ),
    );
  }
}

class _FeedArrive extends StatelessWidget {
  const _FeedArrive({required this.fresh, required this.child});
  final bool fresh;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    if (!fresh || MediaQuery.disableAnimationsOf(context)) return child;
    return TweenAnimationBuilder<double>(
      tween: Tween(begin: 0, end: 1),
      duration: WellnessMotion.fast,
      curve: Curves.easeOut,
      builder: (context, v, child) => Opacity(
        opacity: v,
        child: Transform.translate(offset: Offset(0, 8 * (1 - v)), child: child),
      ),
      child: child,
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
    this.topKey,
    this.controller,
    this.skipAttention = false,
    this.primaryAttention = false,
    this.capKey,
  });
  final List<FeedItemView>? items;
  final Map<String, String> rooms;
  final WellnessFeedState feed;
  final String emptyHint;
  final Widget end;
  final Key? topKey;
  final ScrollController? controller;
  final bool skipAttention;
  final bool primaryAttention;
  final String? capKey;

  @override
  Widget build(BuildContext context) {
    final quiet = TextStyle(color: WellnessTokens.of(context).text2, height: 1.5);
    final entries = items == null
        ? const <(int, FeedItemView)>[]
        : [
            for (final (i, item) in items!.indexed)
              if ((!skipAttention || !feed._attentionItem(item)) && !feed._hiddenItem(item, i))
                (i, item),
          ];
    return RefreshIndicator(
      onRefresh: feed._load,
      child: ListView(
        controller: controller,
        padding: const EdgeInsets.fromLTRB(
          WellnessSpace.lg,
          WellnessSpace.sm,
          WellnessSpace.lg,
          WellnessSpace.xl,
        ),
        children: [
          ...feed._header(attentionItems: skipAttention, primaryAttention: primaryAttention),
          if (items == null) ...[
            for (var i = 0; i < 3; i++)
              Card(child: SizedBox(height: 96, key: ValueKey('feed-placeholder-$i'))),
          ] else ...[
            if (entries.isEmpty)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: WellnessSpace.md),
                child: Text(emptyHint, style: quiet),
              ),
            if (topKey != null) SizedBox(key: topKey, height: 0),
            CappedList(
              count: entries.length,
              cap: 3,
              toggleKey: capKey,
              row: (i) => feed._item(entries[i].$2, rooms, entries[i].$1),
              showAllLabel: () => cappedShowAll(context, entries.length),
              showFewerLabel: context.t(S.showFewer),
            ),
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
            end: feed._followingEnd(),
            topKey: feed._top,
            controller: feed._followingScroll,
            skipAttention: true,
            capKey: 'feed-following-cap',
          ),
        ),
      ],
    );
  }
}

/// The two feeds cross-fade over `motion.fastMs` (spec section 9). Both
/// stay in the tree, so each keeps its scroll place; once the fade ends
/// the hidden one is offstage and cannot be hit or read.
class _CrossFadeTabs extends StatefulWidget {
  const _CrossFadeTabs({required this.index, required this.children});

  final int index;
  final List<Widget> children;

  @override
  State<_CrossFadeTabs> createState() => _CrossFadeTabsState();
}

class _CrossFadeTabsState extends State<_CrossFadeTabs> with SingleTickerProviderStateMixin {
  late int _shown = widget.index;
  int? _leaving;
  late final AnimationController _fade = AnimationController(
    vsync: this,
    duration: WellnessMotion.fast,
    value: 1,
  );

  @override
  void initState() {
    super.initState();
    _fade.addStatusListener((status) {
      if (status == AnimationStatus.completed && _leaving != null && mounted) {
        setState(() => _leaving = null);
      }
    });
  }

  @override
  void didUpdateWidget(_CrossFadeTabs old) {
    super.didUpdateWidget(old);
    if (widget.index == _shown) return;
    _leaving = _shown;
    _shown = widget.index;
    _fade.duration = MediaQuery.disableAnimationsOf(context) ? Duration.zero : WellnessMotion.fast;
    _fade.forward(from: 0);
  }

  @override
  void dispose() {
    _fade.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: _fade,
      builder: (context, _) => Stack(
        fit: StackFit.expand,
        children: [
          for (var i = 0; i < widget.children.length; i++)
            Offstage(
              offstage: i != _shown && i != _leaving,
              child: IgnorePointer(
                ignoring: i != _shown,
                child: ExcludeSemantics(
                  excluding: i != _shown,
                  child: TickerMode(
                    enabled: i == _shown,
                    child: Opacity(
                      opacity: i == _shown ? _fade.value : 1 - _fade.value,
                      child: widget.children[i],
                    ),
                  ),
                ),
              ),
            ),
        ],
      ),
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
    if (PrefsScope.maybeOf(context)?.focusMode ?? false) return const SizedBox.shrink();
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
        color: t.signalSoft,
        borderRadius: BorderRadius.circular(WellnessRadii.panel),
        border: Border.all(color: t.line),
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
                tooltip: context.t(S.moreActions),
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
  bool _marking = false;

  /// Marks today's check-in as a milestone. The words stay in the vault;
  /// sharing one afterwards is a separate, explicit step.
  Future<void> _mark() async {
    if (_marking) return;
    final today = widget.vault.today;
    final initial = today?.note?.trim() ?? '';
    final words = await showAdaptiveDialog<String>(
      context: context,
      animationStyle: motionStyle(context),
      builder: (c) {
        final field = TextEditingController(text: initial);
        return AlertDialog.adaptive(
          title: Text(c.t(S.milestoneMark)),
          content: TextField(
            key: const ValueKey('milestone-text'),
            controller: field,
            minLines: 2,
            maxLines: 4,
            maxLength: 280,
            autofocus: initial.isEmpty,
          ),
          actions: [
            adaptiveAction(
              c,
              onPressed: () => Navigator.pop(c),
              child: Text(c.t(WellnessCommon.cancel)),
            ),
            adaptiveAction(
              c,
              primary: true,
              onPressed: () => Navigator.pop(c, field.text.trim()),
              child: Text(c.t(S.milestoneMark)),
            ),
          ],
        );
      },
    );
    if (!mounted || words == null || words.isEmpty) return;
    setState(() => _marking = true);
    try {
      final d = widget.now();
      final day =
          '${d.year.toString().padLeft(4, '0')}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';
      await widget.vault.core.markMilestone(words, day);
      Feel.commit();
      if (mounted) {
        ScaffoldMessenger.maybeOf(context)
            ?.showSnackBar(SnackBar(content: Text(context.t(S.milestoneShared))));
      }
    } on Failure catch (f) {
      if (mounted) showFailure(context, f);
    } finally {
      if (mounted) setState(() => _marking = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    if (_open) return CheckinCard(vault: widget.vault, now: widget.now, framed: false);
    final t = WellnessTokens.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        InkWell(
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
        ),
        if (widget.vault.today?.refused != null)
          SyncStateLine(
            stateKey: const ValueKey('checkin-content-sync'),
            pendingSync: false,
            syncError: widget.vault.today?.refused,
            pendingMessage: WellnessToday.syncPending,
            conflictMessage: WellnessToday.checkinSyncConflict,
            refusedMessage: WellnessToday.checkinSyncRefused,
          ),
        if (widget.vault.today?.modeRefused != null)
          SyncStateLine(
            stateKey: const ValueKey('checkin-mode-sync'),
            pendingSync: false,
            syncError: widget.vault.today?.modeRefused,
            pendingMessage: WellnessToday.syncPending,
            conflictMessage: WellnessToday.dayModeSyncConflict,
            refusedMessage: WellnessToday.dayModeSyncRefused,
          ),
        Align(
          alignment: AlignmentDirectional.centerEnd,
          child: TextButton(
            key: const ValueKey('checkin-mark-milestone'),
            onPressed: _marking ? null : _mark,
            child: Text(context.t(S.milestoneMark)),
          ),
        ),
      ],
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
            : CheckinCard(vault: vault, now: now ?? DateTime.now, framed: false),
      'week_ago' => Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            context.t(switch (moment.daysAgo.toInt()) {
              30 => S.monthAgoLine,
              365 => S.yearAgoLine,
              _ => S.weekAgoLine,
            }),
            style: TextStyle(height: 1.5, color: t.text1),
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
            style: wellnessDisplay(size: WellnessTypeScale.titleLarge, color: t.text1),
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
          Text(moment.text ?? '', style: TextStyle(height: 1.5, color: t.text1)),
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
