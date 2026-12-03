// Today's shared check-in row (ADR-0009, decision 4). One circle per
// member, the member's own first; opening one is a local, private mark —
// nobody is told, and the ring only means the member has opened it. There
// are no counts here.

import 'package:dutiva_bridge/dutiva_bridge.dart';
import 'package:dutiva_design/wellness.dart';
import 'package:dutiva_l10n/dutiva_l10n.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter/gestures.dart' show PointerDeviceKind;
import 'package:flutter/services.dart';

import 'community_screen.dart';
import 'core_port.dart';
import 'notes_screen.dart';
import 'failures.dart';
import 'strings.dart';

/// The row above the feed's two tabs.
class CheckinRow extends StatefulWidget {
  const CheckinRow({super.key, required this.core, this.onCheckin, this.onChanged, this.onMira});

  final CorePort core;

  /// Brings the feed's inline check-in card into view before sharing is
  /// offered there (ADR-0009: the circle opens the check-in itself).
  final VoidCallback? onCheckin;

  /// Called after the member shares, holds or takes a circle down, so the
  /// feed can settle and redraw.
  final VoidCallback? onChanged;
  final VoidCallback? onMira;

  @override
  State<CheckinRow> createState() => _CheckinRowState();
}

class _CheckinRowState extends State<CheckinRow> {
  List<SharedCheckin>? _circles;
  bool _failed = false;
  bool _canWrite = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      final circles = await widget.core.sharedCheckins();
      CommunityMe? me;
      try {
        me = await widget.core.communityMe();
      } catch (_) {}
      if (mounted) {
        setState(() {
          _circles = circles;
          _canWrite = me?.tier == 'established';
          _failed = false;
        });
      }
    } catch (_) {
      if (mounted) setState(() => _failed = true);
    }
  }

  void _checkin() {
    widget.onCheckin?.call();
  }

  Future<void> _open(SharedCheckin circle) async {
    final circles = _circles ?? const <SharedCheckin>[];
    final index = circles.indexWhere((c) => c.id == circle.id);
    if (index < 0 || !mounted) return;
    await Navigator.of(context, rootNavigator: true).push(
      PageRouteBuilder<void>(
        transitionDuration: MediaQuery.disableAnimationsOf(context)
            ? Duration.zero
            : WellnessMotion.settle,
        reverseTransitionDuration: MediaQuery.disableAnimationsOf(context)
            ? Duration.zero
            : WellnessMotion.settle,
        pageBuilder: (context, animation, secondaryAnimation) => _CheckinViewer(
          core: widget.core,
          circles: circles,
          initialIndex: index,
          canWrite: _canWrite,
          onChanged: widget.onChanged,
          onMira: widget.onMira,
        ),
        transitionsBuilder: (context, animation, secondaryAnimation, child) {
          if (MediaQuery.disableAnimationsOf(context)) return child;
          final curved = CurvedAnimation(parent: animation, curve: Curves.easeOutCubic);
          return FadeTransition(
            opacity: curved,
            child: ScaleTransition(
              scale: Tween(begin: .96, end: 1.0).animate(curved),
              child: child,
            ),
          );
        },
      ),
    );
    await _load();
  }

  @override
  Widget build(BuildContext context) {
    final t = WellnessTokens.of(context);
    final circles = _circles;
    if (_failed || circles == null) return const SizedBox.shrink();
    final mine = circles.where((c) => c.mine).firstOrNull;
    final others = circles.where((c) => !c.mine).toList();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          context.t(S.checkinRowTitle),
          style: TextStyle(color: t.text2, fontSize: WellnessTypeScale.label),
        ),
        const SizedBox(height: WellnessSpace.sm),
        SizedBox(
          height: 88,
          child: ListView(
            scrollDirection: Axis.horizontal,
            children: [
              _Circle(
                key: const ValueKey('checkin-add'),
                label: mine?.handleText ?? context.t(S.checkinAddYours),
                mood: mine?.mood ?? '+',
                opened: mine?.opened ?? true,
                mine: mine != null,
                onTap: mine == null ? _checkin : () => _open(mine),
              ),
              for (final c in others)
                _Circle(
                  key: ValueKey('checkin-${c.id}'),
                  label: c.handleText,
                  mood: c.mood,
                  opened: c.opened,
                  mine: false,
                  onTap: () => _open(c),
                ),
            ],
          ),
        ),
      ],
    );
  }
}

class _Circle extends StatelessWidget {
  const _Circle({
    super.key,
    required this.label,
    required this.mood,
    required this.opened,
    required this.mine,
    required this.onTap,
  });

  final String label;
  final String mood;
  final bool opened;
  final bool mine;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final t = WellnessTokens.of(context);
    return Padding(
      padding: const EdgeInsets.only(right: WellnessSpace.md),
      child: InkWell(
        borderRadius: BorderRadius.circular(40),
        onTap: onTap,
        child: SizedBox(
          width: 66,
          child: Column(
            children: [
              Container(
                width: 54,
                height: 54,
                padding: const EdgeInsets.all(2),
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  border: Border.all(
                    color: opened ? t.border : t.accentStrong,
                    width: opened ? 1 : 2,
                  ),
                ),
                child: CircleAvatar(
                  backgroundColor: mine ? t.accentSoft : t.surface2,
                  child: Text(
                    mood.characters.first.toUpperCase(),
                    style: TextStyle(color: t.accentStrong, fontWeight: FontWeight.w700),
                  ),
                ),
              ),
              const SizedBox(height: 4),
              Text(
                label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(color: t.text2, fontSize: WellnessTypeScale.label),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// The full-screen check-in viewer (spec section 4): sideways swipes,
/// mouse drags, arrow keys or wide-window side arrows move through today's
/// circles, swipe down or Escape closes, and Held stays the only gesture on
/// someone else's circle.
class _CheckinViewer extends StatefulWidget {
  const _CheckinViewer({
    required this.core,
    required this.circles,
    required this.initialIndex,
    required this.canWrite,
    this.onChanged,
    this.onMira,
  });

  final CorePort core;
  final List<SharedCheckin> circles;
  final int initialIndex;
  final bool canWrite;
  final VoidCallback? onChanged;
  final VoidCallback? onMira;

  @override
  State<_CheckinViewer> createState() => _CheckinViewerState();
}

class _CheckinViewerState extends State<_CheckinViewer> {
  late final PageController _pages;
  late List<SharedCheckin> _circles;
  late int _page;
  final _busy = <String>{};

  @override
  void initState() {
    super.initState();
    _circles = widget.circles;
    _page = widget.initialIndex;
    _pages = PageController(initialPage: widget.initialIndex);
    _markOpened(_circles[widget.initialIndex]);
  }

  @override
  void dispose() {
    _pages.dispose();
    super.dispose();
  }

  SharedCheckin _copy(SharedCheckin c, {bool? opened, bool? held}) => SharedCheckin(
    id: c.id,
    handleText: c.handleText,
    mood: c.mood,
    line: c.line,
    status: c.status,
    createdAt: c.createdAt,
    publishedAt: c.publishedAt,
    mine: c.mine,
    opened: opened ?? c.opened,
    held: held ?? c.held,
  );

  void _replace(SharedCheckin next) {
    final i = _circles.indexWhere((c) => c.id == next.id);
    if (i >= 0 && mounted) setState(() => _circles[i] = next);
  }

  Future<void> _markOpened(SharedCheckin circle) async {
    if (circle.opened) return;
    await widget.core.markCheckinOpened(circle.id).catchError((_) {});
    _replace(_copy(circle, opened: true));
  }

  void _move(int delta) {
    final page = _page + delta;
    if (page < 0 || page >= _circles.length) return;
    _pages.animateToPage(
      page,
      duration: MediaQuery.disableAnimationsOf(context) ? Duration.zero : WellnessMotion.fast,
      curve: Curves.easeOutCubic,
    );
  }

  Future<void> _run(SharedCheckin circle, Future<void> Function() action) async {
    if (_busy.contains(circle.id)) return;
    setState(() => _busy.add(circle.id));
    try {
      await action();
      widget.onChanged?.call();
    } catch (e) {
      if (mounted) {
        showFailure(context, e is Failure ? e : const Failure(kind: FailureKind.server, code: ''));
      }
    } finally {
      if (mounted) setState(() => _busy.remove(circle.id));
    }
  }

  Future<void> _hold(SharedCheckin circle) async {
    final next = !circle.held;
    await _run(circle, () async {
      await widget.core.setCheckinHeld(circle.id, next);
      _replace(_copy(circle, held: next));
    });
  }

  SharedCheckin get _current => _circles[_page];

  void _writePrivately(SharedCheckin circle) {
    requestHandleNoteSheet(context, widget.core, circle.handleText, widget.onMira ?? () {});
  }

  Future<void> _takeDown(SharedCheckin circle) async {
    await _run(circle, () => widget.core.takeDownCheckin(circle.id));
    if (mounted) Navigator.of(context).maybePop();
  }

  @override
  Widget build(BuildContext context) {
    final t = WellnessTokens.of(context);
    final inheritedScroll = ScrollConfiguration.of(context);
    final pageScroll = inheritedScroll.copyWith(
      scrollbars: false,
      dragDevices: {...inheritedScroll.dragDevices, PointerDeviceKind.mouse},
    );
    final wide = MediaQuery.sizeOf(context).width >= wellnessWideBreakpoint;
    return Scaffold(
      key: const ValueKey('checkin-viewer'),
      backgroundColor: t.bg,
      body: CallbackShortcuts(
        bindings: {
          const SingleActivator(LogicalKeyboardKey.arrowRight): () => _move(1),
          const SingleActivator(LogicalKeyboardKey.arrowLeft): () => _move(-1),
          const SingleActivator(LogicalKeyboardKey.escape): () => Navigator.of(context).maybePop(),
        },
        child: Focus(
          autofocus: true,
          child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            onVerticalDragEnd: (d) {
              if ((d.primaryVelocity ?? 0) > 240) Navigator.of(context).maybePop();
            },
            child: SafeArea(
              child: Stack(
                children: [
                  PageView.builder(
                    controller: _pages,
                    scrollBehavior: pageScroll,
                    itemCount: _circles.length,
                    onPageChanged: (i) {
                      setState(() => _page = i);
                      _markOpened(_circles[i]);
                    },
                    itemBuilder: (c, i) => _CheckinPage(
                      circle: _circles[i],
                      busy: _busy.contains(_circles[i].id),
                      onHold: () => _hold(_circles[i]),
                    ),
                  ),
                  if (wide && _circles.length > 1) ...[
                    PositionedDirectional(
                      start: WellnessSpace.lg,
                      top: 0,
                      bottom: 0,
                      child: Center(
                        child: _CheckinPageButton(
                          buttonKey: const ValueKey('checkin-page-previous'),
                          tooltip: context.t(S.checkinPrevious),
                          icon: LucideIcons.chevronLeft,
                          onPressed: _page == 0 ? null : () => _move(-1),
                        ),
                      ),
                    ),
                    PositionedDirectional(
                      end: WellnessSpace.lg,
                      top: 0,
                      bottom: 0,
                      child: Center(
                        child: _CheckinPageButton(
                          buttonKey: const ValueKey('checkin-page-next'),
                          tooltip: context.t(S.checkinNext),
                          icon: LucideIcons.chevronRight,
                          onPressed: _page == _circles.length - 1 ? null : () => _move(1),
                        ),
                      ),
                    ),
                  ],
                  Positioned(
                    top: WellnessSpace.sm,
                    left: WellnessSpace.sm,
                    child: Builder(
                      builder: (c) {
                        final circle = _current;
                        final items = [
                          if (!circle.mine && widget.canWrite)
                            PopupMenuItem(
                              value: 'write',
                              key: ValueKey('write-checkin-${circle.id}'),
                              child: Text(c.t(S.writePrivately)),
                            ),
                          if (circle.mine)
                            PopupMenuItem(
                              value: 'down',
                              key: ValueKey('take-down-checkin-${circle.id}'),
                              child: Text(c.t(S.takeDown)),
                            ),
                        ];
                        if (items.isEmpty) return const SizedBox.shrink();
                        return PopupMenuButton<String>(
                          key: const ValueKey('checkin-overflow'),
                          icon: Icon(LucideIcons.ellipsis, color: t.text2),
                          tooltip: '',
                          onSelected: (action) {
                            if (action == 'write') _writePrivately(circle);
                            if (action == 'down') _takeDown(circle);
                          },
                          itemBuilder: (_) => items,
                        );
                      },
                    ),
                  ),
                  Positioned(
                    top: WellnessSpace.sm,
                    right: WellnessSpace.sm,
                    child: IconButton(
                      key: const ValueKey('checkin-viewer-close'),
                      tooltip: context.t(WellnessCommon.close),
                      onPressed: () => Navigator.of(context).maybePop(),
                      icon: Icon(LucideIcons.x, color: t.text2),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _CheckinPageButton extends StatelessWidget {
  const _CheckinPageButton({
    required this.buttonKey,
    required this.tooltip,
    required this.icon,
    required this.onPressed,
  });

  final Key buttonKey;
  final String tooltip;
  final IconData icon;
  final VoidCallback? onPressed;

  @override
  Widget build(BuildContext context) => IconButton.filledTonal(
    key: buttonKey,
    tooltip: tooltip,
    onPressed: onPressed,
    icon: Icon(icon),
  );
}

class _CheckinPage extends StatelessWidget {
  const _CheckinPage({required this.circle, required this.busy, required this.onHold});

  final SharedCheckin circle;
  final bool busy;
  final VoidCallback onHold;

  @override
  Widget build(BuildContext context) {
    final t = WellnessTokens.of(context);
    final c = circle;
    final when = postAgo(context, c.publishedAt ?? c.createdAt);
    return Padding(
      padding: const EdgeInsets.fromLTRB(
        WellnessSpace.xl,
        WellnessSpace.xxl,
        WellnessSpace.xl,
        WellnessSpace.xl,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.center,
        children: [
          const Spacer(),
          HandleMark(handle: c.handleText, dutiva: false, size: 72),
          const SizedBox(height: WellnessSpace.lg),
          Text(
            c.mood,
            textAlign: TextAlign.center,
            style: wellnessDisplay(size: WellnessTypeScale.page, color: t.text),
          ),
          if (c.line != null && c.line!.trim().isNotEmpty) ...[
            const SizedBox(height: WellnessSpace.lg),
            ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 560),
              child: Text(
                c.line!,
                textAlign: TextAlign.center,
                style: TextStyle(color: t.text, fontSize: WellnessTypeScale.title, height: 1.5),
              ),
            ),
          ],
          const SizedBox(height: WellnessSpace.lg),
          Text(
            when == null ? c.handleText : '${c.handleText} · $when',
            textAlign: TextAlign.center,
            style: TextStyle(color: t.text2),
          ),
          const Spacer(),
          if (!c.mine)
            FilledButton.tonalIcon(
              key: ValueKey('hold-checkin-${c.id}'),
              onPressed: busy ? null : onHold,
              icon: Icon(LucideIcons.handHeart, size: 18, color: c.held ? t.accentStrong : null),
              label: Text(context.t(S.actionHeld)),
            ),
        ],
      ),
    );
  }
}
