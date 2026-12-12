// The community stream, "Your grove" (ADR-0007; docs/specs/wellness-four-
// places.md): the member's joined rooms and the square, newest first, in
// posting order. It opens Circles since 2026-11-29 (it was Home's), above
// the rooms directory; Home keeps today and the pauses. Never ranked, no counts, no autoplay, and a clear end:
// "You're caught up". Room chips filter it; the composer card writes to
// the chosen room (the square under "All"). Everything shown has been
// through the server's moderation, as in the rooms themselves.

import 'package:dutiva_bridge/wellness.dart';
import 'package:dutiva_design/wellness.dart';
import 'package:dutiva_l10n/dutiva_l10n.dart';
import 'package:material_ui/material_ui.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import 'adaptive.dart';
import 'community_screen.dart';
import 'live.dart';
import 'sections.dart';
import 'strings.dart';
import 'vault.dart';

class CommunityStream extends StatefulWidget {
  const CommunityStream({
    super.key,
    required this.vault,
    this.onRooms,
    this.titleSize = WellnessTypeScale.titleLarge,
  });
  final Vault vault;

  /// "All rooms": where the rooms are. On Circles, the directory below
  /// the stream; else the directory as a page of its own.
  final VoidCallback? onRooms;

  /// The grove's title size: a section's under a page's own title.
  final double titleSize;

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

  /// Live channels, one per room read; the 45 s poll when one is down.
  final _lives = <String, LiveRefresh>{};

  /// Newer posts held while the member reads further down: "New posts"
  /// brings them in, so the page never moves under them (spec, Motion).
  List<CommunityPost>? _held;

  /// Posts that just arrived, which fade and rise in once.
  final _fresh = <String>{};

  /// The stream's top, to know whether the member is reading below it.
  final _top = GlobalKey();

  /// "New posts" floats at the top of Home, over the page, so showing it
  /// never moves what the member is reading.
  final _newLine = OverlayPortalController();

  void _syncNewLine() {
    if (_held != null) {
      _newLine.show();
    } else if (_newLine.isShowing) {
      _newLine.hide();
    }
  }

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    for (final l in _lives.values) {
      l.dispose();
    }
    super.dispose();
  }

  /// Watches each room the stream reads, and only those.
  void _watch(List<CommunitySpace> rooms) {
    final ids = {for (final r in rooms) r.id};
    for (final gone in _lives.keys.where((k) => !ids.contains(k)).toList()) {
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
          visible: () => mounted && TickerMode.valuesOf(context).enabled,
        ),
      );
    }
  }

  /// The member has scrolled past the stream's top.
  bool get _readingBelow {
    final box = _top.currentContext?.findRenderObject();
    if (box is! RenderBox || !box.attached) return false;
    return box.localToGlobal(Offset.zero).dy < MediaQuery.paddingOf(context).top;
  }

  /// Something changed in a room read: edits and removals apply in place;
  /// new posts come in at the top, or wait behind "New posts".
  Future<void> _arrive() async {
    final token = _loads;
    final List<CommunityPost> posts;
    try {
      posts = await _fetch();
    } on Failure {
      return;
    }
    // A load started since (another room chosen) owns the stream now.
    if (!mounted || token != _loads) return;
    final known = {for (final p in _posts ?? const <CommunityPost>[]) p.id};
    final newer = [
      for (final p in posts)
        if (!known.contains(p.id)) p.id,
    ];
    if (newer.isNotEmpty && _readingBelow) {
      setState(() => _held = posts);
      _syncNewLine();
      return;
    }
    setState(() {
      _fresh
        ..clear()
        ..addAll(newer);
      _posts = posts;
      _held = null;
    });
    _syncNewLine();
  }

  /// Brings the held posts in and goes up to them.
  void _showHeld() {
    final held = _held;
    if (held == null) return;
    final known = {for (final p in _posts ?? const <CommunityPost>[]) p.id};
    setState(() {
      _fresh
        ..clear()
        ..addAll([
          for (final p in held)
            if (!known.contains(p.id)) p.id,
        ]);
      _posts = held;
      _held = null;
    });
    _syncNewLine();
    final top = _top.currentContext;
    if (top != null) {
      Scrollable.ensureVisible(
        top,
        duration: MediaQuery.disableAnimationsOf(context) ? Duration.zero : WellnessMotion.fast,
      );
    }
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

  /// The rooms shown now: the chosen one, or every room read.
  List<CommunitySpace> get _shown => [
    for (final s in _reading)
      if (_room == null || s.id == _room) s,
  ];

  /// The newest top-level posts of the rooms shown, in posting order.
  Future<List<CommunityPost>> _fetch() async {
    final core = widget.vault.core;
    final pages = await Future.wait([for (final s in _shown) core.threads(s.id)]);
    final posts = [
      for (final page in pages)
        for (final p in page)
          if (p.parentId == null) p,
    ]..sort((a, b) => b.createdAt.compareTo(a.createdAt));
    return posts.take(CommunityStream.reach).toList();
  }

  /// Counts loads, so an older answer (the room chosen before) never
  /// replaces a newer one.
  int _loads = 0;

  Future<void> _load() async {
    final core = widget.vault.core;
    final token = ++_loads;
    try {
      final me = await core.communityMe();
      final spaces = await core.spaces();
      if (!mounted || token != _loads) return;
      _me = me;
      _spaces = spaces;
      final posts = await _fetch();
      if (!mounted || token != _loads) return;
      _watch(_shown);
      setState(() {
        _posts = posts;
        _held = null;
        _fresh.clear();
        _away = false;
      });
      _syncNewLine();
    } on Failure {
      if (mounted && token == _loads) setState(() => _away = true);
    }
  }

  String _name(CommunitySpace s) => context.isFrench ? s.nameFr : s.nameEn;

  Future<void> _push(Widget screen) async {
    await Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => screen));
    await _load();
  }

  void _openRooms() {
    final here = widget.onRooms;
    if (here != null) {
      here();
    } else {
      _push(CommunityScreen(vault: widget.vault));
    }
  }

  void _choose(String? room) {
    Feel.selection();
    setState(() => _room = room);
    _load();
  }

  Future<void> _compose(CommunityMe me, CommunitySpace room) async {
    await showModalBottomSheet<void>(
      context: context,
      sheetAnimationStyle: motionStyle(context),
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
        // Scrolls when the keyboard and large text leave too little room.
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

  @override
  Widget build(BuildContext context) {
    final t = WellnessTokens.of(context);
    final me = _me;
    final posts = _posts;
    final quiet = TextStyle(color: t.text2, height: 1.5);
    final rooms = {for (final s in _spaces) s.id: _name(s)};

    // The grove's title in the display face, the way to every room, and
    // one line saying what kind of feed this is (ADR-0010, proposed).
    final header = Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            Expanded(
              child: Semantics(
                header: true,
                child: Text(
                  context.t(S.streamTitle),
                  style: wellnessDisplay(size: widget.titleSize, color: t.text1),
                ),
              ),
            ),
            TextButton(
              key: const ValueKey('all-rooms'),
              onPressed: _openRooms,
              child: Text(context.t(S.streamRooms)),
            ),
          ],
        ),
        Text(
          context.t(S.groveHint),
          style: TextStyle(color: t.text2, fontSize: WellnessTypeScale.bodySmall, height: 1.5),
        ),
        const SizedBox(height: WellnessSpace.md),
      ],
    );

    if (_away) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          header,
          Text(context.t(S.streamAway), key: const ValueKey('stream-away'), style: quiet),
          Align(
            alignment: AlignmentDirectional.centerStart,
            child: TextButton(
              key: const ValueKey('stream-retry'),
              onPressed: _load,
              child: Text(context.t(WellnessCommon.tryAgain)),
            ),
          ),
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
    return OverlayPortal(
      controller: _newLine,
      overlayChildBuilder: (c) => Positioned(
        top: MediaQuery.paddingOf(c).top + WellnessSpace.md,
        left: 0,
        right: 0,
        child: Center(
          child: FilledButton.tonalIcon(
            key: const ValueKey('stream-new'),
            onPressed: _showHeld,
            icon: const Icon(LucideIcons.arrowUp, size: 16),
            label: Text(c.t(S.streamNew)),
          ),
        ),
      ),
      child: Column(
        key: const ValueKey('community-stream'),
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          SizedBox(key: _top, height: 0),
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
                  showCheckmark: false,
                  onSelected: (_) => _choose(null),
                ),
                for (final s in _reading)
                  ChoiceChip(
                    key: ValueKey('stream-room-${s.slug}'),
                    label: Text(_name(s)),
                    selected: _room == s.id,
                    showCheckmark: false,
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
                leading: Icon(LucideIcons.userRound, color: t.signal),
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
            _ComposeCard(room: _name(target), onTap: () => _compose(me, target)),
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
          CappedList(
            count: posts.length,
            cap: 3,
            toggleKey: 'stream-posts-cap',
            row: (i) {
              final p = posts[i];
              return _Arrive(
                key: ValueKey('arrive-${p.id}'),
                fresh: _fresh.contains(p.id),
                child: Padding(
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
              );
            },
            showAllLabel: () => cappedShowAll(context, posts.length),
            showFewerLabel: context.t(S.showFewer),
          ),
        ],
      ),
    );
  }
}

/// A post that just arrived fades in and rises 8 dp, once (spec, Motion);
/// instantly with reduced motion, and never for posts already there.
class _Arrive extends StatelessWidget {
  const _Arrive({super.key, required this.fresh, required this.child});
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

/// The composer's card at the top of the grove: what it is for, a field's
/// shape and where the words would go. The whole card is the target; the
/// sheet it opens holds the real field, the crisis check and the server's
/// answer.
class _ComposeCard extends StatelessWidget {
  const _ComposeCard({required this.room, required this.onTap});
  final String room;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final t = WellnessTokens.of(context);
    final text = Theme.of(context).textTheme;
    final where = context.tf(S.streamShareIn, {'room': room});
    return Card(
      clipBehavior: Clip.antiAlias,
      child: Semantics(
        button: true,
        child: InkWell(
          key: const ValueKey('stream-compose'),
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.all(WellnessSpace.lg),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(context.t(S.composeTitle), style: text.titleLarge),
                const SizedBox(height: WellnessSpace.xs),
                Text(
                  context.t(S.composeHint),
                  style: TextStyle(
                    color: t.text2,
                    fontSize: WellnessTypeScale.bodySmall,
                    height: 1.5,
                  ),
                ),
                const SizedBox(height: WellnessSpace.md),
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: WellnessSpace.lg,
                    vertical: WellnessSpace.md,
                  ),
                  decoration: BoxDecoration(
                    color: t.void_,
                    borderRadius: BorderRadius.circular(WellnessRadii.control),
                    border: Border.all(color: t.line),
                  ),
                  child: Row(
                    children: [
                      Icon(LucideIcons.penLine, size: 16, color: t.text3),
                      const SizedBox(width: WellnessSpace.sm),
                      Expanded(
                        child: Text(where, style: TextStyle(color: t.text3)),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: WellnessSpace.md),
                Align(
                  alignment: AlignmentDirectional.centerEnd,
                  child: ExcludeSemantics(
                    child: IgnorePointer(
                      child: FilledButton(
                        onPressed: () {},
                        child: Text(context.t(S.composeAction)),
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// The end of the grove: the member has seen what there is. One card
/// saying so, and what comes after it, never more loading.
class CaughtUp extends StatelessWidget {
  const CaughtUp({super.key, this.onward});
  final Widget? onward;

  @override
  Widget build(BuildContext context) {
    final t = WellnessTokens.of(context);
    return Column(
      key: const ValueKey('caught-up'),
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const SizedBox(height: WellnessSpace.lg),
        Card(
          child: Padding(
            padding: const EdgeInsets.all(WellnessSpace.xl),
            child: Column(
              children: [
                Icon(LucideIcons.leaf, size: 20, color: t.signal),
                const SizedBox(height: WellnessSpace.sm),
                Semantics(
                  header: true,
                  child: Text(
                    context.t(S.caughtUp),
                    textAlign: TextAlign.center,
                    style: Theme.of(context).textTheme.titleLarge,
                  ),
                ),
                const SizedBox(height: WellnessSpace.xs),
                Text(
                  context.t(S.caughtUpBody),
                  textAlign: TextAlign.center,
                  style: TextStyle(color: t.text2, height: 1.5),
                ),
              ],
            ),
          ),
        ),
        if (onward case final next?) ...[const SizedBox(height: WellnessSpace.lg), next],
      ],
    );
  }
}
