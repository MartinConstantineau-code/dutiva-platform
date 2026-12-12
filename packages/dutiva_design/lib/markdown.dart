/// An assistant's words as they were meant to read (the desktop audit,
/// 2026-11-30): the small part of Markdown the assistants write, drawn
/// instead of shown as asterisks. Paragraphs, `#` headings, `-` and `1.`
/// lists (an indented one under its item), `**bold**`, `*italic*`,
/// `` `code` `` and `[links](https://…)`; anything else is plain text. An
/// emoji a model writes is drawn as its icon where it has one (⚠ as a
/// warning sign) and left out otherwise: Dutiva uses no emoji, and no emoji
/// font ships with the apps (the Advisor audit, 2026-11-30). The text can be
/// selected and copied.
library;

import 'package:flutter/gestures.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:material_ui/material_ui.dart';

import 'dutiva_design.dart';

/// One block of a reply.
sealed class MdBlock {
  const MdBlock();
}

class MdParagraph extends MdBlock {
  const MdParagraph(this.text);
  final String text;
}

class MdHeading extends MdBlock {
  const MdHeading(this.text);
  final String text;
}

class MdItem extends MdBlock {
  const MdItem(this.text, {this.number, this.depth = 0});
  final String text;

  /// Its number in an ordered list; null for a bullet.
  final int? number;

  /// How far it is indented under the item above (0 at the margin).
  final int depth;
}

/// How deep a list line sits: every two spaces (or a tab) one level, at
/// most three.
int _depth(String indent) => (indent.replaceAll('\t', '  ').length ~/ 2).clamp(0, 3);

/// Splits [source] into blocks.
List<MdBlock> parseMarkdownBlocks(String source) {
  final blocks = <MdBlock>[];
  final para = <String>[];
  void flush() {
    // A line's end space is kept on the last line only: a reply still
    // being written shows its words as they come, space and all.
    if (para.isNotEmpty) {
      blocks.add(
        MdParagraph(
          [for (final l in para.take(para.length - 1)) l.trimRight(), para.last].join(' '),
        ),
      );
    }
    para.clear();
  }

  final bullet = RegExp(r'^(\s*)[-*•]\s+(.*)$');
  final numbered = RegExp(r'^(\s*)(\d{1,3})[.)]\s+(.*)$');
  final heading = RegExp(r'^\s{0,3}#{1,6}\s+(.*?)\s*#*\s*$');
  for (final line in source.replaceAll('\r\n', '\n').split('\n')) {
    if (line.trim().isEmpty) {
      flush();
    } else if (heading.firstMatch(line) case final m?) {
      flush();
      blocks.add(MdHeading(m.group(1)!));
    } else if (bullet.firstMatch(line) case final m? when !line.trimLeft().startsWith('**')) {
      flush();
      blocks.add(MdItem(m.group(2)!, depth: _depth(m.group(1)!)));
    } else if (numbered.firstMatch(line) case final m?) {
      flush();
      blocks.add(MdItem(m.group(3)!, number: int.parse(m.group(2)!), depth: _depth(m.group(1)!)));
    } else if (blocks.isNotEmpty &&
        para.isEmpty &&
        blocks.last is MdItem &&
        line.startsWith('  ')) {
      // A list item carried on the next line.
      final last = blocks.removeLast() as MdItem;
      blocks.add(MdItem('${last.text} ${line.trim()}', number: last.number, depth: last.depth));
    } else {
      para.add(line.trimLeft());
    }
  }
  flush();
  return blocks;
}

/// One run of inline text.
class MdRun {
  const MdRun(this.text, {this.bold = false, this.italic = false, this.code = false, this.link});
  final String text;
  final bool bold;
  final bool italic;
  final bool code;

  /// Where a link goes; non-null links are already validated.
  final Uri? link;
}

/// Splits a line into runs: `**bold**`, `*italic*` or `_italic_`, `` `code` ``
/// and `[words](url)`. Unpaired marks stay as they are.
List<MdRun> parseMarkdownInline(String text) {
  final runs = <MdRun>[];
  final pattern = RegExp(
    r'(\*\*|__)(.+?)\1' // bold
    r'|`([^`]+)`' // code
    r'|\[([^\]]+)\]\(((?:\\.|[^()\\]|\([^()]*\))*)\)' // link, one nested pair allowed
    r'|(?<![\w*])\*(?!\s)(.+?)(?<!\s)\*(?![\w*])' // *italic*
    r'|(?<![\w_])_(?!\s)(.+?)(?<!\s)_(?![\w_])', // _italic_
  );
  var at = 0;
  for (final m in pattern.allMatches(text)) {
    if (m.start > at) runs.add(MdRun(text.substring(at, m.start)));
    if (m.group(2) != null) {
      for (final inner in parseMarkdownInline(m.group(2)!)) {
        runs.add(
          MdRun(inner.text, bold: true, italic: inner.italic, code: inner.code, link: inner.link),
        );
      }
    } else if (m.group(3) != null) {
      runs.add(MdRun(m.group(3)!, code: true));
    } else if (m.group(4) != null) {
      final link = markdownLinkUri(m.group(5)!);
      if (link == null) {
        runs.add(MdRun(m.group(0)!));
      } else {
        runs.add(MdRun(m.group(4)!, link: link));
      }
    } else {
      runs.add(MdRun(m.group(6) ?? m.group(7)!, italic: true));
    }
    at = m.end;
  }
  if (at < text.length) runs.add(MdRun(text.substring(at)));
  return runs;
}

/// [raw] as the URI a Markdown link may open, or null. Only secure web,
/// mail and telephone links open; anything else stays visible as text.
Uri? markdownLinkUri(String raw) {
  if (raw.isEmpty || raw.contains(RegExp(r'\s|[\u0000-\u001f\u007f]'))) return null;
  final uri = Uri.tryParse(raw.replaceAll('\\)', ')').replaceAll('\\(', '('));
  if (uri == null || !uri.hasScheme) return null;
  final scheme = uri.scheme.toLowerCase();
  if (!{'https', 'mailto', 'tel'}.contains(scheme)) return null;
  if (scheme == 'https' && uri.host.isEmpty) return null;
  return uri;
}

/// [source] as plain text, for copying: the marks gone, lists kept as
/// "•" and "1.", links as their words, emoji left out.
String markdownPlain(String source) {
  final out = <String>[];
  String words(String line) => [
    for (final r in parseMarkdownInline(line))
      for (final p in splitSymbols(r.text))
        if (p is String) p,
  ].join().replaceAll(RegExp(' {2,}'), ' ').trim();
  for (final b in parseMarkdownBlocks(source)) {
    switch (b) {
      case MdParagraph(:final text):
        if (out.isNotEmpty) out.add('');
        out.add(words(text));
      case MdHeading(:final text):
        if (out.isNotEmpty) out.add('');
        out.add(words(text));
      case MdItem(:final text, :final number, :final depth):
        out.add('${'  ' * depth}${number == null ? '•' : '$number.'} ${words(text)}');
    }
  }
  return out.join('\n').trim();
}

/// The emoji models write, as the icons Dutiva draws instead.
const _symbols = <String, IconData>{
  '⚠': LucideIcons.triangleAlert,
  '✅': LucideIcons.circleCheck,
  '✔': LucideIcons.check,
  '☑': LucideIcons.check,
  '❌': LucideIcons.circleX,
  '✖': LucideIcons.x,
  '📌': LucideIcons.pin,
  '💡': LucideIcons.lightbulb,
  '🔍': LucideIcons.search,
  '🔎': LucideIcons.search,
  '📅': LucideIcons.calendar,
  '🗓': LucideIcons.calendar,
  '📄': LucideIcons.fileText,
  '📝': LucideIcons.fileText,
  '⭐': LucideIcons.star,
  '👉': LucideIcons.arrowRight,
  '➡': LucideIcons.arrowRight,
};

/// Emoji and pictographs (the blocks models draw from), with the
/// variation selector and joiner that follow them.
final _emoji = RegExp(
  r'[\u{1F000}-\u{1FAFF}\u{2300}-\u{23FF}\u{2600}-\u{27BF}\u{2B00}-\u{2BFF}]'
  r'(?:\u{FE0F}|\u{200D}[\u{1F000}-\u{1FAFF}\u{2600}-\u{27BF}]\u{FE0F}?)*',
  unicode: true,
);

/// [text] with each emoji as its icon (an [IconData]) or gone: the pieces
/// to draw, in order. A dropped emoji takes one space with it.
List<Object> splitSymbols(String text) {
  final out = <Object>[];
  final buf = StringBuffer();
  var at = 0;
  for (final m in _emoji.allMatches(text)) {
    buf.write(text.substring(at, m.start));
    final icon = _symbols[String.fromCharCode(m.group(0)!.runes.first)];
    at = m.end;
    if (icon != null) {
      if (buf.isNotEmpty) out.add(buf.toString());
      buf.clear();
      out.add(icon);
    } else {
      final before = buf.toString();
      if ((before.isEmpty || before.endsWith(' ')) && at < text.length && text[at] == ' ') at++;
    }
  }
  buf.write(text.substring(at));
  if (buf.isNotEmpty) out.add(buf.toString());
  return out;
}

// List geometry is internal to the Markdown component: the marker column
// aligns continuation lines, independent of page spacing tokens.
const _listDepthIndent = 20.0;
const _bulletMarkerWidth = 18.0;
const _numberMarkerWidth = 26.0;

/// [text] drawn from its Markdown. Inside a [SelectionArea] it selects with
/// the rest of the page; elsewhere it brings its own.
/// Optical breathing room after an inline symbol; component-internal,
/// deliberately tighter than the spacing scale.
const markdownSymbolGap = 2.0;

class MarkdownText extends StatefulWidget {
  const MarkdownText(this.text, {super.key, this.style, this.onLink});

  final String text;
  final TextStyle? style;

  /// Opens a link; without it, links read as text.
  /// Called with the already validated URI; unsafe links never call it.
  final ValueChanged<Uri>? onLink;

  @override
  State<MarkdownText> createState() => _MarkdownTextState();
}

class _MarkdownTextState extends State<MarkdownText> {
  final _taps = <Uri, TapGestureRecognizer>{};
  final _live = <Uri>{};
  final _retired = <TapGestureRecognizer>[];
  bool _disposeQueued = false;

  @override
  void dispose() {
    for (final r in _taps.values) {
      r.dispose();
    }
    for (final r in _retired) {
      r.dispose();
    }
    super.dispose();
  }

  TextSpan _line(String text, TextStyle base, ({Color link, Color code}) t) {
    final spans = <InlineSpan>[];
    for (final run in parseMarkdownInline(text)) {
      final linked = run.link != null && widget.onLink != null;
      final style = TextStyle(
        fontWeight: run.bold ? FontWeight.w600 : null,
        fontStyle: run.italic ? FontStyle.italic : null,
        fontFamily: run.code ? 'monospace' : null,
        fontFamilyFallback: run.code ? const ['Courier New', 'Menlo'] : null,
        backgroundColor: run.code ? t.code : null,
        color: linked ? t.link : null,
        decoration: linked ? TextDecoration.underline : null,
      );
      for (final piece in splitSymbols(run.text)) {
        if (piece is IconData) {
          final size = (base.fontSize ?? TypeScale.body) * 1.05;
          spans.add(
            WidgetSpan(
              alignment: PlaceholderAlignment.middle,
              child: Padding(
                padding: const EdgeInsets.only(right: markdownSymbolGap),
                child: Icon(
                  piece,
                  size: size,
                  color: base.color,
                  semanticLabel: _symbolName(
                    piece,
                    Localizations.localeOf(context).languageCode == 'fr',
                  ),
                ),
              ),
            ),
          );
        } else {
          spans.add(
            TextSpan(
              text: piece as String,
              style: style,
              recognizer: linked ? _tap(run.link!) : null,
              mouseCursor: linked ? SystemMouseCursors.click : null,
            ),
          );
        }
      }
    }
    return TextSpan(children: spans);
  }

  TapGestureRecognizer _tap(Uri url) {
    _live.add(url);
    // A recognizer stays with its destination across frames. Disposing one
    // during build can break the span the old frame still composes.
    return _taps.putIfAbsent(
      url,
      () => TapGestureRecognizer()..onTap = () => widget.onLink?.call(url),
    );
  }

  void _retireUnused() {
    final gone = [
      for (final url in _taps.keys)
        if (!_live.contains(url)) url,
    ];
    if (gone.isEmpty) return;
    for (final url in gone) {
      final r = _taps.remove(url);
      if (r != null) _retired.add(r);
    }
    if (_disposeQueued) return;
    _disposeQueued = true;
    // The retired recognizer leaves only after the replacement frame has
    // been composed; then nothing still points at it.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _disposeQueued = false;
      for (final r in _retired) {
        r.dispose();
      }
      _retired.clear();
    });
  }

  @override
  Widget build(BuildContext context) {
    _live.clear();
    // Dutiva's palette where it is installed, the theme's own elsewhere
    // (Wellness draws its own).
    final theme = Theme.of(context);
    final d = theme.extension<DutivaTokens>();
    final t = d != null
        ? (link: d.signal, code: d.raised)
        : (link: theme.colorScheme.primary, code: theme.colorScheme.surfaceContainerHighest);
    final base = widget.style ?? DefaultTextStyle.of(context).style;
    final blocks = parseMarkdownBlocks(widget.text);
    final children = <Widget>[];
    for (var i = 0; i < blocks.length; i++) {
      final b = blocks[i];
      final gap = i == 0 ? 0.0 : (b is MdItem && blocks[i - 1] is MdItem ? Space.xs : Space.sm);
      if (gap > 0) children.add(SizedBox(height: gap));
      switch (b) {
        case MdParagraph(:final text):
          children.add(Text.rich(_line(text, base, t), style: base));
        case MdHeading(:final text):
          children.add(
            Semantics(
              header: true,
              child: Text.rich(
                _line(text, base, t),
                style: base.copyWith(fontWeight: FontWeight.w600, fontSize: TypeScale.bodyLarge),
              ),
            ),
          );
        case MdItem(:final text, :final number, :final depth):
          children.add(
            Padding(
              padding: EdgeInsetsDirectional.only(start: depth * _listDepthIndent),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  SizedBox(
                    width: number == null ? _bulletMarkerWidth : _numberMarkerWidth,
                    child: Text(
                      number == null ? (depth == 0 ? '•' : '◦') : '$number.',
                      style: base,
                    ),
                  ),
                  Expanded(child: Text.rich(_line(text, base, t), style: base)),
                ],
              ),
            ),
          );
      }
    }
    final column = Column(crossAxisAlignment: CrossAxisAlignment.start, children: children);
    final out = SelectionContainer.maybeOf(context) == null ? SelectionArea(child: column) : column;
    _retireUnused();
    return out;
  }
}

String _symbolName(IconData icon, bool french) {
  String pick(String en, String fr) => french ? fr : en;
  if (icon == LucideIcons.triangleAlert) return pick('warning', 'avertissement');
  if (icon == LucideIcons.circleCheck) return pick('success', 'succès');
  if (icon == LucideIcons.check) return pick('checked', 'coché');
  if (icon == LucideIcons.circleX) return pick('error', 'erreur');
  if (icon == LucideIcons.x) return pick('not accepted', 'non accepté');
  if (icon == LucideIcons.pin) return pick('pinned', 'épinglé');
  if (icon == LucideIcons.lightbulb) return pick('idea', 'idée');
  if (icon == LucideIcons.search) return pick('search', 'recherche');
  if (icon == LucideIcons.calendar) return pick('calendar', 'calendrier');
  if (icon == LucideIcons.fileText) return pick('document', 'document');
  if (icon == LucideIcons.star) return pick('important', 'important');
  if (icon == LucideIcons.arrowRight) return pick('next', 'suivant');
  return pick('symbol', 'symbole');
}
