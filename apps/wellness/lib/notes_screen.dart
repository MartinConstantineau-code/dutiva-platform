// Private notes (the web's NotesInbox and NoteThread): one-to-one, between
// handles, screened like everything else. Requests wait for the member's
// answer; a decline stays private (the sender never sees "declined", only
// their own refused or expired requests). A conversation can be blocked;
// blocked people can be let back. A note held for crisis is met with the
// support card.

import 'package:dutiva_bridge/wellness.dart';
import 'package:dutiva_design/wellness.dart';
import 'package:dutiva_l10n/dutiva_l10n.dart';
import 'package:dutiva_l10n/wellness.dart';
import 'package:material_ui/material_ui.dart';

import 'adaptive.dart';
import 'community_screen.dart';
import 'conversation_merge.dart';
import 'core_port.dart';
import 'failures.dart';
import 'live.dart';
import 'photo.dart';
import 'sections.dart';
import 'strings.dart';

class NotesScreen extends StatefulWidget {
  const NotesScreen({
    super.key,
    required this.core,
    required this.onMira,
    this.title,
    this.lead = const [],
    this.inbox = true,
    this.onOpen,
    this.selected,
  });
  final CorePort core;
  final VoidCallback onMira;

  /// The bar's title; the notes' own by default. Talk names itself.
  final Msg? title;

  /// What comes above the inbox: Talk pins Mira there.
  final List<Widget> lead;

  /// False when the member has no community face yet: the lead only.
  final bool inbox;

  /// Opens a conversation somewhere other than a page of its own (Talk's
  /// second pane, side by side).
  final Future<void> Function(String threadId)? onOpen;

  /// The conversation open beside the inbox, shown as selected.
  final String? selected;

  @override
  State<NotesScreen> createState() => _NotesScreenState();
}

class _NotesScreenState extends State<NotesScreen> {
  final _appealed = <String>{};
  NotesInbox? _inbox;
  Failure? _failure;

  @override
  void initState() {
    super.initState();
    if (!widget.inbox) return;
    _load();
    // Requests and notes arrive live; without the channel, every 45 s.
    _live = LiveRefresh(
      core: widget.core,
      topic: 'member',
      onChange: () {
        if (mounted) _load();
      },
    );
  }

  LiveRefresh? _live;

  @override
  void dispose() {
    _live?.dispose();
    super.dispose();
  }

  /// Loads the inbox. A failure replaces the page only while there is no
  /// inbox to show; otherwise the inbox stays, and a refresh the member
  /// asked for ([announce]) says what went wrong.
  Future<void> _load({bool announce = false}) async {
    try {
      final inbox = await widget.core.notes();
      if (mounted) {
        setState(() {
          _inbox = inbox;
          _failure = null;
        });
      }
    } on Failure catch (f) {
      if (!mounted) return;
      if (_inbox == null) {
        setState(() => _failure = f);
      } else if (announce) {
        showFailure(context, f);
      }
    }
  }

  Future<void> _retry() {
    setState(() => _failure = null);
    return _load();
  }

  /// One answer at a time: a second tap while one goes out does nothing.
  bool _acting = false;

  Future<void> _act(Future<void> Function() action) async {
    if (_acting) return;
    setState(() => _acting = true);
    try {
      await action();
    } on Failure catch (f) {
      if (mounted) showFailure(context, f);
    } finally {
      if (mounted) setState(() => _acting = false);
    }
  }

  Future<void> _open(String threadId) => widget.onOpen?.call(threadId) ?? _openPage(threadId);

  Future<void> _openPage(String threadId) => Navigator.of(context).push(
    MaterialPageRoute<void>(
      builder: (_) =>
          NoteThreadScreen(core: widget.core, threadId: threadId, onMira: widget.onMira),
    ),
  );

  @override
  Widget build(BuildContext context) {
    final t = WellnessTokens.of(context);
    final inbox = _inbox;
    Widget heading(Msg m) => Padding(
      padding: const EdgeInsets.only(top: WellnessSpace.lg, bottom: WellnessSpace.xs),
      child: Text(context.t(m), style: Theme.of(context).textTheme.titleMedium),
    );
    final scaffold = widget.lead.isEmpty ? null : Colors.transparent;
    Widget only(List<Widget> rest) => ListView(
      padding: const EdgeInsets.all(WellnessSpace.lg),
      children: [...widget.lead, ...rest],
    );
    return Scaffold(
      backgroundColor: scaffold,
      appBar: AppBar(
        backgroundColor: scaffold,
        title: Text(context.t(widget.title ?? WellnessCommunity.notesTitle)),
      ),
      body: ReadingColumn(
        SafeArea(
          child: !widget.inbox
              ? only(const [])
              : inbox == null && _failure != null
              ? only([
                  Text(
                    context.t(failureMessage(_failure!)),
                    key: const ValueKey('notes-failure'),
                    style: TextStyle(color: t.text2),
                  ),
                  Align(
                    alignment: AlignmentDirectional.centerStart,
                    child: TextButton(
                      key: const ValueKey('notes-retry'),
                      onPressed: _retry,
                      child: Text(context.t(WellnessCommon.tryAgain)),
                    ),
                  ),
                ])
              : inbox == null
              ? only(const [
                  Padding(
                    padding: EdgeInsets.all(WellnessSpace.xl),
                    child: Center(child: CircularProgressIndicator.adaptive()),
                  ),
                ])
              : RefreshIndicator.adaptive(
                  onRefresh: () => _load(announce: true),
                  child: ListView(
                    padding: const EdgeInsets.all(WellnessSpace.lg),
                    children: [
                      ...widget.lead,
                      Text(
                        context.t(WellnessCommunity.notesSubtitle),
                        style: TextStyle(color: t.text2, height: 1.5),
                      ),
                      if (inbox.incoming.isNotEmpty)
                        Disclosure(
                          title: context.t(WellnessCommunity.noteRequests),
                          count: scanCount(context, inbox.incoming.length),
                          toggleKey: 'note-requests-toggle',
                          open: true,
                          child: CappedList(
                            count: inbox.incoming.length,
                            cap: 3,
                            toggleKey: 'note-requests-cap',
                            row: (i) {
                              final r = inbox.incoming[i];
                              return Card(
                                key: ValueKey('request-${r.id}'),
                                child: Padding(
                                  padding: const EdgeInsets.all(WellnessSpace.lg),
                                  child: Column(
                                    crossAxisAlignment: CrossAxisAlignment.start,
                                    children: [
                                      Text(
                                        context.tf(WellnessCommunity.noteRequestLine, {
                                          'handle': r.senderHandle,
                                        }),
                                        style: const TextStyle(fontWeight: FontWeight.w600),
                                      ),
                                      const SizedBox(height: WellnessSpace.xs),
                                      Text(r.body),
                                      if (r.mediaPath case final p?)
                                        CommunityPhoto(core: widget.core, path: p),
                                      Wrap(
                                        spacing: WellnessSpace.sm,
                                        children: [
                                          FilledButton(
                                            key: ValueKey('accept-${r.id}'),
                                            onPressed: _acting
                                                ? null
                                                : () => _act(() async {
                                                    final thread = await widget.core.respondNote(
                                                      r.id,
                                                      true,
                                                    );
                                                    Feel.commit();
                                                    await _load();
                                                    if (thread != null && mounted) {
                                                      await _open(thread);
                                                    }
                                                  }),
                                            child: Text(context.t(WellnessCommunity.noteAccept)),
                                          ),
                                          TextButton(
                                            key: ValueKey('ignore-${r.id}'),
                                            onPressed: _acting
                                                ? null
                                                : () => _act(() async {
                                                    await widget.core.respondNote(r.id, false);
                                                    await _load();
                                                  }),
                                            child: Text(context.t(WellnessCommunity.noteIgnore)),
                                          ),
                                        ],
                                      ),
                                    ],
                                  ),
                                ),
                              );
                            },
                            showAllLabel: () => cappedShowAll(context, inbox.incoming.length),
                            showFewerLabel: context.t(S.showFewer),
                          ),
                        ),
                      if (inbox.sent.isNotEmpty)
                        Disclosure(
                          title: context.t(WellnessCommunity.noteSentTitle),
                          count: scanCount(context, inbox.sent.length),
                          toggleKey: 'note-sent-toggle',
                          child: CappedList(
                            count: inbox.sent.length,
                            cap: 3,
                            toggleKey: 'note-sent-cap',
                            row: (i) {
                              final r = inbox.sent[i];
                              return Padding(
                                padding: const EdgeInsets.only(bottom: WellnessSpace.sm),
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(context.t(WellnessCommunity.noteSentRow)),
                                    Text(
                                      context.t(
                                        WellnessCommunity.status[r.status] ??
                                            WellnessCommunity.status['rejected']!,
                                      ),
                                      style: TextStyle(color: t.text2),
                                    ),
                                    if (WellnessCommunity.appealable.contains(r.status))
                                      _appealed.contains(r.id)
                                          ? Text(
                                              context.t(WellnessCommunity.appealSent),
                                              style: TextStyle(color: t.text3),
                                            )
                                          : Align(
                                              alignment: AlignmentDirectional.centerStart,
                                              child: TextButton(
                                                key: ValueKey('appeal-request-${r.id}'),
                                                style: TextButton.styleFrom(
                                                  padding: EdgeInsets.zero,
                                                ),
                                                onPressed: () async {
                                                  try {
                                                    await widget.core.appeal('request', r.id);
                                                    Feel.commit();
                                                    if (mounted) {
                                                      setState(() => _appealed.add(r.id));
                                                    }
                                                  } on Failure catch (f) {
                                                    if (f.kind == FailureKind.rejected &&
                                                        f.code == 'already_appealed') {
                                                      if (mounted) {
                                                        setState(() => _appealed.add(r.id));
                                                      }
                                                    } else if (context.mounted) {
                                                      showFailure(context, f);
                                                    }
                                                  }
                                                },
                                                child: Text(context.t(WellnessCommunity.appealCta)),
                                              ),
                                            ),
                                  ],
                                ),
                              );
                            },
                            showAllLabel: () => cappedShowAll(context, inbox.sent.length),
                            showFewerLabel: context.t(S.showFewer),
                          ),
                        ),
                      if (inbox.threads.isEmpty) ...[
                        heading(WellnessCommunity.noteThreads),
                        Text(
                          context.t(WellnessCommunity.noteThreadsEmpty),
                          style: TextStyle(color: t.text2, height: 1.5),
                        ),
                      ] else
                        Disclosure(
                          title: context.t(WellnessCommunity.noteThreads),
                          count: scanCount(context, inbox.threads.length),
                          toggleKey: 'note-threads-toggle',
                          open: inbox.threads.any((th) => th.lastFromThem),
                          child: CappedList(
                            count: inbox.threads.length,
                            cap: 3,
                            toggleKey: 'note-threads-cap',
                            row: (i) {
                              final th = inbox.threads[i];
                              return Card(
                                clipBehavior: Clip.antiAlias,
                                child: ListTile(
                                  key: ValueKey('thread-${th.id}'),
                                  selected: th.id == widget.selected,
                                  selectedTileColor: t.signalSoft,
                                  title: Text(th.otherHandle),
                                  trailing: th.lastFromThem
                                      ? Text(
                                          context.t(WellnessCommunity.noteNew),
                                          style: TextStyle(color: t.signal),
                                        )
                                      : null,
                                  onTap: () async {
                                    await _open(th.id);
                                    await _load();
                                  },
                                ),
                              );
                            },
                            showAllLabel: () => cappedShowAll(context, inbox.threads.length),
                            showFewerLabel: context.t(S.showFewer),
                          ),
                        ),
                      if (inbox.blocked.isNotEmpty)
                        Disclosure(
                          title: context.t(WellnessCommunity.noteBlockedTitle),
                          count: scanCount(context, inbox.blocked.length),
                          toggleKey: 'note-blocked-toggle',
                          child: CappedList(
                            count: inbox.blocked.length,
                            cap: 3,
                            toggleKey: 'note-blocked-cap',
                            row: (i) {
                              final b = inbox.blocked[i];
                              return ListTile(
                                contentPadding: EdgeInsets.zero,
                                title: Text(
                                  b.handle ?? context.t(WellnessCommunity.noteBlockedAnon),
                                ),
                                trailing: TextButton(
                                  onPressed: _acting
                                      ? null
                                      : () => _act(() async {
                                          await widget.core.unblock(b.key);
                                          await _load();
                                        }),
                                  child: Text(context.t(WellnessCommunity.noteUnblock)),
                                ),
                              );
                            },
                            showAllLabel: () => cappedShowAll(context, inbox.blocked.length),
                            showFewerLabel: context.t(S.showFewer),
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

class NoteThreadScreen extends StatefulWidget {
  const NoteThreadScreen({
    super.key,
    required this.core,
    required this.threadId,
    required this.onMira,
  });
  final CorePort core;
  final String threadId;
  final VoidCallback onMira;

  @override
  State<NoteThreadScreen> createState() => _NoteThreadScreenState();
}

class _NoteThreadScreenState extends State<NoteThreadScreen> {
  NoteThreadView? _view;
  List<NoteMessage> _messages = const [];
  bool _hasMore = false;

  /// Once backward paging reaches the oldest row, continuous refreshes do
  /// not reopen history; a page with no overlap cannot prove continuity.
  bool _historyComplete = false;
  bool _loadingEarlier = false;
  final _reported = <String>{};
  final _appealed = <String>{};

  Future<void> _report(String messageId) async {
    final reason = await showModalBottomSheet<(String, String)>(
      context: context,
      sheetAnimationStyle: motionStyle(context),
      useRootNavigator: true,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (c) => const ReportSheet(),
    );
    if (reason == null) return;
    try {
      await widget.core.reportNote(messageId, reason.$1, reason.$2);
    } on Failure {
      // Reported or not, the web shows it as reported.
    }
    if (mounted) setState(() => _reported.add(messageId));
  }

  Future<void> _appeal(String messageId) async {
    try {
      await widget.core.appeal('note', messageId);
      Feel.commit();
      if (mounted) setState(() => _appealed.add(messageId));
    } on Failure catch (f) {
      if (f.kind == FailureKind.rejected && f.code == 'already_appealed') {
        if (mounted) setState(() => _appealed.add(messageId));
      } else if (mounted) {
        showFailure(context, f);
      }
    }
  }

  final _body = TextEditingController();
  String? _photo;
  Msg? _problem;
  bool _support = false;
  bool _busy = false;
  bool _blocking = false;

  @override
  void initState() {
    super.initState();
    _body.addListener(() => setState(() {}));
    _load();
    _live = LiveRefresh(
      core: widget.core,
      topic: 'note_thread',
      id: widget.threadId,
      onChange: () {
        if (mounted) _load();
      },
    );
  }

  late final LiveRefresh _live;

  @override
  void dispose() {
    _live.dispose();
    _body.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    try {
      final v = await widget.core.noteThread(widget.threadId);
      if (mounted) {
        setState(() {
          final visible = <String>{for (final m in _messages) m.id};
          final continuous = _messages.isEmpty || v.messages.any((m) => visible.contains(m.id));
          _view = v;
          _messages = mergeConversationLatest(
            current: _messages,
            latest: v.messages,
            id: (m) => m.id,
            createdAt: (m) => m.createdAt,
          );
          if (!continuous) _historyComplete = false;
          if (!v.hasMore) _historyComplete = true;
          _hasMore = !_historyComplete && v.hasMore;
        });
      }
    } on Failure {
      if (mounted) setState(() => _problem = WellnessCommunity.noteErrUnavailable);
    }
  }

  Future<void> _loadEarlier() async {
    final v = _view;
    if (v == null || !_hasMore || _loadingEarlier) return;
    final visible = _messages.firstOrNull;
    if (visible == null) return;
    setState(() => _loadingEarlier = true);
    try {
      final page = await widget.core.noteThread(
        widget.threadId,
        before: '${visible.createdAt}|${visible.id}',
      );
      if (mounted) {
        setState(() {
          final seen = <String>{for (final m in _messages) m.id};
          final fresh = <NoteMessage>[];
          for (final m in page.messages) {
            if (seen.add(m.id)) fresh.add(m);
          }
          _messages = [...fresh, ..._messages];
          if (!page.hasMore || page.messages.isEmpty) _historyComplete = true;
          _hasMore = !_historyComplete && page.hasMore;
        });
      }
    } on Failure catch (f) {
      if (mounted) showFailure(context, f);
    } finally {
      if (mounted) setState(() => _loadingEarlier = false);
    }
  }

  Future<void> _send() async {
    final crisis = wordsInCrisis(widget.core, _body.text);
    setState(() {
      _busy = true;
      _problem = null;
      if (crisis) _support = true;
    });
    try {
      final o = await widget.core.sendNote(widget.threadId, _body.text, mediaPath: _photo);
      if (!mounted) return;
      if (o.crisis) {
        setState(() => _support = true);
      } else if (o.status == 'rejected') {
        setState(() => _problem = _reasonOr(o.reason, WellnessCommunity.status['rejected']!));
      } else {
        Feel.commit();
        _body.clear();
        _photo = null;
      }
      await _load();
    } on Failure catch (f) {
      if (!mounted) return;
      setState(
        () => _problem = switch (f.code) {
          'rate_limited' => WellnessCommunity.rateLimited,
          'muted' => WellnessCommunity.muted,
          'suspended' => WellnessCommunity.suspended,
          'unavailable' => WellnessCommunity.noteErrUnavailable,
          _ => WellnessCommunity.errGeneric,
        },
      );
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final t = WellnessTokens.of(context);
    final v = _view;
    return Scaffold(
      appBar: AppBar(
        title: Text(
          v == null ? '' : context.tf(WellnessCommunity.noteWith, {'handle': v.otherHandle}),
        ),
        actions: [
          if (v != null && !v.blocked)
            TextButton(
              onPressed: _blocking
                  ? null
                  : () async {
                      final yes = await confirm(
                        context,
                        title: context.tf(WellnessCommunity.noteBlock, {'handle': v.otherHandle}),
                        body: context.t(WellnessCommunity.noteBlockedDone),
                        confirmLabel: context.tf(WellnessCommunity.noteBlock, {
                          'handle': v.otherHandle,
                        }),
                        cancelLabel: context.t(WellnessCommon.cancel),
                        destructive: true,
                      );
                      if (!yes || _blocking || !mounted) return;
                      setState(() => _blocking = true);
                      try {
                        await widget.core.blockInThread(widget.threadId);
                        Feel.commit();
                        await _load();
                      } on Failure catch (f) {
                        if (context.mounted) showFailure(context, f);
                      } finally {
                        if (mounted) setState(() => _blocking = false);
                      }
                    },
              child: Text(context.tf(WellnessCommunity.noteBlock, {'handle': v.otherHandle})),
            ),
        ],
      ),
      body: ReadingColumn(
        SafeArea(
          child: v == null
              ? Center(
                  child: _problem == null
                      ? const CircularProgressIndicator.adaptive()
                      : Text(context.t(_problem!)),
                )
              : Column(
                  children: [
                    Expanded(
                      child: ListView(
                        padding: const EdgeInsets.all(WellnessSpace.lg),
                        children: [
                          Text(
                            context.t(WellnessCommunity.noteThreadNote),
                            style: TextStyle(color: t.text3, fontSize: WellnessTypeScale.label),
                          ),
                          if (_hasMore)
                            Align(
                              alignment: AlignmentDirectional.centerStart,
                              child: TextButton(
                                key: const ValueKey('note-earlier'),
                                onPressed: _loadingEarlier ? null : _loadEarlier,
                                child: _loadingEarlier
                                    ? const SizedBox.square(
                                        dimension: 18,
                                        child: CircularProgressIndicator.adaptive(strokeWidth: 2),
                                      )
                                    : Text(context.t(WellnessCommunity.earlierNotes)),
                              ),
                            ),
                          for (final m in _messages)
                            Align(
                              alignment: m.mine
                                  ? AlignmentDirectional.centerEnd
                                  : AlignmentDirectional.centerStart,
                              child: Container(
                                key: ValueKey('note-${m.id}'),
                                margin: const EdgeInsets.only(top: WellnessSpace.sm),
                                padding: const EdgeInsets.all(WellnessSpace.md),
                                decoration: BoxDecoration(
                                  color: m.mine ? t.signalSoft : t.panel,
                                  borderRadius: BorderRadius.circular(WellnessRadii.panel),
                                ),
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(
                                      m.status == 'published'
                                          ? m.body
                                          : context.t(
                                              m.mine
                                                  ? WellnessCommunity.noteHiddenOwn
                                                  : WellnessCommunity.noteHidden,
                                            ),
                                    ),
                                    if (m.mediaPath case final p? when m.status == 'published')
                                      CommunityPhoto(core: widget.core, path: p),
                                    if (m.mine && WellnessCommunity.appealable.contains(m.status))
                                      _appealed.contains(m.id)
                                          ? Text(
                                              context.t(WellnessCommunity.appealSent),
                                              style: TextStyle(
                                                color: t.text3,
                                                fontSize: WellnessTypeScale.label,
                                              ),
                                            )
                                          : TextButton(
                                              key: ValueKey('appeal-note-${m.id}'),
                                              onPressed: () => _appeal(m.id),
                                              child: Text(context.t(WellnessCommunity.appealCta)),
                                            ),
                                    if (!m.mine && m.status == 'published')
                                      _reported.contains(m.id)
                                          ? Text(
                                              context.t(WellnessCommunity.reportAlready),
                                              style: TextStyle(
                                                color: t.text3,
                                                fontSize: WellnessTypeScale.label,
                                              ),
                                            )
                                          : TextButton(
                                              key: ValueKey('report-note-${m.id}'),
                                              onPressed: () => _report(m.id),
                                              child: Text(context.t(WellnessCommunity.report)),
                                            ),
                                  ],
                                ),
                              ),
                            ),
                          if (_support)
                            Padding(
                              padding: const EdgeInsets.only(top: WellnessSpace.md),
                              child: SupportCard(
                                onMira: widget.onMira,
                                onDismiss: () => setState(() => _support = false),
                              ),
                            ),
                        ],
                      ),
                    ),
                    if (!v.blocked)
                      Padding(
                        padding: const EdgeInsets.all(WellnessSpace.md),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            if (_problem case final p?)
                              Text(context.t(p), style: TextStyle(color: t.clay)),
                            if (_photo != null)
                              Text(
                                context.t(WellnessCommunity.photoReview),
                                style: TextStyle(color: t.text3, fontSize: WellnessTypeScale.label),
                              ),
                            Row(
                              children: [
                                IconButton(
                                  tooltip: context.t(
                                    _photo == null
                                        ? WellnessCommunity.photoAttach
                                        : WellnessCommunity.photoRemove,
                                  ),
                                  icon: Icon(
                                    _photo == null ? Icons.add_photo_alternate : Icons.close,
                                  ),
                                  onPressed: () async {
                                    if (_photo != null) return setState(() => _photo = null);
                                    final (path, problem) = await pickPhoto(widget.core);
                                    if (!mounted) return;
                                    setState(() {
                                      _photo = path ?? _photo;
                                      _problem = problem;
                                    });
                                  },
                                ),
                                Expanded(
                                  child: TextField(
                                    key: const ValueKey('note-composer'),
                                    controller: _body,
                                    minLines: 1,
                                    maxLines: 5,
                                    decoration: InputDecoration(
                                      hintText: context.t(WellnessCommunity.noteMessage),
                                    ),
                                  ),
                                ),
                                IconButton.filled(
                                  tooltip: context.t(WellnessCommunity.noteSend),
                                  onPressed:
                                      !_busy && (_body.text.trim().isNotEmpty || _photo != null)
                                      ? _send
                                      : null,
                                  icon: const Icon(Icons.arrow_upward),
                                ),
                              ],
                            ),
                          ],
                        ),
                      ),
                  ],
                ),
        ),
      ),
    );
  }
}

/// Asking to write to a post's author: why you're reaching out.
Future<void> requestNoteSheet(
  BuildContext context,
  CorePort core,
  CommunityPost post,
  VoidCallback onMira,
) => showModalBottomSheet<void>(
  context: context,
  sheetAnimationStyle: motionStyle(context),
  useRootNavigator: true,
  isScrollControlled: true,
  showDragHandle: true,
  builder: (c) => _RequestSheet(core: core, post: post, onMira: onMira),
);

/// Asking to write to a handle directly, from a profile or a check-in.
Future<void> requestHandleNoteSheet(
  BuildContext context,
  CorePort core,
  String handle,
  VoidCallback onMira,
) => showModalBottomSheet<void>(
  context: context,
  sheetAnimationStyle: motionStyle(context),
  useRootNavigator: true,
  isScrollControlled: true,
  showDragHandle: true,
  builder: (c) => _RequestSheet(core: core, handle: handle, onMira: onMira),
);

class _RequestSheet extends StatefulWidget {
  const _RequestSheet({required this.core, this.post, this.handle, required this.onMira});
  final CorePort core;
  final CommunityPost? post;
  final String? handle;
  final VoidCallback onMira;

  String get recipientHandle => post?.handleText ?? handle ?? '';

  @override
  State<_RequestSheet> createState() => _RequestSheetState();
}

class _RequestSheetState extends State<_RequestSheet> {
  final _body = TextEditingController();
  Msg? _said;
  bool _support = false;
  bool _busy = false;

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
    if (_busy || _body.text.trim().isEmpty) return;
    final crisis = wordsInCrisis(widget.core, _body.text);
    setState(() {
      _busy = true;
      if (crisis) _support = true;
    });
    try {
      final post = widget.post;
      final o = post == null
          ? await widget.core.requestNoteToHandle(widget.recipientHandle, _body.text)
          : await widget.core.requestNote(post.id, _body.text);
      if (!mounted) return;
      setState(() {
        _support = _support || o.crisis;
        _said = o.crisis
            ? null
            : switch (o.status) {
                'pending' => WellnessCommunity.noteSentPending,
                'held' => WellnessCommunity.noteSentHeld,
                'thread_exists' => WellnessCommunity.noteErrThread,
                _ => _reasonOr(o.reason, WellnessCommunity.status['rejected']!),
              };
      });
    } on Failure catch (f) {
      if (!mounted) return;
      setState(
        () => _said = switch (f.code) {
          'tier_gate' => WellnessCommunity.noteErrTier,
          'request_pending' => WellnessCommunity.noteErrPending,
          'rate_limited' => WellnessCommunity.rateLimited,
          _ => WellnessCommunity.noteErrUnavailable,
        },
      );
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final t = WellnessTokens.of(context);
    return Padding(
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
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              context.tf(WellnessCommunity.noteTo, {'handle': widget.recipientHandle}),
              style: Theme.of(context).textTheme.titleMedium,
            ),
            Text(context.t(WellnessCommunity.noteRequestHint), style: TextStyle(color: t.text2)),
            if (_support)
              SupportCard(
                onMira: widget.onMira,
                // What the server said, if anything, shows once the card goes.
                onDismiss: () =>
                    _said == null ? Navigator.of(context).pop() : setState(() => _support = false),
              )
            else if (_said case final s?)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: WellnessSpace.md),
                child: Text(context.t(s), key: const ValueKey('note-request-said')),
              )
            else ...[
              TextField(
                key: const ValueKey('note-request-field'),
                controller: _body,
                minLines: 2,
                maxLines: 6,
                decoration: InputDecoration(hintText: context.t(WellnessCommunity.notePlaceholder)),
              ),
              const SizedBox(height: WellnessSpace.sm),
              FilledButton(
                key: const ValueKey('note-request-send'),
                onPressed: !_busy && _body.text.trim().isNotEmpty ? _send : null,
                child: Text(context.t(WellnessCommunity.noteSend)),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

/// The server's reason as it gave it, or [fallback] when it gave none.
Msg _reasonOr(String? reason, Msg fallback) {
  final r = reason?.trim();
  return r == null || r.isEmpty ? fallback : Msg(r, r);
}
