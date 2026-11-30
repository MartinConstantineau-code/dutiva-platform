// The Advisor (ADR-0021): its conversations, a conversation, and the
// statutory estimates. The core decides everything: where the Advisor
// thinks, the crisis rule before any model (a crisis turn shows HR's fixed
// reply and the 988 card, and goes nowhere), what a device model sees. On
// `device` the app only runs the model between the core's turn and the
// core's filing of the reply.

import 'dart:typed_data';

import 'package:dutiva_design/frame.dart';
import 'package:dutiva_design/hr.dart';
import 'package:dutiva_design/markdown.dart';
import 'package:dutiva_design/places.dart';
import 'package:dutiva_device_ai/dutiva_device_ai.dart' show DeviceSetupGate;
import 'package:dutiva_l10n/dutiva_l10n.dart';
import 'package:dutiva_l10n/hr.dart';
import 'package:file_selector/file_selector.dart';
import 'package:material_ui/material_ui.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:url_launcher/url_launcher.dart';

import 'actions.dart';
import 'adaptive.dart';
import 'advisor_settings.dart';
import 'core_port.dart';
import 'device_model.dart';
import 'estimates.dart';
import 'screens.dart';
import 'sign_in.dart' show FormError;

/// The words for a failed send, by the core's code.
Msg advisorFailure(Failure f) => switch (f) {
  Failure(kind: FailureKind.offline) => HrAdvisor.errOffline,
  // The server's own code for its usage limit arrives as it is (`ai_usage_limit`).
  Failure(kind: FailureKind.rejected, code: 'rate_limited' || 'ai_usage_limit') =>
    HrAdvisor.errLimit,
  Failure(kind: FailureKind.rejected, code: 'message_too_long') => HrAdvisor.errTooLong,
  Failure(kind: FailureKind.rejected, code: 'modality_unsupported') => HrAdvisor.attachModality,
  Failure(kind: FailureKind.rejected, code: 'bad_attachments') => HrAdvisor.attachRefused,
  Failure(kind: FailureKind.invalidHr, code: 'image_dutiva_only') => HrAdvisor.attachImageDutiva,
  Failure(
    kind: FailureKind.rejected,
    code: 'own_model_unreachable' || 'needs_key' || 'own_model_missing' || 'no_own_model',
  ) =>
    HrAdvisor.errOwn,
  _ => HrAdvisor.errGeneric,
};

/// The words for a file the core would not attach, by its code.
Msg attachFailure(Failure f) => switch (f.code) {
  'too_many_files' => HrAdvisor.attachTooMany,
  'unsupported_file' => HrAdvisor.attachUnsupported,
  'file_too_large' => HrAdvisor.attachTooLarge,
  'empty_file' => HrAdvisor.attachEmpty,
  'too_much_text' => HrAdvisor.attachTooMuchText,
  _ => HrAdvisor.attachRead,
};

/// A picked file: its name and bytes, or null bytes when it is larger
/// than any attachment may be (so it is never read whole).
typedef PickedFile = ({String name, Uint8List? bytes});

/// The largest file worth reading; the core decides the real limits.
const _readLimit = 10 * 1024 * 1024;

/// The system's file picker, for what the Advisor reads.
Future<List<PickedFile>> pickAdvisorFiles() async {
  const group = XTypeGroup(
    label: 'files',
    extensions: [
      'png', 'jpg', 'jpeg', 'webp', 'gif', 'pdf', 'docx', 'xlsx', //
      'txt', 'md', 'csv', 'tsv', 'json',
    ],
    mimeTypes: [
      'image/png',
      'image/jpeg',
      'image/webp',
      'image/gif',
      'application/pdf',
      'application/vnd.openxmlformats-officedocument.wordprocessingml.document',
      'application/vnd.openxmlformats-officedocument.spreadsheetml.sheet',
      'text/plain',
      'text/markdown',
      'text/csv',
      'text/tab-separated-values',
      'application/json',
    ],
    uniformTypeIdentifiers: [
      'public.png',
      'public.jpeg',
      'org.webmproject.webp',
      'com.compuserve.gif',
      'com.adobe.pdf',
      'org.openxmlformats.wordprocessingml.document',
      'org.openxmlformats.spreadsheetml.sheet',
      'public.plain-text',
      'net.daringfireball.markdown',
      'public.comma-separated-values-text',
      'public.tab-separated-values-text',
      'public.json',
    ],
  );
  final files = await openFiles(acceptedTypeGroups: const [group]);
  return [
    for (final f in files)
      (name: f.name, bytes: await f.length() > _readLimit ? null : await f.readAsBytes()),
  ];
}

/// The picker the conversation uses; a test swaps it.
@visibleForTesting
Future<List<PickedFile>> Function() advisorFilePicker = pickAdvisorFiles;

/// One exchange in a conversation as the screen holds it.
class Exchange {
  Exchange(
    this.words, {
    this.files = const [],
    this.reply,
    this.crisis = false,
    this.others = false,
  });
  final String words;
  final List<String> files;
  HrAdvisorReply? reply;
  bool crisis;
  bool others;
}

/// Sends one message where the Advisor thinks. Returns the core's reply,
/// or throws its [Failure]; a device with no model throws
/// `rejected`/`no_device_model`.
Future<HrAdvisorReply> askAdvisor(
  CorePort core,
  DeviceModels models, {
  required String? threadId,
  required String text,
  required String lang,
}) async {
  final brain = await core.advisorBrain();
  if (brain != 'device') return core.advisorSend(threadId, text, lang);
  final turn = await core.advisorLocalTurn(threadId, text, lang);
  if (turn.kind == 'crisis') {
    return HrAdvisorReply(
      kind: 'crisis',
      reply: turn.crisisReply ?? '',
      others: turn.others,
      legalBasis: const [],
      notes: const [],
      professionalReview: false,
      actions: const [],
    );
  }
  final engine = await models.ready();
  if (engine == null) throw const Failure(kind: FailureKind.rejected, code: 'no_device_model');
  final answer = await engine.answer(turn.lines, lang: lang);
  return core.advisorLocalAnswer(threadId, text, answer);
}

/// A conversation's page, with its address once it has one.
Route<void> conversationRoute(
  CorePort core,
  DeviceModels models,
  HrAdvisorThread? thread, {
  bool instant = false,
}) {
  Widget page(BuildContext _) =>
      ConversationScreen(core: core, models: models, threadId: thread?.id);
  if (thread == null) return MaterialPageRoute<void>(builder: page);
  return placeRoute(
    path: '/advisor/${Uri.encodeComponent(thread.id)}',
    label: PlaceLabel((_) => thread.title),
    instant: instant,
    builder: page,
  );
}

/// The conversations, a new one, the estimates and where the Advisor
/// thinks: the Advisor's tab on a phone, the list beside a conversation on
/// a wide window.
class AdvisorPane extends StatefulWidget {
  const AdvisorPane({
    super.key,
    required this.core,
    required this.models,
    required this.onOpen,
    this.selected,
    this.heading = false,
    this.scrolls = false,
  });

  final CorePort core;
  final DeviceModels models;

  /// Opens a conversation; null starts a new one. Resolves once it closes.
  final Future<void> Function(HrAdvisorThread? thread) onOpen;
  final String? selected;
  final bool heading;
  final bool scrolls;

  @override
  State<AdvisorPane> createState() => _AdvisorPaneState();
}

class _AdvisorPaneState extends State<AdvisorPane> {
  List<HrAdvisorThread> _threads = const [];

  @override
  void initState() {
    super.initState();
    _reload();
  }

  @override
  void didUpdateWidget(AdvisorPane old) {
    super.didUpdateWidget(old);
    // A new conversation got its thread: it joins the list.
    if (old.selected != widget.selected) _reload();
  }

  Future<void> _reload() async {
    try {
      final t = await widget.core.advisorThreads();
      if (mounted) setState(() => _threads = t);
    } on Failure {
      // The list stays as it was.
    }
  }

  Future<void> _open(HrAdvisorThread? thread) async {
    await widget.onOpen(thread);
    await _reload();
  }

  @override
  Widget build(BuildContext context) {
    final t = DutivaTokens.of(context);
    final wide = isWideWindow(context);
    final start = FilledButton.icon(
      key: const ValueKey('new-conversation'),
      onPressed: () => _open(null),
      icon: const Icon(LucideIcons.messageCirclePlus),
      label: Text(context.t(HrAdvisor.newConversation)),
    );
    final children = <Widget>[
      if (widget.heading) ...[
        HrHeading(context.t(HrCommon.advisorTitle)),
        const SizedBox(height: Space.md),
      ],
      Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          // A phone's button spans the row; a computer's keeps its size.
          if (wide) Flexible(child: start) else Expanded(child: start),
          const SizedBox(width: Space.sm),
          IconButton(
            key: const ValueKey('advisor-settings'),
            tooltip: context.t(HrAdvisor.thinksTitle),
            icon: const Icon(LucideIcons.cpu),
            onPressed: () => Navigator.of(context).push(
              MaterialPageRoute<void>(
                builder: (_) => AdvisorSettings(core: widget.core, models: widget.models),
              ),
            ),
          ),
        ],
      ),
      const SizedBox(height: Space.md),
      HrCard(
        title: context.t(HrAdvisor.conversations),
        children: [
          if (_threads.isEmpty) Quiet(context.t(HrAdvisor.noConversations)),
          for (final th in _threads)
            ListTile(
              // Beside a detail, the chosen row stands out on its own wash.
              contentPadding: EdgeInsets.symmetric(horizontal: widget.scrolls ? Space.sm : 0),
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(Radii.control)),
              selected: th.id == widget.selected,
              selectedColor: t.text1,
              selectedTileColor: t.signalSoft,
              title: Text(th.title, maxLines: 2, overflow: TextOverflow.ellipsis),
              subtitle: th.local
                  ? Text(context.t(HrAdvisor.onDevice), style: TextStyle(color: t.text3))
                  : null,
              trailing: Icon(LucideIcons.chevronRight, color: t.text3),
              onTap: () => _open(th),
            ),
        ],
      ),
      ListTile(
        key: const ValueKey('open-estimates'),
        contentPadding: EdgeInsets.zero,
        leading: const Icon(LucideIcons.calculator),
        title: Text(context.t(HrAdvisor.estimates)),
        trailing: Icon(LucideIcons.chevronRight, color: t.text3),
        onTap: () =>
            Navigator.of(context)
                .push(MaterialPageRoute<void>(builder: (_) => EstimatesScreen(core: widget.core))),
      ),
      const SizedBox(height: Space.md),
      Quiet(context.t(HrCommon.disclaimer)),
    ];
    if (!widget.scrolls) {
      return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: children);
    }
    return ListView(primary: false, padding: const EdgeInsets.all(Space.lg), children: children);
  }
}

/// The Advisor's tab: ask, the conversations, the estimates.
class AdvisorScreen extends StatelessWidget {
  const AdvisorScreen({super.key, required this.core, required this.models});
  final CorePort core;
  final DeviceModels models;

  @override
  Widget build(BuildContext context) {
    if (showsTwoPanes(context)) {
      return DutivaPage(
        appBar: false,
        width: PageWidth.working,
        body: TwoPanes(
          list: AdvisorPane(
            core: core,
            models: models,
            heading: true,
            scrolls: true,
            onOpen: (th) =>
                Navigator.of(context).push(conversationRoute(core, models, th, instant: true)),
          ),
          detail: Center(
            child: Padding(
              padding: const EdgeInsets.all(Space.xl),
              child: Quiet(context.t(HrAdvisor.pickConversation)),
            ),
          ),
        ),
      );
    }
    return HrPage(
      title: context.t(HrCommon.advisorTitle),
      children: [
        AdvisorPane(
          core: core,
          models: models,
          onOpen: (th) => Navigator.of(context).push(conversationRoute(core, models, th)),
        ),
      ],
    );
  }
}

/// The statutory estimates, on their own page.
class EstimatesScreen extends StatelessWidget {
  const EstimatesScreen({super.key, required this.core});
  final CorePort core;

  @override
  Widget build(BuildContext context) => DutivaPage(
    title: context.t(HrAdvisor.estimates),
    padding: const EdgeInsets.all(Space.lg),
    children: [
      Quiet(context.t(HrCommon.advisorIntro)),
      const SizedBox(height: Space.md),
      TerminationCard(core: core),
      OvertimeCard(core: core),
      Quiet(context.t(HrCommon.disclaimer)),
    ],
  );
}

/// The fixed reply and the 988 card: a crisis turn, on every model.
class CrisisCard extends StatelessWidget {
  const CrisisCard({super.key, required this.reply, required this.others});
  final String reply;
  final bool others;

  @override
  Widget build(BuildContext context) => HrCard(
    key: const ValueKey('crisis-card'),
    care: true,
    title: context.t(HrAdvisor.crisisTitle),
    children: [
      Semantics(liveRegion: true, child: Text(reply)),
      const SizedBox(height: Space.md),
      Wrap(
        spacing: Space.sm,
        runSpacing: Space.sm,
        children: [
          if (others)
            FilledButton.icon(
              onPressed: () => launchUrl(Uri(scheme: 'tel', path: '911')),
              icon: const Icon(LucideIcons.phone),
              label: Text(context.t(HrAdvisor.call911)),
            ),
          FilledButton.icon(
            key: const ValueKey('crisis-988'),
            onPressed: () => launchUrl(Uri(scheme: 'tel', path: '988')),
            icon: const Icon(LucideIcons.phone),
            label: Text(context.t(HrCommon.crisisCall)),
          ),
        ],
      ),
    ],
  );
}

class ConversationScreen extends StatefulWidget {
  const ConversationScreen({super.key, required this.core, required this.models, this.threadId});
  final CorePort core;
  final DeviceModels models;
  final String? threadId;

  @override
  State<ConversationScreen> createState() => _ConversationScreenState();
}

class _ConversationScreenState extends State<ConversationScreen> {
  final _input = TextEditingController();
  late String? _thread = widget.threadId;
  List<HrAdvisorMessage> _earlier = const [];
  List<HrAttachment> _files = const [];
  final _exchanges = <Exchange>[];
  bool _busy = false;
  Msg? _error;

  @override
  void initState() {
    super.initState();
    if (_thread != null) _load();
  }

  @override
  void dispose() {
    _input.dispose();
    // Files attached here never wait for another conversation.
    widget.core.advisorClearAttachments();
    super.dispose();
  }

  Future<void> _attach() async {
    final List<PickedFile> picked;
    try {
      picked = await advisorFilePicker();
    } on Exception {
      return;
    }
    Msg? refused;
    for (final f in picked) {
      final bytes = f.bytes;
      if (bytes == null) {
        refused = HrAdvisor.attachTooLarge;
        continue;
      }
      try {
        await widget.core.advisorAttach(f.name, bytes);
      } on Failure catch (e) {
        refused = attachFailure(e);
      }
    }
    final files = await widget.core.advisorAttachments();
    if (!mounted) return;
    setState(() {
      _files = files;
      _error = refused;
    });
  }

  Future<void> _detach(String id) async {
    await widget.core.advisorDetach(id);
    final files = await widget.core.advisorAttachments();
    if (mounted) setState(() => _files = files);
  }

  Future<void> _load() async {
    try {
      final m = await widget.core.advisorMessages(_thread!);
      if (mounted) setState(() => _earlier = m);
    } on Failure {
      // Shown empty; a send still works.
    }
  }

  Future<void> _send() async {
    final text = _input.text.trim();
    if ((text.isEmpty && _files.isEmpty) || _busy) return;
    final lang = context.isFrench ? 'fr' : 'en';
    final x = Exchange(text, files: [for (final f in _files) f.name]);
    setState(() {
      _busy = true;
      _error = null;
      _exchanges.add(x);
    });
    try {
      final r = await askAdvisor(
        widget.core,
        widget.models,
        threadId: _thread,
        text: text,
        lang: lang,
      );
      Feel.commit();
      setState(() {
        x
          ..reply = r
          ..crisis = r.kind == 'crisis'
          ..others = r.others;
        if (r.threadId != null) _thread = r.threadId;
        _input.clear();
        _files = const [];
      });
    } on Failure catch (f) {
      setState(() {
        _exchanges.remove(x);
        _error = f.code == 'no_device_model' ? HrAdvisor.errNoDeviceModel : advisorFailure(f);
      });
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _forget() async {
    final id = _thread;
    if (id == null) return;
    await widget.core.forgetAdvisorThread(id);
    if (mounted) Navigator.of(context).pop();
  }

  Widget _bubble(BuildContext context, String role, String text) {
    final t = DutivaTokens.of(context);
    final mine = role == 'user';
    return Align(
      alignment: mine ? Alignment.centerRight : Alignment.centerLeft,
      child: Container(
        margin: const EdgeInsets.only(bottom: Space.sm),
        padding: const EdgeInsets.all(Space.md),
        constraints: const BoxConstraints(maxWidth: 560),
        decoration: BoxDecoration(
          color: mine ? t.raised : t.panel,
          borderRadius: BorderRadius.circular(Radii.panel),
          border: Border.all(color: t.line),
        ),
        child: mine ? Text(text) : MarkdownText(text, onLink: (url) => launchUrl(Uri.parse(url))),
      ),
    );
  }

  Widget _reply(BuildContext context, HrAdvisorReply r) {
    final t = DutivaTokens.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _bubble(context, 'assistant', r.reply),
        if (r.jurisdiction != null)
          Quiet('${context.t(HrAdvisor.jurisdiction)}: ${r.jurisdiction}'),
        if (r.legalBasis.isNotEmpty)
          Quiet('${context.t(HrAdvisor.legalBasis)}: ${r.legalBasis.join('; ')}'),
        for (final n in r.notes) Text(n, style: TextStyle(color: t.warn)),
        if (r.professionalReview)
          Text(context.t(HrAdvisor.review), style: TextStyle(color: t.warn)),
        const SizedBox(height: Space.sm),
        for (final a in r.actions) ActionCard(core: widget.core, action: a),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final local = _thread?.startsWith('local-') ?? false;
    final underWay = _earlier.isNotEmpty || _exchanges.isNotEmpty;
    final talk = Column(
      children: [
        Expanded(
          child: SelectionArea(
            child: ListView(
              primary: true,
              keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
              padding: const EdgeInsets.all(Space.lg),
              children: [
                DeviceSetupGate(
                  brain: widget.core.advisorBrain,
                  port: widget.models,
                  assistant: const Msg('The Advisor', 'Le Conseiller'),
                  warmUp: warmUpOf(widget.models),
                  // Above a conversation under way, one line until opened.
                  folded: underWay,
                ),
                for (final m in _earlier) _bubble(context, m.role, m.content),
                for (final x in _exchanges) ...[
                  if (x.words.isNotEmpty) _bubble(context, 'user', x.words),
                  for (final f in x.files)
                    Align(
                      alignment: Alignment.centerRight,
                      child: Padding(
                        padding: const EdgeInsets.only(bottom: Space.sm),
                        child: Chip(
                          avatar: const Icon(LucideIcons.paperclip, size: 16),
                          label: Text(f),
                        ),
                      ),
                    ),
                  if (x.crisis)
                    CrisisCard(reply: x.reply?.reply ?? '', others: x.others)
                  else if (x.reply case final r?)
                    _reply(context, r),
                ],
                if (_busy) Quiet(context.t(HrAdvisor.thinking)),
                if (_error != null) FormError(context.t(_error!)),
                const SizedBox(height: Space.md),
                Quiet(context.t(HrCommon.disclaimer)),
              ],
            ),
          ),
        ),
        if (_files.isNotEmpty)
          Padding(
            padding: const EdgeInsets.fromLTRB(Space.lg, Space.sm, Space.lg, 0),
            child: Align(
              alignment: Alignment.centerLeft,
              child: Wrap(
                spacing: Space.sm,
                runSpacing: Space.sm,
                children: [
                  for (final f in _files)
                    InputChip(
                      key: ValueKey('file-${f.name}'),
                      avatar: Icon(
                        f.kind == 'image' ? LucideIcons.image : LucideIcons.fileText,
                        size: 16,
                      ),
                      label: Text(
                        f.truncated
                            ? '${f.name} · ${context.t(HrAdvisor.attachTruncated)}'
                            : f.name,
                      ),
                      deleteButtonTooltipMessage: context.tf(HrAdvisor.attachRemove, {
                        'name': f.name,
                      }),
                      onDeleted: () => _detach(f.id),
                    ),
                ],
              ),
            ),
          ),
        Padding(
          padding: const EdgeInsets.fromLTRB(Space.lg, Space.sm, Space.lg, Space.md),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              IconButton(
                key: const ValueKey('advisor-attach'),
                tooltip: context.t(HrAdvisor.attach),
                onPressed: _busy ? null : _attach,
                icon: const Icon(LucideIcons.paperclip),
              ),
              const SizedBox(width: Space.xs),
              Expanded(
                child: TextField(
                  key: const ValueKey('advisor-input'),
                  controller: _input,
                  minLines: 1,
                  maxLines: 6,
                  textInputAction: TextInputAction.newline,
                  decoration: InputDecoration(
                    labelText: context.t(HrAdvisor.ask),
                    helperText: context.t(HrAdvisor.askHint),
                  ),
                ),
              ),
              const SizedBox(width: Space.sm),
              IconButton.filled(
                key: const ValueKey('advisor-send'),
                tooltip: context.t(HrAdvisor.send),
                onPressed: _busy ? null : _send,
                icon: const Icon(LucideIcons.send),
              ),
            ],
          ),
        ),
      ],
    );
    final actions = [
      if (local)
        IconButton(
          tooltip: context.t(HrAdvisor.forget),
          icon: const Icon(LucideIcons.trash2),
          onPressed: _forget,
        ),
    ];
    if (showsTwoPanes(context)) {
      return DutivaPage(
        title: context.t(HrAdvisor.ask),
        actions: actions,
        width: PageWidth.working,
        selectable: false,
        body: TwoPanes(
          list: AdvisorPane(
            core: widget.core,
            models: widget.models,
            scrolls: true,
            selected: _thread,
            onOpen: (th) async {
              if (th != null && th.id == _thread) return;
              await Navigator.of(
                context,
              ).pushReplacement(conversationRoute(widget.core, widget.models, th, instant: true));
            },
          ),
          detail: talk,
        ),
      );
    }
    return DutivaPage(
      title: context.t(HrAdvisor.ask),
      actions: actions,
      selectable: false,
      body: talk,
    );
  }
}
