import 'package:material_ui/material_ui.dart';
import 'package:web/web.dart' as web;

/// Whether this platform shows a PDF in the app.
const pdfFrameAvailable = true;

/// The browser's PDF viewer in a frame, on the decrypted copy.
class PdfFrame extends StatelessWidget {
  const PdfFrame({super.key, required this.uri});
  final Uri uri;

  @override
  Widget build(BuildContext context) => HtmlElementView.fromTagName(
    key: ValueKey(uri),
    tagName: 'iframe',
    onElementCreated: (e) {
      final frame = e as web.HTMLIFrameElement;
      frame
        ..src = uri.toString()
        ..title = 'PDF'
        ..style.border = '0'
        ..style.width = '100%'
        ..style.height = '100%';
    },
  );
}
