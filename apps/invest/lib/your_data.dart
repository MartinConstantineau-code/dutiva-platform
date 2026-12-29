// Your data (phase 6 of docs/archive/plans/invest-native.md): a copy of
// everything, handed to the platform's share sheet as a JSON file (the
// web's export plus the check-up answers, a check-up's history and chat
// attachments' records it misses), and erasing the account, asked first
// in the platform's dialog. The copy and the erasing are the core's and
// the server's; nobody at Dutiva is needed for either.

import 'dart:convert';
import 'dart:io';

import 'package:dutiva_bridge/invest.dart';
import 'package:dutiva_design/dutiva_design.dart';
import 'package:dutiva_files/dutiva_files.dart';
import 'package:dutiva_l10n/dutiva_l10n.dart';
import 'package:flutter/foundation.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path_provider/path_provider.dart';
import 'package:share_plus/share_plus.dart';

import 'adaptive.dart';
import 'book.dart';
import 'failures.dart';
import 'strings.dart';

/// Hands the copy over.
typedef SaveExport = Future<void> Function(String json, String fileName, Rect? origin);

/// The share sheet, with the copy as a file; in the browser, from memory.
/// On a device the file waits in the app's cache only as long as the
/// sheet needs it.
Future<void> shareExport(String json, String fileName, Rect? origin) async {
  if (kIsWeb) {
    await SharePlus.instance.share(
      ShareParams(
        files: [
          XFile.fromData(
            Uint8List.fromList(utf8.encode(json)),
            name: fileName,
            mimeType: 'application/json',
          ),
        ],
        fileNameOverrides: [fileName],
        sharePositionOrigin: origin,
      ),
    );
    return;
  }
  final dir = await getTemporaryDirectory();
  await for (final old in dir.list()) {
    if (old is File && old.path.contains('dutiva-invest-export-')) await old.delete();
  }
  final file = File(
    await writeOwnerOnlyString('${dir.path}/$fileName', json, flush: true, replace: true),
  );
  await SharePlus.instance.share(
    ShareParams(
      files: [XFile(file.path, mimeType: 'application/json')],
      sharePositionOrigin: origin,
    ),
  );
  if (!Platform.isAndroid) {
    try {
      await file.delete();
    } on FileSystemException {
      // Already gone; the next copy clears it otherwise.
    }
  }
}

class YourData extends StatefulWidget {
  const YourData({super.key, required this.book, this.save = shareExport});
  final Book book;
  final SaveExport save;

  @override
  State<YourData> createState() => _YourDataState();
}

class _YourDataState extends State<YourData> {
  bool _busy = false;

  void _explain(Failure f) =>
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text(context.t(failureMessage(f)))));

  Future<void> _export() async {
    final box = context.findRenderObject() as RenderBox?;
    final origin = box == null ? null : box.localToGlobal(Offset.zero) & box.size;
    setState(() => _busy = true);
    try {
      final json = await widget.book.exportData();
      final day = widget.book.today;
      await widget.save(json, 'dutiva-invest-export-$day.json', origin);
    } on Failure catch (f) {
      if (mounted) _explain(f);
    } on Object {
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text(context.t(S.exportFailed))));
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _erase() async {
    final ok = await confirm(
      context,
      title: context.t(S.eraseTitle),
      body: context.t(S.eraseBody),
      confirmLabel: context.t(S.eraseConfirm),
      cancelLabel: context.t(S.cancel),
      destructive: true,
    );
    if (!ok || !mounted) return;
    setState(() => _busy = true);
    try {
      await widget.book.deleteAccount();
      Feel.commit();
    } on Failure catch (f) {
      if (mounted) _explain(f);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final t = DutivaTokens.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const SizedBox(height: Space.xl),
        Text(context.t(S.yourData), style: TextStyle(color: t.text2)),
        const SizedBox(height: Space.sm),
        Text(context.t(S.exportHint), style: TextStyle(color: t.text2)),
        const SizedBox(height: Space.sm),
        OutlinedButton.icon(
          key: const ValueKey('export'),
          onPressed: _busy ? null : _export,
          icon: const Icon(LucideIcons.download, size: 18),
          label: Text(context.t(S.exportAction)),
        ),
        const SizedBox(height: Space.md),
        Text(context.t(S.eraseHint), style: TextStyle(color: t.text2)),
        const SizedBox(height: Space.sm),
        OutlinedButton.icon(
          key: const ValueKey('erase'),
          onPressed: _busy ? null : _erase,
          style: OutlinedButton.styleFrom(foregroundColor: t.neg),
          icon: const Icon(LucideIcons.trash2, size: 18),
          label: Text(context.t(S.eraseTitle)),
        ),
      ],
    );
  }
}
