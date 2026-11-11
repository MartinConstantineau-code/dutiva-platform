// The community (the web's /community): rooms, a room's posts, a thread's
// replies, under handles only. Choosing a handle comes first, with the
// community rules. Every post goes to the server, which decides it:
// published, held for review (shown to the author with its status), or
// not posted with its reason. A post held for crisis is met with support,
// 9-8-8 and Mira, never a refusal. Members never see names, records or
// counts of one another.
//
// Not native yet: private notes, photos, search, live updates, editing,
// appeals, the pulse on Today, sharing a check-in to the square.

import 'package:dutiva_bridge/dutiva_bridge.dart';
import 'package:dutiva_design/wellness.dart';
import 'package:dutiva_l10n/dutiva_l10n.dart';
import 'package:dutiva_l10n/wellness.dart';
import 'package:flutter/material.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import 'adaptive.dart';
import 'core_port.dart';
import 'failures.dart';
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
    } else if (me.handle == null || me.handleStatus != 'active') {
      body = _HandleSetup(core: core, existing: me, onDone: _load);
    } else {
      body = RefreshIndicator.adaptive(
        onRefresh: _load,
        child: ListView(
          padding: const EdgeInsets.all(WellnessSpace.lg),
          children: [
            Text(
              context.t(WellnessCommunity.tagline),
              style: Theme.of(context).textTheme.bodyLarge,
            ),
            const SizedBox(height: WellnessSpace.xs),
            Text(
              context.t(WellnessCommunity.anonNote),
              style: TextStyle(color: t.text3, fontSize: WellnessTypeScale.bodySmall),
            ),
            const SizedBox(height: WellnessSpace.lg),
            Text(
              context.t(WellnessCommunity.waysTitle),
              style: TextStyle(color: t.text3, fontWeight: FontWeight.w600),
            ),
            for (final (title, hint) in WellnessCommunity.ways)
              ListTile(
                dense: true,
                contentPadding: EdgeInsets.zero,
                title: Text(context.t(title)),
                subtitle: Text(context.t(hint)),
              ),
            const SizedBox(height: WellnessSpace.md),
            Text(
              context.t(WellnessCommunity.rooms),
              style: Theme.of(context).textTheme.titleMedium,
            ),
            for (final s in _spaces)
              _RoomCard(
                space: s,
                me: me,
                core: core,
                onChange: _load,
                onMira: () => widget.vault.mira.open(),
              ),
          ],
        ),
      );
    }
    return Scaffold(
      backgroundColor: Colors.transparent,
      appBar: AppBar(
        backgroundColor: Colors.transparent,
        title: Text(context.t(WellnessCommunity.brand)),
      ),
      body: SafeArea(top: false, child: body),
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
  bool _busy = false;
  Msg? _error;

  @override
  void initState() {
    super.initState();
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
    return ListView(
      padding: const EdgeInsets.all(WellnessSpace.lg),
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
        if (_error case final e?)
          Padding(
            padding: const EdgeInsets.only(bottom: WellnessSpace.sm),
            child: Text(context.t(e), style: TextStyle(color: t.clay)),
          ),
        FilledButton(
          onPressed: _read && _handle.text.trim().length >= 3 && !_busy ? _join : null,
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

  @override
  void initState() {
    super.initState();
    _load();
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
    } on Failure {
      if (mounted) setState(() => _threads = const []);
    }
  }

  Future<void> _older() async {
    final last = _threads?.lastWhere((p) => p.publishedAt != null).publishedAt;
    if (last == null) return;
    final page = await widget.core.threads(widget.space.id, before: last);
    setState(() {
      _threads = [...?_threads, ...page];
      _hasOlder = page.length >= 30;
    });
  }

  @override
  Widget build(BuildContext context) {
    final t = WellnessTokens.of(context);
    final s = widget.space;
    final threads = _threads;
    return Scaffold(
      appBar: AppBar(title: Text(_name(context, s))),
      body: SafeArea(
        child: threads == null
            ? const Center(child: CircularProgressIndicator.adaptive())
            : RefreshIndicator.adaptive(
                onRefresh: _load,
                child: ListView(
                  padding: const EdgeInsets.all(WellnessSpace.lg),
                  children: [
                    if (_desc(context, s) case final d?) Text(d, style: TextStyle(color: t.text2)),
                    if (_prompt(context, s) case final p?)
                      Card(
                        child: Padding(
                          padding: const EdgeInsets.all(WellnessSpace.lg),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                context.t(WellnessCommunity.promptLabel),
                                style: TextStyle(color: t.text3, fontSize: WellnessTypeScale.label),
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
                    const SizedBox(height: WellnessSpace.md),
                    if (threads.isEmpty)
                      Text(
                        context.t(WellnessCommunity.roomEmpty),
                        style: TextStyle(color: t.text2),
                      ),
                    for (final p in threads)
                      PostCard(
                        core: widget.core,
                        post: p,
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
    } on Failure {
      if (mounted) Navigator.of(context).maybePop();
    }
  }

  @override
  Widget build(BuildContext context) {
    final t = WellnessTokens.of(context);
    final th = _thread;
    return Scaffold(
      appBar: AppBar(title: Text(widget.roomName)),
      body: SafeArea(
        child: th == null
            ? const Center(child: CircularProgressIndicator.adaptive())
            : ListView(
                padding: const EdgeInsets.all(WellnessSpace.lg),
                children: [
                  PostCard(core: widget.core, post: th.first, onChange: _load),
                  const SizedBox(height: WellnessSpace.sm),
                  if (th.replies.isEmpty)
                    Text(
                      context.t(WellnessCommunity.threadEmptyInvite),
                      style: TextStyle(color: t.text2),
                    ),
                  for (final r in th.replies)
                    Padding(
                      padding: const EdgeInsetsDirectional.only(start: WellnessSpace.xl),
                      child: PostCard(core: widget.core, post: r, onChange: _load),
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
    );
  }
}

/// One post: the handle (or "You", Dutiva, the bot), the words, the
/// author's status when it is not published, and its actions.
class PostCard extends StatefulWidget {
  const PostCard({
    super.key,
    required this.core,
    required this.post,
    this.onOpen,
    required this.onChange,
  });
  final CorePort core;
  final CommunityPost post;
  final VoidCallback? onOpen;
  final Future<void> Function() onChange;

  @override
  State<PostCard> createState() => _PostCardState();
}

class _PostCardState extends State<PostCard> {
  bool _reported = false;

  Future<void> _report() async {
    final reason = await showModalBottomSheet<(String, String)>(
      context: context,
      // Above the tab bar, not inside the tab, so the whole sheet shows.
      useRootNavigator: true,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (c) => _ReportSheet(),
    );
    if (reason == null) return;
    try {
      await widget.core.reportPost(widget.post.id, reason.$1, reason.$2);
    } on Failure {
      // Reported or not, the web shows it as reported.
    }
    if (mounted) setState(() => _reported = true);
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
              Row(
                children: [
                  Flexible(
                    child: Text(who, style: const TextStyle(fontWeight: FontWeight.w600)),
                  ),
                  if (p.isBot) ...[
                    const SizedBox(width: WellnessSpace.xs),
                    Text(
                      context.t(WellnessCommunity.bot),
                      style: TextStyle(color: t.text3, fontSize: WellnessTypeScale.label),
                    ),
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
                  if (p.editedAt != null)
                    Text(
                      ' · ${context.t(WellnessCommunity.edited)}',
                      style: TextStyle(color: t.text3, fontSize: WellnessTypeScale.label),
                    ),
                ],
              ),
              const SizedBox(height: WellnessSpace.sm),
              Text(p.body, style: TextStyle(color: t.text, height: 1.55)),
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
                    style: TextStyle(color: t.text, fontSize: WellnessTypeScale.bodySmall),
                  ),
                ),
              Wrap(
                spacing: WellnessSpace.xs,
                children: [
                  if (widget.onOpen != null)
                    TextButton(
                      onPressed: widget.onOpen,
                      child: Text(context.t(WellnessCommunity.reply)),
                    ),
                  if (p.mine)
                    TextButton(
                      onPressed: () async {
                        await widget.core.deletePost(p.id);
                        await widget.onChange();
                      },
                      child: Text(context.t(WellnessCommunity.delete)),
                    )
                  else if (p.status == 'published')
                    TextButton(
                      onPressed: _reported ? null : _report,
                      child: Text(
                        context.t(
                          _reported ? WellnessCommunity.reportSent : WellnessCommunity.report,
                        ),
                      ),
                    ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _ReportSheet extends StatefulWidget {
  @override
  State<_ReportSheet> createState() => _ReportSheetState();
}

class _ReportSheetState extends State<_ReportSheet> {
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
  });
  final CorePort core;
  final CommunityMe me;
  final String spaceId;
  final String? parentId;
  final Msg placeholder;
  final Future<void> Function() onPosted;
  final VoidCallback onMira;

  @override
  State<Composer> createState() => _ComposerState();
}

class _ComposerState extends State<Composer> {
  static const _max = 1200;
  final _body = TextEditingController();
  bool _busy = false;
  bool _support = false;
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

  Future<void> _send() async {
    setState(() {
      _busy = true;
      _problem = null;
    });
    try {
      final o = await widget.core.post(widget.spaceId, _body.text, parentId: widget.parentId);
      if (o.crisis) {
        setState(() => _support = true);
        return;
      }
      if (o.status == 'rejected') {
        setState(() => _problem = o.reason ?? context.t(WellnessCommunity.status['rejected']!));
        return;
      }
      Feel.commit();
      _body.clear();
      await widget.onPosted();
    } on Failure catch (f) {
      final msg = switch (f.code) {
        'rate_limited' => WellnessCommunity.rateLimited,
        'muted' => WellnessCommunity.muted,
        'suspended' => WellnessCommunity.suspended,
        _ => WellnessCommunity.errGeneric,
      };
      setState(() => _problem = context.t(msg));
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
        onDismiss: () => setState(() {
          _support = false;
          _body.clear();
          widget.onPosted();
        }),
      );
    }
    final left = _max - _body.text.characters.length;
    final canPost = _body.text.trim().isNotEmpty && left >= 0 && !_busy;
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
        const SizedBox(height: WellnessSpace.sm),
        Align(
          alignment: AlignmentDirectional.centerEnd,
          child: FilledButton(
            onPressed: canPost ? _send : null,
            child: Text(context.t(WellnessCommunity.post)),
          ),
        ),
      ],
    );
  }
}

/// When the server holds a post for crisis: support, not a refusal. Calm,
/// with 9-8-8 and Mira.
class SupportCard extends StatelessWidget {
  const SupportCard({super.key, required this.onDismiss, required this.onMira});
  final VoidCallback onDismiss;
  final VoidCallback onMira;

  @override
  Widget build(BuildContext context) {
    final t = WellnessTokens.of(context);
    return Card(
      key: const ValueKey('support-card'),
      color: t.accentSoft,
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
              style: TextStyle(color: t.text, height: 1.6),
            ),
            const SizedBox(height: WellnessSpace.md),
            Wrap(
              spacing: WellnessSpace.sm,
              runSpacing: WellnessSpace.sm,
              children: [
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
