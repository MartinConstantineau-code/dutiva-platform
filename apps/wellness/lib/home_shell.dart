// The signed-in app, in its five places (ADR-0010, amending ADR-0007):
// Home, Journey (Story), Mira, Listeners (Talk's inbox, until listeners
// exist) and Circles (the rooms), the same on every surface. You opens
// from Home's header. A bottom bar on phones (the Cupertino tab bar on iOS),
// a rail on wide windows, labels always shown and no badges. Each place
// keeps its own stack, so back pops within the place first; Mira opens in
// Talk's, or in Talk's second pane on a desktop-wide window. Switching places fades over the fast motion token (instant with
// reduced motion); Ctrl+1 to Ctrl+5 switch on a keyboard. The ambient light
// sits behind all five.

import 'dart:async';

import 'package:dutiva_carry/dutiva_carry.dart';
import 'package:dutiva_design/frame.dart';
import 'package:dutiva_design/places.dart';
import 'package:dutiva_design/wellness.dart';
import 'package:dutiva_l10n/dutiva_l10n.dart';
import 'package:dutiva_mira/dutiva_mira.dart' show warmMiraArt;
import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/services.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import 'adaptive.dart';
import 'atmosphere.dart';
import 'brand_header.dart';
import 'carry_screens.dart';
import 'community_screen.dart';
import 'home_screen.dart';
import 'mira.dart';
import 'mira_corner.dart';
import 'mira_screen.dart';
import 'practices_screen.dart';
import 'reach_988.dart';
import 'story_screen.dart';
import 'strings.dart';
import 'talk_screen.dart';
import 'vault.dart';
import 'voice.dart';
import 'you_screen.dart';

class HomeShell extends StatefulWidget {
  const HomeShell({super.key, required this.vault, required this.places, this.now});
  final Vault vault;

  /// Where the member is, in the browser's address bar and tab title.
  final Places places;

  /// The clock, for tests.
  final DateTime Function()? now;

  @override
  State<HomeShell> createState() => _HomeShellState();
}

class _HomeShellState extends State<HomeShell>
    with SingleTickerProviderStateMixin, PlacesShell<HomeShell> {
  int _tab = 0;

  @override
  Places get places => widget.places;

  @override
  List<String> get destinationPaths => const ['/', '/journey', '/mira', '/listeners', '/circles'];

  @override
  List<PlaceLabel> get destinationLabels => [for (final m in _names) PlaceLabel((c) => c.t(m))];

  @override
  int get currentDestination => _tab;

  @override
  void showDestination(int index) => _show(index);

  @override
  String appName(BuildContext context) => context.t(WellnessCommon.appName);

  static const _names = [S.placeHome, S.placeStory, S.placeMira, S.placeTalk, S.placeCircles];

  /// You, from Home (or from wherever an address asks for it).
  static const _youPath = '/you';

  @override
  PlaceTarget? resolvePlace(Uri uri) => switch (uri.path) {
    _youPath => PlaceTarget(0, [_youRoute()]),
    _miraRoute => PlaceTarget(_miraPlace, [_miraTalk()]),
    _ => null,
  };

  Route<void> _youRoute() => placeRoute<void>(
    path: _youPath,
    label: PlaceLabel((c) => c.t(WellnessCommon.you)),
    builder: (_) => YouScreen(vault: widget.vault),
  );

  Route<void> _miraTalk() {
    final mira = widget.vault.mira;
    if (mira.threadId == null && mira.status == MiraStatus.idle) mira.load();
    return placeRoute<void>(
      path: _miraRoute,
      label: PlaceLabel((c) => c.t(S.placeMira)),
      builder: (_) => _mira(),
    );
  }

  /// Ctrl+K: a place, or You, by name.
  Future<void> _find(List<IconData> icons, List<String> labels) => showQuickFind(
    context,
    entries: [
      for (var i = 0; i < _places; i++)
        QuickFindEntry(
          label: labels[i],
          detail: context.t(FrameText.findPlace),
          icon: icons[i],
          open: () => _select(i),
        ),
      QuickFindEntry(
        label: context.t(WellnessCommon.you),
        detail: context.t(FrameText.findPlace),
        icon: LucideIcons.userRound,
        open: () => goToPlace(Uri(path: _youPath)),
      ),
    ],
    text: QuickFindText(
      hint: context.t(FrameText.find),
      empty: context.t(FrameText.findEmpty),
      label: context.t(FrameText.findBox),
    ),
  );

  /// The focus scope for Ctrl+1 to Ctrl+5. Hiding a place drops its focus
  /// to the nearest scope; this one keeps that inside the shortcuts.
  final _keys = FocusScopeNode(debugLabel: 'places');

  /// The fade into a place.
  late final _fade = AnimationController(vsync: this, duration: WellnessMotion.fast, value: 1);
  static const _places = 5;

  /// Mira's own place: her conversation is its first screen, and she
  /// opens there from anywhere.
  static const _miraPlace = 2;
  static const _miraRoute = '/mira/talk';

  /// The conversation open in Talk's second pane (null: Mira).
  final _talkPane = TalkPane(null);

  @override
  void initState() {
    super.initState();
    widget.vault.mira.openRequests.addListener(_openMira);
    CarryInbox.instance.addListener(_carried);
    // Shared before the member was signed in: show it now.
    WidgetsBinding.instance.addPostFrameCallback((_) => _carried());
    // Once the app has settled, Mira is readied so going to her never
    // waits: her artwork is drawn ahead (the first screen she is on paid
    // for it in one long frame), and her newest conversation and the
    // list are fetched quietly.
    _ready = Timer(const Duration(milliseconds: 1500), () {
      if (!mounted) return;
      warmMiraArt(MiraPalette.of(context));
      unawaited(widget.vault.mira.prefetch());
    });
  }

  Timer? _ready;

  @override
  void dispose() {
    _ready?.cancel();
    widget.vault.mira.openRequests.removeListener(_openMira);
    CarryInbox.instance.removeListener(_carried);
    _fade.dispose();
    _keys.dispose();
    _talkPane.dispose();
    super.dispose();
  }

  /// Text shared into the app (ADR-0002): shown in full on the current
  /// tab, inside the app lock, kept only if the member says so.
  void _carried() {
    if (!mounted || CarryInbox.instance.waiting == null) return;
    final text = widget.vault.carriedText(CarryInbox.instance.claim()!);
    if (text == null) return;
    placeKeys[_tab].currentState?.push(
      MaterialPageRoute<void>(
        fullscreenDialog: true,
        builder: (_) => CarryReceiveScreen(vault: widget.vault, text: text),
      ),
    );
  }

  /// Mira, from anywhere: her place, with her conversation open over her
  /// corner. Usually readied already (`prefetch`, once the app settles);
  /// opened before that, it loads now.
  void _openMira() {
    if (_tab != _miraPlace) _show(_miraPlace);
    final stack = placeKeys[_miraPlace].currentState;
    if (stack == null) {
      WidgetsBinding.instance.addPostFrameCallback((_) => _openMira());
      return;
    }
    String? top;
    stack.popUntil((r) {
      top = r.settings.name;
      return true;
    });
    if (top != _miraRoute) {
      stack.popUntil((r) => r.isFirst);
      stack.push(_miraTalk());
    } else {
      final mira = widget.vault.mira;
      if (mira.threadId == null && mira.status == MiraStatus.idle) mira.load();
    }
  }

  void _openYou(int place) => placeKeys[place].currentState?.push(_youRoute());

  Widget _mira() {
    final vault = widget.vault;
    final stack = placeKeys[_miraPlace];
    return MiraScreen(
      mira: vault.mira,
      vault: vault,
      speech: vault.speech,
      openPractices: () => stack.currentState?.push(
        MaterialPageRoute<void>(builder: (_) => PracticesScreen(vault: vault)),
      ),
      onExercise: (run) => stack.currentState?.push(
        MaterialPageRoute<void>(
          builder: (_) =>
              ExerciseFlowScreen(vault: vault, exercise: run.exercise, runId: run.runId),
        ),
      ),
    );
  }

  void _show(int i) {
    setState(() => _tab = i);
    placesChanged();
    focusCurrentPage();
    if (MediaQuery.disableAnimationsOf(context)) return;
    _fade.forward(from: 0);
  }

  void _select(int i) {
    if (i == _tab) {
      placeKeys[i].currentState?.popUntil((r) => r.isFirst);
      return;
    }
    Feel.selection();
    _show(i);
  }

  Widget _stack(int i, Widget first) => NavigatorPopHandler(
    enabled: i == _tab,
    onPopWithResult: (_) => placeKeys[i].currentState?.maybePop(),
    // Only the place on screen takes the keyboard.
    child: ExcludeFocus(excluding: i != _tab, child: placeNavigator(i, first)),
  );

  @override
  Widget build(BuildContext context) {
    final vault = widget.vault;
    // Back on another place's first screen returns Home, as Android apps
    // with a bottom bar do; Back on Home leaves the app.
    return SpeechScope(
      speech: vault.speech,
      child: CallbackShortcuts(
        // Ctrl+1 to Ctrl+5 on a device. In the browser those keys switch the
        // browser's own tabs and never reach the app, so there it is
        // Alt+1 to Alt+5 (Ctrl still works where the browser lets it by).
        bindings: {
          for (var i = 0; i < _places; i++) ...{
            SingleActivator(
              LogicalKeyboardKey(LogicalKeyboardKey.digit1.keyId + i),
              control: true,
            ): () =>
                _select(i),
            if (kIsWeb)
              SingleActivator(
                LogicalKeyboardKey(LogicalKeyboardKey.digit1.keyId + i),
                alt: true,
              ): () =>
                  _select(i),
          },
        },
        // A focus scope inside the shortcuts, so they work before any field
        // is touched and after a place hides the one that was.
        child: FocusScope(
          node: _keys,
          autofocus: true,
          child: PopScope(
            canPop: _tab == 0,
            // A page open in the place goes back first (its stack's own
            // handler pops it); only at a place's root does Back go Home.
            onPopInvokedWithResult: (didPop, _) {
              if (didPop || _tab == 0) return;
              if (placeKeys[_tab].currentState?.canPop() ?? false) return;
              _select(0);
            },
            child: ListenableBuilder(
              listenable: vault,
              builder: (context, _) {
                final t = WellnessTokens.of(context);
                final pages = Atmosphere(
                  child: FadeTransition(
                    opacity: _fade,
                    child: IndexedStack(
                      index: _tab,
                      children: [
                        _stack(
                          0,
                          HomeScreen(
                            vault: vault,
                            now: widget.now,
                            onYou: () => _openYou(0),
                            onOpenStory: () => _show(1),
                          ),
                        ),
                        _stack(
                          1,
                          StoryScreen(vault: vault, now: widget.now, onYou: () => _openYou(1)),
                        ),
                        _stack(
                          _miraPlace,
                          MiraCorner(
                            vault: vault,
                            onYou: () => _openYou(_miraPlace),
                            onHome: () => _select(0),
                            onJourney: () => _select(1),
                            onPeople: () => _select(3),
                          ),
                        ),
                        _stack(3, _Listeners(vault: vault, pane: _talkPane, mira: _mira)),
                        _stack(4, CommunityScreen(vault: vault)),
                      ],
                    ),
                  ),
                );
                final labels = [for (final m in _names) context.t(m)];
                const glyphs = [
                  LucideIcons.house,
                  LucideIcons.sprout,
                  LucideIcons.sparkles,
                  LucideIcons.headphones,
                  LucideIcons.usersRound,
                ];
                final icons = [for (final g in glyphs) Icon(g)];
                // Escape goes back, Ctrl+K finds a place, Page Down and
                // Home move the page (its own Ctrl/Alt+1 to 5 are above).
                final keyed = DesktopKeys(
                  onBack: () => currentStack?.maybePop(),
                  onFind: () => _find(glyphs, labels),
                  child: pages,
                );

                if (MediaQuery.sizeOf(context).width >= wellnessWideBreakpoint) {
                  return Scaffold(
                    body: SafeArea(
                      right: false,
                      child: Row(
                        children: [
                          DutivaRail(
                            selectedIndex: _tab,
                            onSelect: _select,
                            items: [
                              for (var i = 0; i < _places; i++)
                                RailItem(icon: glyphs[i], label: labels[i]),
                            ],
                          ),
                          VerticalDivider(width: 1, color: t.border),
                          Expanded(child: keyed),
                        ],
                      ),
                    ),
                  );
                }

                return Scaffold(
                  body: keyed,
                  bottomNavigationBar: isCupertino(context)
                      ? CupertinoTabBar(
                          currentIndex: _tab,
                          onTap: _select,
                          activeColor: t.accentStrong,
                          backgroundColor: bottomBarColor(page: t.bg, native: t.surface),
                          items: [
                            for (var i = 0; i < _places; i++)
                              BottomNavigationBarItem(icon: icons[i], label: labels[i]),
                          ],
                        )
                      : BottomBarEdge(
                          line: t.border,
                          child: NavigationBar(
                            selectedIndex: _tab,
                            onDestinationSelected: _select,
                            destinations: [
                              for (var i = 0; i < _places; i++)
                                NavigationDestination(icon: icons[i], label: labels[i]),
                            ],
                          ),
                        ),
                );
              },
            ),
          ),
        ),
      ),
    );
  }
}

/// Listeners: Talk's inbox, under one line saying trained listeners are
/// not here yet (ADR-0007, decision 4: never promised before they exist).
class _Listeners extends StatelessWidget {
  const _Listeners({required this.vault, required this.pane, required this.mira});
  final Vault vault;
  final TalkPane pane;
  final Widget Function() mira;

  @override
  Widget build(BuildContext context) {
    final t = WellnessTokens.of(context);
    return Column(
      children: [
        // The painting, where the window is tall enough to spare it: the
        // inbox below must keep its room on a laptop or a phone sideways.
        SafeArea(
          bottom: false,
          child: MediaQuery.sizeOf(context).height >= 820
              ? Padding(
                  padding: const EdgeInsets.fromLTRB(
                    WellnessSpace.lg,
                    WellnessSpace.md,
                    WellnessSpace.lg,
                    0,
                  ),
                  child: Center(
                    child: ConstrainedBox(
                      constraints: const BoxConstraints(maxWidth: wellnessReadingColumn),
                      child: const ArtBanner(
                        'assets/art/listeners_bench.webp',
                        height: 132,
                        alignment: Alignment(0, 0.25),
                      ),
                    ),
                  ),
                )
              : const SizedBox.shrink(),
        ),
        MediaQuery.removePadding(
          context: context,
          removeTop: true,
          child: Container(
            key: const ValueKey('listeners-soon'),
            width: double.infinity,
            margin: const EdgeInsets.fromLTRB(
              WellnessSpace.lg,
              WellnessSpace.md,
              WellnessSpace.lg,
              0,
            ),
            padding: const EdgeInsets.all(WellnessSpace.md),
            decoration: BoxDecoration(
              color: t.goldSoft.withValues(alpha: 0.5),
              borderRadius: BorderRadius.circular(WellnessRadii.control),
              border: Border.all(color: t.border),
            ),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Icon(LucideIcons.headphones, size: 16, color: t.gold),
                const SizedBox(width: WellnessSpace.sm),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        context.t(S.listenersSoon),
                        style: TextStyle(
                          color: t.text2,
                          fontSize: WellnessTypeScale.bodySmall,
                          height: 1.5,
                        ),
                      ),
                      TextButton.icon(
                        key: const ValueKey('listeners-988'),
                        style: TextButton.styleFrom(padding: EdgeInsets.zero),
                        onPressed: () => reach988(context),
                        icon: const Icon(LucideIcons.phone, size: 14),
                        label: Text(context.t(S.listenersCrisis)),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
        Expanded(
          child: MediaQuery.removePadding(
            context: context,
            removeTop: true,
            child: TalkScreen(vault: vault, pane: pane, mira: mira),
          ),
        ),
      ],
    );
  }
}
