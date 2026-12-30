/// Every app's pages on every window, the same way: phone first, widened
/// after (AGENTS.md rules 7 and 8; the desktop audit, 2026-11-30).
///
/// - [DutivaPage]: one page. On a wide window its content keeps to a column
///   ([PageWidth]), but the page scrolls from anywhere in the window, its
///   scrollbar at the window's edge, and its bar lines up with the column.
/// - [DutivaRail]: the navigation rail, with the product's mark at the top,
///   a place for settings at the bottom, and its labels beside the icons on
///   a wide window.
/// - [DesktopKeys]: Escape goes back (or leaves a text field), Home and End
///   reach a page's ends, Page Up and Page Down scroll it, Ctrl+K (⌘K) finds
///   a place, and Ctrl+1… (Alt+1… in a browser) switches destinations.
/// - [FocusRingLayer]: a ring around whatever the keyboard is on.
/// - [showQuickFind]: the find box Ctrl+K opens.
/// - [keepSemanticsOn]: the page's text is the browser's to read (find in
///   page, translation, screen readers) from the first frame.
/// - [BottomBarEdge] and [bottomBarColor]: the phone's bottom bar, flush
///   with the bottom of a browser as it is in an app.
library;

import 'dart:math' as math;

import 'package:flutter/foundation.dart' show defaultTargetPlatform, kIsWeb;
import 'package:flutter/gestures.dart' show GestureBinding, PointerScrollEvent, PointerSignalEvent;
import 'package:flutter/semantics.dart' show SemanticsBinding, SemanticsHandle, SemanticsService;
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import 'dutiva_design.dart';

/// How wide a page's content grows on a wide window.
enum PageWidth {
  /// Prose and forms: [readingColumn].
  reading(readingColumn),

  /// A document drawn as its page, a month's calendar: [paperColumn].
  paper(paperColumn),

  /// Grids, tables and a list beside its detail: [workingColumn].
  working(workingColumn),

  /// Edge to edge.
  full(null);

  const PageWidth(this.max);

  /// The widest the column grows, its padding included; null for none.
  final double? max;
}

/// The empty space on each side of a [width] column in [available] pixels.
double pageInset(double available, PageWidth width) {
  final max = width.max;
  if (max == null) return 0;
  return math.max(0, (available - max) / 2);
}

/// The window is wide enough for a list and what it opens side by side.
bool showsTwoPanes(BuildContext context) => MediaQuery.sizeOf(context).width >= twoPanes;

/// The window is wide enough for the rail (a bottom bar below it).
bool isWideWindow(BuildContext context) => MediaQuery.sizeOf(context).width >= wideBreakpoint;

/// The bottom bar's colour: [native] in an app, whose bar reaches under
/// the gesture handle; in a browser, the page's own [page] colour. A
/// browser paints the strip under the page (over the gesture handle) in
/// the page's colour, so a bar of the same colour reads as reaching the
/// bottom, as it does in an app.
Color bottomBarColor({required Color page, required Color native}) => kIsWeb ? page : native;

/// The phone's bottom bar ([NavigationBar]) with, in a browser, a
/// hairline over it: the bar has the page's colour there
/// ([bottomBarColor]), and the line keeps it apart from the page above.
/// In an app, the bar as it is.
class BottomBarEdge extends StatelessWidget {
  const BottomBarEdge({super.key, required this.line, required this.child});

  /// The hairline's colour (the theme's divider).
  final Color line;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    if (!kIsWeb) return child;
    return DecoratedBox(
      position: DecorationPosition.foreground,
      decoration: BoxDecoration(
        border: Border(top: BorderSide(color: line)),
      ),
      child: child,
    );
  }
}

/// One page. Give it [children] for a page that scrolls as one, or a [body]
/// that lays itself out (two panes, a grid with its own scrolling); either
/// way the content keeps to [width] on a wide window.
///
/// The page scrolls from anywhere in the window, not only over its column:
/// its scroll view fills the window and centres the content with padding.
/// It is the route's primary scroll view, so Page Up, Page Down, Home and
/// End move it (see [DesktopKeys]).
class DutivaPage extends StatelessWidget {
  const DutivaPage({
    super.key,
    this.title,
    this.titleWidget,
    this.actions,
    this.bottom,
    this.appBar = true,
    this.width = PageWidth.reading,
    this.children,
    this.body,
    this.footer,
    this.floatingActionButton,
    this.padding = const EdgeInsets.fromLTRB(Space.lg, Space.lg, Space.lg, Space.xxl),
    this.controller,
    this.listKey,
    this.selectable = true,
  }) : assert(children == null || body == null, 'children or a body, not both');

  /// The bar's title.
  final String? title;

  /// The bar's title as a widget, in place of [title].
  final Widget? titleWidget;

  /// The bar's actions, at the column's right edge.
  final List<Widget>? actions;

  /// Under the bar, in the column: tabs, most often.
  final PreferredSizeWidget? bottom;

  /// A bar at the top (the back button and the title). A destination's first
  /// page draws its own heading instead.
  final bool appBar;

  final PageWidth width;

  /// The page, as one scrolling list.
  final List<Widget>? children;

  /// The page, laid out by itself, kept to [width].
  final Widget? body;

  /// Stays in view under the page, in the column: a form's Save, most often.
  final Widget? footer;

  final Widget? floatingActionButton;

  /// Around [children], inside the column.
  final EdgeInsets padding;

  /// The list's own controller, when the page reads its position.
  final ScrollController? controller;

  /// The list's key, for a page that keeps its scroll position by key.
  final Key? listKey;

  /// Its text can be selected and copied with a mouse (or a long press).
  final bool selectable;

  @override
  Widget build(BuildContext context) {
    final content = LayoutBuilder(
      builder: (context, box) {
        final inset = pageInset(box.maxWidth, width);
        if (children case final list?) {
          return ListView(
            key: listKey,
            controller: controller,
            primary: controller == null,
            keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
            padding: padding.copyWith(left: padding.left + inset, right: padding.right + inset),
            children: list,
          );
        }
        return Padding(
          padding: EdgeInsets.symmetric(horizontal: inset),
          child: body ?? const SizedBox.shrink(),
        );
      },
    );
    final foot = footer;
    final page = selectable ? SelectionArea(child: content) : content;
    return Scaffold(
      appBar: appBar
          ? FrameBar(
              title: titleWidget ?? (title == null ? null : Text(title!)),
              actions: actions,
              bottom: bottom,
              width: width,
            )
          : null,
      floatingActionButton: floatingActionButton,
      body: SafeArea(
        top: !appBar,
        bottom: false,
        // Keep the page inside the same column whether the footer exists
        // or appears later: moving the scrollable through the tree drops
        // its position.
        child: Column(
          children: [
            Expanded(child: page),
            if (foot != null) PageFooter(width: width, child: foot),
          ],
        ),
      ),
    );
  }
}

/// A page's bar, lined up with its column: the back button sits over the
/// content's left edge and the actions over its right, on any window.
class FrameBar extends StatelessWidget implements PreferredSizeWidget {
  const FrameBar({
    super.key,
    this.title,
    this.actions,
    this.bottom,
    this.width = PageWidth.reading,
  });

  final Widget? title;
  final List<Widget>? actions;
  final PreferredSizeWidget? bottom;
  final PageWidth width;

  @override
  Size get preferredSize => Size.fromHeight(kToolbarHeight + (bottom?.preferredSize.height ?? 0));

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, box) => Padding(
      padding: EdgeInsets.symmetric(horizontal: pageInset(box.maxWidth, width)),
      child: AppBar(title: title, actions: actions, bottom: bottom),
    ),
  );
}

/// What stays in view under a page, in its column, over a line.
class PageFooter extends StatelessWidget {
  const PageFooter({super.key, required this.child, this.width = PageWidth.reading});
  final Widget child;
  final PageWidth width;

  @override
  Widget build(BuildContext context) {
    final t = DutivaTokens.of(context);
    return ConstrainedBox(
      // A footer stays useful because it is small. At large text in a
      // short window it may scroll itself rather than consume the page.
      constraints: BoxConstraints(maxHeight: MediaQuery.heightOf(context) * 0.4),
      child: DecoratedBox(
        decoration: BoxDecoration(
          color: t.floor,
          border: Border(top: BorderSide(color: t.line)),
        ),
        child: SafeArea(
          top: false,
          child: LayoutBuilder(
            builder: (context, box) => Padding(
              padding: EdgeInsets.symmetric(
                horizontal: pageInset(box.maxWidth, width) + Space.lg,
                vertical: Space.sm,
              ),
              child: SingleChildScrollView(primary: false, child: child),
            ),
          ),
        ),
      ),
    );
  }
}

/// A list beside what it opens, on a window wide enough ([showsTwoPanes]):
/// the list keeps its width, the detail takes the rest.
/// The list column's usual width in [TwoPanes]; component-internal
/// geometry, overridable by the caller.
const twoPaneListWidth = 360.0;

class TwoPanes extends StatelessWidget {
  const TwoPanes({
    super.key,
    required this.list,
    required this.detail,
    this.listWidth = twoPaneListWidth,
  });
  final Widget list;
  final Widget detail;
  final double listWidth;

  @override
  Widget build(BuildContext context) => Row(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      SizedBox(width: listWidth, child: list),
      VerticalDivider(width: 1, color: DutivaTokens.of(context).line),
      Expanded(child: detail),
    ],
  );
}

/// One destination on the rail or the bottom bar.
class RailItem {
  const RailItem({required this.icon, required this.label, this.key, this.iconWidget});
  final IconData icon;
  final String label;
  final Key? key;

  /// The icon as drawn, when it carries more (a badge); else [icon].
  final Widget? iconWidget;
}

/// Width of the extended rail; component-internal geometry, named rather
/// than a page-layout token.
const railExtendedWidth = 232.0;

/// The navigation rail every app draws on a wide window: the product's
/// mark at the top, the destinations, and [trailing] (settings, the
/// account) pinned to the bottom. From [railExtended] the labels sit beside
/// the icons.
class DutivaRail extends StatelessWidget {
  const DutivaRail({
    super.key,
    required this.selectedIndex,
    required this.onSelect,
    required this.items,
    this.leading,
    this.trailing,
  });

  final int selectedIndex;
  final ValueChanged<int> onSelect;
  final List<RailItem> items;

  /// The product's mark and name; told whether the rail is extended.
  final Widget Function(bool extended)? leading;

  /// Pinned to the bottom; told whether the rail is extended.
  final Widget Function(bool extended)? trailing;

  /// The rail shows its labels beside the icons in [context].
  static bool extendedIn(BuildContext context) => MediaQuery.sizeOf(context).width >= railExtended;

  @override
  Widget build(BuildContext context) {
    final extended = extendedIn(context);
    return NavigationRail(
      extended: extended,
      minExtendedWidth: railExtendedWidth,
      labelType: extended ? NavigationRailLabelType.none : NavigationRailLabelType.all,
      leading: leading?.call(extended),
      trailing: trailing?.call(extended),
      leadingAtTop: true,
      trailingAtBottom: true,
      selectedIndex: selectedIndex,
      onDestinationSelected: onSelect,
      destinations: [
        for (final item in items)
          NavigationRailDestination(
            icon: item.iconWidget ?? Icon(item.icon, key: item.key),
            label: Text(item.label),
          ),
      ],
    );
  }
}

/// The product's mark at the top of the rail, with its name (and, below it,
/// [detail], the organization) when the rail is extended.
class RailBrand extends StatelessWidget {
  const RailBrand({super.key, required this.extended, required this.name, this.mark, this.detail});

  final bool extended;
  final String name;

  /// The product's mark (`DoorMark.asset`); none draws the name alone.
  final String? mark;

  /// A second line under the name: the organization.
  final String? detail;

  @override
  Widget build(BuildContext context) {
    final t = DutivaTokens.of(context);
    final image = mark == null
        ? null
        : ClipRRect(
            borderRadius: BorderRadius.circular(productMarkRadius),
            child: Image.asset(
              mark!,
              width: productMarkSize,
              height: productMarkSize,
              excludeFromSemantics: true,
            ),
          );
    if (!extended) {
      // Without a mark, a compact rail keeps only its space at the top.
      if (image == null) return const SizedBox(height: Space.md);
      return Padding(
        padding: const EdgeInsets.only(top: Space.sm, bottom: Space.md),
        child: Tooltip(message: detail == null ? name : '$name · $detail', child: image),
      );
    }
    return Padding(
      padding: const EdgeInsets.fromLTRB(Space.lg, Space.sm, Space.lg, Space.md),
      child: SizedBox(
        width: railExtendedWidth - 2 * Space.lg,
        child: Row(
          children: [
            if (image != null) ...[image, const SizedBox(width: Space.md)],
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    name,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      color: t.text1,
                      fontSize: TypeScale.body,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  if (detail case final d?)
                    Text(
                      d,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(color: t.text2, fontSize: TypeScale.label),
                    ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// An action pinned to the bottom of the rail (settings, most often): an
/// icon on a compact rail, the icon and its label on an extended one.
class RailAction extends StatelessWidget {
  const RailAction({
    super.key,
    required this.extended,
    required this.icon,
    required this.label,
    required this.onPressed,
    this.selected = false,
  });

  final bool extended;
  final IconData icon;
  final String label;
  final VoidCallback onPressed;
  final bool selected;

  @override
  Widget build(BuildContext context) {
    final t = DutivaTokens.of(context);
    final color = selected ? t.signal : t.text2;
    if (!extended) {
      return Padding(
        padding: const EdgeInsets.only(bottom: Space.md),
        child: IconButton(
          tooltip: label,
          isSelected: selected,
          icon: Icon(icon, color: color),
          onPressed: onPressed,
        ),
      );
    }
    return Padding(
      padding: const EdgeInsets.fromLTRB(Space.sm, 0, Space.sm, Space.md),
      child: SizedBox(
        width: railExtendedWidth - 2 * Space.sm,
        child: TextButton.icon(
          style: TextButton.styleFrom(
            foregroundColor: selected ? t.text1 : t.text2,
            alignment: Alignment.centerLeft,
            padding: const EdgeInsets.symmetric(horizontal: Space.lg, vertical: Space.md),
          ),
          icon: Icon(icon, color: color),
          label: Text(label),
          onPressed: onPressed,
        ),
      ),
    );
  }
}

/// The keyboard on a page, every app's: Escape goes back (or leaves the text
/// field it is in), Home and End reach the page's ends, Page Up and Page
/// Down scroll it, Ctrl+K (⌘K on Apple devices) opens [onFind], and Ctrl+1
/// to Ctrl+9 (Alt in a browser, where Ctrl+1… switch the browser's tabs)
/// go to a destination. A text field keeps every key it uses.
class DesktopKeys extends StatelessWidget {
  const DesktopKeys({
    super.key,
    required this.child,
    this.onBack,
    this.onFind,
    this.onDestination,
    this.destinations = 0,
  });

  final Widget child;

  /// Goes back a page, if there is one to go back to.
  final VoidCallback? onBack;

  /// Opens the find box.
  final VoidCallback? onFind;

  /// Goes to destination `i` (from 0).
  final ValueChanged<int>? onDestination;
  final int destinations;

  @override
  Widget build(BuildContext context) {
    final apple = const {
      TargetPlatform.iOS,
      TargetPlatform.macOS,
    }.contains(Theme.of(context).platform);
    return Shortcuts(
      shortcuts: {
        const SingleActivator(LogicalKeyboardKey.escape): const _BackIntent(),
        const SingleActivator(LogicalKeyboardKey.home): const _EdgeIntent(end: false),
        const SingleActivator(LogicalKeyboardKey.end): const _EdgeIntent(end: true),
        const SingleActivator(LogicalKeyboardKey.pageUp): const _PageIntent(down: false),
        const SingleActivator(LogicalKeyboardKey.pageDown): const _PageIntent(down: true),
        SingleActivator(LogicalKeyboardKey.keyK, control: !apple, meta: apple): const _FindIntent(),
        if (kIsWeb) const SingleActivator(LogicalKeyboardKey.keyK, alt: true): const _FindIntent(),
        for (var i = 0; i < math.min(destinations, 9); i++)
          SingleActivator(
            LogicalKeyboardKey(LogicalKeyboardKey.digit1.keyId + i),
            control: !kIsWeb && !apple,
            meta: !kIsWeb && apple,
            alt: kIsWeb,
          ): _DestinationIntent(
            i,
          ),
      },
      child: Actions(
        actions: {
          _BackIntent: _BackAction(onBack),
          _EdgeIntent: _EdgeAction(),
          _PageIntent: _PageAction(),
          _FindIntent: CallbackAction<_FindIntent>(
            onInvoke: (_) {
              onFind?.call();
              return null;
            },
          ),
          _DestinationIntent: CallbackAction<_DestinationIntent>(
            onInvoke: (i) {
              onDestination?.call(i.index);
              return null;
            },
          ),
        },
        child: child,
      ),
    );
  }
}

/// The keyboard is in a text field (which keeps Escape, Home and End).
bool _editing() {
  final context = primaryFocus?.context;
  if (context == null) return false;
  return context.widget is EditableText ||
      context.findAncestorWidgetOfExactType<EditableText>() != null;
}

/// The scroll position the keys move: the focused page's.
ScrollPosition? _scrolled() {
  final context = primaryFocus?.context;
  if (context == null) return null;
  final scrollable = Scrollable.maybeOf(context);
  if (scrollable != null && scrollable.position.axis == Axis.vertical) {
    final position = scrollable.position;
    if (position.maxScrollExtent > position.minScrollExtent) return position;
    if (context.findAncestorWidgetOfExactType<PageFooter>() == null) return null;
  }
  final primary = PrimaryScrollController.maybeOf(context);
  if (primary == null || !primary.hasClients) return null;
  final positions = primary.positions.where((p) => p.axis == Axis.vertical);
  return positions.length == 1 ? positions.single : null;
}

class _BackIntent extends Intent {
  const _BackIntent();
}

class _BackAction extends Action<_BackIntent> {
  _BackAction(this.onBack);
  final VoidCallback? onBack;

  @override
  bool isEnabled(_BackIntent intent, [BuildContext? context]) => _editing() || onBack != null;

  @override
  Object? invoke(_BackIntent intent) {
    if (_editing()) {
      primaryFocus?.unfocus();
    } else {
      onBack?.call();
    }
    return null;
  }
}

class _EdgeIntent extends Intent {
  const _EdgeIntent({required this.end});
  final bool end;
}

class _EdgeAction extends Action<_EdgeIntent> {
  @override
  bool isEnabled(_EdgeIntent intent, [BuildContext? context]) => !_editing() && _scrolled() != null;

  @override
  Object? invoke(_EdgeIntent intent) {
    final p = _scrolled();
    if (p == null) return null;
    final to = intent.end ? p.maxScrollExtent : p.minScrollExtent;
    p.animateTo(to, duration: _keyScrollDuration(), curve: Curves.easeOut);
    return null;
  }
}

class _PageIntent extends Intent {
  const _PageIntent({required this.down});
  final bool down;
}

class _PageAction extends Action<_PageIntent> {
  @override
  bool isEnabled(_PageIntent intent, [BuildContext? context]) => !_editing() && _scrolled() != null;

  @override
  Object? invoke(_PageIntent intent) {
    final p = _scrolled();
    if (p == null) return null;
    final step = p.viewportDimension * 0.85 * (intent.down ? 1 : -1);
    final to = (p.pixels + step).clamp(p.minScrollExtent, p.maxScrollExtent);
    p.animateTo(to, duration: _keyScrollDuration(), curve: Curves.easeOut);
    return null;
  }
}

/// The focused app's motion setting, where one is running; the platform
/// duration where a test drives the action without a mounted app.
Duration _keyScrollDuration() {
  final context = primaryFocus?.context;
  if (context == null || !context.mounted) return Motion.fast;
  return motionDuration(context, Motion.fast);
}

class _FindIntent extends Intent {
  const _FindIntent();
}

class _DestinationIntent extends Intent {
  const _DestinationIntent(this.index);
  final int index;
}

/// A ring in the signal colour around whatever the keyboard is on, every
/// app's, once the person uses the keyboard (never for a mouse or a touch).
/// Text fields are left out: their own border already says it.
class FocusRingLayer extends StatefulWidget {
  const FocusRingLayer({super.key, required this.child});
  final Widget child;

  @override
  State<FocusRingLayer> createState() => _FocusRingLayerState();
}

class _FocusRingLayerState extends State<FocusRingLayer> with WidgetsBindingObserver {
  final _box = GlobalKey();
  Rect? _ring;
  bool _measureQueued = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    FocusManager.instance.addListener(_later);
    FocusManager.instance.addHighlightModeListener(_mode);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    FocusManager.instance.removeListener(_later);
    FocusManager.instance.removeHighlightModeListener(_mode);
    super.dispose();
  }

  void _mode(FocusHighlightMode _) => _later();

  @override
  void didChangeMetrics() => _later();

  /// After the frame, when the focused widget has its place. Resize and
  /// layout changes are remeasured the same way, not only focus changes.
  void _later() {
    if (_measureQueued) return;
    _measureQueued = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _measureQueued = false;
      if (mounted) _measure();
    });
  }

  void _measure() {
    final ring = _find();
    if (ring != _ring) setState(() => _ring = ring);
  }

  Rect? _find() {
    if (FocusManager.instance.highlightMode != FocusHighlightMode.traditional) return null;
    final node = primaryFocus;
    final context = node?.context;
    if (node == null || node is FocusScopeNode || context == null || !context.mounted) return null;
    if (_editing()) return null;
    final box = _box.currentContext?.findRenderObject();
    final target = context.findRenderObject();
    if (box is! RenderBox || target is! RenderBox || !target.attached || !target.hasSize) {
      return null;
    }
    final origin = box.globalToLocal(target.localToGlobal(Offset.zero));
    final rect = (origin & target.size).inflate(2);
    final size = box.size;
    // A whole page holding the focus is not a control.
    if (rect.width > size.width * 0.9 && rect.height > size.height * 0.6) return null;
    return rect;
  }

  @override
  Widget build(BuildContext context) {
    final t = _Ink.of(context);
    final ring = _ring;
    // A relayout without a focus change (a resized window, a sheet opening)
    // still moves the control the ring surrounds.
    _later();
    return NotificationListener<ScrollNotification>(
      onNotification: (_) {
        if (_ring != null) _measure();
        return false;
      },
      child: Stack(
        key: _box,
        children: [
          widget.child,
          if (ring != null)
            Positioned.fromRect(
              rect: ring,
              child: IgnorePointer(
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    borderRadius: BorderRadius.circular(Radii.control),
                    border: Border.all(color: t.signal, width: 2),
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }
}

/// One thing the find box can open: a place, a person, a template.
class QuickFindEntry {
  const QuickFindEntry({
    required this.label,
    required this.open,
    this.detail,
    this.icon,
    this.keywords = '',
  });

  final String label;

  /// What kind of thing it is, or where it lives: shown under the label and
  /// searched with it.
  final String? detail;
  final IconData? icon;

  /// More words it answers to (another name, a code).
  final String keywords;
  final VoidCallback open;
}

/// The words for the find box, in the person's language.
class QuickFindText {
  const QuickFindText({required this.hint, required this.empty, required this.label});

  /// The field's hint: what can be found.
  final String hint;

  /// No match.
  final String empty;

  /// The box's name, for screen readers.
  final String label;
}

/// Opens the find box over the app: type, then Enter (or a click) opens the
/// first match; the arrow keys move between matches.
Future<void> showQuickFind(
  BuildContext context, {
  required List<QuickFindEntry> entries,
  required QuickFindText text,
}) async {
  final picked = await showDialog<QuickFindEntry>(
    context: context,
    animationStyle: motionStyle(context),
    builder: (context) => _QuickFind(entries: entries, text: text),
  );
  picked?.open();
}

/// Lower case, without French accents, for matching.
String foldForFind(String s) {
  const from = 'àâäáãåçéèêëíìîïñóòôöõúùûüýÿ';
  const to = 'aaaaaaceeeeiiiinooooouuuuyy';
  final b = StringBuffer();
  for (final c in s.toLowerCase().split('')) {
    if (c == 'œ') {
      b.write('oe');
      continue;
    }
    if (c == 'æ') {
      b.write('ae');
      continue;
    }
    final i = from.indexOf(c);
    b.write(i < 0 ? c : to[i]);
  }
  return b.toString();
}

/// The entries matching [query]: every word must appear in the label, the
/// detail or the keywords; labels that start with the query come first.
List<QuickFindEntry> matchQuickFind(List<QuickFindEntry> entries, String query) {
  final words = foldForFind(query).split(RegExp(r'\s+')).where((w) => w.isNotEmpty).toList();
  if (words.isEmpty) return entries;
  final hits = [
    for (final e in entries)
      if (words.every(foldForFind('${e.label} ${e.detail ?? ''} ${e.keywords}').contains)) e,
  ];
  final first = words.join(' ');
  hits.sort((a, b) {
    final sa = foldForFind(a.label).startsWith(first) ? 0 : 1;
    final sb = foldForFind(b.label).startsWith(first) ? 0 : 1;
    return sa - sb;
  });
  return hits;
}

/// Quick Find's component-internal maximum size: a command palette, not a
/// page or a page-layout column.
const quickFindMaxWidth = 560.0;
const quickFindMaxHeight = 480.0;

class _QuickFind extends StatefulWidget {
  const _QuickFind({required this.entries, required this.text});
  final List<QuickFindEntry> entries;
  final QuickFindText text;

  @override
  State<_QuickFind> createState() => _QuickFindState();
}

class _QuickFindState extends State<_QuickFind> {
  final _query = TextEditingController();
  int _at = 0;

  @override
  void dispose() {
    _query.dispose();
    super.dispose();
  }

  List<QuickFindEntry> get _hits => matchQuickFind(widget.entries, _query.text);

  void _move(int by) {
    final n = _hits.length;
    if (n == 0) return;
    setState(() => _at = (_at + by) % n);
    // Focus stays in the search field, so speak the row the arrows select.
    final e = _hits[_at];
    SemanticsService.sendAnnouncement(
      View.of(context),
      e.detail == null ? e.label : '${e.label}, ${e.detail}',
      Directionality.of(context),
    );
  }

  void _open(QuickFindEntry e) => Navigator.of(context).pop(e);

  @override
  Widget build(BuildContext context) {
    final t = _Ink.of(context);
    final hits = _hits;
    final at = hits.isEmpty ? 0 : _at.clamp(0, hits.length - 1);
    return Dialog(
      alignment: const Alignment(0, -0.6),
      insetPadding: const EdgeInsets.all(Space.lg),
      child: ConstrainedBox(
        constraints: const BoxConstraints(
          maxWidth: quickFindMaxWidth,
          maxHeight: quickFindMaxHeight,
        ),
        child: Semantics(
          label: widget.text.label,
          scopesRoute: true,
          explicitChildNodes: true,
          child: CallbackShortcuts(
            bindings: {
              const SingleActivator(LogicalKeyboardKey.arrowDown): () => _move(1),
              const SingleActivator(LogicalKeyboardKey.arrowUp): () => _move(-1),
            },
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Padding(
                  padding: const EdgeInsets.all(Space.md),
                  child: TextField(
                    key: const ValueKey('quick-find-field'),
                    controller: _query,
                    autofocus: true,
                    textInputAction: TextInputAction.go,
                    decoration: InputDecoration(
                      hintText: widget.text.hint,
                      prefixIcon: Icon(Icons.search, color: t.text2),
                    ),
                    onChanged: (_) => setState(() => _at = 0),
                    // Read again: Enter may come before the list redraws.
                    onSubmitted: (_) {
                      final now = _hits;
                      if (now.isNotEmpty) _open(now[_at.clamp(0, now.length - 1)]);
                    },
                  ),
                ),
                Flexible(
                  child: hits.isEmpty
                      ? Padding(
                          padding: const EdgeInsets.fromLTRB(Space.lg, 0, Space.lg, Space.lg),
                          child: Text(widget.text.empty, style: TextStyle(color: t.text2)),
                        )
                      : ListView.builder(
                          shrinkWrap: true,
                          padding: const EdgeInsets.only(bottom: Space.sm),
                          itemCount: hits.length,
                          itemBuilder: (context, i) {
                            final e = hits[i];
                            final active = i == at;
                            return ListTile(
                              key: ValueKey('quick-find-$i'),
                              selected: active,
                              selectedTileColor: t.signalSoft,
                              selectedColor: t.signal,
                              shape: RoundedRectangleBorder(
                                borderRadius: BorderRadius.circular(Radii.control),
                                side: active
                                    ? BorderSide(color: t.signal, width: 1.5)
                                    : BorderSide.none,
                              ),
                              leading: e.icon == null
                                  ? null
                                  : Icon(e.icon, color: active ? t.signal : t.text2),
                              title: Text(
                                e.label,
                                style: TextStyle(
                                  fontWeight: active ? FontWeight.w600 : FontWeight.w400,
                                ),
                              ),
                              subtitle: e.detail == null ? null : Text(e.detail!),
                              onTap: () => _open(e),
                            );
                          },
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

SemanticsHandle? _semantics;

/// Keeps the accessibility tree on in a browser from the first frame, so
/// the page's text is there for find in page, translation, password
/// managers and screen readers without pressing Flutter's hidden
/// "Enable accessibility" button. Elsewhere the platform turns it on.
/// Call it after the app's binding is initialized: semantics are the
/// binding's, and before it there is none.
void keepSemanticsOn() {
  if (!kIsWeb) return;
  _semantics ??= SemanticsBinding.instance.ensureSemantics();
}

/// A desktop computer's interaction model. In a browser Flutter reports the
/// platform the browser runs on, so a phone or tablet browser is Android/iOS
/// here rather than being mistaken for a computer merely because it is web.
bool get onComputer => const {
  TargetPlatform.windows,
  TargetPlatform.macOS,
  TargetPlatform.linux,
}.contains(defaultTargetPlatform);

/// Before a computer's browser asks to save a passkey for the app lock:
/// what it is about to ask, so its window is no surprise (the desktop
/// audit, 2026-11-30). A phone goes straight on.
Future<bool> confirmComputerLock(
  BuildContext context, {
  required String title,
  required String body,
  required String not,
  required String go,
}) async {
  if (!onComputer) return true;
  final yes = await showAdaptiveDialog<bool>(
    context: context,
    animationStyle: motionStyle(context),
    builder: (context) => AlertDialog.adaptive(
      title: Text(title),
      content: Text(body),
      actions: [
        TextButton(onPressed: () => Navigator.of(context).pop(false), child: Text(not)),
        TextButton(
          key: const ValueKey('lock-go'),
          onPressed: () => Navigator.of(context).pop(true),
          child: Text(go),
        ),
      ],
    ),
  );
  return yes ?? false;
}

/// The focus ring's and the find box's colours: Dutiva's palette where it
/// is installed, the theme's own elsewhere (Wellness draws its own).
class _Ink {
  const _Ink(this.signal, this.signalSoft, this.text1, this.text2);
  final Color signal;
  final Color signalSoft;
  final Color text1;
  final Color text2;

  static _Ink of(BuildContext context) {
    final theme = Theme.of(context);
    if (theme.extension<DutivaTokens>() case final t?) {
      return _Ink(t.signal, t.signalSoft, t.text1, t.text2);
    }
    final c = theme.colorScheme;
    return _Ink(c.primary, c.primary.withValues(alpha: 0.12), c.onSurface, c.onSurfaceVariant);
  }
}

/// A column narrower than the window, scrolled inside itself: the wheel
/// over its margins scrolls it too, as on a web page, instead of doing
/// nothing (the desktop audit, 2026-11-30). Over the column itself the
/// column's own scroll view answers first, as ever.
class MarginWheel extends StatefulWidget {
  const MarginWheel({super.key, required this.child});
  final Widget child;

  @override
  State<MarginWheel> createState() => _MarginWheelState();
}

class _MarginWheelState extends State<MarginWheel> {
  /// The page's own scroll view: the last one at the top level to lay out.
  ScrollPosition? _position;

  bool _metrics(ScrollMetricsNotification n) {
    if (n.depth == 0) _position = Scrollable.maybeOf(n.context)?.position;
    return false;
  }

  void _wheel(PointerSignalEvent event) {
    final p = _position;
    if (event is! PointerScrollEvent || p == null || !p.hasContentDimensions) return;
    GestureBinding.instance.pointerSignalResolver.register(event, (e) {
      final d = (e as PointerScrollEvent).scrollDelta;
      final delta = p.axis == Axis.vertical ? d.dy : d.dx;
      if (delta != 0) p.pointerScroll(delta);
    });
  }

  @override
  Widget build(BuildContext context) => Listener(
    behavior: HitTestBehavior.translucent,
    onPointerSignal: _wheel,
    child: NotificationListener<ScrollMetricsNotification>(
      onNotification: _metrics,
      child: widget.child,
    ),
  );
}
