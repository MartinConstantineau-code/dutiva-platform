// Opening an item (ADR-0028, decision 6): what this app opens, it opens
// on the device, from bytes the core decrypts chunk by chunk.
//
// - A picture, a text or subtitles, a book: the whole file, shown here.
//   A book reads chapter by chapter, and where it was left off is kept.
// - A PDF: the browser's own viewer, from a decrypted copy behind a
//   `blob:` address; on a device, a copy saved to open elsewhere.
// - Video and audio: the platform's player, from a decrypted copy (a
//   Blob in a browser, a cache file on a device), dropped on close; where
//   it was left off is kept and played from next time.

import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:dutiva_design/dutiva_design.dart';
import 'package:dutiva_l10n/dutiva_l10n.dart';
import 'package:dutiva_l10n/library.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:material_ui/material_ui.dart';
import 'package:video_player/video_player.dart';

import 'core_port.dart';
import 'files.dart';
import 'pdf_frame.dart';
import 'stream.dart';
import 'ui.dart';
import 'workspace.dart';

class ViewerScreen extends StatelessWidget {
  const ViewerScreen({super.key, required this.workspace, required this.item});
  final Workspace workspace;
  final ShelfItem item;

  @override
  Widget build(BuildContext context) {
    final body = switch (item.mime) {
      'image/jpeg' || 'image/png' || 'image/gif' || 'image/webp' => _Whole(
        workspace: workspace,
        item: item,
        builder: (bytes) => InteractiveViewer(
          maxScale: 8,
          child: Center(child: Image.memory(bytes, semanticLabel: item.title)),
        ),
      ),
      'text/plain' || 'text/vtt' || 'application/x-subrip' => _Whole(
        workspace: workspace,
        item: item,
        builder: (bytes) => _Text(utf8.decode(bytes, allowMalformed: true)),
      ),
      'application/epub+zip' => _Book(workspace: workspace, item: item),
      'application/pdf' => _Pdf(workspace: workspace, item: item),
      _ when item.kind == 'video' || item.kind == 'audio' => _Player(
        workspace: workspace,
        item: item,
      ),
      _ => EmptyState(
        icon: kindIcon(item.kind),
        title: LibraryShelf.cantOpen,
        body: LibraryShelf.cantOpenBody,
      ),
    };
    return Scaffold(
      appBar: AppBar(title: Text(item.title)),
      body: SafeArea(child: body),
    );
  }
}

/// While the core decrypts.
class _Opening extends StatelessWidget {
  const _Opening();

  @override
  Widget build(BuildContext context) => Center(
    child: Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        const CircularProgressIndicator.adaptive(),
        const SizedBox(height: Space.md),
        Quiet(context.t(LibraryShelf.preparing)),
      ],
    ),
  );
}

/// The file's copy didn't open: said plainly.
class _Unreadable extends StatelessWidget {
  const _Unreadable();

  @override
  Widget build(BuildContext context) =>
      const EmptyState(icon: LucideIcons.fileX, title: LibraryShelf.unreadable);
}

/// A file shown whole once decrypted.
class _Whole extends StatefulWidget {
  const _Whole({required this.workspace, required this.item, required this.builder});
  final Workspace workspace;
  final ShelfItem item;
  final Widget Function(Uint8List bytes) builder;

  @override
  State<_Whole> createState() => _WholeState();
}

class _WholeState extends State<_Whole> {
  late final _bytes = widget.workspace.whole(widget.item);

  @override
  Widget build(BuildContext context) => FutureBuilder<Uint8List>(
    future: _bytes,
    builder: (context, snap) {
      if (snap.hasError) return const _Unreadable();
      final b = snap.data;
      return b == null ? const _Opening() : widget.builder(b);
    },
  );
}

class _Text extends StatelessWidget {
  const _Text(this.text);
  final String text;

  @override
  Widget build(BuildContext context) => Align(
    alignment: Alignment.topCenter,
    child: ConstrainedBox(
      constraints: const BoxConstraints(maxWidth: 720),
      child: SingleChildScrollView(
        padding: const EdgeInsets.all(Space.lg),
        // Static text stays in the browser's accessibility tree; a read-only
        // SelectableText reaches Flutter web as an empty editable-text node.
        // SelectionArea is Flutter's selection surface without that semantics shape.
        child: SelectionArea(child: Text(text, key: const ValueKey('text-view'))),
      ),
    ),
  );
}

// ── books ───────────────────────────────────────────────────────────────

class _Book extends StatefulWidget {
  const _Book({required this.workspace, required this.item});
  final Workspace workspace;
  final ShelfItem item;

  @override
  State<_Book> createState() => _BookState();
}

class _BookState extends State<_Book> {
  List<ShelfChapter>? _chapters;
  bool _failed = false;
  int _at = 0;
  final _scroll = ScrollController();

  @override
  void initState() {
    super.initState();
    _open();
  }

  Future<void> _open() async {
    try {
      final w = widget.workspace;
      final chapters = await w.core.bookChapters(await w.whole(widget.item));
      final left = widget.item.leftOff?.locator ?? '';
      final at = left.startsWith('chapter:') ? int.tryParse(left.substring(8)) ?? 0 : 0;
      if (mounted) {
        setState(() {
          _chapters = chapters;
          _at = at.clamp(0, chapters.length - 1);
        });
      }
    } on Object {
      if (mounted) setState(() => _failed = true);
    }
  }

  void _go(int at) {
    final chapters = _chapters!;
    setState(() => _at = at);
    if (_scroll.hasClients) _scroll.jumpTo(0);
    unawaited(widget.workspace.leftOff(widget.item, 'chapter:$at', (at + 1) / chapters.length));
  }

  @override
  void dispose() {
    _scroll.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (_failed) return const _Unreadable();
    final chapters = _chapters;
    if (chapters == null) return const _Opening();
    final c = chapters[_at];
    final text = Theme.of(context).textTheme;
    final t = DutivaTokens.of(context);
    return Column(
      children: [
        Expanded(
          child: Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 680),
              child: ListView(
                key: const ValueKey('book'),
                controller: _scroll,
                padding: const EdgeInsets.all(Space.lg),
                children: [
                  if (c.title.isNotEmpty) ...[
                    Text(c.title, style: text.headlineSmall),
                    const SizedBox(height: Space.lg),
                  ],
                  for (final p in c.text.split('\n\n'))
                    if (p != c.title)
                      Padding(
                        padding: const EdgeInsets.only(bottom: Space.md),
                        child: Text(p, style: text.bodyLarge?.copyWith(height: 1.6)),
                      ),
                ],
              ),
            ),
          ),
        ),
        DecoratedBox(
          decoration: BoxDecoration(
            border: Border(top: BorderSide(color: t.line)),
          ),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: Space.sm, vertical: Space.xs),
            child: Row(
              children: [
                IconButton(
                  key: const ValueKey('chapter-previous'),
                  tooltip: context.t(LibraryShelf.previous),
                  onPressed: _at > 0 ? () => _go(_at - 1) : null,
                  icon: const Icon(LucideIcons.chevronLeft),
                ),
                Expanded(
                  child: TextButton(
                    key: const ValueKey('contents'),
                    onPressed: () => _contents(chapters),
                    child: Text(
                      context.tf(LibraryShelf.chapterOf, {
                        'n': '${_at + 1}',
                        'total': '${chapters.length}',
                      }),
                    ),
                  ),
                ),
                IconButton(
                  key: const ValueKey('chapter-next'),
                  tooltip: context.t(LibraryShelf.next),
                  onPressed: _at < chapters.length - 1 ? () => _go(_at + 1) : null,
                  icon: const Icon(LucideIcons.chevronRight),
                ),
              ],
            ),
          ),
        ),
      ],
    );
  }

  Future<void> _contents(List<ShelfChapter> chapters) async {
    final at = await showModalBottomSheet<int>(
      context: context,
      sheetAnimationStyle: motionStyle(context),
      showDragHandle: true,
      builder: (c) => SafeArea(
        child: ListView(
          shrinkWrap: true,
          children: [
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: Space.lg),
              child: Text(c.t(LibraryShelf.contents), style: Theme.of(c).textTheme.titleMedium),
            ),
            for (var i = 0; i < chapters.length; i++)
              ListTile(
                selected: i == _at,
                title: Text(
                  chapters[i].title.isEmpty
                      ? c.tf(LibraryShelf.chapterOf, {
                          'n': '${i + 1}',
                          'total': '${chapters.length}',
                        })
                      : chapters[i].title,
                ),
                onTap: () => Navigator.pop(c, i),
              ),
          ],
        ),
      ),
    );
    if (at != null) _go(at);
  }
}

// ── PDF ─────────────────────────────────────────────────────────────────

class _Pdf extends StatefulWidget {
  const _Pdf({required this.workspace, required this.item});
  final Workspace workspace;
  final ShelfItem item;

  @override
  State<_Pdf> createState() => _PdfState();
}

class _PdfState extends State<_Pdf> {
  PlainSource? _source;
  bool _failed = false;

  @override
  void initState() {
    super.initState();
    if (pdfFrameAvailable) {
      widget.workspace
          .source(widget.item)
          .then(
            (s) => mounted ? setState(() => _source = s) : s.dispose(),
            onError: (_) => mounted ? setState(() => _failed = true) : null,
          );
    }
  }

  @override
  void dispose() {
    unawaited(_source?.dispose());
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (!pdfFrameAvailable) {
      return const EmptyState(
        icon: LucideIcons.fileText,
        title: LibraryShelf.cantOpen,
        body: LibraryShelf.cantOpenBody,
      );
    }
    if (_failed) return const _Unreadable();
    final s = _source;
    return s == null ? const _Opening() : PdfFrame(uri: s.uri);
  }
}

// ── video and audio ─────────────────────────────────────────────────────

class _Player extends StatefulWidget {
  const _Player({required this.workspace, required this.item});
  final Workspace workspace;
  final ShelfItem item;

  @override
  State<_Player> createState() => _PlayerState();
}

class _PlayerState extends State<_Player> {
  PlainSource? _source;
  Streamer? _stream;
  VideoPlayerController? _player;
  bool _failed = false;

  @override
  void initState() {
    super.initState();
    _open();
  }

  Future<void> _open() async {
    VideoPlayerController? player;
    try {
      // A stream where the browser takes one; else the whole copy.
      final stream = await widget.workspace.stream(widget.item);
      final Uri uri;
      if (stream != null) {
        _stream = stream;
        uri = stream.uri;
      } else {
        final source = await widget.workspace.source(widget.item);
        _source = source;
        uri = source.uri;
      }
      if (!mounted) {
        await _close();
        return;
      }
      final controller = VideoPlayerController.networkUrl(uri);
      player = controller;
      stream?.watch(() => controller.value.position);
      await controller.initialize();
      final left = widget.item.leftOff?.locator ?? '';
      final ms = left.startsWith('ms:') ? int.tryParse(left.substring(3)) : null;
      if (ms != null && ms < controller.value.duration.inMilliseconds - 5000) {
        await controller.seekTo(Duration(milliseconds: ms));
      }
      controller.addListener(_tick);
      if (!mounted) {
        await controller.dispose();
        await _close();
        return;
      }
      setState(() => _player = controller);
    } on Object {
      if (player != null) {
        try {
          await player.dispose();
        } on Object {
          // The platform player is already gone.
        }
      }
      await _close();
      if (mounted) setState(() => _failed = true);
      return;
    }
    try {
      await _player?.play();
    } on Object {
      // A browser that won't start on its own: the person presses play.
    }
  }

  bool _wasPlaying = false;

  void _tick() {
    final p = _player;
    if (p == null) return;
    // Paused: keep where it was left off.
    if (_wasPlaying && !p.value.isPlaying) unawaited(_keep());
    _wasPlaying = p.value.isPlaying;
    if (mounted) setState(() {});
  }

  Future<void> _keep() async {
    final p = _player;
    if (p == null || !p.value.isInitialized) return;
    final d = p.value.duration.inMilliseconds;
    final at = p.value.position.inMilliseconds;
    await widget.workspace.leftOff(widget.item, 'ms:$at', d == 0 ? 0 : at / d);
  }

  @override
  void dispose() {
    final p = _player;
    if (p != null) {
      unawaited(_keep());
      p.removeListener(_tick);
      unawaited(p.dispose());
    }
    unawaited(_close());
    super.dispose();
  }

  Future<void> _close() async {
    final source = _source;
    _source = null;
    final stream = _stream;
    _stream = null;
    try {
      await source?.dispose();
      if (stream != null) {
        await stream.dispose();
        await widget.workspace.core.streamClose(widget.item.id);
      }
    } on Object {
      // Closing is best effort: never keep the screen closed only because
      // the platform could not drop a copy it will drop with the cache.
    }
  }

  @override
  Widget build(BuildContext context) {
    if (_failed) return const _Unreadable();
    final p = _player;
    if (p == null) return const _Opening();
    final v = p.value;
    final t = DutivaTokens.of(context);
    final video = widget.item.kind == 'video' && v.size.width > 0;
    final total = v.duration;
    final at = v.position > total ? total : v.position;
    void skip(int s) {
      Feel.selection();
      p.seekTo(at + Duration(seconds: s));
    }

    return Column(
      children: [
        Expanded(
          child: Center(
            child: video
                ? AspectRatio(aspectRatio: v.aspectRatio, child: VideoPlayer(p))
                : Icon(kindIcon(widget.item.kind), size: 96, color: t.text3),
          ),
        ),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: Space.lg),
          child: Row(
            children: [
              Text(
                formatClock(at),
                style: TextStyle(
                  color: t.text2,
                  fontFeatures: const [FontFeature.tabularFigures()],
                ),
              ),
              Expanded(
                child: Slider.adaptive(
                  key: const ValueKey('position'),
                  value: total.inMilliseconds == 0 ? 0 : at.inMilliseconds / total.inMilliseconds,
                  onChanged: (f) => p.seekTo(total * f),
                ),
              ),
              Text(
                formatClock(total),
                style: TextStyle(
                  color: t.text2,
                  fontFeatures: const [FontFeature.tabularFigures()],
                ),
              ),
            ],
          ),
        ),
        Padding(
          padding: const EdgeInsets.only(bottom: Space.lg),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              IconButton(
                tooltip: context.t(LibraryShelf.back10),
                onPressed: () => skip(-10),
                icon: const Icon(LucideIcons.rewind),
              ),
              const SizedBox(width: Space.lg),
              IconButton.filled(
                key: const ValueKey('play-pause'),
                iconSize: 32,
                tooltip: context.t(v.isPlaying ? LibraryShelf.pause : LibraryShelf.play),
                onPressed: () {
                  Feel.selection();
                  v.isPlaying ? p.pause() : p.play();
                },
                icon: Icon(v.isPlaying ? LucideIcons.pause : LucideIcons.play),
              ),
              const SizedBox(width: Space.lg),
              IconButton(
                tooltip: context.t(LibraryShelf.forward10),
                onPressed: () => skip(10),
                icon: const Icon(LucideIcons.fastForward),
              ),
            ],
          ),
        ),
      ],
    );
  }
}
