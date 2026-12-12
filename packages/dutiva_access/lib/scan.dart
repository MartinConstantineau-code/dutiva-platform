// Scanning primitives shared by every app (ADR-0038): a page reads as a few
// organized chunks, never one endless scroll. What needs the member sits open
// near the top; reference material starts closed with its count in the
// header, and no collection grows without a counted choice to open it.
// One pattern everywhere, so the product is learned once.

import 'package:dutiva_design/dutiva_design.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:material_ui/material_ui.dart';

/// A quiet label naming a section of a place: the chunk's title, never
/// interactive, so the eye can scan the page's organization.
class SectionLabel extends StatelessWidget {
  const SectionLabel(this.text, {super.key});
  final String text;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.only(top: Space.md, bottom: Space.sm),
      child: Semantics(
        header: true,
        child: Text(
          text,
          style: theme.textTheme.bodySmall?.copyWith(
            color: theme.colorScheme.onSurfaceVariant,
            fontSize: TypeScale.label,
            fontWeight: FontWeight.w700,
            letterSpacing: 0.8,
          ),
        ),
      ),
    );
  }
}

/// A section the member opens and closes. The header names it and counts what
/// it holds, so nothing inside is a surprise and a closed section costs one
/// line, not a scroll. [open] decides where it starts; the member's choice
/// then stands while the screen lives.
class Disclosure extends StatefulWidget {
  Disclosure({
    Key? key,
    required this.title,
    required this.child,
    required this.toggleKey,
    this.count,
    this.open = false,
    this.padding = const EdgeInsets.symmetric(vertical: Space.sm),
  }) : super(key: key ?? ValueKey('disclosure-$toggleKey'));

  final String title;

  /// The toggle's own key, unique on the page, so tests and the member's
  /// assistive technology can name one section's control. It also keys the
  /// widget itself: when asynchronous content above it arrives or leaves, this
  /// section's open state cannot migrate onto another section.
  final String toggleKey;

  /// What the section holds, shown in its header when not null.
  final int? count;

  /// Whether it starts open: true when something inside needs the member.
  final bool open;
  final Widget child;
  final EdgeInsets padding;

  @override
  State<Disclosure> createState() => _DisclosureState();
}

class _DisclosureState extends State<Disclosure> {
  late bool _open = widget.open;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Semantics(
          button: true,
          expanded: _open,
          child: InkWell(
            key: ValueKey(widget.toggleKey),
            borderRadius: BorderRadius.circular(Radii.pill),
            onTap: () => setState(() => _open = !_open),
            child: ConstrainedBox(
              constraints: const BoxConstraints(minHeight: kMinInteractiveDimension),
              child: Padding(
                padding: widget.padding,
                child: Row(
                  children: [
                    Expanded(
                      child: Text(
                        widget.count == null ? widget.title : '${widget.title} (${widget.count})',
                        style: theme.textTheme.bodySmall?.copyWith(
                          color: _open ? scheme.onSurface : scheme.onSurfaceVariant,
                          fontSize: TypeScale.label,
                          fontWeight: FontWeight.w700,
                          letterSpacing: 0.8,
                        ),
                      ),
                    ),
                    Icon(
                      key: ValueKey('${widget.toggleKey}-${_open ? 'open' : 'closed'}'),
                      _open ? LucideIcons.chevronUp : LucideIcons.chevronDown,
                      size: 16,
                      color: scheme.onSurfaceVariant,
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
        // A closed section's content is not in the tree at all: nothing hidden
        // holds focus, reads to a screen reader, or fakes presence.
        if (_open) widget.child,
      ],
    );
  }
}

/// A bounded list: at most [cap] rows, the rest behind a quiet line. A long
/// list never pushes the page into an endless scroll, and [showAllLabel] says
/// how much waits before the member commits to it. Hiding counts changes the
/// label's words, never hides this control: everything stays reachable.
class CappedList extends StatefulWidget {
  CappedList({
    Key? key,
    required this.count,
    required this.cap,
    required this.row,
    required this.showAllLabel,
    required this.showFewerLabel,
    this.toggleKey,
  }) : super(key: key ?? (toggleKey == null ? null : ValueKey('capped-list-$toggleKey')));

  final int count;
  final int cap;
  final Widget Function(int index) row;
  final String Function() showAllLabel;
  final String showFewerLabel;

  /// The toggle's own key where a page holds more than one bounded list. It
  /// also keys the widget itself, so its expanded state stays with this list.
  final String? toggleKey;

  @override
  State<CappedList> createState() => _CappedListState();
}

class _CappedListState extends State<CappedList> {
  bool _all = false;

  @override
  Widget build(BuildContext context) {
    final shown = _all ? widget.count : widget.count.clamp(0, widget.cap);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        for (var i = 0; i < shown; i++) widget.row(i),
        if (widget.count > widget.cap)
          TextButton(
            key: ValueKey(widget.toggleKey ?? 'cap-toggle'),
            onPressed: () => setState(() => _all = !_all),
            child: Text(_all ? widget.showFewerLabel : widget.showAllLabel()),
          ),
      ],
    );
  }
}

/// The same bound for chips and other small pieces laid out in a [Wrap].
class CappedWrap extends StatefulWidget {
  CappedWrap({
    Key? key,
    required this.count,
    required this.cap,
    required this.item,
    required this.showAllLabel,
    required this.showFewerLabel,
    this.toggleKey,
    this.spacing = Space.sm,
    this.runSpacing = Space.sm,
  }) : super(key: key ?? (toggleKey == null ? null : ValueKey('capped-wrap-$toggleKey')));

  final int count;
  final int cap;
  final Widget Function(int index) item;
  final String Function() showAllLabel;
  final String showFewerLabel;
  final String? toggleKey;
  final double spacing;
  final double runSpacing;

  @override
  State<CappedWrap> createState() => _CappedWrapState();
}

class _CappedWrapState extends State<CappedWrap> {
  bool _all = false;

  @override
  Widget build(BuildContext context) {
    final shown = _all ? widget.count : widget.count.clamp(0, widget.cap);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Wrap(
          spacing: widget.spacing,
          runSpacing: widget.runSpacing,
          children: [for (var i = 0; i < shown; i++) widget.item(i)],
        ),
        if (widget.count > widget.cap)
          TextButton(
            key: ValueKey(widget.toggleKey ?? 'cap-wrap-toggle'),
            onPressed: () => setState(() => _all = !_all),
            child: Text(_all ? widget.showFewerLabel : widget.showAllLabel()),
          ),
      ],
    );
  }
}
