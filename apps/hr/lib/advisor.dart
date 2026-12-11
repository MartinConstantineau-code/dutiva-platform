// Ellis, HR's assistant (ADR-0021; the Advisor, then Hart, before
// 2026-12-06): its
// conversations, a conversation, and the statutory estimates. The core
// decides everything: where Ellis thinks, the crisis rule before any model
// (a crisis turn shows HR's fixed reply and the 988 card, and goes
// nowhere), what a device model sees, whether a reply stopped too soon.
// On `device` the app only runs the model between the core's turn and the
// core's filing of the reply, showing its words as they come. On a
// computer a conversation sits beside the list, Enter sends, and it opens
// at its newest message (the Advisor audit, 2026-11-30).

import 'dart:typed_data';

import 'package:dutiva_assistant/dutiva_assistant.dart'
    show AnswerWidth, ConversationFollow, CopyReply, CutShortNotice, SendOnEnter;
import 'package:dutiva_design/frame.dart';
import 'package:dutiva_design/hr.dart';
import 'package:dutiva_design/markdown.dart';
import 'package:dutiva_design/places.dart';
import 'package:dutiva_device_ai/dutiva_device_ai.dart' show DeviceSetupGate;
import 'package:dutiva_l10n/dutiva_l10n.dart';
import 'package:dutiva_l10n/hr.dart';
import 'package:file_selector/file_selector.dart';
import 'package:flutter/services.dart' show MaxLengthEnforcement;
import 'package:material_ui/material_ui.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:url_launcher/url_launcher.dart';

import 'actions.dart';
import 'adaptive.dart';
import 'advisor_settings.dart';
import 'core_port.dart';
import 'device_model.dart';
import 'estimates.dart';
import 'compliance.dart' show today;
import 'screens.dart';
import 'sections.dart';
import 'workspace.dart';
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

  /// A device model's words so far, while it is still answering.
  String partial = '';
}

/// Sends one message where Ellis thinks. Returns the core's reply, or
/// throws its [Failure]; a device with no model throws
/// `rejected`/`no_device_model`. A model on this device hands its words to
/// [onWords] as they come.
Future<HrAdvisorReply> askAdvisor(
  CorePort core,
  DeviceModels models, {
  required String? threadId,
  required String text,
  required String lang,
  void Function(String soFar)? onWords,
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
      cutShort: false,
    );
  }
  final engine = await models.ready();
  if (engine == null) throw const Failure(kind: FailureKind.rejected, code: 'no_device_model');
  final words = StringBuffer();
  await for (final piece in engine.stream(turn.lines, lang: lang)) {
    words.write(piece);
    onWords?.call(words.toString());
  }
  return core.advisorLocalAnswer(threadId, text, words.toString());
}

/// Ellis's place and the pages under it (old `/hart` and `/advisor` links
/// read the same).
const ellisPath = '/ellis';

/// A conversation's page: its address once it has a thread, `/ellis/new`
/// before.
Route<void> conversationRoute(
  CorePort core,
  DeviceModels models,
  HrAdvisorThread? thread, {
  Workspace? workspace,
  bool instant = false,
}) => placeRoute(
  path: thread == null ? '$ellisPath/new' : '$ellisPath/${Uri.encodeComponent(thread.id)}',
  label: thread == null
      ? PlaceLabel((c) => c.t(HrAdvisor.newConversation))
      : PlaceLabel((_) => thread.title),
  instant: instant,
  builder: (_) => ConversationScreen(
    core: core,
    models: models,
    workspace: workspace,
    threadId: thread?.id,
    title: thread?.title,
  ),
);

/// Where Ellis thinks, at its own address.
Route<void> thinksRoute(CorePort core, DeviceModels models) => placeRoute(
  path: '$ellisPath/device',
  label: PlaceLabel((c) => c.t(HrAdvisor.thinksTitle)),
  builder: (_) => AdvisorSettings(core: core, models: models),
);

/// The statutory estimates, at their own address.
Route<void> estimatesRoute(CorePort core) => placeRoute(
  path: '$ellisPath/estimates',
  label: PlaceLabel((c) => c.t(HrAdvisor.estimates)),
  builder: (_) => EstimatesScreen(core: core),
);

/// A conversation's day for the list: "Today", or the day in words.
String _when(BuildContext context, String? at) {
  if (at == null || at.length < 10) return '';
  final day = at.substring(0, 10);
  if (day == today()) return context.t(HrAdvisor.today);
  return formatDay(day, french: context.isFrench);
}

/// The longest name a conversation takes (the core's `HR_TITLE_MAX`).
abstract final class HrAdvisorTitle {
  static const max = 80;
}

/// Renames [thread] on this device; true once done.
Future<bool> renameConversation(
  BuildContext context,
  CorePort core,
  HrAdvisorThread thread,
) async =>
    await showAdaptiveDialog<bool>(
      context: context,
      animationStyle: motionStyle(context),
      builder: (_) => _RenameDialog(core: core, thread: thread),
    ) ??
    false;

/// The name box; it owns its field, so the field outlives the closing.
class _RenameDialog extends StatefulWidget {
  const _RenameDialog({required this.core, required this.thread});
  final CorePort core;
  final HrAdvisorThread thread;

  @override
  State<_RenameDialog> createState() => _RenameDialogState();
}

class _RenameDialogState extends State<_RenameDialog> {
  late final _field = TextEditingController(text: widget.thread.title);
  Msg? _error;

  @override
  void dispose() {
    _field.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    try {
      await widget.core.renameAdvisorThread(widget.thread.id, _field.text);
      if (mounted) Navigator.of(context).pop(true);
    } on Failure catch (f) {
      setState(
        () => _error = f.code == 'title_too_long' ? HrAdvisor.titleTooLong : advisorFailure(f),
      );
    }
  }

  @override
  Widget build(BuildContext context) => AlertDialog.adaptive(
    title: Text(context.t(HrAdvisor.renameTitle)),
    content: Material(
      type: MaterialType.transparency,
      child: TextField(
        key: const ValueKey('rename-field'),
        controller: _field,
        autofocus: true,
        // The count shows; the core says no past 80, in words.
        maxLength: HrAdvisorTitle.max,
        maxLengthEnforcement: MaxLengthEnforcement.none,
        onSubmitted: (_) => _save(),
        decoration: InputDecoration(
          helperText: context.t(HrAdvisor.renameHint),
          helperMaxLines: 3,
          errorText: _error == null ? null : context.t(_error!),
          errorMaxLines: 3,
        ),
      ),
    ),
    actions: [
      TextButton(
        onPressed: () => Navigator.of(context).pop(false),
        child: Text(context.t(HrAccess.cancel)),
      ),
      TextButton(
        key: const ValueKey('rename-save'),
        onPressed: _save,
        child: Text(context.t(HrAccess.save)),
      ),
    ],
  );
}

/// Deletes [thread] once the person says so: on Dutiva first for a server
/// conversation (online), then here. True once done.
Future<bool> deleteConversation(BuildContext context, CorePort core, HrAdvisorThread thread) async {
  final yes = await showAdaptiveDialog<bool>(
    context: context,
    animationStyle: motionStyle(context),
    builder: (context) => AlertDialog.adaptive(
      title: Text(context.tf(HrAdvisor.deleteAsk, {'title': thread.title})),
      content: Text(context.t(thread.local ? HrAdvisor.deleteLocalBody : HrAdvisor.deleteBody)),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(false),
          child: Text(context.t(HrAccess.cancel)),
        ),
        TextButton(
          key: const ValueKey('delete-confirm'),
          style: TextButton.styleFrom(foregroundColor: DutivaTokens.of(context).neg),
          onPressed: () => Navigator.of(context).pop(true),
          child: Text(context.t(HrAdvisor.delete)),
        ),
      ],
    ),
  );
  if (yes != true || !context.mounted) return false;
  try {
    await core.forgetAdvisorThread(thread.id);
    return true;
  } on Failure catch (f) {
    if (context.mounted) {
      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(SnackBar(content: Text(context.t(advisorFailure(f)))));
    }
    return false;
  }
}

/// The conversations, a new one, where Ellis thinks and the estimates.
class AdvisorPane extends StatefulWidget {
  const AdvisorPane({
    super.key,
    required this.core,
    required this.models,
    required this.onOpen,
    this.workspace,
    this.selected,
    this.heading = false,
    this.scrolls = false,
    this.onGone,
    this.version = 0,
  });

  final CorePort core;
  final DeviceModels models;
  final Workspace? workspace;

  /// Opens a conversation; null starts a new one. Resolves once it closes.
  final Future<void> Function(HrAdvisorThread? thread) onOpen;
  final String? selected;
  final bool heading;
  final bool scrolls;

  /// The conversation shown beside the list was deleted.
  final VoidCallback? onGone;

  /// Bumped by the conversation beside it when its name or newest message
  /// changes: the list reads again.
  final int version;

  @override
  State<AdvisorPane> createState() => _AdvisorPaneState();
}

class _AdvisorPaneState extends State<AdvisorPane> {
  List<HrAdvisorThread> _threads = const [];
  final _find = TextEditingController();
  bool _current = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    // Read on arrival, and again whenever its page is back on top (a
    // conversation opened by its address may have changed the list).
    final current = ModalRoute.isCurrentOf(context) ?? true;
    if (current && !_current) _reload();
    _current = current;
  }

  @override
  void dispose() {
    _find.dispose();
    super.dispose();
  }

  @override
  void didUpdateWidget(AdvisorPane old) {
    super.didUpdateWidget(old);
    // A new conversation got its thread: it joins the list.
    if (old.selected != widget.selected || old.version != widget.version) _reload();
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

  Future<void> _menu(String what, HrAdvisorThread th) async {
    final changed = what == 'rename'
        ? await renameConversation(context, widget.core, th)
        : await deleteConversation(context, widget.core, th);
    if (!changed) return;
    await _reload();
    if (what == 'delete' && th.id == widget.selected) widget.onGone?.call();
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
    // Past ten conversations, a box finds one by its words.
    final query = _find.text.trim().toLowerCase();
    final shown = query.isEmpty
        ? _threads
        : [
            for (final th in _threads)
              if (th.title.toLowerCase().contains(query)) th,
          ];
    final children = <Widget>[
      if (widget.heading) ...[
        HrHeading(context.t(HrCommon.advisorTitle)),
        const SizedBox(height: Space.md),
      ],
      // A phone's button spans the row; a computer's keeps its size.
      if (wide) Align(alignment: AlignmentDirectional.centerStart, child: start) else start,
      const SizedBox(height: Space.md),
      HrCard(
        title: context.t(HrAdvisor.conversations),
        children: [
          if (_threads.length > 10)
            Padding(
              padding: const EdgeInsets.only(bottom: Space.sm),
              child: TextField(
                key: const ValueKey('find-conversation'),
                controller: _find,
                onChanged: (_) => setState(() {}),
                decoration: InputDecoration(
                  prefixIcon: const Icon(LucideIcons.search, size: 18),
                  hintText: context.t(HrAdvisor.findConversation),
                  isDense: true,
                ),
              ),
            ),
          if (_threads.isEmpty) Quiet(context.t(HrAdvisor.noConversations)),
          if (_threads.isNotEmpty && shown.isEmpty) Quiet(context.t(HrAdvisor.noneFound)),
          if (shown.isNotEmpty)
            CappedList(
              count: shown.length,
              cap: 3,
              toggleKey: 'conversation-cap',
              row: (i) {
                final th = shown[i];
                return ListTile(
                  key: ValueKey('thread-${th.id}'),
                  // Beside a detail, the chosen row stands out on its own wash.
                  contentPadding: EdgeInsetsDirectional.only(start: widget.scrolls ? Space.sm : 0),
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(Radii.control)),
                  selected: th.id == widget.selected,
                  selectedColor: t.text1,
                  selectedTileColor: t.signalSoft,
                  title: Text(th.title, maxLines: 2, overflow: TextOverflow.ellipsis),
                  subtitle: Text(
                    [
                      _when(context, th.updatedAt),
                      if (th.local) context.t(HrAdvisor.onDevice),
                    ].where((w) => w.isNotEmpty).join(' · '),
                    style: TextStyle(color: t.text3, fontSize: TypeScale.label),
                  ),
                  trailing: PopupMenuButton<String>(
                    key: ValueKey('thread-more-${th.id}'),
                    tooltip: context.tf(HrAdvisor.more, {'title': th.title}),
                    icon: Icon(LucideIcons.ellipsisVertical, color: t.text3, size: 18),
                    onSelected: (w) => _menu(w, th),
                    itemBuilder: (context) => [
                      PopupMenuItem(
                        key: const ValueKey('thread-rename'),
                        value: 'rename',
                        child: Text(context.t(HrAdvisor.rename)),
                      ),
                      PopupMenuItem(
                        key: const ValueKey('thread-delete'),
                        value: 'delete',
                        child: Text(context.t(HrAdvisor.delete)),
                      ),
                    ],
                  ),
                  onTap: () => _open(th),
                );
              },
              showAllLabel: () => context.tf(HrCommon.showAll, {'n': '${shown.length}'}),
              showFewerLabel: context.t(HrCommon.showFewer),
            ),
        ],
      ),
      ListTile(
        key: const ValueKey('advisor-settings'),
        contentPadding: EdgeInsets.zero,
        leading: const Icon(LucideIcons.cpu),
        title: Text(context.t(HrAdvisor.thinksTitle)),
        trailing: Icon(LucideIcons.chevronRight, color: t.text3),
        onTap: () => Navigator.of(context).push(thinksRoute(widget.core, widget.models)),
      ),
      ListTile(
        key: const ValueKey('open-estimates'),
        contentPadding: EdgeInsets.zero,
        leading: const Icon(LucideIcons.calculator),
        title: Text(context.t(HrAdvisor.estimates)),
        trailing: Icon(LucideIcons.chevronRight, color: t.text3),
        onTap: () => Navigator.of(context).push(estimatesRoute(widget.core)),
      ),
      // Beside a conversation the disclaimer is under the conversation.
      if (!widget.scrolls) ...[
        const SizedBox(height: Space.md),
        Quiet(context.t(HrCommon.disclaimer)),
      ],
    ];
    if (!widget.scrolls) {
      return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: children);
    }
    return ListView(primary: false, padding: const EdgeInsets.all(Space.lg), children: children);
  }
}

/// Ellis's tab: ask, the conversations, the estimates.
class AdvisorScreen extends StatelessWidget {
  const AdvisorScreen({super.key, required this.core, required this.models, this.workspace});
  final CorePort core;
  final DeviceModels models;
  final Workspace? workspace;

  @override
  Widget build(BuildContext context) {
    Future<void> open(HrAdvisorThread? th, {bool instant = false}) =>
        Navigator.of(context)
            .push(conversationRoute(core, models, th, workspace: workspace, instant: instant));
    if (showsTwoPanes(context)) {
      return DutivaPage(
        appBar: false,
        width: PageWidth.working,
        body: TwoPanes(
          list: AdvisorPane(
            core: core,
            models: models,
            workspace: workspace,
            heading: true,
            scrolls: true,
            onOpen: (th) => open(th, instant: true),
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
      children: [AdvisorPane(core: core, models: models, workspace: workspace, onOpen: open)],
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

/// What to ask first, from the workspace: an overdue task, the policies an
/// employer this size needs, notice in its province, an accommodation.
List<String> ellisStarters(BuildContext context, Workspace? w) {
  final counts = <String, int>{};
  for (final p in w?.people ?? const <HrPerson>[]) {
    final j = p.jurisdiction;
    if (j.isNotEmpty) counts[j] = (counts[j] ?? 0) + 1;
  }
  final top = counts.isEmpty
      ? null
      : (counts.entries.toList()..sort((a, b) => b.value.compareTo(a.value))).first.key;
  final place = context.t(switch (top) {
    'Ontario' => HrAdvisor.whereOntario,
    'Quebec' => HrAdvisor.whereQuebec,
    'British Columbia' => HrAdvisor.whereBritishColumbia,
    'Alberta' => HrAdvisor.whereAlberta,
    'Federal' || 'Remote Federal' => HrAdvisor.whereFederal,
    _ => HrAdvisor.whereUnknown,
  });
  final day = today();
  final overdue = [
    for (final t in w?.tasks ?? const <HrTask>[])
      if (t.status != 'completed' &&
          t.status != 'cancelled' &&
          t.dueDate != null &&
          t.dueDate!.compareTo(day) < 0)
        t,
  ];
  final n = w?.headcount ?? 0;
  return [
    if (overdue.isNotEmpty) context.tf(HrAdvisor.starterOverdue, {'task': overdue.first.title}),
    if (n == 0)
      context.tf(HrAdvisor.starterFirstHire, {'where': place})
    else if (w != null && w.policies.isEmpty)
      context.tf(HrAdvisor.starterPolicies, {'n': '$n', 'where': place}),
    context.tf(HrAdvisor.starterNotice, {'years': '5', 'where': place}),
    context.t(HrAdvisor.starterAccommodation),
  ].take(4).toList();
}

class ConversationScreen extends StatefulWidget {
  const ConversationScreen({
    super.key,
    required this.core,
    required this.models,
    this.workspace,
    this.threadId,
    this.title,
  });
  final CorePort core;
  final DeviceModels models;
  final Workspace? workspace;
  final String? threadId;

  /// The conversation's name, when the list knew it.
  final String? title;

  @override
  State<ConversationScreen> createState() => _ConversationScreenState();
}

class _ConversationScreenState extends State<ConversationScreen> {
  final _input = TextEditingController();
  final _field = FocusNode();
  final _follow = ConversationFollow();
  late String? _thread = widget.threadId;
  late String? _title = widget.title;
  List<HrAdvisorMessage> _earlier = const [];
  List<HrAttachment> _files = const [];
  final _exchanges = <Exchange>[];
  bool _busy = false;
  Msg? _error;
  int _version = 0;

  bool _asked = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    // Read once, in the person's language.
    if (_asked || _thread == null) return;
    _asked = true;
    _load();
  }

  @override
  void dispose() {
    _input.dispose();
    _field.dispose();
    _follow.dispose();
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

  Future<HrAdvisorThread?> _threadOf(String id) async {
    try {
      for (final th in await widget.core.advisorThreads()) {
        if (th.id == id) return th;
      }
    } on Failure {
      // Unnamed, then.
    }
    return null;
  }

  Future<void> _load() async {
    final lang = context.isFrench ? 'fr' : 'en';
    try {
      final m = await widget.core.advisorMessages(_thread!, lang);
      final th = await _threadOf(_thread!);
      if (!mounted) return;
      setState(() {
        _earlier = m;
        _title = th?.title ?? _title;
      });
      // It opens at its newest message.
      _follow.toEnd();
    } on Failure {
      // Shown empty; a send still works.
    }
  }

  Future<void> _send([String? words]) async {
    final text = (words ?? _input.text).trim();
    if ((text.isEmpty && _files.isEmpty) || _busy) return;
    final lang = context.isFrench ? 'fr' : 'en';
    final x = Exchange(text, files: [for (final f in _files) f.name]);
    setState(() {
      _busy = true;
      _error = null;
      _exchanges.add(x);
      if (words == null) _input.clear();
    });
    _follow.toEnd();
    try {
      final r = await askAdvisor(
        widget.core,
        widget.models,
        threadId: _thread,
        text: text,
        lang: lang,
        onWords: (soFar) {
          if (mounted) setState(() => x.partial = soFar);
        },
      );
      Feel.commit();
      final first = _thread == null && r.threadId != null;
      setState(() {
        x
          ..reply = r
          ..crisis = r.kind == 'crisis'
          ..others = r.others;
        if (r.threadId != null) _thread = r.threadId;
        _files = const [];
        _version++;
      });
      // A new conversation takes its own address once it has a thread
      // (nothing it showed is lost: the core kept the turn).
      if (first && r.actions.isEmpty && mounted) {
        final th = await _threadOf(r.threadId!);
        if (th != null && mounted) {
          await Navigator.of(context).pushReplacement(
            conversationRoute(
              widget.core,
              widget.models,
              th,
              workspace: widget.workspace,
              instant: true,
            ),
          );
          return;
        }
      }
      _follow.toNewest();
    } on Failure catch (f) {
      setState(() {
        _exchanges.remove(x);
        if (words == null) _input.text = text;
        _error = f.code == 'no_device_model' ? HrAdvisor.errNoDeviceModel : advisorFailure(f);
      });
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _rename() async {
    final id = _thread;
    if (id == null) return;
    final th = await _threadOf(id);
    if (th == null || !mounted) return;
    if (await renameConversation(context, widget.core, th)) {
      final again = await _threadOf(id);
      if (mounted) {
        setState(() {
          _title = again?.title ?? _title;
          _version++;
        });
      }
    }
  }

  Future<void> _delete() async {
    final id = _thread;
    if (id == null) return;
    final th = await _threadOf(id);
    if (th == null || !mounted) return;
    if (await deleteConversation(context, widget.core, th) && mounted) {
      Navigator.of(context).pop();
    }
  }

  Widget _bubble(BuildContext context, String role, String text, {Key? key}) {
    final t = DutivaTokens.of(context);
    final mine = role == 'user';
    return AnswerWidth(
      key: key,
      mine: mine,
      child: Container(
        margin: const EdgeInsets.only(bottom: Space.xs),
        padding: const EdgeInsets.all(Space.md),
        decoration: BoxDecoration(
          color: mine ? t.raised : t.panel,
          borderRadius: BorderRadius.circular(Radii.panel),
          border: Border.all(color: t.line),
        ),
        child: mine ? Text(text) : MarkdownText(text, onLink: (url) => launchUrl(Uri.parse(url))),
      ),
    );
  }

  /// A reply with what it showed when it came, its Copy, and (the newest,
  /// stopped too soon) the way to ask for the rest.
  Widget _reply(
    BuildContext context, {
    required String text,
    String? jurisdiction,
    List<String> legalBasis = const [],
    List<String> notes = const [],
    bool review = false,
    bool cutShort = false,
    bool newest = false,
    List<HrProposedAction> actions = const [],
  }) {
    final t = DutivaTokens.of(context);
    return Column(
      key: newest ? _follow.newest : null,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _bubble(context, 'assistant', text),
        Wrap(
          crossAxisAlignment: WrapCrossAlignment.center,
          spacing: Space.sm,
          children: [
            CopyReply(text),
            if (jurisdiction != null) Quiet('${context.t(HrAdvisor.jurisdiction)}: $jurisdiction'),
          ],
        ),
        if (legalBasis.isNotEmpty)
          Quiet('${context.t(HrAdvisor.legalBasis)}: ${legalBasis.join('; ')}'),
        for (final n in notes) Text(n, style: TextStyle(color: t.warn)),
        if (review) Text(context.t(HrAdvisor.review), style: TextStyle(color: t.warn)),
        if (cutShort && newest)
          CutShortNotice(
            enabled: !_busy,
            onContinue: () => _send(context.t(ConversationText.keepGoingAsk)),
          ),
        const SizedBox(height: Space.sm),
        for (final a in actions) ActionCard(core: widget.core, action: a),
      ],
    );
  }

  /// What to ask, in a conversation with nothing in it yet.
  Widget _empty(BuildContext context) => Padding(
    padding: const EdgeInsets.only(bottom: Space.md),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Quiet(context.t(HrAdvisor.emptyIntro)),
        const SizedBox(height: Space.md),
        Wrap(
          spacing: Space.sm,
          runSpacing: Space.sm,
          children: [
            for (final (i, s) in ellisStarters(context, widget.workspace).indexed)
              ActionChip(
                key: ValueKey('starter-$i'),
                label: Text(s),
                onPressed: () {
                  _input.text = s;
                  _input.selection = TextSelection.collapsed(offset: s.length);
                  _field.requestFocus();
                },
              ),
          ],
        ),
      ],
    ),
  );

  @override
  Widget build(BuildContext context) {
    final underWay = _earlier.isNotEmpty || _exchanges.isNotEmpty;
    final lastEarlier = _exchanges.isEmpty
        ? _earlier.lastIndexWhere((m) => m.role == 'assistant')
        : -1;
    final talk = Column(
      children: [
        Expanded(
          child: SelectionArea(
            child: ListView(
              controller: _follow.scroll,
              keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
              padding: const EdgeInsets.all(Space.lg),
              children: [
                DeviceSetupGate(
                  brain: widget.core.advisorBrain,
                  port: widget.models,
                  assistant: HrCommon.advisor,
                  warmUp: warmUpOf(widget.models),
                  // Above a conversation under way, one line until opened.
                  folded: underWay,
                ),
                if (!underWay) _empty(context),
                for (final (i, m) in _earlier.indexed)
                  if (m.role == 'assistant')
                    _reply(
                      context,
                      text: m.content,
                      jurisdiction: m.jurisdiction,
                      legalBasis: m.legalBasis,
                      notes: m.notes,
                      review: m.professionalReview,
                      cutShort: m.cutShort,
                      newest: i == lastEarlier,
                    )
                  else
                    _bubble(context, m.role, m.content),
                for (final (i, x) in _exchanges.indexed) ...[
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
                    _reply(
                      context,
                      text: r.reply,
                      jurisdiction: r.jurisdiction,
                      legalBasis: r.legalBasis,
                      notes: r.notes,
                      review: r.professionalReview,
                      cutShort: r.cutShort,
                      newest: i == _exchanges.length - 1,
                      actions: r.actions,
                    )
                  else if (x.partial.isNotEmpty)
                    _bubble(context, 'assistant', x.partial),
                ],
                if (_busy && (_exchanges.isEmpty || _exchanges.last.partial.isEmpty))
                  Quiet(context.t(HrAdvisor.thinking)),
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
            crossAxisAlignment: CrossAxisAlignment.center,
            children: [
              IconButton(
                key: const ValueKey('advisor-attach'),
                tooltip: context.t(HrAdvisor.attach),
                onPressed: _busy ? null : _attach,
                icon: const Icon(LucideIcons.paperclip),
              ),
              const SizedBox(width: Space.xs),
              Expanded(
                child: SendOnEnter(
                  controller: _input,
                  enabled: !_busy,
                  onSend: _send,
                  child: TextField(
                    key: const ValueKey('advisor-input'),
                    controller: _input,
                    focusNode: _field,
                    minLines: 1,
                    maxLines: 6,
                    textInputAction: TextInputAction.newline,
                    decoration: InputDecoration(
                      hintText: onComputer
                          ? '${context.t(HrAdvisor.ask)} · ${context.t(ConversationText.enterSends)}'
                          : context.t(HrAdvisor.ask),
                    ),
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
    final title = _title ?? context.t(HrAdvisor.newConversation);
    final more = _thread == null
        ? null
        : PopupMenuButton<String>(
            key: const ValueKey('conversation-more'),
            tooltip: context.tf(HrAdvisor.more, {'title': title}),
            icon: const Icon(LucideIcons.ellipsisVertical),
            onSelected: (w) => w == 'rename' ? _rename() : _delete(),
            itemBuilder: (context) => [
              PopupMenuItem(value: 'rename', child: Text(context.t(HrAdvisor.rename))),
              PopupMenuItem(
                key: const ValueKey('conversation-delete'),
                value: 'delete',
                child: Text(context.t(HrAdvisor.delete)),
              ),
            ],
          );
    if (showsTwoPanes(context)) {
      // The list keeps its heading; the conversation has its own title and
      // closes in place (Escape too).
      final t = DutivaTokens.of(context);
      return DutivaPage(
        appBar: false,
        width: PageWidth.working,
        selectable: false,
        body: TwoPanes(
          list: AdvisorPane(
            core: widget.core,
            models: widget.models,
            workspace: widget.workspace,
            heading: true,
            scrolls: true,
            selected: _thread,
            version: _version,
            onGone: () => Navigator.of(context).maybePop(),
            onOpen: (th) async {
              if (th != null && th.id == _thread) return;
              await Navigator.of(context).pushReplacement(
                conversationRoute(
                  widget.core,
                  widget.models,
                  th,
                  workspace: widget.workspace,
                  instant: true,
                ),
              );
            },
          ),
          detail: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(Space.lg, Space.md, Space.sm, 0),
                child: Row(
                  children: [
                    Expanded(
                      child: Text(
                        title,
                        key: const ValueKey('conversation-title'),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: Theme.of(context).textTheme.titleMedium?.copyWith(color: t.text1),
                      ),
                    ),
                    ?more,
                    IconButton(
                      key: const ValueKey('conversation-close'),
                      tooltip: context.t(HrAdvisor.close),
                      icon: const Icon(LucideIcons.x),
                      onPressed: () => Navigator.of(context).maybePop(),
                    ),
                  ],
                ),
              ),
              Expanded(child: talk),
            ],
          ),
        ),
      );
    }
    return DutivaPage(title: title, actions: [?more], selectable: false, body: talk);
  }
}
