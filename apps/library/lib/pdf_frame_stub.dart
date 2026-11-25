import 'package:material_ui/material_ui.dart';

/// Whether this platform shows a PDF in the app.
const pdfFrameAvailable = false;

class PdfFrame extends StatelessWidget {
  const PdfFrame({super.key, required this.uri});
  final Uri uri;

  @override
  Widget build(BuildContext context) => const SizedBox.shrink();
}
