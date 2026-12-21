// Tally (phase 4 of docs/plans/invest-native.md): conversations with her,
// the review inbox where everything she or the daily check proposes waits
// for a yes, and the memories she may read. Every message goes through
// the core's crisis check before it leaves the device: a crisis turn is
// never sent, and the screen shows fixed words and the 9-8-8 route
// instead. A turn that fails is never posted again on its own. A
// conversation opens at its newest message and follows a new reply to its
// start; an answer keeps a readable width, copies, and asks for the rest
// when it stopped too soon; on a computer Enter sends (the Advisor audit,
// 2026-11-30, for every assistant).

import 'dart:convert';

import 'package:dutiva_assistant/dutiva_assistant.dart'
    show AnswerWidth, ConversationFollow, ReplyTools, SendOnEnter;
import 'package:dutiva_bridge/invest.dart';
import 'package:dutiva_design/copy_text.dart';
import 'package:dutiva_design/frame.dart';
import 'package:dutiva_design/markdown.dart';
import 'package:dutiva_design/dutiva_design.dart';
import 'package:dutiva_device_ai/dutiva_device_ai.dart'
    show DeviceAiSetup, DeviceAiWarmUp, DeviceSetupGate;
import 'package:dutiva_l10n/dutiva_l10n.dart';
import 'package:dutiva_l10n/invest.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:material_ui/material_ui.dart';
import 'package:url_launcher/url_launcher.dart';

import 'adaptive.dart';
import 'book.dart';
import 'failures.dart';
import 'memories_screen.dart';
import 'strings.dart';
import 'tally_thinks.dart';
import 'trades_screen.dart' show showWatchForm;

void _say(BuildContext context, String text) =>
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(text)));

void _explain(BuildContext context, Failure f) {
  final msg = switch (f.kind) {
    FailureKind.offline => InvestTally.sendMaybe,
    FailureKind.rejected when f.code == 'no_provider' => InvestTally.sendFailedModel,
    FailureKind.rejected => switch (f.code) {
      'device_unavailable' || 'device_brain' => S.brainDeviceNone,
      'needs_key' => S.errNeedsKey,
      'own_model_unreachable' => S.errOwnUnreachable,
      'own_model_missing' => S.errOwnMissing,
      'thread_on_device' => S.onDeviceReadOnly,
      'not_private' => S.errNotPrivate,
      'bad_address' => S.errBadAddress,
      _ => failureMessage(f),
    },
    _ => failureMessage(f),
  };
  _say(context, context.t(msg));
}

class TallyScreen extends StatelessWidget {
  const TallyScreen({super.key, required this.book});
  final Book book;

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: book,
      builder: (context, _) {
        final t = DutivaTokens.of(context);
        final waiting = book.waiting;
        final v = book.tallyIn(french: context.isFrench);
        final inbox = v?.suggestions.length ?? 0;
        final threads = v?.threads ?? const <TallyThread>[];
        return DutivaPage(
          title: context.t(S.tallyTab),
          floatingActionButton: FloatingActionButton.extended(
            key: const ValueKey('tally-new'),
            onPressed: () => openChat(context, book, null),
            icon: const Icon(LucideIcons.messageCirclePlus),
            label: Text(context.t(InvestTally.newChat)),
          ),
          selectable: false,
          body: RefreshIndicator.adaptive(
            onRefresh: book.sync,
            child: ListView(
              padding: const EdgeInsets.fromLTRB(Space.lg, Space.lg, Space.lg, 96),
              children: [
                Text(context.t(S.tallyIntro), style: TextStyle(color: t.text2)),
                const SizedBox(height: Space.lg),
                Card(
                  clipBehavior: Clip.antiAlias,
                  child: Column(
                    children: [
                      ListTile(
                        key: const ValueKey('tally-inbox'),
                        minTileHeight: 64,
                        leading: Icon(LucideIcons.inbox, color: t.signal),
                        title: Text(context.t(InvestTally.inbox)),
                        subtitle: inbox == 0
                            ? null
                            : Text(
                                context.tf(InvestTally.inboxCount, {'n': '$inbox'}),
                                style: TextStyle(color: t.status('pending')),
                              ),
                        trailing: Icon(LucideIcons.chevronRight, color: t.text3),
                        onTap: () => Navigator.of(context)
                            .push(MaterialPageRoute<void>(builder: (_) => InboxScreen(book: book))),
                      ),
                      const Divider(height: 1),
                      ListTile(
                        key: const ValueKey('tally-brain'),
                        minTileHeight: 64,
                        leading: Icon(LucideIcons.cpu, color: t.signal),
                        title: Text(context.t(S.brainTitle)),
                        subtitle: Text(
                          context.t(switch (book.tallyBrain) {
                            'device' => S.brainDevice,
                            'own' => S.brainOwn,
                            _ => S.brainDutiva,
                          }),
                          style: TextStyle(color: t.text2),
                        ),
                        trailing: Icon(LucideIcons.chevronRight, color: t.text3),
                        onTap: () => Navigator.of(context).push(
                          MaterialPageRoute<void>(builder: (_) => TallyThinksScreen(book: book)),
                        ),
                      ),
                      const Divider(height: 1),
                      ListTile(
                        minTileHeight: 64,
                        leading: Icon(LucideIcons.bookmark, color: t.signal),
                        title: Text(context.t(S.memories)),
                        subtitle: waiting == 0
                            ? null
                            : Text(
                                context.tf(S.memoriesWaitingCount, {'n': '$waiting'}),
                                style: TextStyle(color: t.status('pending')),
                              ),
                        trailing: Icon(LucideIcons.chevronRight, color: t.text3),
                        onTap: () => Navigator.of(
                          context,
                        ).push(MaterialPageRoute<void>(builder: (_) => MemoriesScreen(book: book))),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: Space.lg),
                Text(
                  context.t(InvestTally.conversations),
                  style: TextStyle(fontWeight: FontWeight.w600, color: t.text2),
                ),
                const SizedBox(height: Space.sm),
                if (threads.isEmpty)
                  Text(context.t(InvestTally.emptyChat), style: TextStyle(color: t.text2))
                else
                  Card(
                    clipBehavior: Clip.antiAlias,
                    child: Column(
                      children: [
                        for (final (i, th) in threads.indexed) ...[
                          if (i > 0) const Divider(height: 1),
                          ListTile(
                            key: ValueKey('thread-${th.id}'),
                            leading: Icon(
                              th.onDevice ? LucideIcons.smartphone : LucideIcons.messageCircle,
                              color: t.text2,
                            ),
                            title: Text(
                              th.title.isEmpty ? context.t(InvestTally.untitled) : th.title,
                              maxLines: 2,
                              overflow: TextOverflow.ellipsis,
                            ),
                            subtitle: Text(
                              [
                                formatWhen(th.updatedAt, french: context.isFrench),
                                if (th.onDevice) context.t(S.onDevice),
                                if (th.closed) context.t(InvestTally.closedChat),
                              ].join(' · '),
                              style: TextStyle(color: t.text3),
                            ),
                            onTap: () => openChat(context, book, th.id),
                          ),
                        ],
                      ],
                    ),
                  ),
              ],
            ),
          ),
        );
      },
    );
  }
}

/// A conversation, or a new one when [threadId] is null.
Future<void> openChat(
  BuildContext context,
  Book book,
  String? threadId, {
  String? interview,
  String? opening,
}) => Navigator.of(context).push(
  MaterialPageRoute<void>(
    builder: (_) =>
        ChatScreen(book: book, threadId: threadId, interview: interview, opening: opening),
  ),
);

class ChatScreen extends StatefulWidget {
  const ChatScreen({super.key, required this.book, this.threadId, this.interview, this.opening});
  final Book book;
  final String? threadId;

  /// A new conversation that interviews on this Charter article (`a1` to
  /// `a10`); its clauses wait in the review inbox.
  final String? interview;

  /// Words already in the composer, to send or change.
  final String? opening;

  @override
  State<ChatScreen> createState() => _ChatScreenState();
}

/// A crisis turn kept on the device: the holder's words and the fixed
/// reply, never sent.
typedef _Crisis = ({String text, bool others});

class _ChatScreenState extends State<ChatScreen> {
  late final _text = TextEditingController(text: widget.opening);
  final _follow = ConversationFollow();
  late String? _thread = widget.threadId;
  List<TallyMessage> _messages = const [];
  List<LocalProposal> _proposals = const [];
  final _crises = <_Crisis>[];
  bool _sending = false;

  /// The words being sent, and a device model's reply as it is written.
  String? _asking;
  String _streamed = '';
  bool? _french;

  Book get book => widget.book;

  /// Kept on this device (ADR-0015): no reactions or undo, which are the
  /// server's; deleted here.
  bool get _local {
    final id = _thread;
    return id == null ? book.tallyBrain != 'dutiva' : book.isOnDevice(id);
  }

  /// A device conversation while Tally thinks on Dutiva's server.
  bool get _readOnly => _thread != null && _local && book.tallyBrain == 'dutiva';

  Future<void> _settle(LocalProposal p, {required bool keep}) async {
    try {
      if (keep && p.kind == 'watch') {
        await showWatchForm(
          context,
          book,
          symbol: p.value,
          onSaved: () => book.settleTallyProposal(p, keep: true),
        );
      } else {
        await book.settleTallyProposal(p, keep: keep);
        Feel.commit();
      }
      await _load();
    } on Failure catch (f) {
      if (mounted) _explain(context, f);
    }
  }

  Future<void> _forget() async {
    final id = _thread;
    if (id == null) return;
    await book.forgetTallyThread(id);
    Feel.commit();
    if (mounted) Navigator.of(context).pop();
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final french = context.isFrench;
    if (_french != french) {
      _french = french;
      _load();
    }
  }

  @override
  void dispose() {
    _text.dispose();
    _follow.dispose();
    super.dispose();
  }

  /// Reads the conversation; it opens at its newest message, and a new
  /// reply shows from its start.
  Future<void> _load({bool follow = false, bool reply = false}) async {
    final id = _thread;
    if (id == null) return;
    final first = _messages.isEmpty;
    final list = await book.tallyMessages(id, french: _french ?? false);
    final proposals = book.isOnDevice(id) ? await book.tallyProposals(id) : const <LocalProposal>[];
    if (mounted) {
      setState(() {
        _messages = list;
        _proposals = proposals;
      });
      if (reply) {
        _follow.toNewest();
      } else if (first || follow) {
        _follow.toEnd();
      }
    }
  }

  /// Sends the box's words, or [words] (the way to ask for the rest).
  Future<void> _send([String? words]) async {
    final text = (words ?? _text.text).trim();
    if (text.isEmpty || _sending) return;
    setState(() {
      _sending = true;
      _asking = text;
      _streamed = '';
    });
    _follow.toEnd();
    try {
      final interview = widget.interview;
      final sent = interview != null && _thread == null
          ? await book.tallyInterview(null, text, interview, french: context.isFrench)
          : await book.tallySend(
              _thread,
              text,
              french: context.isFrench,
              onWords: (soFar) {
                if (mounted) setState(() => _streamed = soFar);
              },
            );
      if (words == null) _text.clear();
      if (sent.kind == 'crisis' && sent.threadId == null) {
        Feel.warning();
        setState(() => _crises.add((text: text, others: sent.others)));
        _follow.toEnd();
      } else {
        Feel.commit();
        _thread = sent.threadId ?? _thread;
        await _load(reply: true);
      }
    } on Failure catch (f) {
      // The words stay in the composer; nothing is sent again on its own.
      if (mounted) _explain(context, f);
    } finally {
      if (mounted) {
        setState(() {
          _sending = false;
          _asking = null;
          _streamed = '';
        });
      }
    }
  }

  Future<void> _react(TallyMessage m, String event) async {
    final id = _thread;
    if (id == null) return;
    try {
      await book.tallyReact(id, m.id, event);
      Feel.selection();
      if (mounted) _say(context, context.t(InvestTally.thanks));
    } on Failure catch (f) {
      if (mounted) _explain(context, f);
    }
  }

  Future<void> _undo(TallyMessage m) async {
    final id = _thread;
    if (id == null) return;
    try {
      await book.tallyUndo(id, m.id);
      Feel.commit();
      await _load();
    } on Failure catch (f) {
      if (mounted) _explain(context, f);
    }
  }

  @override
  Widget build(BuildContext context) {
    final t = DutivaTokens.of(context);
    final newest = _messages.lastIndexWhere((m) => m.role != 'user');
    return DutivaPage(
      title: context.t(S.tallyTab),
      bottom: _local
          ? PreferredSize(
              preferredSize: const Size.fromHeight(24),
              child: Padding(
                padding: const EdgeInsets.only(bottom: Space.xs),
                child: Text(context.t(S.onDevice), style: TextStyle(color: t.text2)),
              ),
            )
          : null,
      actions: [
        if (_local && _thread != null)
          IconButton(
            key: const ValueKey('chat-forget'),
            tooltip: context.t(S.forgetConversation),
            onPressed: _forget,
            icon: const Icon(LucideIcons.trash2),
          ),
      ],
      selectable: false,
      body: Column(
        children: [
          Expanded(
            child: ListView(
              key: const ValueKey('chat-list'),
              controller: _follow.scroll,
              padding: const EdgeInsets.all(Space.lg),
              children: [
                // Tally thinks on this device while Dutiva's cloud AI
                // is off: until a model here can answer, the way to
                // get one (ADR-0018, amended).
                DeviceSetupGate(
                  brain: () async => book.tallyBrain,
                  port: DeviceAiSetup(book.deviceAi),
                  assistant: const Msg('Tally', 'Tally'),
                  warmUp: () => book.deviceAi.warmUp(),
                ),
                if (_messages.isEmpty && _crises.isEmpty)
                  Padding(
                    padding: const EdgeInsets.symmetric(vertical: Space.xl),
                    child: Text(
                      context.t(InvestTally.emptyChat),
                      textAlign: TextAlign.center,
                      style: TextStyle(color: t.text2),
                    ),
                  ),
                for (final (i, m) in _messages.indexed) ...[
                  _Bubble(
                    key: i == newest ? _follow.newest : null,
                    message: m,
                    onReact: _local ? null : (e) => _react(m, e),
                    onUndo: _local ? null : () => _undo(m),
                    newest: i == newest,
                    busy: _sending,
                    onContinue: _readOnly
                        ? null
                        : () => _send(context.t(ConversationText.keepGoingAsk)),
                  ),
                  for (final p in _proposals.where((p) => p.messageId == m.id))
                    _ProposalCard(
                      proposal: p,
                      onKeep: () => _settle(p, keep: true),
                      onDismiss: () => _settle(p, keep: false),
                    ),
                ],
                for (final c in _crises) ...[
                  _Bubble.user(text: c.text),
                  CrisisCard(others: c.others, kept: true),
                ],
                if (_sending && _streamed.isNotEmpty) ...[
                  if (_asking case final asked?) _Bubble.user(text: asked),
                  _Bubble.reply(text: _streamed),
                ] else if (_sending)
                  Padding(
                    padding: const EdgeInsets.all(Space.md),
                    child: Row(
                      children: [
                        const SizedBox.square(
                          dimension: 16,
                          child: CircularProgressIndicator.adaptive(strokeWidth: 2),
                        ),
                        const SizedBox(width: Space.sm),
                        Text(context.t(InvestTally.thinking), style: TextStyle(color: t.text2)),
                      ],
                    ),
                  ),
              ],
            ),
          ),
          const Divider(height: 1),
          if (_readOnly)
            Padding(
              padding: const EdgeInsets.all(Space.lg),
              child: Text(
                context.t(S.onDeviceReadOnly),
                key: const ValueKey('chat-read-only'),
                style: TextStyle(color: t.text2),
              ),
            )
          else
            Padding(
              padding: const EdgeInsets.all(Space.sm),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  Expanded(
                    child: SendOnEnter(
                      controller: _text,
                      enabled: !_sending,
                      onSend: _send,
                      child: TextField(
                        key: const ValueKey('chat-input'),
                        controller: _text,
                        minLines: 1,
                        maxLines: 5,
                        textInputAction: TextInputAction.newline,
                        decoration: InputDecoration(
                          hintText: onComputer
                              ? '${context.t(InvestTally.placeholder)} · ${context.t(ConversationText.enterSends)}'
                              : context.t(InvestTally.placeholder),
                          border: const OutlineInputBorder(),
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(width: Space.sm),
                  IconButton.filled(
                    key: const ValueKey('chat-send'),
                    tooltip: context.t(InvestTally.send),
                    onPressed: _sending ? null : _send,
                    icon: const Icon(LucideIcons.send),
                  ),
                ],
              ),
            ),
        ],
      ),
    );
  }
}

/// Something a local Tally proposed (ADR-0015): nothing applies until
/// the holder keeps it.
class _ProposalCard extends StatelessWidget {
  const _ProposalCard({required this.proposal, required this.onKeep, required this.onDismiss});
  final LocalProposal proposal;
  final VoidCallback onKeep;
  final VoidCallback onDismiss;

  @override
  Widget build(BuildContext context) {
    final t = DutivaTokens.of(context);
    final p = proposal;
    final watch = p.kind == 'watch';
    final words = context.tf(watch ? S.proposalWatch : S.proposalMemory, {'value': p.value});
    return Padding(
      padding: const EdgeInsets.only(bottom: Space.md),
      child: Card(
        key: ValueKey('proposal-${p.messageId}-${p.index}'),
        child: Padding(
          padding: const EdgeInsets.all(Space.md),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Icon(watch ? LucideIcons.eye : LucideIcons.bookmark, size: 18, color: t.signal),
                  const SizedBox(width: Space.sm),
                  Expanded(child: Text(words)),
                ],
              ),
              const SizedBox(height: Space.sm),
              if (p.state == 'open')
                Wrap(
                  spacing: Space.sm,
                  children: [
                    FilledButton.tonal(
                      key: ValueKey('proposal-keep-${p.index}'),
                      onPressed: onKeep,
                      child: Text(context.t(watch ? S.proposalAdd : S.proposalKeep)),
                    ),
                    TextButton(
                      key: ValueKey('proposal-dismiss-${p.index}'),
                      onPressed: onDismiss,
                      child: Text(context.t(S.proposalDismiss)),
                    ),
                  ],
                )
              else
                Text(
                  context.t(p.state == 'kept' ? S.proposalKept : S.proposalDismissed),
                  style: TextStyle(color: t.text3),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

class _Bubble extends StatelessWidget {
  const _Bubble({
    super.key,
    required TallyMessage this.message,
    this.onReact,
    this.onUndo,
    this.newest = false,
    this.busy = false,
    this.onContinue,
  }) : text = null,
       fromTally = false;
  const _Bubble.user({required this.text})
    : message = null,
      onReact = null,
      onUndo = null,
      fromTally = false,
      newest = false,
      busy = false,
      onContinue = null;

  /// Tally's words as a model on this device writes them.
  const _Bubble.reply({required this.text})
    : message = null,
      onReact = null,
      onUndo = null,
      fromTally = true,
      newest = false,
      busy = false,
      onContinue = null;

  final TallyMessage? message;
  final String? text;
  final ValueChanged<String>? onReact;
  final VoidCallback? onUndo;
  final bool fromTally;

  /// The newest of Tally's answers: if it stopped too soon, [onContinue]
  /// asks for the rest.
  final bool newest;
  final bool busy;
  final VoidCallback? onContinue;

  @override
  Widget build(BuildContext context) {
    final t = DutivaTokens.of(context);
    final m = message;
    final mine = m == null ? !fromTally : m.role == 'user';
    final words = m?.text ?? text ?? '';
    final bubble = Container(
      padding: const EdgeInsets.symmetric(horizontal: Space.md, vertical: Space.sm),
      decoration: BoxDecoration(
        color: mine ? t.signalSoft : t.raised,
        borderRadius: BorderRadius.circular(Radii.panel),
      ),
      child: mine ? CopyableText(words) : MarkdownText(words, onLink: launchUrl),
    );
    return Padding(
      padding: const EdgeInsets.only(bottom: Space.md),
      child: AnswerWidth(
        mine: mine,
        child: Column(
          crossAxisAlignment: mine ? CrossAxisAlignment.end : CrossAxisAlignment.start,
          children: [
            bubble,
            if (m != null && m.crisis) const CrisisCard(others: false),
            if (m != null && !mine) ...[
              for (final w in m.warnings)
                Padding(
                  padding: const EdgeInsets.only(top: Space.xs),
                  child: Text(
                    context.t(investWarningMessage(w)),
                    style: TextStyle(color: t.warn, fontSize: TypeScale.bodySmall),
                  ),
                ),
              ReplyTools(
                text: words,
                newest: newest && !m.crisis,
                enabled: !busy,
                onContinue: onContinue,
                beside: [
                  if (m.proposed > 0)
                    Tooltip(
                      message: context.t(InvestTally.proposedHint),
                      child: Chip(label: Text('${m.proposed} ${context.t(InvestTally.proposed)}')),
                    ),
                  if (m.undone)
                    Text(context.t(InvestTally.undone), style: TextStyle(color: t.text3))
                  else if (m.canUndo)
                    TextButton(
                      key: ValueKey('undo-${m.id}'),
                      onPressed: onUndo,
                      child: Text(context.t(InvestTally.undo)),
                    ),
                  if (!m.crisis && onReact != null)
                    PopupMenuButton<String>(
                      key: ValueKey('react-${m.id}'),
                      tooltip: context.t(InvestTally.helpful),
                      icon: Icon(
                        m.feedback == 'up'
                            ? LucideIcons.thumbsUp
                            : m.feedback == 'down'
                            ? LucideIcons.thumbsDown
                            : LucideIcons.ellipsis,
                        size: 18,
                        color: t.text3,
                      ),
                      onSelected: onReact,
                      itemBuilder: (_) => [
                        for (final (e, label) in [
                          ('helpful', InvestTally.helpful),
                          ('incorrect', InvestTally.incorrect),
                          ('unclear', InvestTally.unclear),
                          ('risky', InvestTally.risky),
                        ])
                          PopupMenuItem(value: e, child: Text(context.t(label))),
                      ],
                    ),
                ],
              ),
            ],
          ],
        ),
      ),
    );
  }
}

/// The fixed words and the route for a crisis turn: 9-8-8 for the
/// holder, 911 first when someone else could be hurt. [kept]: the message
/// stayed on the device.
class CrisisCard extends StatelessWidget {
  const CrisisCard({super.key, required this.others, this.kept = false});
  final bool others;
  final bool kept;

  @override
  Widget build(BuildContext context) {
    final t = DutivaTokens.of(context);
    return Card(
      key: const ValueKey('crisis-card'),
      margin: const EdgeInsets.only(top: Space.sm, bottom: Space.md),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(Radii.panel),
        side: BorderSide(color: t.warn),
      ),
      child: Padding(
        padding: const EdgeInsets.all(Space.lg),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (kept) ...[
              Text(context.t(InvestTally.crisisLead)),
              const SizedBox(height: Space.sm),
            ],
            Text(
              context.t(others ? InvestTally.crisisOthers : InvestTally.crisisSelf),
              style: const TextStyle(fontWeight: FontWeight.w600),
            ),
            const SizedBox(height: Space.md),
            Wrap(
              spacing: Space.sm,
              runSpacing: Space.sm,
              children: [
                if (others)
                  FilledButton.icon(
                    onPressed: () => launchUrl(Uri(scheme: 'tel', path: '911')),
                    icon: const Icon(LucideIcons.phone, size: 18),
                    label: Text(context.t(InvestTally.call911)),
                  ),
                FilledButton.icon(
                  key: const ValueKey('crisis-call'),
                  onPressed: () => launchUrl(Uri(scheme: 'tel', path: '988')),
                  icon: const Icon(LucideIcons.phone, size: 18),
                  label: Text(context.t(InvestTally.call988)),
                ),
                OutlinedButton.icon(
                  onPressed: () => launchUrl(Uri(scheme: 'sms', path: '988')),
                  icon: const Icon(LucideIcons.messageSquare, size: 18),
                  label: Text(context.t(InvestTally.text988)),
                ),
                if (!others)
                  OutlinedButton.icon(
                    onPressed: () => launchUrl(Uri(scheme: 'tel', path: '911')),
                    icon: const Icon(LucideIcons.phone, size: 18),
                    label: Text(context.t(InvestTally.call911)),
                  ),
              ],
            ),
            if (kept) ...[
              const SizedBox(height: Space.md),
              Text(context.t(InvestTally.crisisAfter)),
              const SizedBox(height: Space.xs),
              Text(
                context.t(InvestTally.crisisNotSent),
                style: TextStyle(color: t.text3, fontSize: TypeScale.bodySmall),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

class _IdeaDetails extends StatelessWidget {
  const _IdeaDetails({required this.payload});
  final String payload;

  @override
  Widget build(BuildContext context) {
    final t = DutivaTokens.of(context);
    final decoded = () {
      try {
        return jsonDecode(payload);
      } on FormatException {
        return null;
      }
    }();
    if (decoded is! Map) return const SizedBox.shrink();
    final french = context.isFrench;
    String localized(String en, String fr) {
      final frValue = decoded[fr];
      final enValue = decoded[en];
      if (french && frValue is String && frValue.trim().isNotEmpty) return frValue;
      return enValue is String ? enValue : '';
    }

    final body = localized('case', 'caseFr');
    final wrong = localized('proveWrong', 'proveWrongFr');
    final sources = decoded['sources'] is List ? decoded['sources'] as List : const [];
    final bodyStyle = TextStyle(color: t.text2, fontSize: TypeScale.bodySmall, height: 1.35);
    final label = TextStyle(color: t.text3, fontSize: TypeScale.label);
    void Function()? linkFor(Object? value) {
      if (value is! String) return null;
      final uri = Uri.tryParse(value);
      if (uri == null || !(uri.isScheme('http') || uri.isScheme('https'))) return null;
      return () => launchUrl(uri);
    }

    return Padding(
      padding: const EdgeInsets.only(top: Space.sm),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (body.isNotEmpty) Text(body, style: bodyStyle),
          if (wrong.isNotEmpty) ...[
            const SizedBox(height: Space.sm),
            Text(context.t(InvestCallCopy.ideaProveWrong), style: label),
            Text(wrong, style: bodyStyle),
          ],
          if (sources.isNotEmpty) ...[
            const SizedBox(height: Space.sm),
            Text(context.t(InvestCallCopy.ideaSources), style: label),
            for (final source in sources.take(3))
              if (source is Map && source['title'] is String)
                Padding(
                  padding: const EdgeInsets.only(top: 2),
                  child: InkWell(
                    onTap: linkFor(source['url']),
                    child: Text(
                      source['title'] as String,
                      style: bodyStyle.copyWith(color: t.signal),
                    ),
                  ),
                ),
          ],
        ],
      ),
    );
  }
}

class _ExtractionDetails extends StatelessWidget {
  const _ExtractionDetails({required this.payload});
  final String payload;

  @override
  Widget build(BuildContext context) {
    final t = DutivaTokens.of(context);
    final decoded = () {
      try {
        return jsonDecode(payload);
      } on FormatException {
        return null;
      }
    }();
    if (decoded is! Map || decoded['positions'] is! List) return const SizedBox.shrink();
    final rows = (decoded['positions'] as List).whereType<Map>().toList();
    final style = TextStyle(color: t.text2, fontSize: TypeScale.bodySmall, height: 1.35);
    String line(Map row) {
      final symbol = row['symbol']?.toString() ?? '';
      final quantity = row['quantity']?.toString() ?? '';
      final cost = row['avgCost']?.toString() ?? '';
      final currency = row['currency']?.toString() ?? '';
      if (cost.isEmpty) {
        return context.tf(InvestTally.extractionRowNoCost, {
          'symbol': symbol,
          'quantity': quantity,
        });
      }
      var shownCost = cost;
      if (currency.length == 3) {
        try {
          shownCost = formatMoney(cost, currency, french: context.isFrench);
        } on FormatException {
          // A malformed stored card still renders its raw digits; it must not
          // take the review inbox down.
        } on ArgumentError {
          // An unknown currency code is malformed card data, not a crash.
        }
      }
      return context.tf(InvestTally.extractionRowCost, {
        'symbol': symbol,
        'quantity': quantity,
        'cost': shownCost,
      });
    }

    return Padding(
      padding: const EdgeInsets.only(top: Space.sm),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          for (final row in rows.take(6)) Text(line(row), style: style),
          if (rows.length > 6)
            Text(context.tf(InvestTally.extractionMore, {'n': '${rows.length - 6}'}), style: style),
        ],
      ),
    );
  }
}

/// The review inbox: everything Tally or the daily check proposed,
/// waiting for a yes. Nothing applies until the holder accepts it.
class InboxScreen extends StatelessWidget {
  const InboxScreen({super.key, required this.book});
  final Book book;

  Future<void> _do(BuildContext context, Future<void> Function() call, Msg done) async {
    try {
      await call();
      Feel.commit();
      if (context.mounted) _say(context, context.t(done));
    } on Failure catch (f) {
      if (context.mounted) _explain(context, f);
    }
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: book,
      builder: (context, _) {
        final t = DutivaTokens.of(context);
        final list = book.tallyIn(french: context.isFrench)?.suggestions ?? const [];
        return DutivaPage(
          title: context.t(InvestTally.inbox),
          padding: const EdgeInsets.all(Space.lg),
          children: [
            Text(context.t(InvestTally.proposedHint), style: TextStyle(color: t.text2)),
            const SizedBox(height: Space.md),
            if (list.isEmpty)
              Text(context.t(InvestTally.inboxEmpty), style: TextStyle(color: t.text2)),
            for (final s in list)
              Dismissible(
                key: ValueKey('suggestion-${s.id}'),
                direction: DismissDirection.endToStart,
                background: Container(
                  alignment: AlignmentDirectional.centerEnd,
                  padding: const EdgeInsets.symmetric(horizontal: Space.lg),
                  child: Icon(LucideIcons.x, color: t.text2),
                ),
                onDismissed: (_) =>
                    _do(context, () => book.dismissSuggestion(s.id), InvestTally.dismissed),
                child: Card(
                  margin: const EdgeInsets.only(bottom: Space.md),
                  child: Padding(
                    padding: const EdgeInsets.all(Space.lg),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          context.t(InvestTally.kinds[s.kind] ?? Msg(s.kind, s.kind)),
                          style: TextStyle(color: t.signal, fontSize: TypeScale.label),
                        ),
                        const SizedBox(height: Space.xs),
                        Text(s.title, style: const TextStyle(fontWeight: FontWeight.w600)),
                        if (s.kind == 'idea') _IdeaDetails(payload: s.payload),
                        if (s.kind == 'extraction') _ExtractionDetails(payload: s.payload),
                        const SizedBox(height: Space.md),
                        Wrap(
                          spacing: Space.sm,
                          children: [
                            FilledButton(
                              key: ValueKey('accept-${s.id}'),
                              onPressed: () => _do(
                                context,
                                () => book.acceptSuggestion(s.id),
                                InvestTally.accepted,
                              ),
                              child: Text(context.t(InvestTally.accept)),
                            ),
                            TextButton(
                              key: ValueKey('dismiss-${s.id}'),
                              onPressed: () => _do(
                                context,
                                () => book.dismissSuggestion(s.id),
                                InvestTally.dismissed,
                              ),
                              child: Text(context.t(InvestTally.dismiss)),
                            ),
                          ],
                        ),
                      ],
                    ),
                  ),
                ),
              ),
          ],
        );
      },
    );
  }
}
