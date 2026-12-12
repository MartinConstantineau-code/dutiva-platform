// The public signing page (ADR-0020): a counterparty opens the link in
// their invitation (`/sign/<token>`, `/fr/sign/<token>`) and signs without
// a Dutiva account, as on the web. The link's token is the only key; the
// core asks the server's token-scoped functions and the server decides
// everything: whether the link is good, whose turn it is, what a
// signature completes. Nothing is kept on the device.

import 'dart:async';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:dutiva_design/hr.dart';
import 'package:dutiva_l10n/dutiva_l10n.dart';
import 'package:dutiva_l10n/hr.dart';
import 'package:material_ui/material_ui.dart';

import 'adaptive.dart';
import 'core_port.dart';
import 'documents.dart' show DocPaper;
import 'screens.dart';
import 'sign_in.dart' show FormError;

/// The token in a signing link's path, and whether it asks for French.
/// Null when the path is not a signing link.
({String token, bool french})? signingLink(Uri uri) {
  final m = RegExp(r'(?:^|/)(fr/)?sign/([^/?#]+)/?$').firstMatch(uri.path);
  if (m == null) return null;
  return (token: Uri.decodeComponent(m.group(2)!), french: m.group(1) != null);
}

/// The signing link's route inside the app. The browser's base (`/app` in
/// the hosted web build) is added by the URL strategy, never stored here.
Uri signingPlace(String token, {bool french = false}) =>
    Uri(path: '${french ? '/fr' : ''}/sign/$token');

/// A signature being made: the typed name, and the strokes drawn or the
/// name typed as the mark.
class SignatureDraft {
  const SignatureDraft({
    required this.name,
    required this.strokes,
    required this.typed,
    required this.size,
  });

  final String name;
  final List<List<Offset>> strokes;
  final bool typed;
  final Size size;

  /// Ready to sign: a name, and a mark.
  bool get complete => name.trim().isNotEmpty && (typed || strokes.isNotEmpty);
}

/// Draws the mark as a PNG, dark ink on clear, as the web's pad does;
/// tests replace it.
typedef RenderSignature = Future<Uint8List> Function(SignatureDraft draft);

/// The renderer a page uses when none is given; widget tests, which cannot
/// wait on the engine's PNG encoder, replace it.
@visibleForTesting
RenderSignature signatureRenderer = renderSignature;

Future<Uint8List> renderSignature(SignatureDraft d) async {
  const scale = 2.0;
  // The mark goes on a white page, whatever this screen's theme.
  final ink = DutivaTokens.light.text1;
  final recorder = ui.PictureRecorder();
  final canvas = Canvas(recorder)..scale(scale);
  if (d.typed) {
    final painter = TextPainter(
      text: TextSpan(
        text: d.name.trim(),
        style: TextStyle(fontSize: 32, fontStyle: FontStyle.italic, color: ink),
      ),
      textDirection: TextDirection.ltr,
      maxLines: 1,
      ellipsis: '…',
    )..layout(maxWidth: d.size.width - 16);
    painter.paint(
      canvas,
      Offset((d.size.width - painter.width) / 2, (d.size.height - painter.height) / 2),
    );
  } else {
    _paintStrokes(canvas, d.strokes, ink);
  }
  final image = await recorder.endRecording().toImage(
    (d.size.width * scale).ceil(),
    (d.size.height * scale).ceil(),
  );
  final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
  return bytes!.buffer.asUint8List();
}

void _paintStrokes(Canvas canvas, List<List<Offset>> strokes, Color ink) {
  final pen = Paint()
    ..color = ink
    ..strokeWidth = 2.2
    ..strokeCap = StrokeCap.round
    ..strokeJoin = StrokeJoin.round
    ..style = PaintingStyle.stroke;
  for (final s in strokes) {
    if (s.length == 1) {
      canvas.drawCircle(s.first, 1.1, pen..style = PaintingStyle.fill);
      pen.style = PaintingStyle.stroke;
      continue;
    }
    final path = Path()..moveTo(s.first.dx, s.first.dy);
    for (final p in s.skip(1)) {
      path.lineTo(p.dx, p.dy);
    }
    canvas.drawPath(path, pen);
  }
}

class SigningPage extends StatefulWidget {
  const SigningPage({
    super.key,
    required this.core,
    required this.token,
    this.render,
    this.poll = const Duration(seconds: 15),
  });

  final CorePort core;
  final String token;
  final RenderSignature? render;

  /// How often the page looks again while an earlier signer has the turn.
  final Duration poll;

  @override
  State<SigningPage> createState() => _SigningPageState();
}

class _SigningPageState extends State<SigningPage> {
  HrSigningPackage? _pkg;
  bool _loading = true;
  bool _badLink = false;
  bool _viewed = false;
  bool _busy = false;
  bool _consent = false;
  SignatureDraft? _draft;
  bool? _completedFully;
  Msg? _error;
  Timer? _timer;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  Future<void> _load() async {
    try {
      final p = await widget.core.signingPackage(widget.token);
      if (!mounted) return;
      setState(() {
        _pkg = p;
        _loading = false;
        _badLink = false;
      });
      if (!_viewed) {
        _viewed = true;
        // The trail's note that it was opened; the page carries on regardless.
        unawaited(widget.core.signingViewed(widget.token).catchError((_) {}));
      }
      _schedule(p);
    } on Failure catch (e) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        if (_pkg == null || e.code == 'bad_link') {
          _pkg = null;
          _badLink = true;
        }
      });
    }
  }

  /// While someone earlier has the turn, look again now and then.
  void _schedule(HrSigningPackage p) {
    _timer?.cancel();
    final waiting = !p.canSign && p.status != 'signed' && p.status != 'declined';
    if (waiting && _completedFully == null) {
      _timer = Timer(widget.poll, _load);
    }
  }

  Msg _failure(Failure e) => switch (e.code) {
    'sign_limit' => HrSigning.limit,
    'bad_link' => HrSigning.invalidLink,
    _ => HrSigning.failed,
  };

  Future<void> _sign() async {
    final d = _draft;
    if (d == null || !d.complete || !_consent || _busy) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final png = await (widget.render ?? signatureRenderer)(d);
      final fully = await widget.core.signByToken(widget.token, d.name.trim(), png);
      Feel.commit();
      _timer?.cancel();
      if (mounted) setState(() => _completedFully = fully);
    } on Failure catch (e) {
      if (mounted) setState(() => _error = _failure(e));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _decline() async {
    if (_busy) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await widget.core.declineByToken(widget.token);
      Feel.commit();
      await _load();
    } on Failure catch (e) {
      if (mounted) setState(() => _error = _failure(e));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) => Title(
    title: context.t(HrSigning.pageTitle),
    color: DutivaTokens.of(context).navy,
    child: _page(context),
  );

  Widget _page(BuildContext context) {
    final pkg = _pkg;
    if (_loading) {
      return const Scaffold(body: Center(child: CircularProgressIndicator.adaptive()));
    }
    if (_badLink || pkg == null) {
      return _Ending(title: HrSigning.notFound, body: HrSigning.invalidLink);
    }
    if (_completedFully != null || pkg.status == 'signed') {
      final fully = _completedFully ?? pkg.documentSigned;
      return _Ending(
        title: fully ? HrSigning.signedTitle : HrSigning.signedPartialTitle,
        body: fully ? HrSigning.signedBody : HrSigning.signedPartialBody,
      );
    }
    if (pkg.status == 'declined') return const _Ending(title: HrSigning.declined);

    final t = DutivaTokens.of(context);
    final head = [
      Text(
        pkg.reference,
        style: Theme.of(context).textTheme.labelSmall?.copyWith(color: t.text2, letterSpacing: 0.8),
      ),
      const SizedBox(height: Space.xs),
      Semantics(
        header: true,
        child: Text(pkg.title, style: Theme.of(context).textTheme.headlineSmall),
      ),
      const SizedBox(height: Space.xs),
      Quiet(context.t(HrSigning.intro)),
      const SizedBox(height: Space.md),
      if (pkg.waitingName != null && !pkg.canSign)
        HrCard(
          children: [
            Quiet(
              '${context.t(HrSigning.waitingTurn)} ${pkg.waitingName}${pkg.waitingEmail == null ? '' : ' (${pkg.waitingEmail})'}',
            ),
          ],
        ),
      if (_error != null) FormError(context.t(_error!)),
    ];
    final paper = Card(
      margin: const EdgeInsets.only(bottom: Space.md),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(Radii.panel),
        side: BorderSide(color: t.line),
      ),
      child: Padding(
        padding: const EdgeInsets.all(Space.lg),
        child: DocPaper(blocks: pkg.blocks),
      ),
    );
    final aside = [
      HrCard(
        title: context.t(HrSigning.title),
        children: pkg.canSign ? _signing(context, pkg) : [Quiet(context.t(HrSigning.waitingTurn))],
      ),
      Quiet(context.t(HrCommon.disclaimer)),
    ];
    return Scaffold(
      body: SafeArea(
        bottom: false,
        child: LayoutBuilder(
          builder: (context, box) {
            const pad = EdgeInsets.fromLTRB(Space.lg, Space.lg, Space.lg, Space.xxl);
            if (box.maxWidth < 900) {
              return ListView(
                keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
                padding: pad,
                children: [...head, paper, ...aside],
              );
            }
            return Center(
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 1200),
                child: Padding(
                  padding: pad,
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Expanded(child: ListView(children: [...head, paper])),
                      const SizedBox(width: Space.xl),
                      SizedBox(width: 360, child: ListView(children: aside)),
                    ],
                  ),
                ),
              ),
            );
          },
        ),
      ),
    );
  }

  List<Widget> _signing(BuildContext context, HrSigningPackage pkg) {
    final ready = (_draft?.complete ?? false) && _consent && !_busy;
    return [
      Quiet('${pkg.signerName} · ${pkg.signerEmail}'),
      const SizedBox(height: Space.md),
      SignaturePad(onChanged: (d) => setState(() => _draft = d)),
      const SizedBox(height: Space.md),
      MergeSemantics(
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Checkbox.adaptive(
              key: const ValueKey('sign-consent'),
              value: _consent,
              onChanged: (v) {
                Feel.selection();
                setState(() => _consent = v ?? false);
              },
            ),
            Expanded(
              child: GestureDetector(
                onTap: () => setState(() => _consent = !_consent),
                child: Padding(
                  padding: const EdgeInsets.only(top: Space.sm),
                  child: Text(context.t(HrSigning.consent)),
                ),
              ),
            ),
          ],
        ),
      ),
      const SizedBox(height: Space.sm),
      Quiet(context.t(HrSigning.legalNotice)),
      const SizedBox(height: Space.md),
      SizedBox(
        width: double.infinity,
        child: FilledButton(
          key: const ValueKey('sign-now'),
          onPressed: ready ? _sign : null,
          child: Text(context.t(HrSigning.title)),
        ),
      ),
      const SizedBox(height: Space.sm),
      SizedBox(
        width: double.infinity,
        child: OutlinedButton(
          key: const ValueKey('sign-decline'),
          onPressed: _busy ? null : _decline,
          child: Text(context.t(HrSigning.decline)),
        ),
      ),
    ];
  }
}

/// Where the page ends: a title and, maybe, a line under it.
class _Ending extends StatelessWidget {
  const _Ending({required this.title, this.body});
  final Msg title;
  final Msg? body;

  @override
  Widget build(BuildContext context) => Scaffold(
    body: SafeArea(
      child: Center(
        child: Padding(
          padding: const EdgeInsets.all(Space.lg),
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 520),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Semantics(
                  header: true,
                  child: Text(
                    context.t(title),
                    textAlign: TextAlign.center,
                    style: Theme.of(context).textTheme.headlineSmall,
                  ),
                ),
                if (body != null) ...[
                  const SizedBox(height: Space.sm),
                  Text(
                    context.t(body!),
                    textAlign: TextAlign.center,
                    style: Theme.of(context).textTheme.bodyMedium
                        ?.copyWith(color: DutivaTokens.of(context).text2),
                  ),
                ],
              ],
            ),
          ),
        ),
      ),
    ),
  );
}

/// The signer's name and their mark, drawn or typed, as the web's pad.
class SignaturePad extends StatefulWidget {
  const SignaturePad({super.key, required this.onChanged});

  /// The draft whenever it changes; null once it is cleared.
  final ValueChanged<SignatureDraft?> onChanged;

  @override
  State<SignaturePad> createState() => _SignaturePadState();
}

class _SignaturePadState extends State<SignaturePad> {
  final _name = TextEditingController();
  final _strokes = <List<Offset>>[];
  bool _typed = false;
  Size _size = const Size(320, 140);

  @override
  void dispose() {
    _name.dispose();
    super.dispose();
  }

  void _emit() {
    final d = SignatureDraft(
      name: _name.text,
      strokes: [for (final s in _strokes) List.of(s)],
      typed: _typed,
      size: _size,
    );
    widget.onChanged(_name.text.trim().isEmpty && _strokes.isEmpty ? null : d);
  }

  @override
  Widget build(BuildContext context) {
    final t = DutivaTokens.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        TextField(
          key: const ValueKey('sign-name'),
          controller: _name,
          textCapitalization: TextCapitalization.words,
          autofillHints: const [AutofillHints.name],
          decoration: InputDecoration(
            labelText: context.t(HrSigning.name),
            hintText: context.t(HrSigning.namePlaceholder),
          ),
          onChanged: (_) => setState(_emit),
        ),
        const SizedBox(height: Space.md),
        SegmentedButton<bool>(
          segments: [
            ButtonSegment(value: false, label: Text(context.t(HrSigning.draw))),
            ButtonSegment(value: true, label: Text(context.t(HrSigning.type))),
          ],
          selected: {_typed},
          showSelectedIcon: false,
          onSelectionChanged: (v) {
            Feel.selection();
            setState(() {
              _typed = v.first;
              _emit();
            });
          },
        ),
        const SizedBox(height: Space.sm),
        LayoutBuilder(
          builder: (context, box) {
            _size = Size(box.maxWidth, 140);
            return Semantics(
              label: context.t(_typed ? HrSigning.type : HrSigning.draw),
              child: Container(
                key: const ValueKey('sign-pad'),
                height: 140,
                width: double.infinity,
                decoration: BoxDecoration(
                  // A page's white under the ink, in either theme.
                  color: DutivaTokens.light.raised,
                  borderRadius: BorderRadius.circular(Radii.panel),
                  border: Border.all(color: t.line),
                ),
                clipBehavior: Clip.antiAlias,
                child: _typed
                    ? Center(
                        child: Text(
                          _name.text.trim(),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: 32,
                            fontStyle: FontStyle.italic,
                            color: DutivaTokens.light.text1,
                          ),
                        ),
                      )
                    : GestureDetector(
                        onPanStart: (e) => setState(() => _strokes.add([e.localPosition])),
                        onPanUpdate: (e) => setState(() => _strokes.last.add(e.localPosition)),
                        onPanEnd: (_) => setState(_emit),
                        onTapUp: (e) => setState(() {
                          _strokes.add([e.localPosition]);
                          _emit();
                        }),
                        child: CustomPaint(
                          painter: _Ink(_strokes, DutivaTokens.light.text1),
                          child: _strokes.isEmpty
                              ? Center(
                                  child: Text(
                                    context.t(HrSigning.drawHere),
                                    style: TextStyle(color: DutivaTokens.light.text2),
                                  ),
                                )
                              : const SizedBox.expand(),
                        ),
                      ),
              ),
            );
          },
        ),
        if (!_typed)
          Align(
            alignment: AlignmentDirectional.centerEnd,
            child: TextButton(
              key: const ValueKey('sign-clear'),
              onPressed: _strokes.isEmpty
                  ? null
                  : () => setState(() {
                      _strokes.clear();
                      _emit();
                    }),
              child: Text(context.t(HrSigning.clear)),
            ),
          ),
      ],
    );
  }
}

class _Ink extends CustomPainter {
  _Ink(this.strokes, this.ink);
  final List<List<Offset>> strokes;
  final Color ink;

  @override
  void paint(Canvas canvas, Size size) => _paintStrokes(canvas, strokes, ink);

  // The strokes list is changed in place; always repaint.
  @override
  bool shouldRepaint(_Ink old) => true;
}
