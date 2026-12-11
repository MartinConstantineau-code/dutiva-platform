// Mira's conversation as a screen: what was said, oldest at the top, the
// reply streaming in, and the composer with the 9-8-8 notice under it,
// always visible (the web's MiraChat). An empty conversation offers three
// starters that fill the composer. Her proposals to remember something
// wait for the member's answer.
//
// Her conversations open from the app bar (a new one keeps the old); the
// member's newest message can be taken back to edit and resend; her
// replies take "Helpful" or "Not helpful", and Copy. Her newest reply,
// stopped before it was finished, asks for the rest in one tap; an answer
// keeps a readable width; on a computer Enter sends (the Advisor audit,
// 2026-11-30, for every assistant).
//
// Voice (ADR-0003): a mic in the composer, "Read aloud" under her replies,
// voice replies (a preference), and the voice call, which takes the
// composer's place while it lasts. Each shows only where the device or
// the product's speech service can do it.
//
// Her figure (docs/plans/mira-avatar.md, C1): small, at the top of an
// empty conversation and in the app bar once it has turns, listening while
// the member writes and thinking while she replies; her face on the call's
// strip; and the video call, the same call with her full screen, from its
// own button beside the voice call's (it needs no voice on the device:
// captions alone will do).
//
// Not native yet: the screener proposal.

import 'dart:async';
import 'dart:math' as math;

import 'package:dutiva_assistant/dutiva_assistant.dart'
    show AnswerWidth, CopyReply, CutShortNotice, SendOnEnter, endsMidSentence;
import 'package:dutiva_bridge/wellness.dart';
import 'package:dutiva_design/frame.dart' show onComputer;
import 'package:dutiva_design/markdown.dart';
import 'package:dutiva_design/wellness.dart';
import 'package:dutiva_device_ai/dutiva_device_ai.dart'
    show DeviceAiSetup, DeviceAiWarmUp, DeviceSetupGate;
import 'package:dutiva_l10n/dutiva_l10n.dart';
import 'package:dutiva_l10n/wellness.dart';
import 'package:dutiva_mira/dutiva_mira.dart' show MiraView;
import 'package:flutter/gestures.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter/rendering.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import 'package:image_picker/image_picker.dart';

import 'package:url_launcher/url_launcher.dart';

import 'adaptive.dart';
import 'app_lock.dart';
import 'calendar.dart';
import 'failures.dart';
import 'knowledge_screen.dart';
import 'library_screen.dart';
import 'mira.dart';
import 'mira_bubble.dart';
import 'mira_figure.dart';
import 'reach_988.dart';
import 'sections.dart';
import 'settings.dart';
import 'strings.dart';
import 'vault.dart';
import 'video_call_screen.dart';
import 'voice.dart';

class MiraScreen extends StatefulWidget {
  const MiraScreen({
    super.key,
    required this.mira,
    required this.vault,
    this.speech,
    this.openPractices,
    this.onExercise,
  });
  final MiraConversation mira;

  /// The member's vault: a source's title opens the read in its library
  /// or the topic in its Knowledge Centre.
  final Vault vault;

  /// Listening and speaking, where the app has them.
  final Speech? speech;

  /// Opens the guided practices (the web's "Practices" in her drawer).
  final VoidCallback? openPractices;

  /// Runs an exercise the member started from Mira's suggestion.
  final void Function(ExerciseRun run)? onExercise;

  @override
  State<MiraScreen> createState() => _MiraScreenState();
}

class _MiraScreenState extends State<MiraScreen> {
  final _scroll = ScrollController();

  MiraConversation get mira => widget.mira;

  /// The voice call, while there is one.
  CallController? _call;
  Prefs? _prefs;
  String _lang = 'en';

  /// What a source line can name, asked of the core once for the
  /// screen, never once per reply: the Knowledge Centre's topics, and
  /// the shelf's reads in the app's language (re-asked when it turns).
  /// `_topicsAsked` marks the request out the way `_readsLang` does —
  /// a streaming reply notices many times before the answer lands —
  /// and a failure leaves room for one retry at the next notice.
  List<KnowledgeTopic>? _topics;
  bool _topicsAsked = false;
  int _topicsTries = 0;
  List<LibraryRead>? _reads;
  String? _readsLang;

  late final AppLifecycleListener _lifecycle;

  /// Whether this device can place the call (a tablet or laptop often
  /// cannot): the crisis card then says how to reach 9-8-8 another way.
  bool _canDial = true;

  @override
  void initState() {
    super.initState();
    canLaunchUrl(Uri(scheme: 'tel', path: '988')).then((v) {
      if (mounted && _canDial != v) setState(() => _canDial = v);
    }).ignore();
    // The floor goes with the app: backgrounding stops her voice and
    // closes the mic (nothing plays or listens hidden); returning picks
    // the call back up where its machine left it.
    _lifecycle = AppLifecycleListener(
      onPause: () {
        _call?.pause();
        unawaited(widget.speech?.stopReading());
      },
      onResume: () => _call?.resume(),
    );
    mira.draft.addListener(_rebuild);
    mira.onReply = _replied;
    mira.addListener(_sourceLookups);
    mira.addListener(_followNewest);
    _sourceLookups();
    // While her screen is open a held turn retries on a backoff.
    mira.watchUnsent();
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _prefs = PrefsScope.maybeOf(context);
    _lang = context.isFrench ? 'fr' : 'en';
    // A language turn asks the shelf again, in the other language.
    _sourceLookups();
    // The app lock covered the screen (it stays mounted beneath): the
    // call ends, so no mic or wake lock runs behind the lock.
    if (AppLock.lockedOf(context) && _call != null) scheduleMicrotask(_endCall);
    // Whether Mira can float as a bubble here (Android 11+), asked once.
    final bubble = BubbleScope.of(context);
    if (!identical(bubble, _bubblePort)) {
      _bubblePort = bubble;
      unawaited(
        bubble.state().then((s) {
          if (mounted) setState(() => _bubble = s);
        }),
      );
    }
  }

  BubblePort? _bubblePort;
  BubbleState _bubble = BubbleState.unsupported;

  /// "Float as a bubble" is offered where the device has bubbles, never
  /// inside the bubble itself.
  bool get _canFloat =>
      _bubble != BubbleState.unsupported && !(_bubblePort?.inBubble.value ?? false);

  /// Her face for the bubble's icon: the bar's still avatar.
  Widget get _avatar => TabFigure(mira: mira, view: MiraView.close, room: true, animate: false);

  void _float() => unawaited(floatMira(context, avatar: _avatar));

  @override
  void dispose() {
    _lifecycle.dispose();
    mira.draft.removeListener(_rebuild);
    mira.removeListener(_sourceLookups);
    mira.removeListener(_followNewest);
    mira.unwatchUnsent();
    // Her voice goes with her screen: nothing reads on with no Stop shown.
    unawaited(widget.speech?.stopReading());
    // A call asked for but never started does not wait for the next
    // time she opens: the member asked once, in Talk, for now.
    mira.callRequested = false;
    if (mira.onReply == _replied) mira.onReply = null;
    _call?.dispose();
    _scroll.dispose();
    super.dispose();
  }

  void _rebuild() => setState(() {});

  /// What was newest when last looked at: a new message, a turn starting
  /// or the crisis card arriving brings the conversation back to its
  /// newest end, even when the member had scrolled up.
  (int, bool, bool) _newest = (0, false, false);

  void _followNewest() {
    final now = (mira.messages.length, mira.pendingText != null, mira.crisis != null);
    if (now == _newest) return;
    final grew = now.$1 > _newest.$1 || (now.$2 && !_newest.$2) || (now.$3 && !_newest.$3);
    _newest = now;
    if (!grew) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || !_scroll.hasClients || _scroll.offset <= 0) return;
      _scroll.animateTo(
        0,
        duration: MediaQuery.disableAnimationsOf(context) ? Duration.zero : WellnessMotion.settle,
        curve: Curves.easeOutCubic,
      );
    });
  }

  /// Asks the core for what the visible source lines could open, once
  /// each. A reply can arrive after the screen opens, so the check runs
  /// on every build and notice but each list is fetched at most twice
  /// (once, and once more if it failed; reads: once per language).
  void _sourceLookups() {
    final core = widget.vault.core;
    final sources = mira.messages.expand((m) => m.sources);
    if (_topics == null &&
        !_topicsAsked &&
        _topicsTries < 2 &&
        sources.any((s) => s.kind == 'topic')) {
      _topicsAsked = true;
      _topicsTries++;
      core
          .knowledgeTopics()
          .then((topics) {
            if (mounted) setState(() => _topics = topics);
          })
          .catchError((_) {
            _topicsAsked = false;
          });
    }
    if ((_reads == null || _readsLang != _lang) && sources.any((s) => s.kind == 'member')) {
      final lang = _lang;
      _readsLang = lang;
      core.libraryReads(lang).catchError((_) => <LibraryRead>[]).then((reads) {
        if (mounted && _readsLang == lang) setState(() => _reads = reads);
      });
    }
  }

  /// Voice replies: her new reply, read aloud (a call speaks for itself).
  void _replied(MiraMessage reply) {
    final speech = widget.speech;
    if (speech == null || _call != null || _prefs?.voiceReplies != true) return;
    unawaited(speech.read(reply.id, reply.content, _lang));
  }

  /// A video call needs only a way to listen: with no voice on the device
  /// her words show as captions.
  bool get _canVideo {
    final speech = widget.speech;
    return speech != null &&
        !mira.preview &&
        mira.threadId != null &&
        speech.listenRoute(_lang) != null;
  }

  /// A voice call needs her voice too.
  bool get _canCall => _canVideo && widget.speech!.canSpeak(_lang);

  void _startCall() {
    final speech = widget.speech!;
    if (!speech.canSpeak(_lang)) return;
    _begin(speech);
  }

  /// The video call: a call that opens with her greeting, shown full
  /// screen. Back returns to the strip; the call goes on.
  void _startVideo() {
    final call = _begin(widget.speech!, greeting: context.t(WellnessVoice.greeting));
    if (call != null) _openVideo(call);
  }

  CallController? _begin(Speech speech, {String? greeting}) {
    final ear = speech.ear(_lang);
    if (ear == null || mira.status != MiraStatus.idle) return null;
    Feel.commit();
    unawaited(speech.stopReading());
    // Between calls, never inside one: the facts June's load measured
    // may be stale (power saver, warmth, free memory), so the stored
    // plans are re-asked with a fresh read before this call's speaker
    // is made. The answer lands a moment later — the call after this
    // one already hears it — unless it arrived in time.
    unawaited(speech.refreshLocalFacts());
    final call = CallController(
      machine: speech.newCall(),
      mira: mira,
      ear: ear,
      speaker: speech.speaker(_lang),
      lang: _lang,
      onEarUnavailable: speech.earUnavailable,
    );
    setState(() => _call = call);
    call.start(greeting: greeting);
    return call;
  }

  void _openVideo(CallController call) => unawaited(openVideoCall(context, call, onEnd: _endCall));

  void _endCall() {
    final call = _call;
    if (call == null) return;
    // A call asked for while this one ran waits no longer: ending a
    // call never starts another.
    mira.callRequested = false;
    setState(() => _call = null);
    call.dispose();
    // Between calls: the device's facts may have moved during this one
    // (power saver, warmth, memory) — the stored plans hear the new
    // read before the next call is made.
    unawaited(widget.speech?.refreshLocalFacts());
  }

  /// The conversation has turns: her small figure moves to the app bar.
  bool get _turns => mira.messages.isNotEmpty || mira.pendingText != null;

  @override
  Widget build(BuildContext context) {
    final t = WellnessTokens.of(context);
    final text = Theme.of(context).textTheme;
    return ListenableBuilder(
      listenable: Listenable.merge([mira, ?widget.speech]),
      builder: (context, _) {
        // A voice call asked for from Talk's row: start it once she can
        // take one. The flag stays until then — her thread still
        // loading, say — and a notice after the load tries again. This
        // sits in the builder, not the state's build: her notices
        // rebuild this closure, and on a wide window she is already
        // open beside the inbox, so no fresh build comes to notice it.
        if (mira.callRequested && _call == null) {
          WidgetsBinding.instance.addPostFrameCallback((_) {
            if (!mounted || !mira.callRequested || _call != null) return;
            if (_canCall && mira.status == MiraStatus.idle) {
              mira.callRequested = false;
              _startCall();
            }
          });
        }
        return Scaffold(
          backgroundColor: Colors.transparent,
          appBar: AppBar(
            // Clear over the page; once the conversation slides under it,
            // a wash of the page colour, so no line is cut mid-word.
            backgroundColor: WidgetStateColor.resolveWith(
              (s) => s.contains(WidgetState.scrolledUnder)
                  ? t.bg.withValues(alpha: 0.94)
                  : Colors.transparent,
            ),
            scrolledUnderElevation: 0,
            surfaceTintColor: Colors.transparent,
            actions: [
              if (_call == null && _canVideo)
                IconButton(
                  key: const ValueKey('video-start'),
                  tooltip: context.t(WellnessVoice.videoStart),
                  icon: const Icon(LucideIcons.video),
                  onPressed: mira.status == MiraStatus.idle ? _startVideo : null,
                ),
              if (_call == null && _canCall)
                IconButton(
                  key: const ValueKey('call-start'),
                  tooltip: context.t(WellnessVoice.callStart),
                  icon: const Icon(LucideIcons.phone),
                  onPressed: mira.status == MiraStatus.idle ? _startCall : null,
                ),
              // On a phone her earlier conversations and the practices sit
              // behind one menu, so her name and presence line keep the bar;
              // on a wide window each has its own button.
              if (MediaQuery.sizeOf(context).width >= wellnessWideBreakpoint) ...[
                if (_canFloat && !mira.preview)
                  IconButton(
                    key: const ValueKey('mira-float'),
                    tooltip: context.t(WellnessMira.floatBubble),
                    icon: const Icon(LucideIcons.pictureInPicture2),
                    onPressed: _float,
                  ),
                if (!mira.preview)
                  IconButton(
                    key: const ValueKey('mira-threads'),
                    tooltip: context.t(WellnessMira.threads),
                    icon: const Icon(LucideIcons.history),
                    onPressed: () => _showThreads(context),
                  ),
                if (widget.openPractices != null && !mira.preview)
                  TextButton(
                    key: const ValueKey('mira-practices'),
                    onPressed: widget.openPractices,
                    child: Text(context.t(WellnessExercise.practices)),
                  ),
              ] else if (!mira.preview)
                PopupMenuButton<String>(
                  key: const ValueKey('mira-more'),
                  tooltip: context.t(WellnessMira.more),
                  icon: const Icon(LucideIcons.ellipsis),
                  onOpened: Feel.selection,
                  onSelected: (choice) => switch (choice) {
                    'threads' => _showThreads(context),
                    'float' => _float(),
                    _ => widget.openPractices?.call(),
                  },
                  itemBuilder: (context) => [
                    PopupMenuItem(
                      key: const ValueKey('mira-threads'),
                      value: 'threads',
                      child: ListTile(
                        contentPadding: EdgeInsets.zero,
                        leading: const Icon(LucideIcons.history),
                        title: Text(context.t(WellnessMira.threads)),
                      ),
                    ),
                    if (_canFloat)
                      PopupMenuItem(
                        key: const ValueKey('mira-float'),
                        value: 'float',
                        child: ListTile(
                          contentPadding: EdgeInsets.zero,
                          leading: const Icon(LucideIcons.pictureInPicture2),
                          title: Text(context.t(WellnessMira.floatBubble)),
                        ),
                      ),
                    if (widget.openPractices != null)
                      PopupMenuItem(
                        key: const ValueKey('mira-practices'),
                        value: 'practices',
                        child: ListTile(
                          contentPadding: EdgeInsets.zero,
                          leading: const Icon(LucideIcons.wind),
                          title: Text(context.t(WellnessExercise.practices)),
                        ),
                      ),
                  ],
                ),
            ],
            title: Row(
              children: [
                // Her small figure, once the conversation has turns (in a
                // call, her face is on the strip instead).
                if (_call == null && _turns && !mira.preview) ...[
                  ClipOval(
                    child: SizedBox.square(
                      dimension: 40,
                      child: TabFigure(
                        key: const ValueKey('mira-figure-bar'),
                        mira: mira,
                        view: MiraView.close,
                        room: true,
                        // An avatar: a still pose that follows her expression.
                        animate: false,
                      ),
                    ),
                  ),
                  const SizedBox(width: WellnessSpace.md),
                ],
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(context.t(WellnessCommon.mira), style: text.titleLarge),
                      Text(
                        context.t(WellnessMira.presence),
                        maxLines: 2,
                        softWrap: true,
                        overflow: TextOverflow.fade,
                        style: TextStyle(color: t.text3, fontSize: WellnessTypeScale.label),
                      ),
                      // The member's own model answers (ADR-0012): said
                      // quietly, under her presence line.
                      if (mira.local && !mira.preview)
                        Row(
                          key: const ValueKey('mira-local-line'),
                          children: [
                            Icon(LucideIcons.laptop, size: 12, color: t.text3),
                            const SizedBox(width: WellnessSpace.xs),
                            Flexible(
                              child: Text(
                                mira.brain == 'device'
                                    ? context.t(WellnessThinks.onDevice)
                                    : context.tf(WellnessMind.miraOnComputer, {
                                        'model': mira.localModelName ?? '',
                                      }),
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(color: t.text3, fontSize: WellnessTypeScale.label),
                              ),
                            ),
                          ],
                        ),
                    ],
                  ),
                ),
              ],
            ),
          ),
          body: SafeArea(
            top: false,
            child: ReadingColumn(
              Column(
                children: [
                  Expanded(
                    child: Semantics(label: context.t(WellnessMira.logLabel), child: _log(context)),
                  ),
                  if (_call case final call?)
                    CallStrip(call: call, onEnd: _endCall, onVideo: () => _openVideo(call))
                  else
                    _Composer(mira: mira, speech: widget.speech),
                ],
              ),
            ),
          ),
        );
      },
    );
  }

  Widget _log(BuildContext context) {
    final t = WellnessTokens.of(context);
    if (mira.preview) {
      return _Centered(child: Text(context.t(WellnessMira.error), textAlign: TextAlign.center));
    }
    // The spinner stands alone only with nothing safety-critical to show:
    // a crisis card and a held turn never wait on the network.
    if (mira.status == MiraStatus.loading &&
        mira.messages.isEmpty &&
        mira.crisis == null &&
        mira.unsent == null) {
      return _Centered(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const CircularProgressIndicator.adaptive(),
            const SizedBox(height: WellnessSpace.md),
            Text(context.t(WellnessMira.loading), style: TextStyle(color: t.text2)),
          ],
        ),
      );
    }
    final latestReply = mira.messages.where((x) => x.role != 'member').lastOrNull;
    final children = <Widget>[
      // Mira thinks on this device while Dutiva's cloud AI is off: until
      // a model here can answer, the way to get one (ADR-0018, amended).
      if (!mira.preview)
        DeviceSetupGate(
          brain: widget.vault.core.assistantBrain,
          port: DeviceAiSetup(mira.device),
          assistant: const Msg('Mira', 'Mira'),
          warmUp: () => mira.device.warmUp(),
        ),
      if (mira.hasMore)
        Center(
          child: TextButton(
            onPressed: mira.loadingEarlier ? null : mira.loadEarlier,
            child: Text(
              context.t(mira.loadingEarlier ? WellnessMira.earlierLoading : WellnessMira.earlier),
            ),
          ),
        ),
      if (mira.messages.isEmpty && mira.pendingText == null && mira.threadId != null) ...[
        // Mira herself, at the top of an empty conversation.
        if (_call == null)
          Center(
            child: SizedBox(
              width: 168,
              height: 196,
              // Still here too: her full drawing redrawn every frame held a phone's
              // browser near 12 frames a second. Her expression still follows
              // the conversation; she moves in calls.
              child: TabFigure(key: const ValueKey('mira-figure'), mira: mira, animate: false),
            ),
          ),
        _Bubble(mine: false, text: context.t(WellnessMira.empty)),
        const SizedBox(height: WellnessSpace.md),
        Wrap(
          spacing: WellnessSpace.sm,
          runSpacing: WellnessSpace.sm,
          children: [
            for (final seed in [
              WellnessMira.seedDay,
              WellnessMira.seedLog,
              WellnessMira.seedExplain,
            ])
              ActionChip(
                label: Text(context.t(seed)),
                onPressed: () {
                  Feel.selection();
                  mira.open(context.t(seed));
                },
              ),
          ],
        ),
      ],
      for (final m in mira.messages) ...[
        _Bubble(
          mine: m.role == 'member',
          text: [
            if (m.content.isNotEmpty) m.content,
            if (m.imageCount > 0) _photoLine(context, m.imageCount),
          ].join('\n'),
        ),
        if (m.role == 'member' &&
            m.id == mira.lastMine?.id &&
            mira.pendingText == null &&
            mira.status == MiraStatus.idle)
          Align(
            alignment: AlignmentDirectional.centerEnd,
            // A quiet aside, not a link: muted, small, with its pencil, so it
            // never reads as "that didn't send".
            child: TextButton.icon(
              key: ValueKey('mira-edit-${m.id}'),
              onPressed: () => mira.takeBack(m),
              style: TextButton.styleFrom(
                foregroundColor: t.text3,
                textStyle: const TextStyle(
                  fontSize: WellnessTypeScale.label,
                  fontWeight: FontWeight.w500,
                ),
                visualDensity: VisualDensity.compact,
              ),
              icon: const Icon(LucideIcons.pencil, size: 13),
              label: Text(context.t(WellnessMira.edit)),
            ),
          ),
        if (m.role != 'member')
          _Thumbs(mira: mira, message: m, speech: widget.speech, latest: identical(m, latestReply)),
        // Her newest reply stopped before it was finished: one tap asks for
        // the rest (into the box instead, when the member is writing).
        if (m.role != 'member' &&
            identical(m, latestReply) &&
            mira.pendingText == null &&
            endsMidSentence(m.content))
          CutShortNotice(
            enabled: mira.canSendNow,
            onContinue: () {
              final ask = context.t(ConversationText.keepGoingAsk);
              if (mira.draft.text.trim().isEmpty && mira.photos.isEmpty) {
                Feel.commit();
                mira.draft.text = ask;
                unawaited(mira.send(context.isFrench ? 'fr' : 'en'));
              } else {
                mira.open(ask);
              }
            },
          ),
        if (m.role == 'mira' && m.sources.isNotEmpty)
          _Sources(
            vault: widget.vault,
            sources: m.sources,
            topics: _topics,
            reads: _readsLang == _lang ? _reads : null,
          ),
        for (final p in m.proposals.where((p) => p.kind == 'memory'))
          _MemoryProposal(mira: mira, message: m, proposal: p),
        for (final p in m.proposals.where((p) => p.kind == 'guide_line' && p.guideSection != 's6'))
          _GuideProposal(mira: mira, message: m, proposal: p),
        for (final p in m.proposals.where((p) => p.kind == 'exercise' || p.kind == 'path'))
          _StartProposal(mira: mira, message: m, proposal: p, onExercise: widget.onExercise),
      ],
      if (mira.pendingText case final pending?) ...[
        _Bubble(
          mine: true,
          text: [
            if (pending.isNotEmpty) pending,
            if (mira.pendingPhotos > 0) _photoLine(context, mira.pendingPhotos),
          ].join('\n'),
        ),
        if (mira.streamed.isNotEmpty) _Bubble(mine: false, text: mira.streamed),
        _Waiting(mira: mira),
      ],
      if (mira.error case final e?)
        Padding(
          padding: const EdgeInsets.only(top: WellnessSpace.md),
          child: Row(
            children: [
              Expanded(
                child: Semantics(
                  liveRegion: true,
                  child: Text(
                    context.t(e),
                    key: const ValueKey('mira-error'),
                    style: TextStyle(color: t.clay, height: 1.5),
                  ),
                ),
              ),
              // A failed send put the words back in the composer: sending
              // again is the retry. A conversation that did not load needs one.
              if (mira.threadId == null)
                TextButton(onPressed: mira.load, child: Text(context.t(WellnessCommon.tryAgain))),
            ],
          ),
        ),
      // A held turn retrying shows as the pending bubble instead.
      if (mira.unsent case final held? when mira.pendingText == null) ...[
        _Bubble(
          mine: true,
          text: [
            if (held.text.isNotEmpty) held.text,
            if (held.photos.isNotEmpty) _photoLine(context, held.photos.length),
          ].join('\n'),
        ),
        Align(
          alignment: AlignmentDirectional.centerEnd,
          child: Text(
            context.t(WellnessMira.unsentNote),
            key: const ValueKey('mira-unsent'),
            style: TextStyle(
              color: t.text3,
              fontSize: WellnessTypeScale.label,
              fontStyle: FontStyle.italic,
            ),
          ),
        ),
        // A day old, it waits on the member instead of going by itself
        // (the core's age limit) — the route line and the card stay.
        if (held.stale)
          Align(
            alignment: AlignmentDirectional.centerEnd,
            child: Wrap(
              spacing: WellnessSpace.xs,
              children: [
                TextButton(
                  key: const ValueKey('unsent-send-now'),
                  onPressed: () {
                    Feel.commit();
                    unawaited(mira.sendNow());
                  },
                  child: Text(context.t(WellnessMira.unsentSendNow)),
                ),
                TextButton(
                  key: const ValueKey('unsent-remove'),
                  onPressed: () {
                    Feel.commit();
                    unawaited(mira.removeUnsent());
                  },
                  child: Text(context.t(WellnessMira.unsentRemove)),
                ),
              ],
            ),
          ),
      ],
      if (mira.crisis case final signal?)
        _CrisisCard(signal: signal, canDial: _canDial, onDismiss: mira.dismissCrisis),
    ];
    // Newest at the bottom, where the eye and the composer are.
    return ListView(
      controller: _scroll,
      reverse: true,
      padding: const EdgeInsets.fromLTRB(
        WellnessSpace.lg,
        WellnessSpace.lg,
        WellnessSpace.lg,
        WellnessSpace.md,
      ),
      children: children.reversed
          .map(
            // A sources row carries the same gap inside its own box —
            // padding here would clip the band its titles' room lives in.
            (w) => w is _Sources
                ? w
                : Padding(
                    padding: const EdgeInsets.only(bottom: WellnessSpace.sm),
                    child: w,
                  ),
          )
          .toList(),
    );
  }

  Future<void> _showThreads(BuildContext context) => showModalBottomSheet<void>(
    context: context,
    sheetAnimationStyle: motionStyle(context),
    useRootNavigator: true,
    isScrollControlled: true,
    showDragHandle: true,
    builder: (c) => _Threads(mira: mira),
  );
}

/// "Helpful" and "Not helpful" under one of her replies; a second tap on
/// the other replaces the answer.
class _Thumbs extends StatelessWidget {
  const _Thumbs({required this.mira, required this.message, this.speech, this.latest = true});
  final MiraConversation mira;
  final MiraMessage message;
  final Speech? speech;

  /// Her latest reply: the only one that asks how it landed. An earlier
  /// reply shows its thumbs only once rated, and keeps Read aloud.
  final bool latest;

  @override
  Widget build(BuildContext context) {
    final t = WellnessTokens.of(context);
    final now = mira.feedback[message.id];
    Widget thumb(String signal, IconData icon, Msg label) => IconButton(
      key: ValueKey('mira-$signal-${message.id}'),
      tooltip: context.t(label),
      isSelected: now == signal,
      visualDensity: VisualDensity.compact,
      iconSize: 16,
      color: now == signal ? t.accentStrong : t.text3,
      icon: Icon(icon),
      onPressed: () {
        Feel.selection();
        mira.rate(message, signal);
      },
    );
    final lang = context.isFrench ? 'fr' : 'en';
    final speech = this.speech;
    final reading = speech?.reading == message.id;
    return Row(
      children: [
        if (message.content.isNotEmpty) CopyReply(message.content),
        if (latest || now != null) ...[
          thumb('helpful', LucideIcons.thumbsUp, WellnessMira.helpful),
          thumb('unhelpful', LucideIcons.thumbsDown, WellnessMira.unhelpful),
        ],
        if (speech != null && speech.canRead(lang) && message.content.isNotEmpty)
          IconButton(
            key: ValueKey('mira-read-${message.id}'),
            tooltip: context.t(reading ? WellnessVoice.stopRead : WellnessVoice.speak),
            isSelected: reading,
            visualDensity: VisualDensity.compact,
            iconSize: 16,
            color: reading ? t.accentStrong : t.text3,
            icon: Icon(reading ? LucideIcons.square : LucideIcons.volume2),
            onPressed: () {
              Feel.selection();
              reading ? speech.stopReading() : speech.read(message.id, message.content, lang);
            },
          ),
      ],
    );
  }
}

/// "Sources: A · B" under a knowledge-backed reply — quiet, the web's
/// own line under MiraChat's bubbles: what she read, each title opening
/// what it names. A member read opens in the library; a topic its
/// Knowledge Centre page — plain text when it can't be found
/// (withdrawn, or not yet visible), never a dead link; a corpus source
/// its original in the browser — plain text without an https URL. A
/// member's message never gets the line, whatever its meta holds (the
/// core only fills `mira`'s).
class _Sources extends StatelessWidget {
  const _Sources({required this.vault, required this.sources, this.topics, this.reads});
  final Vault vault;
  final List<MiraSource> sources;

  /// The screen's once-fetched lookup lists, shared by every line.
  final List<KnowledgeTopic>? topics;
  final List<LibraryRead>? reads;

  /// What a source's title opens, or `null` for plain text. A member
  /// read's slug arrives in the reply's own language (the server names
  /// French reads `-fr` already); if the app's language has drifted
  /// from the reply's since, the other variant gets one try — add or
  /// strip `-fr`, never twice — else the shelf resolves it and opens
  /// alone. A corpus source opens only an https original: any other
  /// scheme, or a URL that won't parse, stays plain text.
  ({String? read, KnowledgeTopic? topic, Uri? url})? _target(MiraSource s, {required bool fr}) =>
      switch (s.kind) {
        'member' => (read: _readSlug(s.slug, fr), topic: null, url: null),
        'topic' => switch (topics?.where((t) => t.slug == s.slug).firstOrNull) {
          final t? => (read: null, topic: t, url: null),
          null => null,
        },
        'corpus' => switch (_httpsUrl(s.sourceUrl)) {
          final u? => (read: null, topic: null, url: u),
          null => null,
        },
        _ => null,
      };

  /// The slug as it came, or the other language's variant once, when it
  /// is the one the shelf has. The shelf itself answers for anything
  /// else (an unknown slug opens it without a read).
  String _readSlug(String slug, bool fr) {
    final slugs = reads?.map((r) => r.slug).toSet();
    if (slugs == null || slugs.contains(slug)) return slug;
    final other = fr
        ? (slug.endsWith('-fr') ? slug : '$slug-fr')
        : (slug.endsWith('-fr') ? slug.substring(0, slug.length - 3) : slug);
    return slugs.contains(other) ? other : slug;
  }

  static Uri? _httpsUrl(String? url) {
    final uri = url == null ? null : Uri.tryParse(url);
    return uri != null && uri.scheme == 'https' ? uri : null;
  }

  @override
  Widget build(BuildContext context) {
    final t = WellnessTokens.of(context);
    final fr = context.isFrench;
    final style = TextStyle(color: t.text3, fontSize: WellnessTypeScale.label, height: 1.5);
    final linkStyle = style.copyWith(
      decoration: TextDecoration.underline,
      decorationStyle: TextDecorationStyle.dotted,
      decorationColor: t.text3,
    );

    void open(MiraSource s) {
      final target = _target(s, fr: fr);
      if (target?.read case final read?) {
        Navigator.of(context).push(
          MaterialPageRoute<void>(
            builder: (_) => LibraryScreen(vault: vault, openRead: read),
          ),
        );
      } else if (target?.topic case final topic?) {
        openTopic(context, vault, topic);
      } else if (target?.url case final url?) {
        launchUrl(url);
      }
    }

    Widget title(MiraSource s) => _target(s, fr: fr) != null
        ? _LinkTitle(
            title: s.title,
            onOpen: () => open(s),
            style: linkStyle,
            hotColor: t.text2,
            focusColor: t.accent,
          )
        : ExcludeSemantics(child: Text(s.title, style: style));

    return SourcesRow(
      label: '${context.t(WellnessMira.sources)} ${sources.map((s) => s.title).join(', ')}',
      children: [
        Icon(LucideIcons.bookOpen, size: 11, color: t.text3),
        ExcludeSemantics(child: Text(context.t(WellnessMira.sources), style: style)),
        for (final (i, s) in sources.indexed) ...[
          if (i > 0) ExcludeSemantics(child: Text('·', style: style)),
          title(s),
        ],
      ],
    );
  }
}

/// A linked title and its manners: the quiet words turn solid and one
/// step darker under a mouse or a press, and a focused title wears a
/// ring drawn around the words — feedback that paints, never lays out.
class _LinkTitle extends StatefulWidget {
  const _LinkTitle({
    required this.title,
    required this.onOpen,
    required this.style,
    required this.hotColor,
    required this.focusColor,
  });
  final String title;
  final VoidCallback onOpen;
  final TextStyle style;
  final Color hotColor;
  final Color focusColor;

  @override
  State<_LinkTitle> createState() => _LinkTitleState();
}

class _LinkTitleState extends State<_LinkTitle> {
  bool _focused = false;
  bool _hovered = false;
  bool _pressed = false;

  @override
  Widget build(BuildContext context) {
    // A hover or a press: the same treatment — a solid underline and
    // the colour one step stronger.
    final hot = _hovered || _pressed;
    final style = widget.style.copyWith(
      color: hot ? widget.hotColor : null,
      decorationStyle: hot ? TextDecorationStyle.solid : null,
      decorationColor: hot ? widget.hotColor : null,
    );
    // The title's own render stays the row's direct child — the
    // band's hits are dispatched to it, past the widgets inside.
    return FatTitle(
      onTap: () {
        Feel.selection();
        widget.onOpen();
      },
      onPressedChanged: (v) => setState(() => _pressed = v),
      focused: _focused,
      focusColor: widget.focusColor,
      child: FocusableActionDetector(
        mouseCursor: SystemMouseCursors.click,
        onShowFocusHighlight: (v) => setState(() => _focused = v),
        onShowHoverHighlight: (v) => setState(() => _hovered = v),
        actions: {
          ActivateIntent: CallbackAction<ActivateIntent>(
            onInvoke: (_) {
              widget.onOpen();
              return null;
            },
          ),
        },
        child: Semantics(
          link: true,
          label: widget.title,
          onTap: () {
            Feel.selection();
            widget.onOpen();
          },
          child: ExcludeSemantics(child: Text(widget.title, style: style)),
        ),
      ),
    );
  }
}

/// One linked title's tap room: the words keep their own box, so the
/// line's spacing is untouched, and the tap counts anywhere in a 48 dp
/// square that reaches down from the words' top edge, centred on their
/// width. Padding can't lend the room — a box is only ever hit where it
/// was laid out — so the render claims it here.
class FatTitle extends SingleChildRenderObjectWidget {
  const FatTitle({
    super.key,
    required this.onTap,
    this.onPressedChanged,
    this.focused = false,
    this.focusColor = const Color(0x00000000),
    required super.child,
  });
  final VoidCallback onTap;
  final ValueChanged<bool>? onPressedChanged;
  final bool focused;
  final Color focusColor;

  @override
  RenderObject createRenderObject(BuildContext context) => RenderFatTitle(
    onTap,
    onPressedChanged: onPressedChanged,
    focused: focused,
    focusColor: focusColor,
  );

  @override
  void updateRenderObject(BuildContext context, RenderFatTitle renderObject) {
    renderObject
      ..onTap = onTap
      ..onPressedChanged = onPressedChanged;
    if (renderObject.focused != focused || renderObject.focusColor != focusColor) {
      renderObject
        ..focused = focused
        ..focusColor = focusColor
        ..markNeedsPaint();
    }
  }
}

class RenderFatTitle extends RenderProxyBox {
  RenderFatTitle(
    this._onTap, {
    this.onPressedChanged,
    this.focused = false,
    this.focusColor = const Color(0x00000000),
  }) : _tap = TapGestureRecognizer() {
    _tap
      ..onTap = _fire
      ..onTapDown = (_) {
        onPressedChanged?.call(true);
      }
      ..onTapUp = (_) {
        onPressedChanged?.call(false);
      }
      ..onTapCancel = () {
        onPressedChanged?.call(false);
      };
  }

  /// The side of a finger's square.
  static const target = 48.0;

  VoidCallback _onTap;
  set onTap(VoidCallback v) => _onTap = v;
  void _fire() => _onTap();
  final TapGestureRecognizer _tap;

  /// The pressed state, mirrored to the widget so the words can
  /// answer with the hover's own treatment.
  ValueChanged<bool>? onPressedChanged;

  /// Keyboard focus, drawn by the render as an overlay ring — the
  /// words' box stays untouched, so the line's spacing never moves.
  bool focused;
  Color focusColor;

  /// The words' own box grown to the square — from their top edge down,
  /// so the room spends the spacing under the line, never the row
  /// above's.
  Rect get hitRect => Rect.fromLTWH(
    size.center(Offset.zero).dx - math.max(size.width, target) / 2,
    0,
    math.max(size.width, target),
    math.max(size.height, target),
  );

  /// Claims what its square covers — the position can sit outside the
  /// words' box. The child is asked too: the words keep their hover.
  @override
  bool hitTest(BoxHitTestResult result, {required Offset position}) {
    if (!hitRect.contains(position)) return false;
    result.add(BoxHitTestEntry(this, position));
    hitTestChildren(result, position: position);
    return true;
  }

  @override
  void handleEvent(PointerEvent event, BoxHitTestEntry entry) {
    if (event is PointerDownEvent) _tap.addPointer(event);
  }

  /// The focus ring hugs the words from just outside their box — an
  /// overlay, so it changes nothing the Wrap laid out.
  @override
  void paint(PaintingContext context, Offset offset) {
    super.paint(context, offset);
    if (focused) {
      context.canvas.drawRRect(
        RRect.fromRectAndRadius((offset & size).inflate(2), const Radius.circular(3)),
        Paint()
          ..color = focusColor
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1.5,
      );
    }
  }

  @override
  void dispose() {
    _tap.dispose();
    super.dispose();
  }
}

/// The line itself: a Wrap that answers for the whole band its titles'
/// rooms reach — under the line's own box, where a widget's bounds alone
/// could not send a tap. In the band it asks only the titles' rooms;
/// dots and the label stay inert, and whatever sits under the band still
/// gets its taps. The room reaches down, into the spacing before the
/// next block, so the row above keeps every one of its own.
class SourcesRow extends MultiChildRenderObjectWidget {
  const SourcesRow({super.key, required this.label, required super.children});
  final String label;

  @override
  RenderObject createRenderObject(BuildContext context) =>
      RenderSourcesRow(label: label, textDirection: Directionality.of(context));

  @override
  void updateRenderObject(BuildContext context, RenderSourcesRow renderObject) {
    if (renderObject.label != label) {
      renderObject.label = label;
      renderObject.markNeedsSemanticsUpdate();
    }
    renderObject.textDirection = Directionality.of(context);
  }
}

class RenderSourcesRow extends RenderWrap {
  RenderSourcesRow({required this.label, super.textDirection})
    : super(
        spacing: WellnessSpace.xs,
        runSpacing: 2,
        crossAxisAlignment: WrapCrossAlignment.center,
      );

  /// The group's own words for screen readers — set on the render: an
  /// ancestor widget's box would clip the band's taps before they
  /// arrived.
  String label;

  /// The gap to the next block is part of this box, so a title's room
  /// under the line overlaps it instead of pushing the neighbours apart.
  @override
  void performLayout() {
    super.performLayout();
    size = constraints.constrain(Size(size.width, size.height + WellnessSpace.sm));
  }

  /// The band the row answers for: every title's square sits inside it —
  /// the line's own box, a little to either side, and far enough below
  /// that a last-line title's 48 dp still fits.
  Rect get _band => Rect.fromLTRB(-24, 0, size.width + 24, size.height + 24);

  @override
  bool hitTest(BoxHitTestResult result, {required Offset position}) {
    if (!_band.contains(position)) return false;
    for (RenderBox? child = lastChild; child != null;) {
      final pd = child.parentData! as WrapParentData;
      final c = child;
      if (c is RenderFatTitle) {
        final hit = result.addWithPaintOffset(
          offset: pd.offset,
          position: position,
          hitTest: (result, transformed) => c.hitTest(result, position: transformed),
        );
        if (hit) return true;
      }
      child = pd.previousSibling;
    }
    return false;
  }

  /// The group — "Sources: A, B" — set on the render: an ancestor
  /// widget's box would clip the band's taps before they arrived.
  @override
  void describeSemanticsConfiguration(SemanticsConfiguration config) {
    super.describeSemanticsConfiguration(config);
    config
      ..isSemanticBoundary = true
      ..label = label;
    if (textDirection != null) config.textDirection = textDirection;
  }
}

/// The member's conversations: open one, start one, delete one.
class _Threads extends StatefulWidget {
  const _Threads({required this.mira});
  final MiraConversation mira;

  @override
  State<_Threads> createState() => _ThreadsState();
}

class _ThreadsState extends State<_Threads> {
  List<MiraThreadSummary>? _list;
  bool _failed = false;
  String? _armed;

  @override
  void initState() {
    super.initState();
    // The list as last read shows at once; the fresh one replaces it.
    _list = widget.mira.threadList;
    _load();
  }

  Future<void> _load() async {
    try {
      final list = await widget.mira.threads();
      if (mounted) setState(() => _list = list);
    } on Object {
      // A list already shown stays; only an empty sheet says it failed.
      if (mounted && _list == null) setState(() => _failed = true);
    }
  }

  Future<void> _rename(MiraThreadSummary th) async {
    final text = TextEditingController(text: th.title ?? '');
    final save = await showAdaptiveDialog<bool>(
      context: context,
      animationStyle: motionStyle(context),
      builder: (c) => AlertDialog.adaptive(
        title: Text(c.t(WellnessMira.rename)),
        content: Material(
          type: MaterialType.transparency,
          child: TextField(
            key: const ValueKey('mira-rename-field'),
            controller: text,
            autofocus: true,
            maxLength: 80,
            decoration: InputDecoration(hintText: c.t(WellnessMira.threadGeneric)),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(c, false),
            child: Text(c.t(WellnessCommon.cancel)),
          ),
          FilledButton(
            key: const ValueKey('mira-rename-save'),
            onPressed: () => Navigator.pop(c, true),
            child: Text(c.t(WellnessCommon.save)),
          ),
        ],
      ),
    );
    if (save == true) {
      Feel.commit();
      try {
        await widget.mira.renameThread(th.id, text.text);
        await _load();
      } on Failure {
        if (mounted) setState(() => _failed = true);
      }
    }
    // After the dialog has finished closing.
    Future<void>.delayed(const Duration(seconds: 1), text.dispose);
  }

  String _when(BuildContext context, String iso) {
    final at = DateTime.tryParse(iso)?.toLocal();
    if (at == null) return '';
    final now = DateTime.now();
    final days = calendarDaysBetween(at, now);
    if (days == 0) return context.t(WellnessMira.dayToday);
    if (days == 1) return context.t(WellnessMira.dayYesterday);
    return MaterialLocalizations.of(context).formatMediumDate(at);
  }

  @override
  Widget build(BuildContext context) {
    final t = WellnessTokens.of(context);
    final list = _list;
    return SafeArea(
      child: ConstrainedBox(
        constraints: BoxConstraints(maxHeight: MediaQuery.sizeOf(context).height * 0.8),
        child: ListView(
          shrinkWrap: true,
          padding: const EdgeInsets.fromLTRB(
            WellnessSpace.lg,
            0,
            WellnessSpace.lg,
            WellnessSpace.lg,
          ),
          children: [
            Text(context.t(WellnessMira.threads), style: Theme.of(context).textTheme.titleLarge),
            const SizedBox(height: WellnessSpace.md),
            FilledButton.icon(
              key: const ValueKey('mira-new-thread'),
              icon: const Icon(LucideIcons.plus, size: 16),
              label: Text(context.t(WellnessMira.newThread)),
              onPressed: () async {
                Feel.commit();
                Navigator.of(context).pop();
                await widget.mira.newThread();
              },
            ),
            const SizedBox(height: WellnessSpace.md),
            if (_failed)
              Text(context.t(WellnessMira.error), style: TextStyle(color: t.clay))
            else if (list == null)
              const Center(child: CircularProgressIndicator.adaptive())
            else if (list.isEmpty)
              Text(context.t(WellnessMira.noThreads), style: TextStyle(color: t.text3))
            else
              CappedList(
                count: list.length,
                cap: 3,
                toggleKey: 'mira-threads-cap',
                row: (i) {
                  final th = list[i];
                  return ListTile(
                    key: ValueKey('mira-thread-${th.id}'),
                    contentPadding: EdgeInsets.zero,
                    title: Text(
                      [
                        th.title ?? context.t(WellnessMira.threadGeneric),
                        if (th.id == widget.mira.threadId) context.t(WellnessMira.threadCurrent),
                      ].join(' · '),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                    subtitle: Text(
                      [
                        _when(context, th.lastAt),
                        th.preview ??
                            context.t(
                              th.hasPhoto ? WellnessMira.threadPhoto : WellnessMira.threadEmpty,
                            ),
                      ].where((s) => s.isNotEmpty).join(' — '),
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                    ),
                    onTap: () async {
                      Navigator.of(context).pop();
                      await widget.mira.switchTo(th.id);
                    },
                    trailing: _armed == th.id
                        ? TextButton(
                            key: ValueKey('mira-delete-confirm-${th.id}'),
                            style: TextButton.styleFrom(foregroundColor: t.clay),
                            onPressed: () async {
                              Feel.commit();
                              try {
                                await widget.mira.deleteThread(th.id);
                              } on Failure catch (f) {
                                if (context.mounted) showFailure(context, f);
                                return;
                              }
                              if (!mounted) return;
                              setState(() => _armed = null);
                              await _load();
                            },
                            child: Text(context.t(WellnessMira.deleteConfirm)),
                          )
                        : Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              IconButton(
                                key: ValueKey('mira-rename-${th.id}'),
                                tooltip: context.t(WellnessMira.rename),
                                icon: Icon(LucideIcons.pencil, size: 18, color: t.text3),
                                onPressed: () => _rename(th),
                              ),
                              IconButton(
                                key: ValueKey('mira-delete-${th.id}'),
                                tooltip: context.t(WellnessMira.delete),
                                icon: Icon(LucideIcons.trash2, size: 18, color: t.text3),
                                onPressed: () => setState(() => _armed = th.id),
                              ),
                            ],
                          ),
                  );
                },
                showAllLabel: () => cappedShowAll(context, list.length),
                showFewerLabel: context.t(S.showFewer),
              ),
          ],
        ),
      ),
    );
  }
}

String _photoLine(BuildContext context, int n) {
  // Hide all counts (S5): photos are attached, without saying how many.
  if (PrefsScope.maybeOf(context)?.hideCounts ?? false) {
    return context.t(WellnessMira.photoWords);
  }
  return n == 1
      ? context.t(WellnessMira.photoOne)
      : context.tf(WellnessMira.photoMany, {'n': '$n'});
}

class _Centered extends StatelessWidget {
  const _Centered({required this.child});
  final Widget child;

  @override
  Widget build(BuildContext context) => Center(
    child: Padding(padding: const EdgeInsets.all(WellnessSpace.xl), child: child),
  );
}

class _Bubble extends StatelessWidget {
  const _Bubble({required this.mine, required this.text});
  final bool mine;
  final String text;

  @override
  Widget build(BuildContext context) {
    final t = WellnessTokens.of(context);
    return AnswerWidth(
      mine: mine,
      child: Container(
        padding: const EdgeInsets.symmetric(
          horizontal: WellnessSpace.lg,
          vertical: WellnessSpace.md,
        ),
        decoration: BoxDecoration(
          color: mine ? t.accentSoft : t.surface,
          borderRadius: BorderRadius.circular(WellnessRadii.panel),
          border: mine ? null : Border.all(color: t.border),
        ),
        // Mira's words keep her lists and emphasis; the member's are as typed.
        child: mine
            ? SelectableText(text, style: TextStyle(color: t.text, height: 1.55))
            : MarkdownText(
                text,
                style: TextStyle(color: t.text, height: 1.55),
                onLink: (url) => launchUrl(Uri.parse(url)),
              ),
      ),
    );
  }
}

/// While Mira answers: thinking, then still working after 45 s, or what
/// she is looking up.
class _Waiting extends StatelessWidget {
  const _Waiting({required this.mira});
  final MiraConversation mira;

  @override
  Widget build(BuildContext context) {
    final t = WellnessTokens.of(context);
    final label = mira.busyTools.isNotEmpty
        ? miraBusyLabel(mira.busyTools)
        : mira.slow
        ? WellnessMira.slow
        : mira.streamed.isEmpty
        ? WellnessMira.typing
        : null;
    if (label == null) return const SizedBox.shrink();
    return Row(
      key: const ValueKey('mira-waiting'),
      children: [
        const SizedBox(width: 14, height: 14, child: CircularProgressIndicator.adaptive()),
        const SizedBox(width: WellnessSpace.sm),
        Flexible(
          child: Text(
            context.t(label),
            style: TextStyle(color: t.text3, fontSize: WellnessTypeScale.bodySmall),
          ),
        ),
      ],
    );
  }
}

/// "Remember this": the member keeps it with Mira, on this device only, or
/// passes. Once answered it says what happened.
class _MemoryProposal extends StatelessWidget {
  const _MemoryProposal({required this.mira, required this.message, required this.proposal});
  final MiraConversation mira;
  final MiraMessage message;
  final MiraProposal proposal;

  @override
  Widget build(BuildContext context) {
    final t = WellnessTokens.of(context);
    final p = proposal;
    final answered = switch ((p.status, p.scope)) {
      ('accepted', 'device') => WellnessMemoryText.keptOnDevice,
      ('accepted', _) => WellnessMemoryText.kept,
      ('declined', _) => WellnessMemoryText.passed,
      _ => null,
    };
    return Card(
      color: t.accentSoft.withValues(alpha: 0.5),
      child: Padding(
        padding: const EdgeInsets.all(WellnessSpace.lg),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              context.t(WellnessMemoryText.proposeRemember),
              style: TextStyle(
                color: t.text3,
                fontSize: WellnessTypeScale.label,
                fontWeight: FontWeight.w600,
              ),
            ),
            const SizedBox(height: WellnessSpace.xs),
            Text(p.content ?? '', style: TextStyle(color: t.text, height: 1.5)),
            const SizedBox(height: WellnessSpace.md),
            if (answered != null)
              Text(context.t(answered), style: TextStyle(color: t.accentStrong))
            else
              Wrap(
                spacing: WellnessSpace.sm,
                runSpacing: WellnessSpace.sm,
                children: [
                  FilledButton(
                    onPressed: () {
                      Feel.commit();
                      mira.keep(message, p, deviceOnly: false);
                    },
                    child: Text(context.t(WellnessMemoryText.yes)),
                  ),
                  OutlinedButton(
                    onPressed: () {
                      Feel.commit();
                      mira.keep(message, p, deviceOnly: true);
                    },
                    child: Text(context.t(WellnessMemoryText.yesThisDevice)),
                  ),
                  TextButton(
                    onPressed: () => mira.decline(message, p),
                    child: Text(context.t(WellnessMemoryText.noThanks)),
                  ),
                ],
              ),
          ],
        ),
      ),
    );
  }
}

/// "Try this exercise" or "A path": started only on the member's yes.
class _StartProposal extends StatelessWidget {
  const _StartProposal({
    required this.mira,
    required this.message,
    required this.proposal,
    required this.onExercise,
  });
  final MiraConversation mira;
  final MiraMessage message;
  final MiraProposal proposal;
  final void Function(ExerciseRun run)? onExercise;

  @override
  Widget build(BuildContext context) {
    final t = WellnessTokens.of(context);
    final p = proposal;
    final exercise = p.kind == 'exercise';
    final name = (exercise ? p.exerciseSlug : p.pathSlug) ?? '';
    final label = context.t(exercise ? WellnessExercise.proposal : WellnessPaths.proposal);
    final answered = switch (p.status) {
      'accepted' => WellnessMemoryText.kept,
      'declined' => WellnessMemoryText.passed,
      _ => null,
    };
    return Card(
      color: t.accentSoft.withValues(alpha: 0.5),
      child: Padding(
        padding: const EdgeInsets.all(WellnessSpace.lg),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              // The slug only until the catalogue answers (or offline);
              // French sets a narrow no-break space before the colon.
              context.isFrench
                  ? '$label : ${mira.proposalTitle(p, fr: true) ?? name.replaceAll('-', ' ')}'
                  : '$label: ${mira.proposalTitle(p, fr: false) ?? name.replaceAll('-', ' ')}',
              style: TextStyle(color: t.text),
            ),
            const SizedBox(height: WellnessSpace.sm),
            if (answered != null)
              Text(context.t(answered), style: TextStyle(color: t.accentStrong))
            else
              Wrap(
                spacing: WellnessSpace.sm,
                children: [
                  FilledButton(
                    onPressed: () async {
                      Feel.commit();
                      if (exercise) {
                        final run = await mira.keepExercise(message, p);
                        if (run != null) onExercise?.call(run);
                      } else {
                        await mira.keepPath(message, p);
                      }
                    },
                    child: Text(context.t(WellnessMemoryText.yes)),
                  ),
                  TextButton(
                    onPressed: () => mira.decline(message, p),
                    child: Text(context.t(WellnessMemoryText.noThanks)),
                  ),
                ],
              ),
          ],
        ),
      ),
    );
  }
}

/// "A line for your guide": Mira's words, editable, added to the named
/// section only when the member says so.
class _GuideProposal extends StatefulWidget {
  const _GuideProposal({required this.mira, required this.message, required this.proposal});
  final MiraConversation mira;
  final MiraMessage message;
  final MiraProposal proposal;

  @override
  State<_GuideProposal> createState() => _GuideProposalState();
}

class _GuideProposalState extends State<_GuideProposal> {
  late final _body = TextEditingController(text: widget.proposal.content ?? '');

  @override
  void dispose() {
    _body.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final t = WellnessTokens.of(context);
    final p = widget.proposal;
    final section = WellnessGuide.sectionTitles[p.guideSection];
    final answered = switch (p.status) {
      'accepted' => WellnessGuide.proposalAdded,
      'declined' => WellnessMemoryText.passed,
      _ => null,
    };
    return Card(
      color: t.accentSoft.withValues(alpha: 0.5),
      child: Padding(
        padding: const EdgeInsets.all(WellnessSpace.lg),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              context.t(WellnessGuide.proposalTitle),
              style: TextStyle(
                color: t.text3,
                fontSize: WellnessTypeScale.label,
                fontWeight: FontWeight.w600,
              ),
            ),
            if (section != null)
              Text(
                context.tf(WellnessGuide.proposalIn, {'section': context.t(section)}),
                style: TextStyle(color: t.text3, fontSize: WellnessTypeScale.label),
              ),
            const SizedBox(height: WellnessSpace.sm),
            if (answered != null) ...[
              Text(p.content ?? '', style: TextStyle(color: t.text, height: 1.5)),
              const SizedBox(height: WellnessSpace.sm),
              Text(context.t(answered), style: TextStyle(color: t.accentStrong)),
            ] else ...[
              TextField(
                key: ValueKey('guide-proposal-${widget.message.id}-${p.index}'),
                controller: _body,
                minLines: 1,
                maxLines: 4,
              ),
              const SizedBox(height: WellnessSpace.md),
              Wrap(
                spacing: WellnessSpace.sm,
                children: [
                  FilledButton(
                    onPressed: () {
                      if (_body.text.trim().isEmpty) return;
                      Feel.commit();
                      widget.mira.keepGuideLine(widget.message, p, _body.text);
                    },
                    child: Text(context.t(WellnessGuide.proposalAdd)),
                  ),
                  TextButton(
                    onPressed: () => widget.mira.decline(widget.message, p),
                    child: Text(context.t(WellnessMemoryText.noThanks)),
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

/// The composer: up to 4,000 characters (the count shows in the last 600),
/// Send or Stop, and the standing 9-8-8 notice under it, always.
class _Composer extends StatelessWidget {
  const _Composer({required this.mira, this.speech});
  final MiraConversation mira;
  final Speech? speech;

  static const _max = 4000;

  @override
  Widget build(BuildContext context) {
    final t = WellnessTokens.of(context);
    final left = _max - mira.draft.text.characters.length;
    final sending = mira.status == MiraStatus.sending;
    final lang = context.isFrench ? 'fr' : 'en';
    return Padding(
      padding: const EdgeInsets.fromLTRB(
        WellnessSpace.lg,
        WellnessSpace.sm,
        WellnessSpace.lg,
        WellnessSpace.md,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (mira.photos.isNotEmpty)
            Padding(
              padding: const EdgeInsets.only(bottom: WellnessSpace.sm),
              child: Wrap(
                spacing: WellnessSpace.sm,
                children: [
                  for (final (i, p) in mira.photos.indexed)
                    Stack(
                      key: ValueKey('mira-photo-$i'),
                      children: [
                        ClipRRect(
                          borderRadius: BorderRadius.circular(WellnessRadii.control),
                          child: Image.memory(
                            p,
                            width: 56,
                            height: 56,
                            fit: BoxFit.cover,
                            cacheWidth: (56 * MediaQuery.devicePixelRatioOf(context)).round(),
                          ),
                        ),
                        Positioned(
                          right: 0,
                          top: 0,
                          child: IconButton.filledTonal(
                            visualDensity: VisualDensity.compact,
                            iconSize: 14,
                            tooltip: context.t(WellnessMira.photoRemove),
                            onPressed: () => mira.removePhoto(i),
                            icon: const Icon(LucideIcons.x),
                          ),
                        ),
                      ],
                    ),
                ],
              ),
            ),
          Row(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              // A model of the member's own reads no photos (ADR-0012).
              if (!mira.preview && !mira.local)
                IconButton(
                  key: const ValueKey('mira-attach'),
                  tooltip: context.t(WellnessMira.attach),
                  onPressed: mira.photos.length >= 3 || sending
                      ? null
                      : () async {
                          try {
                            // Scaled on the way in: a phone's full-size photo
                            // costs tens of megabytes to hold and decode.
                            final f = await ImagePicker().pickImage(
                              source: ImageSource.gallery,
                              maxWidth: 2048,
                              maxHeight: 2048,
                            );
                            if (f != null) mira.addPhoto(await f.readAsBytes());
                          } on Object {
                            // Photos refused (permission) or unreadable.
                            if (context.mounted) {
                              ScaffoldMessenger.of(context).showSnackBar(
                                SnackBar(content: Text(context.t(WellnessCommon.loadFailed))),
                              );
                            }
                          }
                        },
                  icon: const Icon(LucideIcons.imagePlus),
                ),
              if (speech case final speech? when !mira.preview)
                MicButton(
                  speech: speech,
                  controller: mira.draft,
                  enabled: !sending,
                  id: 'mira-mic',
                ),
              Expanded(
                child: SendOnEnter(
                  controller: mira.draft,
                  enabled: !sending && !mira.preview,
                  onSend: () {
                    if (!mira.canSend) return;
                    Feel.commit();
                    mira.send(lang);
                  },
                  child: TextField(
                    key: const ValueKey('mira-composer'),
                    controller: mira.draft,
                    enabled: !mira.preview,
                    minLines: 1,
                    maxLines: 6,
                    maxLength: _max,
                    buildCounter: (
                      _, {
                      required currentLength,
                      required isFocused,
                      required maxLength,
                    }) => null,
                    keyboardType: TextInputType.multiline,
                    textInputAction: TextInputAction.newline,
                    textCapitalization: TextCapitalization.sentences,
                    decoration: InputDecoration(
                      hintText: onComputer
                          ? '${context.t(WellnessMira.composer)} · ${context.t(ConversationText.enterSends)}'
                          : context.t(WellnessMira.composer),
                    ),
                  ),
                ),
              ),
              const SizedBox(width: WellnessSpace.sm),
              if (sending)
                IconButton.filledTonal(
                  tooltip: context.t(WellnessMira.stop),
                  onPressed: mira.stop,
                  icon: const Icon(LucideIcons.square, size: 18),
                )
              else
                IconButton.filled(
                  tooltip: context.t(WellnessMira.send),
                  onPressed: mira.canSend
                      ? () {
                          Feel.commit();
                          mira.send(lang);
                        }
                      : null,
                  icon: const Icon(LucideIcons.arrowUp, size: 18),
                ),
            ],
          ),
          if (left <= 600)
            Padding(
              padding: const EdgeInsets.only(top: WellnessSpace.xs),
              child: Text(
                context.tf(WellnessMira.charsLeft, {'n': '$left'}),
                style: TextStyle(color: t.text3, fontSize: WellnessTypeScale.label),
              ),
            ),
          const SizedBox(height: WellnessSpace.sm),
          Text988(
            context.t(WellnessCommon.miraDisclaimer),
            key: const ValueKey('mira-disclaimer'),
            textAlign: TextAlign.center,
            style: TextStyle(color: t.text3, fontSize: WellnessTypeScale.label),
          ),
        ],
      ),
    );
  }
}

/// The fixed route line and the 9-8-8 card on a crisis turn (ADR-0005):
/// the core's signal picked it — a send that never left the device still
/// shows it, and it stays until the member sets it aside. No telephony
/// adds 911 and another way to reach 9-8-8.
class _CrisisCard extends StatelessWidget {
  const _CrisisCard({required this.signal, required this.canDial, required this.onDismiss});
  final CrisisSignal signal;
  final bool canDial;
  final VoidCallback onDismiss;

  @override
  Widget build(BuildContext context) {
    final t = WellnessTokens.of(context);
    // The self route covers a turn that carries both flags; only an
    // others-only signal gets the 911-first line — the server's
    // crisisRouteLine picks the same way.
    final self = signal.selfHarm || !signal.others;
    return Card(
      key: const ValueKey('crisis-card'),
      color: t.accentSoft,
      child: Padding(
        padding: const EdgeInsets.all(WellnessSpace.xl),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Semantics(
              liveRegion: true,
              child: Text(
                context.t(self ? WellnessMira.crisisRouteSelf : WellnessMira.crisisRouteOthers),
                key: const ValueKey('crisis-route'),
                style: TextStyle(color: t.text, height: 1.6),
              ),
            ),
            if (!canDial) ...[
              const SizedBox(height: WellnessSpace.sm),
              Text(
                context.t(WellnessMira.crisisNoPhone),
                key: const ValueKey('crisis-nophone'),
                style: TextStyle(color: t.text2, height: 1.6),
              ),
            ],
            const SizedBox(height: WellnessSpace.md),
            Wrap(
              spacing: WellnessSpace.sm,
              runSpacing: WellnessSpace.sm,
              children: [
                if (canDial) ...[
                  FilledButton.icon(
                    key: const ValueKey('call-988'),
                    onPressed: () {
                      Feel.commit();
                      launch988(context, 'tel');
                    },
                    icon: const Icon(LucideIcons.phone, size: 16),
                    label: Text(context.t(WellnessCommunity.call988)),
                  ),
                  FilledButton.tonalIcon(
                    key: const ValueKey('text-988'),
                    onPressed: () {
                      Feel.selection();
                      launch988(context, 'sms');
                    },
                    icon: const Icon(LucideIcons.messageSquare, size: 16),
                    label: Text(context.t(WellnessMira.crisisText)),
                  ),
                ],
                TextButton(
                  key: const ValueKey('crisis-dismiss'),
                  onPressed: onDismiss,
                  child: Text(context.t(WellnessMira.crisisDismiss)),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}
