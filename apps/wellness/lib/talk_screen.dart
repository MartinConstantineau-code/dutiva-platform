// Talk (ADR-0007; docs/specs/wellness-four-places.md): every conversation
// in one inbox. Mira pinned first, then requests and private notes; later,
// listeners. Her row shows her figure, her last line (or "Talk with
// Mira") and a voice-call button (S4). Before the member has a community
// name, Talk is Mira alone, with a line saying where notes come from.
//
// On a desktop-wide window (`wellnessTwoPanes`, the spec's Wide windows)
// the inbox and the open conversation sit side by side: Mira until the
// member opens a note thread, and Mira again whenever she is asked for.

import 'package:dutiva_bridge/dutiva_bridge.dart';
import 'package:dutiva_design/wellness.dart';
import 'package:dutiva_l10n/dutiva_l10n.dart';
import 'package:dutiva_l10n/wellness.dart';
import 'package:dutiva_mira/dutiva_mira.dart' show MiraView;
import 'package:material_ui/material_ui.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import 'adaptive.dart';
import 'mira.dart';
import 'mira_figure.dart';
import 'notes_screen.dart';
import 'strings.dart';
import 'vault.dart';

/// Which conversation Talk's second pane shows: Mira (null) or a note
/// thread by id. The shell holds it, so Mira asked for from anywhere lands
/// there.
typedef TalkPane = ValueNotifier<String?>;

class TalkScreen extends StatefulWidget {
  const TalkScreen({super.key, required this.vault, required this.pane, required this.mira});
  final Vault vault;

  /// The open conversation on a desktop-wide window.
  final TalkPane pane;

  /// Mira's conversation, as the shell builds it.
  final Widget Function() mira;

  @override
  State<TalkScreen> createState() => _TalkScreenState();
}

class _TalkScreenState extends State<TalkScreen> {
  /// Whether the member has an active community face: notes need one.
  bool? _face;

  @override
  void initState() {
    super.initState();
    _check();
    // Her last line shows in the inbox: the thread loads when Talk
    // opens, as it does when she opens.
    _loadMira();
  }

  Future<void> _check() async {
    if (widget.vault.preview) return setState(() => _face = false);
    try {
      final me = await widget.vault.core.communityMe();
      if (mounted) setState(() => _face = me.handle != null && me.handleStatus == 'active');
    } on Failure {
      if (mounted) setState(() => _face = false);
    }
  }

  /// Mira's conversation loads the first time it shows, as it does when
  /// she opens as a page.
  void _loadMira() {
    final mira = widget.vault.mira;
    if (mira.threadId == null && mira.status == MiraStatus.idle) mira.load();
  }

  @override
  Widget build(BuildContext context) {
    final two = MediaQuery.sizeOf(context).width >= wellnessTwoPanes;
    if (!two) return _inbox(context, two: false, open: null);
    return ValueListenableBuilder<String?>(
      valueListenable: widget.pane,
      builder: (context, open, _) {
        final t = WellnessTokens.of(context);
        if (open == null) WidgetsBinding.instance.addPostFrameCallback((_) => _loadMira());
        return Row(
          key: const ValueKey('talk-two-panes'),
          children: [
            SizedBox(width: 400, child: _inbox(context, two: true, open: open)),
            VerticalDivider(width: 1, color: t.border),
            Expanded(
              child: KeyedSubtree(
                key: ValueKey('talk-pane-${open ?? 'mira'}'),
                child: open == null
                    ? widget.mira()
                    : NoteThreadScreen(
                        core: widget.vault.core,
                        threadId: open,
                        onMira: () => widget.vault.mira.open(),
                      ),
              ),
            ),
          ],
        );
      },
    );
  }

  /// Her last line, or null when she has said nothing yet: the
  /// conversation's newest reply of hers, first line only.
  String? _lastLine(MiraConversation mira) {
    final last = mira.messages
        .where((m) => m.role != 'member' && m.content.trim().isNotEmpty)
        .lastOrNull;
    if (last == null) return null;
    final line = last.content
        .split('\n')
        .firstWhere((l) => l.trim().isNotEmpty, orElse: () => '')
        .trim();
    return line.isEmpty ? null : line;
  }

  /// A voice call can start from her row: she is here (not the
  /// preview), her thread is loaded, and her voice is known to work
  /// in this language.
  bool _canCall(BuildContext context) {
    final mira = widget.vault.mira;
    if (mira.preview || mira.threadId == null) return false;
    final lang = context.isFrench ? 'fr' : 'en';
    final speech = widget.vault.speech;
    return speech.listenRoute(lang) != null && speech.canSpeak(lang);
  }

  Widget _inbox(BuildContext context, {required bool two, required String? open}) {
    final t = WellnessTokens.of(context);
    final vault = widget.vault;
    final face = _face;
    // Her figure, her last line and the call button answer to her
    // conversation loading and to her voice becoming known.
    final mira = ListenableBuilder(
      listenable: Listenable.merge([vault.mira, vault.speech]),
      builder: (context, _) {
        final conversation = vault.mira;
        final last = _lastLine(conversation);
        final canCall = _canCall(context);
        return Card(
          clipBehavior: Clip.antiAlias,
          child: ListTile(
            key: const ValueKey('talk-mira'),
            minTileHeight: 80,
            selected: two && open == null,
            selectedTileColor: t.accentSoft,
            contentPadding: const EdgeInsets.symmetric(horizontal: WellnessSpace.lg),
            leading: conversation.preview
                ? CircleAvatar(
                    backgroundColor: t.accentSoft,
                    child: Icon(LucideIcons.sparkles, size: 18, color: t.accentStrong),
                  )
                : ClipOval(
                    child: SizedBox.square(
                      dimension: 48,
                      child: TabFigure(
                        key: const ValueKey('talk-mira-figure'),
                        mira: conversation,
                        view: MiraView.close,
                        room: true,
                        // An avatar: a still pose that follows her expression.
                        animate: false,
                      ),
                    ),
                  ),
            title: Text(
              context.t(WellnessCommon.mira),
              style: TextStyle(fontWeight: FontWeight.w600, color: t.text),
            ),
            subtitle: Text(
              last ?? context.t(WellnessCommon.talkWithMira),
              key: const ValueKey('talk-mira-line'),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(color: t.text2),
            ),
            trailing: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                if (canCall)
                  IconButton(
                    key: const ValueKey('talk-mira-call'),
                    tooltip: context.t(WellnessVoice.callStart),
                    icon: const Icon(LucideIcons.phone),
                    onPressed: () {
                      Feel.commit();
                      conversation.requestCall();
                    },
                  ),
                if (!two) Icon(LucideIcons.chevronRight, color: t.text3),
              ],
            ),
            onTap: () => vault.mira.open(),
          ),
        );
      },
    );
    return NotesScreen(
      // A new face rebuilds the inbox below Mira.
      key: ValueKey('talk-$face'),
      core: vault.core,
      onMira: () => vault.mira.open(),
      title: S.placeTalk,
      inbox: face == true,
      // Side by side, a thread opens in the second pane, not as a page.
      onOpen: two ? (id) async => widget.pane.value = id : null,
      selected: two ? open : null,
      lead: [
        mira,
        const SizedBox(height: WellnessSpace.lg),
        if (face == false && !vault.preview)
          Text(
            context.t(S.talkNoHandle),
            key: const ValueKey('talk-no-handle'),
            style: TextStyle(color: t.text2, height: 1.5),
          ),
      ],
    );
  }
}
