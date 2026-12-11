// Scan structure shared by every Wellness place (the founder's
// neurodivergent-friendly organization, 2026-12-10): a page reads as a few
// organized chunks, never one endless scroll. What needs the member sits
// open near the top; reference material starts closed with its count in the
// header, one tap away. One pattern everywhere, so the app is learned once.

import 'package:dutiva_design/wellness.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:material_ui/material_ui.dart';
import 'package:dutiva_l10n/dutiva_l10n.dart';

import 'settings.dart';
import 'strings.dart';

/// The count a scan section may show. In hide-counts mode the number is
/// absent, as that preference promises, while the section still scans.
int? scanCount(BuildContext context, int count) =>
    (PrefsScope.maybeOf(context)?.hideCounts ?? false) ? null : count;

/// A capped list's opening words, counted unless numbers are hidden.
String cappedShowAll(BuildContext context, int count) =>
    (PrefsScope.maybeOf(context)?.hideCounts ?? false)
    ? context.t(S.showAll)
    : context.tf(S.showAllItems, {'n': '$count'});

/// A quiet label naming a section of a place — the chunk's title, never
/// interactive, so the eye can scan the page's organization.
class SectionLabel extends StatelessWidget {
  const SectionLabel(this.text, {super.key});
  final String text;

  @override
  Widget build(BuildContext context) {
    final t = WellnessTokens.of(context);
    return Padding(
      padding: const EdgeInsets.only(top: WellnessSpace.md, bottom: WellnessSpace.sm),
      child: Semantics(
        header: true,
        child: Text(
          text,
          style: TextStyle(
            color: t.text2,
            fontSize: WellnessTypeScale.label,
            fontWeight: FontWeight.w700,
            letterSpacing: 0.8,
          ),
        ),
      ),
    );
  }
}

/// A section the member opens and closes. The header names it and counts
/// what it holds, so nothing inside is a surprise and a closed section
/// costs one line, not a scroll. [open] decides where it starts; the
/// member's choice then stands while the screen lives.
class Disclosure extends StatefulWidget {
  Disclosure({
    Key? key,
    required this.title,
    required this.child,
    required this.toggleKey,
    this.count,
    this.open = false,
  }) : super(key: key ?? ValueKey('disclosure-$toggleKey'));
  final String title;

  /// The toggle's own key, unique on the page, so tests and the member's
  /// assistive technology can name one section's control.
  final String toggleKey;

  /// What the section holds, shown in its header when not null.
  final int? count;

  /// Whether it starts open — true when something inside needs the member.
  final bool open;
  final Widget child;

  @override
  State<Disclosure> createState() => _DisclosureState();
}

class _DisclosureState extends State<Disclosure> {
  late bool _open = widget.open;

  @override
  Widget build(BuildContext context) {
    final t = WellnessTokens.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        InkWell(
          key: ValueKey(widget.toggleKey),
          borderRadius: BorderRadius.circular(WellnessRadii.pill),
          onTap: () => setState(() => _open = !_open),
          child: ConstrainedBox(
            constraints: const BoxConstraints(minHeight: wellnessMinTarget),
            child: Row(
              children: [
                Expanded(
                  child: Semantics(
                    header: true,
                    child: Text(
                      widget.count == null ? widget.title : '${widget.title} (${widget.count})',
                      style: TextStyle(
                        color: _open ? t.text : t.text2,
                        fontSize: WellnessTypeScale.label,
                        fontWeight: FontWeight.w700,
                        letterSpacing: 0.8,
                      ),
                    ),
                  ),
                ),
                Icon(
                  key: ValueKey('${widget.toggleKey}-${_open ? 'open' : 'closed'}'),
                  _open ? LucideIcons.chevronUp : LucideIcons.chevronDown,
                  size: 16,
                  color: t.text3,
                ),
              ],
            ),
          ),
        ),
        // A closed section's content is not in the tree at all: nothing
        // hidden holds focus, reads to a screen reader, or fakes presence.
        if (_open) widget.child,
      ],
    );
  }
}

/// A bounded list: at most [cap] rows, the rest behind a quiet "show all"
/// line — a long list never pushes the page into an endless scroll, and
/// the count says how much waits before the member commits to it.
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

  /// The toggle's own key, unique on the page when several lists share it.
  final String? toggleKey;

  @override
  State<CappedList> createState() => _CappedListState();
}

class _CappedListState extends State<CappedList> {
  bool _all = false;

  @override
  Widget build(BuildContext context) {
    final t = WellnessTokens.of(context);
    final shown = _all ? widget.count : widget.count.clamp(0, widget.cap);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        for (var i = 0; i < shown; i++) widget.row(i),
        if (widget.count > widget.cap)
          TextButton(
            key: ValueKey(widget.toggleKey ?? 'cap-toggle'),
            onPressed: () => setState(() => _all = !_all),
            child: Text(
              _all ? widget.showFewerLabel : widget.showAllLabel(),
              style: TextStyle(color: t.accentStrong, fontSize: WellnessTypeScale.bodySmall),
            ),
          ),
      ],
    );
  }
}

/// A bounded horizontal wrap, for chip inventories. It is the same rule as
/// [CappedList] where rows would squeeze every chip onto one narrow line.
class CappedWrap extends StatefulWidget {
  CappedWrap({
    Key? key,
    required this.count,
    required this.cap,
    required this.item,
    required this.showAllLabel,
    required this.showFewerLabel,
    this.toggleKey,
    this.spacing = WellnessSpace.sm,
    this.runSpacing = WellnessSpace.sm,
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
    final t = WellnessTokens.of(context);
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
            child: Text(
              _all ? widget.showFewerLabel : widget.showAllLabel(),
              style: TextStyle(color: t.accentStrong, fontSize: WellnessTypeScale.bodySmall),
            ),
          ),
      ],
    );
  }
}
