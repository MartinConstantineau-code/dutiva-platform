// The community (the web's /community): rooms, a room's posts, a thread's
// replies, under handles only. Choosing a handle comes first, with the
// community rules. Every post goes to the server, which decides it:
// published, held for review (shown to the author with its status), or
// not posted with its reason. A post held for crisis is met with support,
// 9-8-8 and Mira, never a refusal. Members never see names, records or
// counts of one another.
//
// A room refreshes every 45 seconds while it is open (the web's fallback
// to live updates) and offers search once it has eight threads.
//
// Since ADR-0007 this screen is Circles: the stream first ("Your grove",
// `community_stream.dart`, moved here from Home on 2026-11-29) to its end,
// "You're caught up"; then the rooms directory ("All rooms" scrolls to
// it): joining, the rooms' prompts, choosing a handle, and the bot
// switch. Private notes are Talk's. Posts and notes may carry a photo, reviewed by
// a person before anyone else sees it.

import 'dart:async';

import 'package:dutiva_bridge/wellness.dart';
import 'package:dutiva_design/wellness.dart';
import 'package:dutiva_l10n/dutiva_l10n.dart';
import 'package:dutiva_l10n/wellness.dart';
import 'package:material_ui/material_ui.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:url_launcher/url_launcher.dart';

import 'adaptive.dart';
import 'community_stream.dart';
import 'core_port.dart';
import 'learn_links.dart';
import 'live.dart';
import 'failures.dart';
import 'notes_screen.dart';
import 'photo.dart';
import 'sections.dart';
import 'strings.dart' show S;
import 'vault.dart';

String _name(BuildContext context, CommunitySpace s) => context.isFrench ? s.nameFr : s.nameEn;
String? _desc(BuildContext context, CommunitySpace s) => context.isFrench ? s.descFr : s.descEn;
String? _prompt(BuildContext context, CommunitySpace s) =>
    context.isFrench ? s.promptFr : s.promptEn;

class CommunityScreen extends StatefulWidget {
  const CommunityScreen({super.key, required this.vault});
  final Vault vault;

  @override
  State<CommunityScreen> createState() => _CommunityScreenState();
}

class _CommunityScreenState extends State<CommunityScreen> {
  CommunityMe? _me;
  List<CommunitySpace> _spaces = const [];
  Failure? _failure;
  bool _loading = false;

  /// The rooms directory's heading, for "All rooms" in the stream above.
  final _roomsKey = GlobalKey();

  /// A new stream after each load, so a room joined or left (or a pull to
  /// refresh) shows in it at once.
  int _streamGen = 0;

  void _toRooms() {
    final here = _roomsKey.currentContext;
    if (here == null) return;
    Scrollable.ensureVisible(
      here,
      duration: MediaQuery.disableAnimationsOf(context)
          ? Duration.zero
          : const Duration(milliseconds: 350),
      curve: Curves.easeOutCubic,
    );
  }

  CorePort get core => widget.vault.core;

  @override
  void initState() {
    super.initState();
    if (!widget.vault.preview) _load();
  }

  Future<void> _load() async {
    setState(() => _loading = true);
    try {
      final me = await core.communityMe();
      final spaces = await core.spaces();
      if (!mounted) return;
      setState(() {
        _me = me;
        _spaces = spaces;
        _failure = null;
        _streamGen++;
      });
    } on Failure catch (f) {
      if (mounted) setState(() => _failure = f);
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final t = WellnessTokens.of(context);
    final me = _me;
    final Widget body;
    if (widget.vault.preview) {
      body = Center(child: Text(context.t(WellnessCommunity.errGeneric)));
    } else if (_failure case final f?) {
      body = Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(context.t(failureMessage(f))),
            TextButton(onPressed: _load, child: Text(context.t(WellnessCommon.tryAgain))),
          ],
        ),
      );
    } else if (me == null || _loading && _spaces.isEmpty) {
      body = const Center(child: CircularProgressIndicator.adaptive());
    } else {
      // Without an active name the member still reads the grove; the
      // name's setup stands where the rooms will be, and the grove's
      // "choose a name" leads down to it.
      final named = me.handle != null && me.handleStatus == 'active';
      // One column, built whole (a few dozen posts and the rooms), so
      // "All rooms" and "Choose a name" always have somewhere to scroll.
      body = RefreshIndicator.adaptive(
        onRefresh: _load,
        child: SingleChildScrollView(
          physics: const AlwaysScrollableScrollPhysics(),
          padding: const EdgeInsets.all(WellnessSpace.lg),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Semantics(
                header: true,
                child: Text(
                  context.t(S.circlesTitle),
                  style: wellnessDisplay(size: WellnessTypeScale.titleLarge, color: t.text1),
                ),
              ),
              const SizedBox(height: WellnessSpace.sm),
              Text(
                context.t(WellnessCommunity.tagline),
                style: Theme.of(context).textTheme.bodyLarge,
              ),
              const SizedBox(height: WellnessSpace.xs),
              Text(
                context.t(WellnessCommunity.anonNote),
                style: TextStyle(color: t.text3, fontSize: WellnessTypeScale.bodySmall),
              ),
              // What needs setting up leads; reading waits below it.
              const SizedBox(height: WellnessSpace.xl),
              if (!named)
                KeyedSubtree(
                  key: _roomsKey,
                  child: _HandleSetup(core: core, existing: me, onDone: _load),
                ),
              if (!named) const SizedBox(height: WellnessSpace.xl),
              CommunityStream(
                key: ValueKey('circles-stream-$_streamGen'),
                vault: widget.vault,
                onRooms: _toRooms,
                titleSize: WellnessTypeScale.title,
              ),
              const CaughtUp(),
              const SizedBox(height: WellnessSpace.xxl),
              if (named) ...[
                Text(
                  context.t(WellnessCommunity.rooms),
                  key: _roomsKey,
                  style: Theme.of(context).textTheme.titleMedium,
                ),
                CappedList(
                  count: _spaces.length,
                  cap: 3,
                  toggleKey: 'rooms-cap',
                  row: (i) => _RoomCard(
                    space: _spaces[i],
                    me: me,
                    core: core,
                    onChange: _load,
                    onMira: () => widget.vault.mira.open(),
                  ),
                  showAllLabel: () => cappedShowAll(context, _spaces.length),
                  showFewerLabel: context.t(S.showFewer),
                ),
                const SizedBox(height: WellnessSpace.lg),
                Disclosure(
                  title: context.t(WellnessCommunity.waysTitle),
                  count: scanCount(context, WellnessCommunity.ways.length),
                  toggleKey: 'circles-ways-toggle',
                  child: Column(
                    children: [
                      for (final (title, hint) in WellnessCommunity.ways)
                        ListTile(
                          dense: true,
                          contentPadding: EdgeInsets.zero,
                          title: Text(context.t(title)),
                          subtitle: Text(context.t(hint)),
                        ),
                    ],
                  ),
                ),
                const SizedBox(height: WellnessSpace.sm),
                Disclosure(
                  title: context.t(WellnessCommunity.botsToggle),
                  toggleKey: 'circles-settings-toggle',
                  child: _BotsSwitch(core: core),
                ),
              ],
              const SizedBox(height: WellnessSpace.lg),
              LearnLinks(vault: widget.vault, id: 'circles-learn'),
            ],
          ),
        ),
      );
    }
    return Scaffold(
      backgroundColor: Colors.transparent,
      appBar: AppBar(backgroundColor: Colors.transparent, title: Text(context.t(S.placeCircles))),
      body: ReadingColumn(SafeArea(top: false, child: body)),
    );
  }
}

/// "Bot replies": on by default; off hides the house bot's posts. The core
/// keeps the choice and does the hiding.
class _BotsSwitch extends StatefulWidget {
  const _BotsSwitch({required this.core});
  final CorePort core;

  @override
  State<_BotsSwitch> createState() => _BotsSwitchState();
}

class _BotsSwitchState extends State<_BotsSwitch> {
  bool? _hidden;

  @override
  void initState() {
    super.initState();
    widget.core.hideBots().then((h) {
      if (mounted) setState(() => _hidden = h);
    }, onError: (Object _) {});
  }

  @override
  Widget build(BuildContext context) {
    final hidden = _hidden;
    if (hidden == null) return const SizedBox.shrink();
    return SwitchListTile.adaptive(
      key: const ValueKey('bots-switch'),
      contentPadding: EdgeInsets.zero,
      title: Text(context.t(WellnessCommunity.botsToggle)),
      subtitle: Text(context.t(WellnessCommunity.botsToggleNote)),
      value: !hidden,
      onChanged: (show) async {
        Feel.selection();
        setState(() => _hidden = !show);
        try {
          await widget.core.setHideBots(!show);
        } on Failure {
          // The device keeps the choice; the account catches up later.
        }
      },
    );
  }
}

class _RoomCard extends StatelessWidget {
  const _RoomCard({
    required this.space,
    required this.me,
    required this.core,
    required this.onChange,
    required this.onMira,
  });
  final CommunitySpace space;
  final CommunityMe me;
  final CorePort core;
  final Future<void> Function() onChange;
  final VoidCallback onMira;

  @override
  Widget build(BuildContext context) {
    final t = WellnessTokens.of(context);
    final joined = me.joined.contains(space.id);
    final canEnter = joined || space.isPublic;
    return Card(
      key: ValueKey('room-${space.slug}'),
      clipBehavior: Clip.antiAlias,
      child: ListTile(
        title: Text(_name(context, space)),
        subtitle: Text(
          [
            ?_desc(context, space),
            if (space.isPublic) context.t(WellnessCommunity.publicBadge),
          ].join('\n'),
          style: TextStyle(color: t.text2),
        ),
        trailing: canEnter
            ? Icon(LucideIcons.chevronRight, color: t.text3)
            : OutlinedButton(
                onPressed: () async {
                  try {
                    await core.setSpaceJoined(space.id, true);
                  } on Failure {
                    // A full room just stays unjoined, as on the web.
                  }
                  await onChange();
                },
                child: Text(context.t(WellnessCommunity.join)),
              ),
        onTap: canEnter
            ? () => Navigator.of(context).push(
                MaterialPageRoute<void>(
                  builder: (_) => RoomScreen(core: core, space: space, me: me, onMira: onMira),
                ),
              )
            : null,
      ),
    );
  }
}

class _HandleSetup extends StatefulWidget {
  const _HandleSetup({required this.core, required this.existing, required this.onDone});
  final CorePort core;
  final CommunityMe existing;
  final Future<void> Function() onDone;

  @override
  State<_HandleSetup> createState() => _HandleSetupState();
}

class _HandleSetupState extends State<_HandleSetup> {
  final _handle = TextEditingController();
  bool _read = false;
  bool _adult = false;
  bool _busy = false;
  Msg? _error;

  @override
  void initState() {
    super.initState();
    if (widget.existing.handleStatus == 'adult_required') {
      _handle.text = widget.existing.handle ?? '';
    }
    _handle.addListener(() => setState(() {}));
  }

  @override
  void dispose() {
    _handle.dispose();
    super.dispose();
  }

  Future<void> _join() async {
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await widget.core.createHandle(_handle.text);
      Feel.commit();
      await widget.onDone();
    } on Failure catch (f) {
      final code = f.code;
      setState(() {
        _error = code == 'handle_taken'
            ? WellnessCommunity.handleTaken
            : code.startsWith('handle_invalid:')
            ? WellnessCommunity.handleErrors[code.substring(15)] ?? WellnessCommunity.errGeneric
            : WellnessCommunity.errGeneric;
      });
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final t = WellnessTokens.of(context);
    final existing = widget.existing;
    // A section of Circles, under the grove: where the rooms go once the
    // member has a name.
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(context.t(WellnessCommunity.joinTitle), style: Theme.of(context).textTheme.titleLarge),
        const SizedBox(height: WellnessSpace.sm),
        Text(context.t(WellnessCommunity.joinBody), style: TextStyle(color: t.text2, height: 1.5)),
        if (existing.handle case final h?)
          Padding(
            padding: const EdgeInsets.only(top: WellnessSpace.md),
            child: Text(
              '$h — ${context.t(WellnessCommunity.status[existing.handleStatus] ?? WellnessCommunity.status['held']!)}',
              style: TextStyle(color: t.clay),
            ),
          ),
        const SizedBox(height: WellnessSpace.lg),
        TextField(
          key: const ValueKey('handle-field'),
          controller: _handle,
          maxLength: 30,
          decoration: InputDecoration(
            labelText: context.t(WellnessCommunity.handle),
            helperText: context.t(WellnessCommunity.handleHint),
            helperMaxLines: 3,
          ),
        ),
        ExpansionTile(
          expansionAnimationStyle: motionStyle(context),
          tilePadding: EdgeInsets.zero,
          title: Text(context.t(WellnessCommunity.rulesTitle)),
          children: [
            Text(context.t(WellnessCommunity.rules), style: TextStyle(color: t.text2, height: 1.6)),
          ],
        ),
        CheckboxListTile.adaptive(
          key: const ValueKey('rules-check'),
          contentPadding: EdgeInsets.zero,
          controlAffinity: ListTileControlAffinity.leading,
          value: _read,
          title: Text(context.t(WellnessCommunity.rulesCheck)),
          onChanged: (v) => setState(() => _read = v ?? false),
        ),
        CheckboxListTile.adaptive(
          key: const ValueKey('adult-check'),
          contentPadding: EdgeInsets.zero,
          controlAffinity: ListTileControlAffinity.leading,
          value: _adult,
          title: Text(context.t(WellnessCommunity.adultCheck)),
          onChanged: (v) => setState(() => _adult = v ?? false),
        ),
        if (_error case final e?)
          Padding(
            padding: const EdgeInsets.only(bottom: WellnessSpace.sm),
            child: Text(context.t(e), style: TextStyle(color: t.clay)),
          ),
        FilledButton(
          onPressed: _read && _adult && _handle.text.trim().length >= 3 && !_busy ? _join : null,
          child: Text(context.t(WellnessCommunity.joinCta)),
        ),
      ],
    );
  }
}

class RoomScreen extends StatefulWidget {
  const RoomScreen({
    super.key,
    required this.core,
    required this.space,
    required this.me,
    required this.onMira,
  });
  final CorePort core;
  final CommunitySpace space;
  final CommunityMe me;
  final VoidCallback onMira;

  @override
  State<RoomScreen> createState() => _RoomScreenState();
}

class _RoomScreenState extends State<RoomScreen> {
  List<CommunityPost>? _threads;
  bool _hasOlder = false;
  late final LiveRefresh _live;
  final _search = TextEditingController();
  Timer? _debounce;
  List<CommunityPost>? _found;

  @override
  void initState() {
    super.initState();
    _load();
    // New posts arrive live; without the channel, every 45 s.
    _live = LiveRefresh(
      core: widget.core,
      topic: 'space',
      id: widget.space.id,
      onChange: () {
        if (mounted) _load();
      },
      visible: () => mounted && TickerMode.valuesOf(context).enabled,
    );
    _search.addListener(_searchChanged);
  }

  @override
  void dispose() {
    _live.dispose();
    _debounce?.cancel();
    _search.dispose();
    super.dispose();
  }

  /// The web's search: 300 ms after typing stops, two characters or more.
  void _searchChanged() {
    _debounce?.cancel();
    final q = _search.text.trim();
    if (q.length < 2) {
      setState(() => _found = null);
      return;
    }
    _debounce = Timer(const Duration(milliseconds: 300), () async {
      try {
        final found = await widget.core.searchRoom(widget.space.id, q);
        if (mounted && _search.text.trim() == q) setState(() => _found = found);
      } on Failure {
        if (mounted) setState(() => _found = const []);
      }
    });
  }

  Future<void> _load() async {
    try {
      final page = await widget.core.threads(widget.space.id);
      if (mounted) {
        setState(() {
          _threads = page;
          _hasOlder = page.length >= 30;
        });
      }
    } on Failure catch (f) {
      if (!mounted) return;
      // A refresh that fails keeps what is shown; only a first load with
      // nothing to show falls back to the empty room.
      if (_threads == null) {
        setState(() => _threads = const []);
      } else {
        showFailure(context, f);
      }
    }
  }

  bool _loadingOlder = false;

  Future<void> _older() async {
    if (_loadingOlder) return;
    final threads = _threads;
    if (threads == null || threads.isEmpty) return;
    final last = threads.last;
    final published = last.publishedAt ?? '';
    final pinned = last.pinned ? 'true' : 'false';
    _loadingOlder = true;
    try {
      final page = await widget.core.threads(
        widget.space.id,
        before: '$published|${last.id}|$pinned',
      );
      if (!mounted) return;
      setState(() {
        _threads = [...?_threads, ...page];
        _hasOlder = page.length >= 30;
      });
    } on Failure catch (f) {
      if (mounted) showFailure(context, f);
    } finally {
      _loadingOlder = false;
    }
  }

  @override
  Widget build(BuildContext context) {
    final t = WellnessTokens.of(context);
    final s = widget.space;
    final threads = _threads;
    return Scaffold(
      appBar: AppBar(title: Text(_name(context, s))),
      body: ReadingColumn(
        SafeArea(
          child: threads == null
              ? const Center(child: CircularProgressIndicator.adaptive())
              : RefreshIndicator.adaptive(
                  onRefresh: _load,
                  child: ListView(
                    padding: const EdgeInsets.all(WellnessSpace.lg),
                    children: [
                      if (_desc(context, s) case final d?)
                        Text(d, style: TextStyle(color: t.text2)),
                      if (_prompt(context, s) case final p?)
                        Card(
                          child: Padding(
                            padding: const EdgeInsets.all(WellnessSpace.lg),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  context.t(WellnessCommunity.promptLabel),
                                  style: TextStyle(
                                    color: t.text3,
                                    fontSize: WellnessTypeScale.label,
                                  ),
                                ),
                                Text(p, style: Theme.of(context).textTheme.titleMedium),
                              ],
                            ),
                          ),
                        ),
                      const SizedBox(height: WellnessSpace.md),
                      Composer(
                        core: widget.core,
                        me: widget.me,
                        spaceId: s.id,
                        placeholder: _prompt(context, s) == null
                            ? WellnessCommunity.composerThread
                            : WellnessCommunity.composerSpace,
                        onPosted: _load,
                        onMira: widget.onMira,
                      ),
                      if (threads.length >= 8 || _search.text.isNotEmpty) ...[
                        const SizedBox(height: WellnessSpace.md),
                        TextField(
                          key: const ValueKey('room-search'),
                          controller: _search,
                          decoration: InputDecoration(
                            hintText: context.t(WellnessCommunity.search),
                            prefixIcon: const Icon(LucideIcons.search, size: 18),
                            suffixIcon: _search.text.isEmpty
                                ? null
                                : IconButton(
                                    tooltip: context.t(WellnessCommunity.clearSearch),
                                    icon: const Icon(LucideIcons.x, size: 18),
                                    onPressed: _search.clear,
                                  ),
                          ),
                        ),
                        if (_found case final found?) ...[
                          if (found.isEmpty)
                            Padding(
                              padding: const EdgeInsets.only(top: WellnessSpace.sm),
                              child: Text(
                                context.t(WellnessCommunity.searchNone),
                                style: TextStyle(color: t.text2),
                              ),
                            ),
                          CappedList(
                            count: found.length,
                            cap: 3,
                            toggleKey: 'room-found-cap',
                            row: (i) {
                              final f = found[i];
                              return ListTile(
                                key: ValueKey('found-${f.id}'),
                                contentPadding: EdgeInsets.zero,
                                title: Text(f.body, maxLines: 2, overflow: TextOverflow.ellipsis),
                                subtitle: Text(
                                  f.parentId == null
                                      ? f.handleText
                                      : '${f.handleText} · ${context.t(WellnessCommunity.searchReply)}',
                                ),
                                onTap: () => Navigator.of(context).push(
                                  MaterialPageRoute<void>(
                                    builder: (_) => ThreadScreen(
                                      core: widget.core,
                                      postId: f.parentId ?? f.id,
                                      roomName: _name(context, s),
                                      me: widget.me,
                                      onMira: widget.onMira,
                                    ),
                                  ),
                                ),
                              );
                            },
                            showAllLabel: () => cappedShowAll(context, found.length),
                            showFewerLabel: context.t(S.showFewer),
                          ),
                        ],
                      ],
                      const SizedBox(height: WellnessSpace.md),
                      if (threads.isEmpty)
                        Text(
                          context.t(WellnessCommunity.roomEmpty),
                          style: TextStyle(color: t.text2),
                        ),
                      CappedList(
                        count: threads.length,
                        cap: 3,
                        toggleKey: 'room-threads-cap',
                        row: (i) {
                          final p = threads[i];
                          return PostCard(
                            core: widget.core,
                            post: p,
                            me: widget.me,
                            onMira: widget.onMira,
                            onOpen: () => Navigator.of(context).push(
                              MaterialPageRoute<void>(
                                builder: (_) => ThreadScreen(
                                  core: widget.core,
                                  postId: p.id,
                                  roomName: _name(context, s),
                                  me: widget.me,
                                  onMira: widget.onMira,
                                ),
                              ),
                            ),
                            onChange: _load,
                          );
                        },
                        showAllLabel: () => cappedShowAll(context, threads.length),
                        showFewerLabel: context.t(S.showFewer),
                      ),
                      if (_hasOlder)
                        TextButton(
                          onPressed: _older,
                          child: Text(context.t(WellnessCommunity.older)),
                        ),
                    ],
                  ),
                ),
        ),
      ),
    );
  }
}

class ThreadScreen extends StatefulWidget {
  const ThreadScreen({
    super.key,
    required this.core,
    required this.postId,
    required this.roomName,
    required this.me,
    required this.onMira,
  });
  final CorePort core;
  final String postId;
  final String roomName;
  final CommunityMe me;
  final VoidCallback onMira;

  @override
  State<ThreadScreen> createState() => _ThreadScreenState();
}

class _ThreadScreenState extends State<ThreadScreen> {
  CommunityThread? _thread;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      final th = await widget.core.thread(widget.postId);
      if (mounted) setState(() => _thread = th);
    } on Failure catch (f) {
      if (!mounted) return;
      // Nothing to show yet: back to where the member came from. A refresh
      // that fails keeps the thread on screen.
      if (_thread == null) {
        Navigator.of(context).maybePop();
      } else {
        showFailure(context, f);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final t = WellnessTokens.of(context);
    final th = _thread;
    return Scaffold(
      appBar: AppBar(title: Text(widget.roomName)),
      body: ReadingColumn(
        SafeArea(
          child: th == null
              ? const Center(child: CircularProgressIndicator.adaptive())
              : ListView(
                  padding: const EdgeInsets.all(WellnessSpace.lg),
                  children: [
                    PostCard(
                      core: widget.core,
                      post: th.first,
                      me: widget.me,
                      onMira: widget.onMira,
                      onChange: _load,
                    ),
                    const SizedBox(height: WellnessSpace.sm),
                    if (th.replies.isEmpty)
                      Text(
                        context.t(WellnessCommunity.threadEmptyInvite),
                        style: TextStyle(color: t.text2),
                      ),
                    for (final r in th.replies)
                      Padding(
                        padding: const EdgeInsetsDirectional.only(start: WellnessSpace.xl),
                        child: PostCard(
                          core: widget.core,
                          post: r,
                          me: widget.me,
                          onMira: widget.onMira,
                          onChange: _load,
                        ),
                      ),
                    const SizedBox(height: WellnessSpace.md),
                    Composer(
                      core: widget.core,
                      me: widget.me,
                      spaceId: th.first.spaceId,
                      parentId: th.first.id,
                      placeholder: WellnessCommunity.composerReply,
                      onPosted: _load,
                      onMira: widget.onMira,
                    ),
                  ],
                ),
        ),
      ),
    );
  }
}

/// One post: the handle (or "You", Dutiva, the bot), the words, the
/// author's status when it is not published, and its actions.
class PostCard extends StatefulWidget {
  const PostCard({
    this.me,
    this.onMira,
    super.key,
    required this.core,
    required this.post,
    this.onOpen,
    required this.onChange,
    this.room,
    this.reason,
    this.onProfile,
  });

  /// Why For you chose it — the overlapping topic, when one did
  /// (ADR-0009): "Because you follow sleep", never a score.
  final String? reason;
  final CorePort core;
  final CommunityPost post;
  final VoidCallback? onOpen;

  /// The room's name, where posts from several rooms share one stream.
  final String? room;
  final Future<void> Function() onChange;

  /// The member, to offer "Private note" (established members only).
  final CommunityMe? me;
  final VoidCallback? onMira;

  /// Opens the author's quiet profile (ADR-0009, decision 6).
  final VoidCallback? onProfile;

  @override
  State<PostCard> createState() => _PostCardState();
}

class _PostCardState extends State<PostCard> {
  bool _reported = false;
  bool _appealed = false;
  bool _expanded = false;
  bool _revealed = false;
  bool _held = false;
  bool _savedPost = false;
  bool _holding = false;
  bool _saving = false;

  /// Held: the one gesture, quiet by construction (ADR-0009) — a light
  /// tap of haptics, no notification, no count beside the action.
  Future<void> _hold() async {
    if (_holding) return;
    final p = widget.post;
    final next = !(p.held || _held);
    setState(() {
      _holding = true;
      _held = next;
    });
    Feel.selection();
    try {
      await widget.core.setPostHeld(p.id, next);
    } on Failure catch (f) {
      if (mounted) {
        setState(() => _held = !next);
        showFailure(context, f);
      }
    } finally {
      if (mounted) setState(() => _holding = false);
    }
  }

  /// Save: into Story's Saved shelf, private — nobody else ever reads it.
  Future<void> _savePost() async {
    if (_saving) return;
    final p = widget.post;
    final next = !(p.saved || _savedPost);
    setState(() {
      _saving = true;
      _savedPost = next;
    });
    Feel.selection();
    try {
      await widget.core.setPostSaved(p.id, next);
    } on Failure catch (f) {
      if (mounted) {
        setState(() => _savedPost = !next);
        showFailure(context, f);
      }
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  /// Mute this handle: quiet, and the list never leaves the device.
  Future<void> _mute() async {
    try {
      await widget.core.setHandleMuted(widget.post.handleText, true);
      Feel.selection();
      if (mounted) await widget.onChange();
    } on Failure catch (f) {
      if (mounted) showFailure(context, f);
    }
  }

  /// "Not interested in this topic": out of For you on this device,
  /// undone in Story. When the post carries several, the member picks.
  Future<void> _notInterested() async {
    final topics = widget.post.topics;
    if (topics.isEmpty) return;
    String key = topics.first;
    if (topics.length > 1) {
      final picked = await showModalBottomSheet<String>(
        context: context,
        sheetAnimationStyle: motionStyle(context),
        useRootNavigator: true,
        showDragHandle: true,
        builder: (c) => SafeArea(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              for (final topic in topics)
                ListTile(title: Text(topic), onTap: () => Navigator.of(c).pop(topic)),
            ],
          ),
        ),
      );
      if (picked == null) return;
      key = picked;
    }
    try {
      await widget.core.blockTopic(key);
      Feel.selection();
      if (mounted) await widget.onChange();
    } on Failure catch (f) {
      if (mounted) showFailure(context, f);
    }
  }

  Future<void> _edit() async {
    final changed = await showModalBottomSheet<bool>(
      context: context,
      sheetAnimationStyle: motionStyle(context),
      useRootNavigator: true,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (c) =>
          _EditSheet(core: widget.core, post: widget.post, onMira: widget.onMira ?? () {}),
    );
    if (changed == true) await widget.onChange();
  }

  bool _deleting = false;

  /// Deleting asks first: it cannot be undone.
  Future<void> _delete() async {
    final p = widget.post;
    final yes = await confirm(
      context,
      title: context.t(WellnessMira.deleteConfirm),
      body: p.body,
      confirmLabel: context.t(WellnessCommunity.delete),
      cancelLabel: context.t(WellnessCommon.cancel),
      destructive: true,
    );
    if (!yes || !mounted) return;
    setState(() => _deleting = true);
    try {
      await widget.core.deletePost(p.id);
      Feel.commit();
      await widget.onChange();
    } on Failure catch (f) {
      if (mounted) showFailure(context, f);
    } finally {
      if (mounted) setState(() => _deleting = false);
    }
  }

  Future<void> _appeal() async {
    try {
      await widget.core.appeal('post', widget.post.id);
      Feel.commit();
      if (mounted) setState(() => _appealed = true);
    } on Failure catch (f) {
      if (f.kind == FailureKind.rejected && f.code == 'already_appealed') {
        if (mounted) setState(() => _appealed = true);
      } else if (mounted) {
        showFailure(context, f);
      }
    }
  }

  Future<void> _report() async {
    final reason = await showModalBottomSheet<(String, String)>(
      context: context,
      sheetAnimationStyle: motionStyle(context),
      // Above the tab bar, not inside the tab, so the whole sheet shows.
      useRootNavigator: true,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (c) => const ReportSheet(),
    );
    if (reason == null) return;
    try {
      await widget.core.reportPost(widget.post.id, reason.$1, reason.$2);
    } on Failure {
      // Reported or not, the web shows it as reported.
    }
    if (mounted) {
      setState(() => _reported = true);
      ScaffoldMessenger.maybeOf(context)?.showSnackBar(
        SnackBar(content: Text(context.t(WellnessCommunity.reportSent)), persist: false),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final t = WellnessTokens.of(context);
    final p = widget.post;
    final who = p.mine
        ? '${p.handleText} · ${context.t(WellnessCommunity.you)}'
        : p.isPrompt
        ? context.t(WellnessCommunity.dutiva)
        : p.handleText;
    return Card(
      key: ValueKey('post-${p.id}'),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: widget.onOpen,
        child: Padding(
          padding: const EdgeInsets.all(WellnessSpace.lg),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              // The header (ADR-0010, proposed): who, on a line of their
              // own, so a long handle never squeezes; then when and where
              // on the full width beside the mark.
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  HandleMark(handle: p.handleText, dutiva: p.isPrompt),
                  const SizedBox(width: WellnessSpace.md),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            Flexible(
                              child: GestureDetector(
                                key: widget.onProfile == null
                                    ? null
                                    : ValueKey('profile-${p.handleText}'),
                                behavior: HitTestBehavior.opaque,
                                onTap: widget.onProfile,
                                child: Text(
                                  who,
                                  overflow: TextOverflow.ellipsis,
                                  style: const TextStyle(fontWeight: FontWeight.w600),
                                ),
                              ),
                            ),
                            if (p.isBot) ...[
                              const SizedBox(width: WellnessSpace.sm),
                              _Pill(text: context.t(WellnessCommunity.bot)),
                            ],
                            if (p.pinned)
                              Padding(
                                padding: const EdgeInsets.only(left: WellnessSpace.xs),
                                child: Icon(
                                  LucideIcons.pin,
                                  size: 12,
                                  color: t.text3,
                                  semanticLabel: context.t(WellnessCommunity.pinned),
                                ),
                              ),
                          ],
                        ),
                        const SizedBox(height: 2),
                        Row(
                          children: [
                            if (postAgo(context, p.publishedAt ?? p.createdAt) case final ago?)
                              Text(
                                ago,
                                style: TextStyle(
                                  color: t.text3,
                                  fontSize: WellnessTypeScale.bodySmall,
                                ),
                              ),
                            if (widget.room case final room?)
                              Flexible(
                                child: Text(
                                  ' · $room',
                                  key: ValueKey('post-room-${p.id}'),
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(
                                    color: t.text3,
                                    fontSize: WellnessTypeScale.bodySmall,
                                  ),
                                ),
                              ),
                            if (p.editedAt != null)
                              Text(
                                ' · ${context.t(WellnessCommunity.edited)}',
                                style: TextStyle(
                                  color: t.text3,
                                  fontSize: WellnessTypeScale.bodySmall,
                                ),
                              ),
                          ],
                        ),
                        // Why For you chose it, when it did (ADR-0009):
                        // "Because you follow sleep", never a score.
                        if (widget.reason case final reason?)
                          Text(
                            context.tf(S.becauseYouFollow, {'topic': reason}),
                            key: ValueKey('post-reason-${p.id}'),
                            style: TextStyle(color: t.text2, fontSize: WellnessTypeScale.bodySmall),
                          ),
                      ],
                    ),
                  ),
                  _PostOverflow(
                    post: p,
                    me: widget.me,
                    reported: _reported,
                    deleting: _deleting,
                    onEdit: _edit,
                    onDelete: _delete,
                    onReport: _report,
                    onMute: _mute,
                    onNotInterested: _notInterested,
                    onNote: () => requestNoteSheet(context, widget.core, p, widget.onMira ?? () {}),
                  ),
                ],
              ),
              const SizedBox(height: WellnessSpace.md),
              // A hard topic stays behind the safe-messaging cover
              // until the member asks, in the feed as in the rooms.
              if (p.hardTopic && !_revealed)
                Container(
                  key: ValueKey('cover-${p.id}'),
                  width: double.infinity,
                  padding: const EdgeInsets.all(WellnessSpace.lg),
                  decoration: BoxDecoration(
                    color: t.void_,
                    borderRadius: BorderRadius.circular(WellnessRadii.control),
                    border: Border.all(color: t.line),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(context.t(S.hardCover), style: TextStyle(color: t.text2, height: 1.5)),
                      Align(
                        alignment: AlignmentDirectional.centerEnd,
                        child: TextButton(
                          key: ValueKey('reveal-${p.id}'),
                          onPressed: () => setState(() => _revealed = true),
                          child: Text(context.t(S.hardShow)),
                        ),
                      ),
                    ],
                  ),
                )
              else ...[
                if (p.kind == 'milestone')
                  _MilestoneBody(post: p)
                else ...[
                  if (p.body.isNotEmpty)
                    _ClampText(
                      body: p.body,
                      expanded: _expanded,
                      onToggle: () => setState(() => _expanded = !_expanded),
                    ),
                  if (p.mediaPath case final path?) CommunityPhoto(core: widget.core, path: path),
                ],
              ],
              if (p.mine && p.status != 'published')
                Container(
                  key: ValueKey('status-${p.id}'),
                  margin: const EdgeInsets.only(top: WellnessSpace.sm),
                  padding: const EdgeInsets.all(WellnessSpace.md),
                  decoration: BoxDecoration(
                    color: t.claySoft,
                    borderRadius: BorderRadius.circular(WellnessRadii.control),
                  ),
                  child: Text(
                    [
                      context.t(
                        WellnessCommunity.status[p.status] ?? WellnessCommunity.status['held']!,
                      ),
                      if (p.statusReason case final r?) '${context.t(WellnessCommunity.why)} $r',
                    ].join('\n'),
                    style: TextStyle(color: t.text1, fontSize: WellnessTypeScale.bodySmall),
                  ),
                ),
              if (p.mine && WellnessCommunity.appealable.contains(p.status))
                Align(
                  alignment: AlignmentDirectional.centerStart,
                  child: _appealed
                      ? Padding(
                          padding: const EdgeInsets.only(top: WellnessSpace.sm),
                          child: Text(
                            context.t(WellnessCommunity.appealSent),
                            key: ValueKey('appealed-${p.id}'),
                            style: TextStyle(color: t.text2, fontWeight: FontWeight.w600),
                          ),
                        )
                      : TextButton(
                          key: ValueKey('appeal-${p.id}'),
                          onPressed: _appeal,
                          child: Text(context.t(WellnessCommunity.appealCta)),
                        ),
                ),
              const SizedBox(height: WellnessSpace.sm),
              // The action row (spec section 3): icon buttons with
              // labels, no counts beside any of them. Held and Save are
              // quiet — nobody is told; Save is the member's own shelf.
              Transform.translate(
                offset: const Offset(-WellnessSpace.md, 0),
                child: Row(
                  children: [
                    _FeedAction(
                      key: ValueKey('held-${p.id}'),
                      icon: p.held || _held ? LucideIcons.handHeart : LucideIcons.handHeart,
                      label: context.t(S.actionHeld),
                      active: p.held || _held,
                      busy: _holding,
                      onTap: p.mine ? null : _hold,
                    ),
                    _FeedAction(
                      key: ValueKey('reply-${p.id}'),
                      icon: LucideIcons.messageCircle,
                      label: context.t(WellnessCommunity.reply),
                      onTap: widget.onOpen,
                    ),
                    _FeedAction(
                      key: ValueKey('save-${p.id}'),
                      icon: LucideIcons.bookmark,
                      label: context.t(S.actionSave),
                      active: p.saved || _savedPost,
                      busy: _saving,
                      onTap: _savePost,
                    ),
                    _FeedAction(
                      key: ValueKey('mira-${p.id}'),
                      icon: LucideIcons.sparkles,
                      label: context.t(S.talkToMira),
                      onTap: widget.onMira,
                    ),
                  ],
                ),
              ),
              // The feed's only number, and only the author ever sees it.
              if (p.mine && (p.holdCount?.toInt() ?? 0) > 0)
                Padding(
                  padding: const EdgeInsets.only(top: WellnessSpace.xs),
                  child: Text(
                    (p.holdCount?.toInt() ?? 0) == 1
                        ? context.t(S.heldThisOne)
                        : context.tf(S.heldThis, {'n': '${p.holdCount?.toInt() ?? 0}'}),
                    key: ValueKey('hold-count-${p.id}'),
                    style: TextStyle(color: t.text2, fontSize: WellnessTypeScale.bodySmall),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

/// A shared milestone's own body (spec section 5): a soft clay panel,
/// a small leaf, the member's words in the display face and the date
/// they chose — never the post's media treatment.
class _MilestoneBody extends StatelessWidget {
  const _MilestoneBody({required this.post});

  final CommunityPost post;

  @override
  Widget build(BuildContext context) {
    final t = WellnessTokens.of(context);
    final day = DateTime.tryParse(post.milestoneOn ?? '');
    final loc = MaterialLocalizations.of(context);
    return Container(
      key: ValueKey('milestone-body-${post.id}'),
      width: double.infinity,
      padding: const EdgeInsets.all(WellnessSpace.lg),
      decoration: BoxDecoration(
        color: t.claySoft,
        borderRadius: BorderRadius.circular(WellnessRadii.control),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(LucideIcons.leaf, size: 18, color: t.signal),
          const SizedBox(height: WellnessSpace.sm),
          Text(
            post.body,
            style: wellnessDisplay(size: WellnessTypeScale.titleLarge, color: t.text1),
          ),
          if (day != null) ...[
            const SizedBox(height: WellnessSpace.sm),
            Text(
              loc.formatMediumDate(day),
              style: TextStyle(color: t.text2, fontSize: WellnessTypeScale.bodySmall),
            ),
          ],
        ],
      ),
    );
  }
}

/// When a post was written, in words: "Just now", minutes, hours,
/// "Yesterday", then days. Null when the server's time cannot be read.
String? postAgo(BuildContext context, String at, {DateTime? now}) {
  final then = DateTime.tryParse(at);
  if (then == null) return null;
  final gap = (now ?? DateTime.now()).difference(then);
  if (gap.inMinutes < 1) return context.t(S.agoNow);
  if (gap.inHours < 1) return context.tf(S.agoMinutes, {'n': '${gap.inMinutes}'});
  if (gap.inHours < 24) return context.tf(S.agoHours, {'n': '${gap.inHours}'});
  if (gap.inHours < 48) return context.t(S.agoYesterday);
  return context.tf(S.agoDays, {'n': '${gap.inDays}'});
}

/// The mark beside a post: the handle's first letter in a soft circle, or
/// a leaf for Dutiva's own prompts. Decoration only; the handle is said
/// beside it.
class HandleMark extends StatelessWidget {
  const HandleMark({super.key, required this.handle, required this.dutiva, this.size = 40});
  final String handle;
  final bool dutiva;
  final double size;

  @override
  Widget build(BuildContext context) {
    final t = WellnessTokens.of(context);
    final name = handle.replaceFirst('@', '').trim();
    return ExcludeSemantics(
      child: Container(
        width: size,
        height: size,
        alignment: Alignment.center,
        decoration: BoxDecoration(
          color: t.signalSoft,
          shape: BoxShape.circle,
          border: Border.all(color: t.line),
        ),
        child: dutiva || name.isEmpty
            ? Icon(LucideIcons.leaf, size: 18, color: t.signal)
            : Text(
                name.characters.first.toUpperCase(),
                style: TextStyle(color: t.signal, fontWeight: FontWeight.w600),
              ),
      ),
    );
  }
}

/// A small label on a post's header, such as "Bot".
class _Pill extends StatelessWidget {
  const _Pill({required this.text});
  final String text;

  @override
  Widget build(BuildContext context) {
    final t = WellnessTokens.of(context);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: WellnessSpace.sm, vertical: 2),
      decoration: ShapeDecoration(
        color: t.void_,
        shape: StadiumBorder(side: BorderSide(color: t.line)),
      ),
      child: Text(
        text,
        style: TextStyle(color: t.text2, fontSize: WellnessTypeScale.label),
      ),
    );
  }
}

/// Changing the words of the member's own post: the server decides again.
class _EditSheet extends StatefulWidget {
  const _EditSheet({required this.core, required this.post, required this.onMira});
  final CorePort core;
  final CommunityPost post;
  final VoidCallback onMira;

  @override
  State<_EditSheet> createState() => _EditSheetState();
}

class _EditSheetState extends State<_EditSheet> {
  static const _max = 1200;
  late final _body = TextEditingController(text: widget.post.body);
  bool _busy = false;
  bool _support = false;
  bool _saved = false;
  String? _problem;

  @override
  void initState() {
    super.initState();
    _body.addListener(() => setState(() {}));
  }

  @override
  void dispose() {
    _body.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    final crisis = wordsInCrisis(widget.core, _body.text);
    setState(() {
      _busy = true;
      _problem = null;
      if (crisis) _support = true;
    });
    try {
      final o = await widget.core.editPost(widget.post.id, _body.text);
      if (!mounted) return;
      if (o.crisis) {
        setState(() {
          _support = true;
          _saved = true;
        });
        return;
      }
      if (o.status == 'rejected') {
        setState(() => _problem = o.reason ?? context.t(WellnessCommunity.status['rejected']!));
        return;
      }
      Feel.commit();
      // The card stays until the member lets it go; then the sheet closes.
      if (_support) return setState(() => _saved = true);
      Navigator.of(context).pop(true);
    } on Failure catch (f) {
      final msg = switch (f.code) {
        'not_editable' => WellnessCommunity.errNotEditable,
        'rate_limited' => WellnessCommunity.rateLimited,
        'muted' => WellnessCommunity.muted,
        'suspended' => WellnessCommunity.suspended,
        _ => WellnessCommunity.errGeneric,
      };
      if (mounted) setState(() => _problem = context.t(msg));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final t = WellnessTokens.of(context);
    final left = _max - _body.text.characters.length;
    final changed = _body.text.trim() != widget.post.body.trim();
    final pad = EdgeInsets.fromLTRB(
      WellnessSpace.lg,
      0,
      WellnessSpace.lg,
      MediaQuery.viewInsetsOf(context).bottom + WellnessSpace.lg,
    );
    if (_support) {
      return Padding(
        padding: pad,
        child: SupportCard(
          onMira: () {
            Navigator.of(context).pop(_saved);
            widget.onMira();
          },
          // Saved: the sheet closes. Not saved (failed, or still going): the
          // member's words stay, with what went wrong.
          onDismiss: () =>
              _saved ? Navigator.of(context).pop(true) : setState(() => _support = false),
        ),
      );
    }
    return Padding(
      padding: pad,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          TextField(
            key: const ValueKey('edit-body'),
            controller: _body,
            autofocus: true,
            minLines: 2,
            maxLines: 8,
            maxLength: _max + 40,
            buildCounter: (_, {required currentLength, required isFocused, required maxLength}) =>
                null,
          ),
          const SizedBox(height: WellnessSpace.xs),
          Text(
            left <= 200
                ? context.tf(WellnessCommunity.charsLeft, {'n': '$left'})
                : context.t(WellnessCommunity.gentle),
            style: TextStyle(color: t.text3, fontSize: WellnessTypeScale.label),
          ),
          if (_problem case final p?)
            Padding(
              padding: const EdgeInsets.only(top: WellnessSpace.sm),
              child: Text(
                p,
                key: const ValueKey('edit-problem'),
                style: TextStyle(color: t.clay),
              ),
            ),
          const SizedBox(height: WellnessSpace.sm),
          FilledButton(
            key: const ValueKey('edit-save'),
            onPressed: changed && _body.text.trim().isNotEmpty && left >= 0 && !_busy
                ? _save
                : null,
            child: Text(context.t(WellnessCommon.save)),
          ),
        ],
      ),
    );
  }
}

/// Why the member reports a post or a note.
class ReportSheet extends StatefulWidget {
  const ReportSheet({super.key});

  @override
  State<ReportSheet> createState() => _ReportSheetState();
}

class _ReportSheetState extends State<ReportSheet> {
  String _reason = 'other';
  final _note = TextEditingController();

  @override
  void dispose() {
    _note.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Padding(
    padding: EdgeInsets.fromLTRB(
      WellnessSpace.lg,
      0,
      WellnessSpace.lg,
      MediaQuery.viewInsetsOf(context).bottom + WellnessSpace.lg,
    ),
    // Scrolls when the keyboard and large text leave too little room.
    child: SingleChildScrollView(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            context.t(WellnessCommunity.reportTitle),
            style: Theme.of(context).textTheme.titleMedium,
          ),
          const SizedBox(height: WellnessSpace.sm),
          Wrap(
            spacing: WellnessSpace.sm,
            runSpacing: WellnessSpace.sm,
            children: [
              for (final MapEntry(:key, :value) in WellnessCommunity.reportReasons.entries)
                ChoiceChip(
                  label: Text(context.t(value)),
                  selected: _reason == key,
                  showCheckmark: false,
                  onSelected: (_) => setState(() => _reason = key),
                ),
            ],
          ),
          TextField(
            controller: _note,
            maxLength: 280,
            decoration: InputDecoration(hintText: context.t(WellnessCommunity.reportNote)),
          ),
          FilledButton(
            onPressed: () => Navigator.of(context).pop((_reason, _note.text)),
            child: Text(context.t(WellnessCommunity.reportSend)),
          ),
        ],
      ),
    ),
  );
}

/// Writing a post or a reply. The server decides; this shows what it said.
class Composer extends StatefulWidget {
  const Composer({
    super.key,
    required this.core,
    required this.me,
    required this.spaceId,
    this.parentId,
    required this.placeholder,
    required this.onPosted,
    required this.onMira,
    this.initial,
    this.allowAudience = false,
    this.milestoneId,
  });
  final CorePort core;
  final CommunityMe me;
  final String spaceId;
  final String? parentId;
  final Msg placeholder;
  final Future<void> Function() onPosted;
  final VoidCallback onMira;

  /// Words already in the field — a milestone being shared is the
  /// member's own words, shown in full before it can go (ADR-0009).
  final String? initial;

  /// Whether the composer offers the quiet audience choice (a top-level
  /// feed post). Replies inherit their thread's audience and don't ask.
  final bool allowAudience;

  /// The vault milestone being shared. Its words and chosen day stay in
  /// the core; the field shows them in full only so the member can read
  /// what will go.
  final String? milestoneId;

  @override
  State<Composer> createState() => _ComposerState();
}

class _ComposerState extends State<Composer> {
  static const _max = 1200;
  late final _body = TextEditingController(text: widget.initial);
  bool _busy = false;
  bool _support = false;
  bool? _followers;
  String? _problem;

  /// The uploaded photo's path, until the post goes.
  String? _photo;

  @override
  void initState() {
    super.initState();
    // A milestone's audience is off until the member chooses it; an
    // ordinary post keeps the spec's square default.
    _followers = widget.milestoneId == null ? false : null;
    _body.addListener(() => setState(() {}));
  }

  @override
  void dispose() {
    _body.dispose();
    super.dispose();
  }

  Future<void> _send() async {
    final crisis = wordsInCrisis(widget.core, _body.text);
    setState(() {
      _busy = true;
      _problem = null;
      if (crisis) _support = true;
    });
    try {
      final audience = _followers == true ? 'followers' : 'square';
      final milestoneId = widget.milestoneId;
      final o = milestoneId == null
          ? await widget.core.post(
              widget.spaceId,
              _body.text,
              parentId: widget.parentId,
              mediaPath: _photo,
              audience: audience,
            )
          : await widget.core.shareMilestone(widget.spaceId, milestoneId, audience);
      if (!mounted) return;
      if (o.crisis) {
        setState(() => _support = true);
        return;
      }
      if (o.status == 'rejected') {
        final reason = o.reason?.trim();
        setState(
          () => _problem = reason == null || reason.isEmpty
              ? context.t(WellnessCommunity.status['rejected']!)
              : reason,
        );
        return;
      }
      Feel.commit();
      _photo = null;
      // The on-device check already showed support: the card stays until
      // the member dismisses it, and its dismissal reports the post.
      if (_support) return;
      _body.clear();
      await widget.onPosted();
    } on Failure catch (f) {
      final msg = switch (f.code) {
        'rate_limited' => WellnessCommunity.rateLimited,
        'muted' => WellnessCommunity.muted,
        'suspended' => WellnessCommunity.suspended,
        _ => WellnessCommunity.errGeneric,
      };
      if (mounted) setState(() => _problem = context.t(msg));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final t = WellnessTokens.of(context);
    final me = widget.me;
    if (me.suspended || me.mutedUntil != null) {
      return Text(
        context.t(me.suspended ? WellnessCommunity.suspended : WellnessCommunity.muted),
        style: TextStyle(color: t.text2),
      );
    }
    if (_support) {
      return SupportCard(
        onMira: widget.onMira,
        // A send that failed keeps the member's words, with what went wrong.
        onDismiss: () => setState(() {
          _support = false;
          if (_problem == null) {
            _body.clear();
            widget.onPosted();
          }
        }),
      );
    }
    final left = _max - _body.text.characters.length;
    final audienceReady = widget.milestoneId == null || _followers != null;
    final canPost =
        (_body.text.trim().isNotEmpty || _photo != null) && left >= 0 && !_busy && audienceReady;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        TextField(
          key: const ValueKey('community-composer'),
          controller: _body,
          minLines: 2,
          maxLines: 8,
          maxLength: _max + 40,
          buildCounter: (_, {required currentLength, required isFocused, required maxLength}) =>
              null,
          decoration: InputDecoration(hintText: context.t(widget.placeholder)),
        ),
        const SizedBox(height: WellnessSpace.xs),
        Text(
          left <= 200
              ? context.tf(WellnessCommunity.charsLeft, {'n': '$left'})
              : context.t(WellnessCommunity.gentle),
          style: TextStyle(color: t.text3, fontSize: WellnessTypeScale.label),
        ),
        if (_problem case final p?)
          Padding(
            padding: const EdgeInsets.only(top: WellnessSpace.sm),
            child: Text(
              p,
              key: const ValueKey('post-problem'),
              style: TextStyle(color: t.clay),
            ),
          ),
        if (widget.allowAudience) ...[
          const SizedBox(height: WellnessSpace.sm),
          AdaptiveChoice<bool>(
            key: const ValueKey('composer-audience'),
            options: {false: context.t(S.audienceSquare), true: context.t(S.audienceFollowers)},
            selected: _followers,
            onChanged: (v) => setState(() => _followers = v),
          ),
          if (widget.milestoneId != null && _followers == null)
            Padding(
              padding: const EdgeInsets.only(top: WellnessSpace.xs),
              child: Text(
                context.t(S.audienceChoose),
                key: const ValueKey('audience-choose'),
                style: TextStyle(color: t.text3, fontSize: WellnessTypeScale.label),
              ),
            ),
          if (_followers == true)
            Padding(
              padding: const EdgeInsets.only(top: WellnessSpace.xs),
              child: Text(
                context.t(S.audienceFollowersNote),
                style: TextStyle(color: t.text3, fontSize: WellnessTypeScale.label),
              ),
            ),
        ],
        const SizedBox(height: WellnessSpace.sm),
        if (_photo != null)
          Padding(
            padding: const EdgeInsets.only(top: WellnessSpace.xs),
            child: Text(
              context.t(WellnessCommunity.photoReview),
              style: TextStyle(color: t.text3, fontSize: WellnessTypeScale.label),
            ),
          ),
        Row(
          children: [
            if (widget.milestoneId == null)
              TextButton.icon(
                key: const ValueKey('attach-photo'),
                onPressed: _busy
                    ? null
                    : () async {
                        if (_photo != null) return setState(() => _photo = null);
                        final (path, problem) = await pickPhoto(widget.core);
                        if (!mounted) return;
                        setState(() {
                          _photo = path ?? _photo;
                          _problem = problem == null ? _problem : context.t(problem);
                        });
                      },
                icon: Icon(_photo == null ? LucideIcons.imagePlus : LucideIcons.x, size: 16),
                label: Text(
                  context.t(
                    _photo == null ? WellnessCommunity.photoAttach : WellnessCommunity.photoRemove,
                  ),
                ),
              ),
            const Spacer(),
            FilledButton(
              onPressed: canPost ? _send : null,
              child: Text(context.t(WellnessCommunity.post)),
            ),
          ],
        ),
      ],
    );
  }
}

/// Opens the phone's dialer with 9-8-8 filled in. It never places the call:
/// the member does.
class Call988Button extends StatelessWidget {
  const Call988Button({super.key});

  @override
  Widget build(BuildContext context) => FilledButton.icon(
    key: const ValueKey('call-988'),
    onPressed: () => launchUrl(Uri(scheme: 'tel', path: '988')),
    icon: const Icon(LucideIcons.phone, size: 16),
    label: Text(context.t(WellnessCommunity.call988)),
  );
}

/// The core's crisis check on the member's own words, on the device, before
/// they leave (ADR-0007, decision 5; ADR-0005, decision 3): every composer
/// shows the support card at once on a signal, whatever the network says.
/// The server's crisis lane still decides what is published.
bool wordsInCrisis(CorePort core, String text) {
  final s = core.crisisSignal(text);
  return s.selfHarm || s.others;
}

/// When the member's words carry a crisis signal, or the server holds a post
/// for crisis: support, not a refusal. Calm, with 9-8-8 and Mira.
class SupportCard extends StatelessWidget {
  const SupportCard({super.key, required this.onDismiss, required this.onMira});
  final VoidCallback onDismiss;
  final VoidCallback onMira;

  @override
  Widget build(BuildContext context) {
    final t = WellnessTokens.of(context);
    return Card(
      key: const ValueKey('support-card'),
      color: t.signalSoft,
      child: Padding(
        padding: const EdgeInsets.all(WellnessSpace.xl),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              context.t(WellnessCommunity.supportTitle),
              style: Theme.of(context).textTheme.titleMedium,
            ),
            const SizedBox(height: WellnessSpace.sm),
            Text(
              context.t(WellnessCommunity.supportBody),
              style: TextStyle(color: t.text1, height: 1.6),
            ),
            const SizedBox(height: WellnessSpace.md),
            Wrap(
              spacing: WellnessSpace.sm,
              runSpacing: WellnessSpace.sm,
              children: [
                const Call988Button(),
                FilledButton(
                  onPressed: onMira,
                  child: Text(context.t(WellnessCommunity.supportMira)),
                ),
                TextButton(
                  onPressed: onDismiss,
                  child: Text(context.t(WellnessCommunity.supportDismiss)),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

/// The post card's overflow (spec section 3): Report, Mute this handle,
/// Not interested in this topic; Edit and Delete on one's own, and a
/// private note where the rooms allow one.
class _PostOverflow extends StatelessWidget {
  const _PostOverflow({
    required this.post,
    required this.me,
    required this.reported,
    required this.deleting,
    required this.onEdit,
    required this.onDelete,
    required this.onReport,
    required this.onMute,
    required this.onNotInterested,
    required this.onNote,
  });
  final CommunityPost post;
  final CommunityMe? me;
  final bool reported;
  final bool deleting;
  final VoidCallback onEdit;
  final VoidCallback onDelete;
  final VoidCallback onReport;
  final VoidCallback onMute;
  final VoidCallback onNotInterested;
  final VoidCallback onNote;

  @override
  Widget build(BuildContext context) {
    final p = post;
    final note =
        !p.mine && p.status == 'published' && me?.tier == 'established' && !p.isBot && !p.isPrompt;
    return PopupMenuButton<String>(
      key: ValueKey('overflow-${p.id}'),
      icon: const Icon(LucideIcons.ellipsis, size: 18),
      tooltip: context.t(S.moreActions),
      onSelected: (choice) => switch (choice) {
        'edit' => onEdit(),
        'delete' => onDelete(),
        'report' => onReport(),
        'mute' => onMute(),
        'topic' => onNotInterested(),
        'note' => onNote(),
        _ => null,
      },
      itemBuilder: (c) => [
        if (p.editable)
          PopupMenuItem(
            value: 'edit',
            key: ValueKey('edit-${p.id}'),
            child: Text(c.t(WellnessCommunity.postEdit)),
          ),
        if (p.mine)
          PopupMenuItem(
            value: 'delete',
            key: ValueKey('delete-${p.id}'),
            child: Text(c.t(WellnessCommunity.delete)),
          ),
        if (note)
          PopupMenuItem(
            value: 'note',
            key: ValueKey('note-${p.id}'),
            child: Text(c.t(WellnessCommunity.noteCta)),
          ),
        if (!p.mine) ...[
          if (p.topics.isNotEmpty)
            PopupMenuItem(
              value: 'topic',
              key: ValueKey('topic-${p.id}'),
              child: Text(c.t(S.notInterested)),
            ),
          PopupMenuItem(
            value: 'mute',
            key: ValueKey('mute-${p.id}'),
            child: Text(c.t(S.muteHandle)),
          ),
          PopupMenuItem(
            value: 'report',
            key: ValueKey('report-${p.id}'),
            enabled: !reported,
            child: Text(c.t(reported ? WellnessCommunity.reportSent : WellnessCommunity.report)),
          ),
        ],
      ],
    );
  }
}

/// One of the post card's actions: a small icon with its label under it.
/// No count ever stands beside one (ADR-0009).
class _FeedAction extends StatelessWidget {
  const _FeedAction({
    super.key,
    required this.icon,
    required this.label,
    this.active = false,
    this.busy = false,
    this.onTap,
  });
  final IconData icon;
  final String label;
  final bool active;
  final bool busy;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final t = WellnessTokens.of(context);
    final color = active ? t.signal : t.text2;
    return Expanded(
      child: InkWell(
        onTap: busy ? null : onTap,
        borderRadius: BorderRadius.circular(WellnessRadii.control),
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: wellnessMinTarget),
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Icon(icon, size: 18, color: color),
              const SizedBox(height: 2),
              Text(
                label,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(color: color, fontSize: WellnessTypeScale.label),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// The post's words: five lines, then "more" (spec section 3).
class _ClampText extends StatelessWidget {
  const _ClampText({required this.body, required this.expanded, required this.onToggle});
  final String body;
  final bool expanded;
  final VoidCallback onToggle;

  @override
  Widget build(BuildContext context) {
    final t = WellnessTokens.of(context);
    final style = TextStyle(color: t.text1, height: 1.55);
    return LayoutBuilder(
      builder: (context, box) {
        final painter = TextPainter(
          text: TextSpan(text: body, style: style),
          maxLines: 5,
          textDirection: Directionality.of(context),
        )..layout(maxWidth: box.maxWidth);
        final overflows = painter.didExceedMaxLines;
        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              body,
              style: style,
              maxLines: expanded ? null : 5,
              overflow: expanded ? null : TextOverflow.ellipsis,
            ),
            if (overflows)
              InkWell(
                onTap: onToggle,
                child: Padding(
                  padding: const EdgeInsets.symmetric(vertical: WellnessSpace.xs),
                  child: Text(
                    context.t(expanded ? S.readLess : S.readMore),
                    style: TextStyle(color: t.signal, fontWeight: FontWeight.w600),
                  ),
                ),
              ),
          ],
        );
      },
    );
  }
}
