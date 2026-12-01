// Helm (ADR-0023, decision 5; ADR-0018): his conversations and a
// conversation, the proposals waiting on Home, and his help in the forms.
// The core builds every turn and files every reply; the app only runs a
// turn on this device's model when he thinks here. A crisis message reaches
// no model anywhere: the core gives Ops's fixed reply, and the card offers
// 988 (and 911 first when someone else is in danger).
//
// Each action of a turn comes back typed, and shows as what it is: a draft
// (it waits for the person, with an undo), a proposal (it runs only on the
// person's Confirm, right there), or a refusal, in words.
//
// Helm opens from the button at the top of every page rather than a sixth
// tab: a phone's bottom bar holds five destinations (AGENTS.md rule 8).
//
// A conversation opens at its newest message and follows a new reply to
// its start; an answer keeps a readable width, copies, and asks for the
// rest when it stopped too soon; on a computer Enter sends (the Advisor
// audit, 2026-11-30, for every assistant).

import 'package:dutiva_assistant/dutiva_assistant.dart'
    show AnswerWidth, ConversationFollow, ReplyTools, SendOnEnter;
import 'package:dutiva_design/frame.dart';
import 'package:dutiva_design/markdown.dart';
import 'package:dutiva_design/dutiva_design.dart';
import 'package:dutiva_device_ai/dutiva_device_ai.dart' show DeviceSetupGate;
import 'package:dutiva_l10n/dutiva_l10n.dart';
import 'package:dutiva_l10n/ops.dart';
import 'package:file_selector/file_selector.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:material_ui/material_ui.dart';

import 'core_port.dart';
import 'device_model.dart';
import 'helm_settings.dart';
import 'local_core.dart' show testingBuildCode;
import 'records.dart' show DocumentForm;
import 'relationships.dart' show CommsDraftForm;
import 'ui.dart';
import 'work.dart' show PlanForm;
import 'workspace.dart';

/// Sends one message where Helm thinks. Returns the core's reply, or throws
/// its [Failure]; a device with no model throws `rejected`/`no_device_model`.
Future<OpsHelmReply> askHelm(
  CorePort core,
  DeviceModels models, {
  required String? threadId,
  required String text,
  required String lang,
  List<OpsAttachment> files = const [],
}) async {
  final brain = await core.helmBrain();
  if (brain != 'device') return core.helmSend(threadId, text, lang, files);
  final turn = await core.helmLocalTurn(threadId, text, lang, files);
  if (turn.kind == 'crisis') {
    return OpsHelmReply(
      kind: 'crisis',
      reply: turn.crisisReply ?? '',
      others: turn.others,
      outcomes: const [],
      sources: const [],
      suggests: const [],
    );
  }
  final engine = await models.ready();
  if (engine == null) throw const Failure(kind: FailureKind.rejected, code: 'no_device_model');
  final answer = await engine.answer(turn.lines, lang: lang);
  return core.helmLocalAnswer(threadId, text, answer, [for (final f in files) f.name]);
}

/// The system's file picker, for what Helm reads: images and text files.
Future<List<OpsAttachment>> pickHelmFiles() async {
  const group = XTypeGroup(
    label: 'files',
    extensions: ['png', 'jpg', 'jpeg', 'webp', 'gif', 'txt', 'md', 'csv'],
    mimeTypes: [
      'image/png',
      'image/jpeg',
      'image/webp',
      'image/gif',
      'text/plain',
      'text/markdown',
      'text/csv',
    ],
    uniformTypeIdentifiers: [
      'public.png',
      'public.jpeg',
      'org.webmproject.webp',
      'com.compuserve.gif',
      'public.plain-text',
      'net.daringfireball.markdown',
      'public.comma-separated-values-text',
    ],
  );
  final files = await openFiles(acceptedTypeGroups: const [group]);
  return [for (final f in files) OpsAttachment(name: f.name, bytes: await f.readAsBytes())];
}

/// The picker the conversation uses; a test swaps it.
@visibleForTesting
Future<List<OpsAttachment>> Function() helmFilePicker = pickHelmFiles;

/// What went wrong with Helm, in words.
Msg helmTrouble(Failure f) => switch ((f.kind, f.code)) {
  (_, testingBuildCode) => OpsCommon.testingUnavailable,
  (FailureKind.offline, _) => OpsHelm.errOffline,
  (FailureKind.invalidOps, _) => failureWords(f),
  (_, 'no_device_model') => OpsHelm.errNoDeviceModel,
  (_, 'message_too_long') => OpsHelm.errTooLong,
  (_, 'ai_usage_limit' || 'rate_limited') => OpsHelm.errLimit,
  (_, 'no_route' || 'no_key' || 'usage_unavailable' || 'route_lookup') => OpsHelm.errNotReady,
  (_, 'own_model_unreachable' || 'needs_key' || 'own_model_missing') => OpsHelm.errOwn,
  (_, 'not_undoable') => OpsHelm.errUndo,
  (_, 'image_not_supported') => OpsHelm.errNoImage,
  (_, 'not_pending') => OpsHelm.errPending,
  (_, 'not_in_tier' || 'not_allowed' || 'forbidden') => OpsHelm.errTier,
  (_, 'attach_too_many') => OpsHelmHelp.attachTooMany,
  (_, 'attach_too_large' || 'attach_too_much_text') => OpsHelmHelp.attachTooLarge,
  (_, 'attach_unsupported') => OpsHelmHelp.attachUnsupported,
  (_, 'image_dutiva_only') => OpsHelmHelp.attachImageDutiva,
  _ => OpsHelm.errGeneric,
};

/// Why an action was refused or failed, in words.
String _why(BuildContext context, String? code) {
  if (code == null) return context.t(OpsHelm.otherReason);
  final refusal = OpsHelm.refusals[code];
  if (refusal != null) return context.t(refusal);
  final rule = OpsRules.codes[code];
  return rule == null ? context.t(OpsHelm.otherReason) : context.t(rule);
}

/// The button at the top of every page that opens Helm.
class HelmButton extends StatelessWidget {
  const HelmButton({super.key, required this.workspace});
  final Workspace workspace;

  @override
  Widget build(BuildContext context) => IconButton(
    key: const ValueKey('open-helm'),
    tooltip: context.t(OpsHelm.ask),
    icon: const Icon(LucideIcons.shipWheel),
    onPressed: () => open(context, HelmScreen(workspace: workspace)),
  );
}

/// Helm's conversations.
class HelmScreen extends StatefulWidget {
  const HelmScreen({super.key, required this.workspace});
  final Workspace workspace;

  @override
  State<HelmScreen> createState() => _HelmScreenState();
}

class _HelmScreenState extends State<HelmScreen> {
  List<OpsHelmThread> _threads = const [];

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final core = widget.workspace.core;
    final t = await core.helmThreads();
    if (mounted) setState(() => _threads = t);
    // The server's list, when it can be read; the device's copy otherwise.
    if (await core.helmBrain() != 'dutiva') return;
    try {
      final fresh = await core.helmRefreshThreads();
      if (mounted) setState(() => _threads = fresh);
    } on Failure {
      // Offline: the conversations as last read.
    }
  }

  Future<void> _open(String? threadId) async {
    await open(context, ConversationScreen(workspace: widget.workspace, threadId: threadId));
    final t = await widget.workspace.core.helmThreads();
    if (mounted) setState(() => _threads = t);
  }

  @override
  Widget build(BuildContext context) {
    final fr = context.isFrench;
    return OpsScreen(
      title: context.t(OpsHelm.name),
      actions: [
        IconButton(
          key: const ValueKey('helm-settings'),
          tooltip: context.t(OpsHelm.thinksTitle),
          icon: const Icon(LucideIcons.cpu),
          onPressed: () => open(
            context,
            HelmSettings(core: widget.workspace.core, models: widget.workspace.models),
          ),
        ),
      ],
      children: [
        Quiet(context.t(OpsHelm.intro)),
        const SizedBox(height: Space.md),
        Align(
          alignment: AlignmentDirectional.centerStart,
          child: FilledButton.icon(
            key: const ValueKey('helm-new'),
            icon: const Icon(LucideIcons.messageSquarePlus),
            onPressed: () => _open(null),
            label: Text(context.t(OpsHelm.newConversation)),
          ),
        ),
        const SizedBox(height: Space.lg),
        OpsCard(
          title: context.t(OpsHelm.conversations),
          children: [
            if (_threads.isEmpty) Quiet(context.t(OpsHelm.noConversations)),
            for (final t in _threads)
              RecordTile(
                key: ValueKey('thread-${t.id}'),
                title: t.title.isEmpty ? context.t(OpsHelm.defaultThread) : t.title,
                subtitle: [
                  if (t.updatedAt != null) formatWhen(t.updatedAt!, french: fr),
                  if (t.local) context.t(OpsHelm.onDevice),
                ].join(' · '),
                onTap: () => _open(t.id),
              ),
          ],
        ),
      ],
    );
  }
}

/// One conversation with Helm.
class ConversationScreen extends StatefulWidget {
  const ConversationScreen({super.key, required this.workspace, this.threadId});
  final Workspace workspace;
  final String? threadId;

  @override
  State<ConversationScreen> createState() => _ConversationScreenState();
}

class _ConversationScreenState extends State<ConversationScreen> {
  late String? _thread = widget.threadId;
  List<OpsHelmMessage> _messages = const [];
  List<String> _suggests = const [];
  OpsHelmReply? _crisis;
  final _text = TextEditingController();
  final _follow = ConversationFollow();
  List<OpsAttachment> _files = const [];
  bool _busy = false;
  Msg? _error;

  CorePort get _core => widget.workspace.core;

  bool get _local => _thread?.startsWith('local-') ?? false;

  @override
  void initState() {
    super.initState();
    _load(fromServer: true);
  }

  @override
  void dispose() {
    _text.dispose();
    _follow.dispose();
    super.dispose();
  }

  /// Reads the conversation: it opens at its newest message, and a new
  /// reply shows from its start.
  Future<void> _load({bool fromServer = false, bool reply = false}) async {
    final t = _thread;
    if (t == null) return;
    final m = await _core.helmMessages(t);
    if (!mounted) return;
    setState(() => _messages = m);
    reply ? _follow.toNewest() : _follow.toEnd();
    if (!fromServer || _local) return;
    try {
      final fresh = await _core.helmHistory(t);
      if (mounted) setState(() => _messages = fresh);
    } on Failure {
      // Offline: the conversation as last read.
    }
  }

  Future<void> _attach() async {
    final picked = await helmFilePicker();
    if (picked.isEmpty || !mounted) return;
    setState(() {
      _files = [..._files, ...picked];
      _error = _files.length > 4 ? OpsHelmHelp.attachTooMany : null;
    });
  }

  String get _lang => context.isFrench ? 'fr' : 'en';

  Future<void> _after(OpsHelmReply r) async {
    if (r.kind == 'crisis') {
      setState(() => _crisis = r);
      return;
    }
    Feel.commit();
    _thread = r.threadId ?? _thread;
    _suggests = r.suggests;
    await _load(reply: true);
    // A draft or a proposal shows on its own surface at once.
    if (r.outcomes.isNotEmpty) await widget.workspace.changed();
  }

  Future<void> _run(Future<void> Function() act) async {
    setState(() {
      _busy = true;
      _error = null;
      _crisis = null;
    });
    _follow.toEnd();
    try {
      await act();
    } on Failure catch (f) {
      if (mounted) setState(() => _error = helmTrouble(f));
      _follow.toEnd();
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _send([String? said]) async {
    final text = (said ?? _text.text).trim();
    final files = said == null ? _files : const <OpsAttachment>[];
    if (text.isEmpty && files.isEmpty || _busy) return;
    await _run(() async {
      final r = await askHelm(
        _core,
        widget.workspace.models,
        threadId: _thread,
        text: text,
        lang: _lang,
        files: files,
      );
      // Words sent from elsewhere (a suggestion, Continue) leave the box
      // and its files as they were.
      if (said == null) {
        _text.clear();
        _files = const [];
      }
      await _after(r);
    });
  }

  Future<void> _again() async {
    final t = _thread;
    if (t == null) return;
    await _run(() async => _after(await _core.helmRegenerate(t, _lang)));
  }

  Future<void> _undo(OpsHelmMessage m) async {
    final t = _thread;
    final id = m.messageId;
    if (t == null || id == null) return;
    await _run(() async {
      await _core.helmUndo(t, id);
      Feel.commit();
      await _load();
      await widget.workspace.changed();
    });
  }

  Future<void> _rate(OpsHelmMessage m, int rating) async {
    final t = _thread;
    final id = m.messageId;
    if (t == null || id == null) return;
    await _run(() async {
      await _core.helmFeedback(t, id, m.feedback == rating ? 0 : rating);
      Feel.selection();
      await _load();
    });
  }

  Future<void> _settle(OpsHelmOutcome o, {required bool confirmIt}) async {
    final id = o.proposalId;
    if (id == null) return;
    if (confirmIt &&
        !await confirm(
          context,
          title: context.t(OpsHelm.confirmAsk),
          body: '${inLang(context, o.summaryEn, o.summaryFr)}\n\n${context.t(OpsHelm.confirmBody)}',
          action: OpsHelm.confirm,
          key: 'helm-confirm',
        )) {
      return;
    }
    await _run(() async {
      final s = confirmIt ? await _core.helmConfirm(id) : await _core.helmDismiss(id);
      Feel.commit();
      if (s.status == 'failed' && mounted) {
        setState(
          () => _error = Msg(
            OpsHelm.failed.en.replaceAll('{why}', _whyIn(s.error, french: false)),
            OpsHelm.failed.fr.replaceAll('{why}', _whyIn(s.error, french: true)),
          ),
        );
      }
      await widget.workspace.changed();
      await _load();
    });
  }

  Future<void> _rename() async {
    final t = _thread;
    if (t == null) return;
    final title = await showAdaptiveDialog<String>(
      context: context,
      builder: (_) => const _RenameDialog(),
    );
    if (title == null || title.trim().isEmpty) return;
    await _run(() => _core.helmRenameThread(t, title));
  }

  Future<void> _clear() async {
    final t = _thread;
    if (t == null) return;
    if (!await confirm(
      context,
      title: context.t(OpsHelm.clearAsk),
      body: context.t(OpsHelm.cannotUndo),
      action: OpsHelm.clear,
      key: 'helm-clear',
    )) {
      return;
    }
    await _run(() async {
      await _core.helmClearThread(t);
      _suggests = const [];
      await _load();
    });
  }

  Future<void> _delete() async {
    final t = _thread;
    if (t == null) return;
    final navigator = Navigator.of(context);
    if (!await confirm(
      context,
      title: context.t(OpsHelm.deleteAsk),
      body: context.t(OpsHelm.cannotUndo),
      action: OpsHelm.delete,
      key: 'helm-delete',
    )) {
      return;
    }
    await _run(() async {
      await _core.helmDeleteThread(t);
      navigator.pop();
    });
  }

  Future<void> _memories() async {
    final t = _thread;
    if (t == null) return;
    await _run(() async {
      final found = await _core.helmReviewMemories(t, _lang);
      if (mounted) await open(context, MemoriesScreen(workspace: widget.workspace, found: found));
    });
  }

  @override
  Widget build(BuildContext context) {
    final tk = DutivaTokens.of(context);
    final lastHelm = _messages.lastIndexWhere((m) => m.role == 'assistant');
    return DutivaPage(
      title: context.t(OpsHelm.name),
      actions: [
        if (_thread != null)
          PopupMenuButton<String>(
            key: const ValueKey('helm-menu'),
            tooltip: context.t(OpsHelm.more),
            onSelected: (v) => switch (v) {
              'rename' => _rename(),
              'clear' => _clear(),
              'memories' => _memories(),
              _ => _delete(),
            },
            itemBuilder: (c) => [
              PopupMenuItem(
                key: const ValueKey('helm-rename'),
                value: 'rename',
                child: Text(c.t(OpsHelm.rename)),
              ),
              if (!_local && (widget.workspace.active?.role ?? 'viewer') != 'viewer')
                PopupMenuItem(
                  key: const ValueKey('helm-memories'),
                  value: 'memories',
                  child: Text(c.t(OpsHelm.reviewMemories)),
                ),
              PopupMenuItem(
                key: const ValueKey('helm-clear-item'),
                value: 'clear',
                child: Text(c.t(OpsHelm.clear)),
              ),
              PopupMenuItem(
                key: const ValueKey('helm-delete-item'),
                value: 'delete',
                child: Text(c.t(OpsHelm.delete)),
              ),
            ],
          ),
      ],
      selectable: false,
      body: Column(
        children: [
          Expanded(
            child: ListView(
              controller: _follow.scroll,
              keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
              padding: const EdgeInsets.all(Space.lg),
              children: [
                DeviceSetupGate(
                  brain: widget.workspace.core.helmBrain,
                  port: widget.workspace.models,
                  assistant: const Msg('Helm', 'Helm'),
                  warmUp: warmUpOf(widget.workspace.models),
                ),
                if (_messages.isEmpty && _crisis == null) Quiet(context.t(OpsHelm.intro)),
                for (final (i, m) in _messages.indexed)
                  _Bubble(
                    key: i == lastHelm ? _follow.newest : null,
                    message: m,
                    last: i == lastHelm,
                    onContinue: () => _send(context.t(ConversationText.keepGoingAsk)),
                    local: _local,
                    busy: _busy,
                    onUndo: _undo,
                    onRate: _rate,
                    onAgain: _again,
                    onSettle: _settle,
                  ),
                if (_crisis case final c?) CrisisCard(reply: c.reply, others: c.others),
                if (_busy) Quiet(context.t(OpsHelm.thinking)),
                if (_error != null) FormError(context.t(_error!)),
                if (_suggests.isNotEmpty && !_busy)
                  Wrap(
                    spacing: Space.sm,
                    runSpacing: Space.sm,
                    children: [
                      for (final s in _suggests)
                        ActionChip(label: Text(s), onPressed: () => _send(s)),
                    ],
                  ),
              ],
            ),
          ),
          if (_files.isNotEmpty)
            Padding(
              padding: const EdgeInsets.fromLTRB(Space.lg, Space.sm, Space.lg, 0),
              child: Wrap(
                spacing: Space.sm,
                runSpacing: Space.xs,
                children: [
                  for (final (i, f) in _files.indexed)
                    InputChip(
                      key: ValueKey('file-${f.name}'),
                      label: Text(f.name),
                      deleteButtonTooltipMessage: context.tf(OpsHelmHelp.removeFile, {
                        'name': f.name,
                      }),
                      onDeleted: () => setState(() => _files = [..._files]..removeAt(i)),
                    ),
                ],
              ),
            ),
          Container(
            decoration: BoxDecoration(
              border: Border(top: BorderSide(color: tk.line)),
            ),
            padding: const EdgeInsets.fromLTRB(Space.lg, Space.sm, Space.sm, Space.sm),
            child: Row(
              children: [
                IconButton(
                  key: const ValueKey('helm-attach'),
                  tooltip: '${context.t(OpsHelmHelp.attach)}. ${context.t(OpsHelmHelp.attachHint)}',
                  icon: const Icon(LucideIcons.paperclip),
                  onPressed: _busy ? null : _attach,
                ),
                Expanded(
                  child: SendOnEnter(
                    controller: _text,
                    enabled: !_busy,
                    onSend: _send,
                    child: TextField(
                      key: const ValueKey('helm-text'),
                      controller: _text,
                      minLines: 1,
                      maxLines: 5,
                      textInputAction: TextInputAction.newline,
                      decoration: InputDecoration(
                        hintText: onComputer
                            ? '${context.t(OpsHelm.askHint)} · ${context.t(ConversationText.enterSends)}'
                            : context.t(OpsHelm.askHint),
                      ),
                    ),
                  ),
                ),
                IconButton(
                  key: const ValueKey('helm-send'),
                  tooltip: context.t(OpsHelm.send),
                  icon: const Icon(LucideIcons.sendHorizontal),
                  onPressed: _busy ? null : _send,
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// A conversation's new name; the dialog owns its field.
class _RenameDialog extends StatefulWidget {
  const _RenameDialog();

  @override
  State<_RenameDialog> createState() => _RenameDialogState();
}

class _RenameDialogState extends State<_RenameDialog> {
  final _c = TextEditingController();

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AlertDialog.adaptive(
    title: Text(context.t(OpsHelm.rename)),
    content: Material(
      type: MaterialType.transparency,
      child: TextField(
        key: const ValueKey('helm-rename-field'),
        controller: _c,
        autofocus: true,
        decoration: InputDecoration(labelText: context.t(OpsHelm.renameLabel)),
      ),
    ),
    actions: [
      TextButton(
        onPressed: () => Navigator.of(context).pop(),
        child: Text(context.t(OpsCommon.cancel)),
      ),
      TextButton(
        key: const ValueKey('helm-rename-save'),
        onPressed: () => Navigator.of(context).pop(_c.text),
        child: Text(context.t(OpsHelm.save)),
      ),
    ],
  );
}

String _whyIn(String? code, {required bool french}) {
  final m = code == null ? null : (OpsHelm.refusals[code] ?? OpsRules.codes[code]);
  final words = m ?? OpsHelm.otherReason;
  return french ? words.fr : words.en;
}

class _Bubble extends StatelessWidget {
  const _Bubble({
    super.key,
    required this.message,
    required this.last,
    required this.onContinue,
    required this.local,
    required this.busy,
    required this.onUndo,
    required this.onRate,
    required this.onAgain,
    required this.onSettle,
  });
  final OpsHelmMessage message;
  final bool last;
  final bool local;
  final bool busy;
  final Future<void> Function(OpsHelmMessage) onUndo;
  final Future<void> Function(OpsHelmMessage, int) onRate;
  final Future<void> Function() onAgain;
  final Future<void> Function(OpsHelmOutcome, {required bool confirmIt}) onSettle;

  /// Asks for the rest of his newest answer, when it stopped too soon.
  final VoidCallback onContinue;

  @override
  Widget build(BuildContext context) {
    final t = DutivaTokens.of(context);
    final mine = message.role == 'user';
    final server = !local && message.messageId != null;
    final records = [
      for (final s in message.sources)
        if (s.kind == 'record' && s.label.isNotEmpty) s.label,
    ];
    final looked = message.sources
        .where((s) => s.kind == 'read')
        .fold<int>(0, (n, s) => n + s.count);
    return AnswerWidth(
      mine: mine,
      child: Container(
        margin: const EdgeInsets.only(bottom: Space.sm),
        padding: const EdgeInsets.all(Space.md),
        decoration: BoxDecoration(
          color: mine ? t.raised : t.panel,
          border: Border.all(color: t.line),
          borderRadius: BorderRadius.circular(Radii.panel),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            if (mine)
              SelectableText(message.content)
            else
              MarkdownText(message.content, onLink: (url) => openLink(Uri.parse(url))),
            for (final o in message.outcomes)
              _Outcome(
                outcome: o,
                canUndo: server && !busy,
                onUndo: () => onUndo(message),
                onSettle: busy ? null : onSettle,
              ),
            if (records.isNotEmpty || looked > 0) ...[
              const SizedBox(height: Space.sm),
              Quiet(
                [
                  if (records.isNotEmpty) '${context.t(OpsHelm.sources)}: ${records.join(' · ')}',
                  if (looked > 0) context.tf(OpsHelm.looked, {'n': '$looked'}),
                ].join('\n'),
              ),
            ],
            if (!mine)
              ReplyTools(
                text: message.content,
                newest: last,
                enabled: !busy,
                onContinue: onContinue,
                beside: [
                  if (server) ...[
                    IconButton(
                      key: ValueKey('good-${message.messageId}'),
                      tooltip: context.t(OpsHelm.helpful),
                      isSelected: message.feedback == 1,
                      icon: const Icon(LucideIcons.thumbsUp, size: 18),
                      onPressed: busy ? null : () => onRate(message, 1),
                    ),
                    IconButton(
                      key: ValueKey('bad-${message.messageId}'),
                      tooltip: context.t(OpsHelm.notHelpful),
                      isSelected: message.feedback == -1,
                      icon: const Icon(LucideIcons.thumbsDown, size: 18),
                      onPressed: busy ? null : () => onRate(message, -1),
                    ),
                    if (last)
                      TextButton(
                        key: const ValueKey('helm-again'),
                        onPressed: busy ? null : onAgain,
                        child: Text(context.t(OpsHelm.again)),
                      ),
                  ],
                ],
              ),
          ],
        ),
      ),
    );
  }
}

/// One action of a turn, as what it is.
class _Outcome extends StatelessWidget {
  const _Outcome({
    required this.outcome,
    required this.canUndo,
    required this.onUndo,
    required this.onSettle,
  });
  final OpsHelmOutcome outcome;
  final bool canUndo;
  final VoidCallback onUndo;
  final Future<void> Function(OpsHelmOutcome, {required bool confirmIt})? onSettle;

  @override
  Widget build(BuildContext context) {
    final t = DutivaTokens.of(context);
    final o = outcome;
    final summary = inLang(context, o.summaryEn, o.summaryFr);
    final Widget body = switch (o.kind) {
      'draft' => Row(
        children: [
          Icon(LucideIcons.filePen, size: 16, color: t.text2),
          const SizedBox(width: Space.xs),
          Expanded(
            child: Quiet(
              [
                context.t(o.undone ? OpsHelm.undone : OpsHelm.drafted),
                if (summary.isNotEmpty) summary,
              ].join(': '),
            ),
          ),
          if (o.ok && !o.undone && canUndo)
            TextButton(
              key: ValueKey('undo-${o.refId ?? o.toolId}'),
              onPressed: onUndo,
              child: Text(context.t(OpsHelm.undo)),
            ),
        ],
      ),
      'proposal' => Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(context.t(OpsHelm.proposes), style: Theme.of(context).textTheme.labelLarge),
          Text(summary),
          const SizedBox(height: Space.xs),
          switch (o.status) {
            'proposed' => Wrap(
              spacing: Space.sm,
              children: [
                FilledButton.tonal(
                  key: ValueKey('confirm-${o.proposalId}'),
                  onPressed: onSettle == null ? null : () => onSettle!(o, confirmIt: true),
                  child: Text(context.t(OpsHelm.confirm)),
                ),
                TextButton(
                  key: ValueKey('dismiss-${o.proposalId}'),
                  onPressed: onSettle == null ? null : () => onSettle!(o, confirmIt: false),
                  child: Text(context.t(OpsHelm.dismiss)),
                ),
              ],
            ),
            'executed' || 'confirmed' => Quiet(context.t(OpsHelm.executed)),
            'dismissed' => Quiet(context.t(OpsHelm.dismissed)),
            _ => Text(
              context.tf(OpsHelm.failed, {'why': _why(context, o.error)}),
              style: TextStyle(color: t.neg),
            ),
          },
        ],
      ),
      _ => Quiet(context.tf(OpsHelm.refused, {'why': _why(context, o.error)})),
    };
    return Container(
      key: ValueKey('outcome-${o.kind}-${o.proposalId ?? o.refId ?? o.toolId}'),
      width: double.infinity,
      margin: const EdgeInsets.only(top: Space.sm),
      padding: const EdgeInsets.all(Space.sm),
      decoration: BoxDecoration(
        border: Border.all(color: t.line),
        borderRadius: BorderRadius.circular(Radii.panel),
      ),
      child: body,
    );
  }
}

/// The fixed reply to a crisis message, with the way to call.
class CrisisCard extends StatelessWidget {
  const CrisisCard({super.key, required this.reply, required this.others});
  final String reply;
  final bool others;

  @override
  Widget build(BuildContext context) => OpsCard(
    key: const ValueKey('crisis-card'),
    title: context.t(OpsHelm.crisisTitle),
    children: [
      Semantics(liveRegion: true, child: Text(reply)),
      const SizedBox(height: Space.md),
      Wrap(
        spacing: Space.sm,
        runSpacing: Space.sm,
        children: [
          if (others)
            FilledButton(
              key: const ValueKey('call-911'),
              onPressed: () => openLink(Uri.parse('tel:911')),
              child: Text(context.t(OpsHelm.call911)),
            ),
          FilledButton.tonal(
            key: const ValueKey('call-988'),
            onPressed: () => openLink(Uri.parse('tel:988')),
            child: Text(context.t(OpsHelm.call988)),
          ),
        ],
      ),
    ],
  );
}

/// The memories Helm proposes from a conversation: kept or forgotten by the
/// person, one by one.
class MemoriesScreen extends StatefulWidget {
  const MemoriesScreen({super.key, required this.workspace, required this.found});
  final Workspace workspace;
  final List<OpsHelmMemory> found;

  @override
  State<MemoriesScreen> createState() => _MemoriesScreenState();
}

class _MemoriesScreenState extends State<MemoriesScreen> {
  late final _left = [...widget.found];

  Future<void> _act(OpsHelmMemory m, {required bool keep}) async {
    final core = widget.workspace.core;
    final ok = await attempt(
      context,
      () => keep ? core.helmKeepMemory(m.id) : core.helmForgetMemory(m.id),
    );
    if (!ok || !mounted) return;
    if (keep) say(context, OpsHelm.memoryKept);
    setState(() => _left.remove(m));
  }

  @override
  Widget build(BuildContext context) => OpsScreen(
    title: context.t(OpsHelm.reviewMemories),
    children: [
      Quiet(context.t(OpsHelm.memoriesIntro)),
      const SizedBox(height: Space.md),
      if (_left.isEmpty) Quiet(context.t(OpsHelm.noMemories)),
      for (final m in _left)
        OpsCard(
          key: ValueKey('memory-${m.id}'),
          title: m.key,
          children: [
            Text(m.value),
            const SizedBox(height: Space.sm),
            Wrap(
              spacing: Space.sm,
              children: [
                FilledButton.tonal(
                  key: ValueKey('keep-${m.id}'),
                  onPressed: () => _act(m, keep: true),
                  child: Text(context.t(OpsHelm.keepMemory)),
                ),
                TextButton(
                  key: ValueKey('forget-${m.id}'),
                  onPressed: () => _act(m, keep: false),
                  child: Text(context.t(OpsHelm.forgetMemory)),
                ),
              ],
            ),
          ],
        ),
    ],
  );
}

/// Helm's proposals waiting for a person, on Home: each runs only on its
/// Confirm; a dismissal runs nothing.
class HelmInboxCard extends StatelessWidget {
  const HelmInboxCard({super.key, required this.workspace});
  final Workspace workspace;

  Future<void> _settle(BuildContext context, OpsHelmProposal p, {required bool confirmIt}) async {
    final w = workspace;
    final messenger = ScaffoldMessenger.of(context);
    final words = context.t;
    if (confirmIt &&
        !await confirm(
          context,
          title: context.t(OpsHelm.confirmAsk),
          body: '${inLang(context, p.summaryEn, p.summaryFr)}\n\n${context.t(OpsHelm.confirmBody)}',
          action: OpsHelm.confirm,
          key: 'helm-confirm',
        )) {
      return;
    }
    try {
      final s = confirmIt ? await w.core.helmConfirm(p.id) : await w.core.helmDismiss(p.id);
      Feel.commit();
      if (s.status == 'failed') {
        final french = context.mounted && context.isFrench;
        messenger
          ..hideCurrentSnackBar()
          ..showSnackBar(
            SnackBar(
              content: Text(
                words(OpsHelm.failed).replaceAll('{why}', _whyIn(s.error, french: french)),
              ),
            ),
          );
      }
      await w.changed();
    } on Failure catch (f) {
      messenger
        ..hideCurrentSnackBar()
        ..showSnackBar(SnackBar(content: Text(words(helmTrouble(f)))));
    }
  }

  @override
  Widget build(BuildContext context) {
    final w = workspace;
    if (w.inbox.isEmpty) return const SizedBox.shrink();
    return OpsCard(
      key: const ValueKey('helm-inbox'),
      title: context.t(OpsHelmHelp.inboxTitle),
      children: [
        Quiet(context.t(OpsHelmHelp.inboxIntro)),
        for (final p in w.inbox)
          Padding(
            key: ValueKey('proposal-${p.id}'),
            padding: const EdgeInsets.only(top: Space.md),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(inLang(context, p.summaryEn, p.summaryFr)),
                if (p.memberId == null || p.origin == 'sweep')
                  Quiet(
                    [
                      if (p.memberId == null) context.t(OpsHelmHelp.forOrganization),
                      if (p.origin == 'sweep') context.t(OpsHelmHelp.fromSweep),
                    ].join(' · '),
                  ),
                const SizedBox(height: Space.xs),
                Wrap(
                  spacing: Space.sm,
                  children: [
                    if (p.mayConfirm)
                      FilledButton.tonal(
                        key: ValueKey('inbox-confirm-${p.id}'),
                        onPressed: () => _settle(context, p, confirmIt: true),
                        child: Text(context.t(OpsHelm.confirm)),
                      ),
                    if (p.mayDismiss)
                      TextButton(
                        key: ValueKey('inbox-dismiss-${p.id}'),
                        onPressed: () => _settle(context, p, confirmIt: false),
                        child: Text(context.t(OpsHelm.dismiss)),
                      ),
                  ],
                ),
              ],
            ),
          ),
      ],
    );
  }
}

/// Helm's summary of the organization or a module: the server's counts,
/// worded; the figures never the model's own.
class HelmSummaryCard extends StatefulWidget {
  const HelmSummaryCard({super.key, required this.workspace, this.scope = 'overview'});
  final Workspace workspace;
  final String scope;

  @override
  State<HelmSummaryCard> createState() => _HelmSummaryCardState();
}

class _HelmSummaryCardState extends State<HelmSummaryCard> {
  OpsHelmSummary? _summary;
  bool _busy = false;
  Msg? _error;

  Future<void> _ask() async {
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final s = await widget.workspace.core.helmSummary(
        widget.scope,
        context.isFrench ? 'fr' : 'en',
      );
      if (mounted) setState(() => _summary = s);
    } on Failure catch (f) {
      if (mounted) setState(() => _error = helmTrouble(f));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final s = _summary;
    return OpsCard(
      key: const ValueKey('helm-summary'),
      title: context.t(OpsHelm.name),
      children: [
        if (s != null) ...[
          Semantics(liveRegion: true, child: Text(s.intro, key: const ValueKey('summary-intro'))),
          const SizedBox(height: Space.xs),
          Quiet(
            context.t(s.source == 'model' ? OpsHelmHelp.summaryNote : OpsHelmHelp.summaryLines),
          ),
        ],
        if (_error != null) FormError(context.t(_error!)),
        Align(
          alignment: AlignmentDirectional.centerStart,
          child: TextButton.icon(
            key: const ValueKey('helm-summarize'),
            icon: const Icon(LucideIcons.shipWheel),
            onPressed: _busy ? null : _ask,
            label: Text(context.t(_busy ? OpsHelmHelp.drafting : OpsHelmHelp.summarize)),
          ),
        ),
      ],
    );
  }
}

/// What Helm drafts for a form.
enum HelmDraftKind { comms, document, plan }

/// The button on a card that asks Helm for a draft; only for a member who
/// writes the kind.
Widget? helmDraftButton(BuildContext context, Workspace w, HelmDraftKind kind) {
  final (code, label) = switch (kind) {
    HelmDraftKind.comms => ('comms_draft', OpsHelmHelp.draftComms),
    HelmDraftKind.document => ('document', OpsHelmHelp.draftDocument),
    HelmDraftKind.plan => ('plan', OpsHelmHelp.draftPlan),
  };
  if (!w.writesKind(code)) return null;
  return Align(
    alignment: AlignmentDirectional.centerStart,
    child: TextButton.icon(
      key: ValueKey('helm-draft-${kind.name}'),
      icon: const Icon(LucideIcons.shipWheel),
      onPressed: () => open(context, HelmDraftScreen(workspace: w, kind: kind)),
      label: Text(context.t(label)),
    ),
  );
}

/// Asks Helm for a comms draft, a document or a plan's steps; what he
/// drafts lands as a draft on the server and opens in its own form for
/// the person to read, change, and act on.
class HelmDraftScreen extends StatefulWidget {
  const HelmDraftScreen({super.key, required this.workspace, required this.kind});
  final Workspace workspace;
  final HelmDraftKind kind;

  @override
  State<HelmDraftScreen> createState() => _HelmDraftScreenState();
}

class _HelmDraftScreenState extends State<HelmDraftScreen> {
  final _first = TextEditingController();
  final _second = TextEditingController();

  /// A document's kind, as its own form takes it (free text).
  final _kind = TextEditingController();
  bool _busy = false;
  Msg? _error;
  OpsHelmDraft? _crisis;

  @override
  void dispose() {
    _first.dispose();
    _second.dispose();
    _kind.dispose();
    super.dispose();
  }

  Future<void> _draft() async {
    final w = widget.workspace;
    final lang = context.isFrench ? 'fr' : 'en';
    final navigator = Navigator.of(context);
    final messenger = ScaffoldMessenger.of(context);
    final words = context.t;
    setState(() {
      _busy = true;
      _error = null;
      _crisis = null;
    });
    try {
      final d = switch (widget.kind) {
        HelmDraftKind.comms => await w.core.helmDraftComms(
          _first.text,
          null,
          _second.text.trim().isEmpty ? null : _second.text.trim(),
          lang,
        ),
        HelmDraftKind.document => await w.core.helmDraftDocument(
          _first.text,
          _second.text,
          _kind.text.trim().isEmpty ? null : _kind.text.trim(),
          lang,
        ),
        HelmDraftKind.plan => await w.core.helmDraftPlan(_first.text, lang),
      };
      if (d.kind == 'crisis') {
        if (mounted) setState(() => _crisis = d);
        return;
      }
      Feel.commit();
      await w.changed();
      final Widget? page = switch (widget.kind) {
        HelmDraftKind.comms =>
          w.commsDrafts
              .where((x) => x.id == d.id)
              .map<Widget>((x) => CommsDraftForm(workspace: w, draft: x))
              .firstOrNull,
        HelmDraftKind.document =>
          w.documents
              .where((x) => x.id == d.id)
              .map<Widget>((x) => DocumentForm(workspace: w, document: x))
              .firstOrNull,
        HelmDraftKind.plan =>
          w.plans
              .where((x) => x.id == d.id)
              .map<Widget>((x) => PlanForm(workspace: w, plan: x))
              .firstOrNull,
      };
      messenger
        ..hideCurrentSnackBar()
        ..showSnackBar(SnackBar(content: Text(words(OpsHelmHelp.drafted))));
      if (page == null) {
        navigator.pop();
      } else {
        await navigator.pushReplacement(MaterialPageRoute<void>(builder: (_) => page));
      }
    } on Failure catch (f) {
      if (mounted) {
        setState(
          () => _error = switch (f.code) {
            'purpose_required' ||
            'goal_required' ||
            'title_and_brief_required' => OpsRules.codes['blank_title'],
            'bad_to_address' => OpsRules.codes['bad_email'],
            _ => helmTrouble(f),
          },
        );
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final (title, first, second) = switch (widget.kind) {
      HelmDraftKind.comms => (OpsHelmHelp.draftComms, OpsHelmHelp.purpose, OpsComms.to),
      HelmDraftKind.document => (
        OpsHelmHelp.draftDocument,
        OpsHelmHelp.docTitle,
        OpsHelmHelp.brief,
      ),
      HelmDraftKind.plan => (OpsHelmHelp.draftPlan, OpsHelmHelp.goal, null),
    };
    return OpsScreen(
      title: context.t(title),
      children: [
        Quiet(context.t(OpsHelm.intro)),
        const SizedBox(height: Space.md),
        TextField(
          key: const ValueKey('helm-draft-first'),
          controller: _first,
          minLines: widget.kind == HelmDraftKind.document ? 1 : 2,
          maxLines: widget.kind == HelmDraftKind.document ? 1 : 5,
          decoration: InputDecoration(labelText: context.t(first)),
        ),
        if (second != null) ...[
          const SizedBox(height: Space.md),
          TextField(
            key: const ValueKey('helm-draft-second'),
            controller: _second,
            minLines: widget.kind == HelmDraftKind.document ? 2 : 1,
            maxLines: widget.kind == HelmDraftKind.document ? 6 : 1,
            keyboardType: widget.kind == HelmDraftKind.comms
                ? TextInputType.emailAddress
                : TextInputType.multiline,
            decoration: InputDecoration(labelText: context.t(second)),
          ),
        ],
        if (widget.kind == HelmDraftKind.document) ...[
          const SizedBox(height: Space.md),
          TextField(
            key: const ValueKey('helm-draft-kind'),
            controller: _kind,
            decoration: InputDecoration(labelText: context.t(OpsDocuments.kind)),
          ),
        ],
        if (_error != null) FormError(context.t(_error!)),
        if (_crisis case final c?) ...[
          const SizedBox(height: Space.md),
          CrisisCard(reply: c.crisisReply ?? '', others: c.others),
        ],
        const SizedBox(height: Space.lg),
        Align(
          alignment: AlignmentDirectional.centerStart,
          child: FilledButton(
            key: const ValueKey('helm-draft-go'),
            onPressed: _busy ? null : _draft,
            child: Text(context.t(_busy ? OpsHelmHelp.drafting : OpsHelmHelp.draftIt)),
          ),
        ),
      ],
    );
  }
}
