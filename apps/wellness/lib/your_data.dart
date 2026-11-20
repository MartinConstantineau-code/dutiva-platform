// Your data (the web's DataSection, on You): how many pages and record
// items Mira may read, with one way to stop it all; whether Mira may use
// services outside Canada (off by default, never guessed); a copy of
// everything, handed to the platform's share sheet; and erasing the
// account, asked once in the platform's dialog. The rules live in the core.
// In the preview there is no account: the count and stopping it work on
// the sample vault; consent, the copy and erasing wait.

import 'dart:convert';
import 'dart:io';

import 'package:dutiva_bridge/dutiva_bridge.dart';
import 'package:dutiva_design/wellness.dart';
import 'package:dutiva_l10n/dutiva_l10n.dart';
import 'package:dutiva_l10n/wellness.dart';
import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:path_provider/path_provider.dart';
import 'package:share_plus/share_plus.dart';

import 'adaptive.dart';
import 'failures.dart';
import 'journey_privacy.dart';
import 'settings.dart';
import 'vault.dart';

/// Hands the copy over; returns where it was saved when it was saved
/// rather than shared.
typedef SaveExport = Future<String?> Function(String json, String fileName, Rect? origin);

/// The share sheet, where the platform has one for files; on Linux the
/// copy goes into Downloads. In the browser the copy is handed over from
/// memory: its share sheet, or a download where it has none for files. On
/// a device the file waits in the app's cache for the app that receives
/// it: cleared once the sheet is done (on Android, where the receiving
/// app may still be reading it then, by the next copy, signing out or
/// erasing the account).
Future<String?> shareExport(String json, String fileName, Rect? origin) async {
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
    return null;
  }
  if (Platform.isLinux) {
    final dir = await getDownloadsDirectory() ?? await getApplicationDocumentsDirectory();
    final file = File('${dir.path}/$fileName');
    await file.writeAsString(json, flush: true);
    return file.path;
  }
  final dir = await getTemporaryDirectory();
  await for (final old in dir.list()) {
    if (old is File && old.path.contains('dutiva-wellness-export-')) await old.delete();
  }
  final file = File('${dir.path}/$fileName');
  await file.writeAsString(json, flush: true);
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
  return null;
}

class YourDataScreen extends StatefulWidget {
  const YourDataScreen({super.key, required this.vault, this.save = shareExport});
  final Vault vault;
  final SaveExport save;

  @override
  State<YourDataScreen> createState() => _YourDataScreenState();
}

class _YourDataScreenState extends State<YourDataScreen> {
  /// Null while unknown, or when it could not be read: the switch waits
  /// rather than guess a consent.
  bool? _cloud;

  /// Reading the consent failed: the switch says so and offers to try again.
  bool _cloudFailed = false;
  String? _busy;
  final _exportButton = GlobalKey();

  @override
  void initState() {
    super.initState();
    if (widget.vault.preview) return;
    _readCloud();
  }

  void _readCloud() {
    if (_cloudFailed) setState(() => _cloudFailed = false);
    widget.vault.core.cloudAiConsent().then(
      (on) {
        if (mounted) setState(() => _cloud = on);
      },
      onError: (Object e) {
        debugPrint('wellness: cloud consent unread: ${e.runtimeType}');
        if (mounted) setState(() => _cloudFailed = true);
      },
    );
  }

  Future<void> _run(String what, Future<void> Function() action) async {
    setState(() => _busy = what);
    try {
      await action();
    } on Failure catch (f) {
      if (mounted) showFailure(context, f);
    } on Object catch (e) {
      // The share sheet or the file system, not the core: said plainly.
      debugPrint('wellness: $what failed: ${e.runtimeType}');
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text(context.t(WellnessCommon.loadFailed))));
      }
    } finally {
      if (mounted) setState(() => _busy = null);
    }
  }

  Future<void> _stopSharing() => _run('stop', () async {
    Feel.commit();
    await widget.vault.stopSharingEverything();
  });

  Future<void> _setCloud(bool on) => _run('cloud', () async {
    Feel.selection();
    await widget.vault.core.setCloudAiConsent(on);
    // The platform's recognizer may be used only with this consent.
    widget.vault.speech.refresh();
    if (mounted) setState(() => _cloud = on);
  });

  Future<void> _export() => _run('export', () async {
    final json = await widget.vault.core.exportData();
    final box = _exportButton.currentContext?.findRenderObject() as RenderBox?;
    final origin = box == null ? null : box.localToGlobal(Offset.zero) & box.size;
    final saved = await widget.save(
      json,
      'dutiva-wellness-export-${widget.vault.todayKey}.json',
      origin,
    );
    Feel.commit();
    if (saved != null && mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(context.tf(WellnessData.exportSaved, {'path': saved}))),
      );
    }
  });

  Future<void> _delete() async {
    final ok = await confirm(
      context,
      title: context.t(WellnessData.deleteTitle),
      body: context.t(WellnessData.deleteBody),
      confirmLabel: context.t(WellnessData.deleteYes),
      cancelLabel: context.t(WellnessCommon.cancel),
      destructive: true,
    );
    if (!ok || !mounted) return;
    final navigator = Navigator.of(context);
    await _run('delete', () async {
      Feel.warning();
      await widget.vault.deleteAccount();
      // Signed out: the app shows sign-in under every screen.
      navigator.popUntil((r) => r.isFirst);
    });
  }

  /// While the consent is unknown the switch waits, off and disabled; this
  /// line says why: still reading, or it couldn't be read, with a retry.
  Widget _cloudUnknown(WellnessTokens t) => Padding(
    key: const ValueKey('data-cloud-unknown'),
    padding: const EdgeInsets.fromLTRB(WellnessSpace.lg, 0, WellnessSpace.lg, WellnessSpace.sm),
    child: _cloudFailed
        ? Row(
            children: [
              Expanded(
                child: Text(
                  context.t(WellnessCommon.loadFailed),
                  style: TextStyle(color: t.clay, height: 1.5),
                ),
              ),
              TextButton(
                key: const ValueKey('data-cloud-retry'),
                onPressed: _readCloud,
                child: Text(context.t(WellnessCommon.tryAgain)),
              ),
            ],
          )
        : const Align(
            alignment: AlignmentDirectional.centerStart,
            child: SizedBox.square(
              dimension: WellnessSpace.lg,
              child: CircularProgressIndicator.adaptive(strokeWidth: 2),
            ),
          ),
  );

  @override
  Widget build(BuildContext context) {
    final vault = widget.vault;
    final t = WellnessTokens.of(context);
    final busy = _busy != null;
    Widget spinner(String what, Widget icon) => _busy == what
        ? const SizedBox.square(dimension: 16, child: CircularProgressIndicator.adaptive())
        : icon;
    return Scaffold(
      appBar: AppBar(title: Text(context.t(WellnessData.title))),
      body: SafeArea(
        child: ListenableBuilder(
          listenable: vault,
          builder: (context, _) {
            final n = vault.sharedCount;
            // Hide all counts (S5): something is shared, without
            // saying how much.
            final hideCounts = PrefsScope.maybeOf(context)?.hideCounts ?? false;
            final shared = n == 0
                ? context.t(WellnessData.sharedNone)
                : hideCounts
                ? context.t(WellnessData.sharedSome)
                : n == 1
                ? context.t(WellnessData.sharedOne)
                : context.tf(WellnessData.sharedMany, {'count': '$n'});
            return Align(
              alignment: Alignment.topCenter,
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: wellnessReadingColumn),
                child: ListView(
                  padding: const EdgeInsets.all(WellnessSpace.lg),
                  children: [
                    Text(
                      context.t(WellnessData.intro),
                      style: TextStyle(color: t.text2, height: 1.6),
                    ),
                    const SizedBox(height: WellnessSpace.lg),
                    JourneyPrivacyCard(vault: vault),
                    const SizedBox(height: WellnessSpace.lg),
                    Card(
                      child: Padding(
                        padding: const EdgeInsets.all(WellnessSpace.lg),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              shared,
                              key: const ValueKey('data-shared'),
                              style: TextStyle(color: t.text),
                            ),
                            const SizedBox(height: WellnessSpace.sm),
                            OutlinedButton.icon(
                              key: const ValueKey('data-stop-sharing'),
                              onPressed: n == 0 || busy ? null : _stopSharing,
                              icon: spinner('stop', const Icon(LucideIcons.eyeOff, size: 16)),
                              label: Text(context.t(WellnessData.stopSharing)),
                            ),
                          ],
                        ),
                      ),
                    ),
                    Card(
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          SwitchListTile.adaptive(
                            key: const ValueKey('data-cloud'),
                            contentPadding: const EdgeInsets.symmetric(
                              horizontal: WellnessSpace.lg,
                              vertical: WellnessSpace.sm,
                            ),
                            title: Text(context.t(WellnessData.cloudTitle)),
                            subtitle: Padding(
                              padding: const EdgeInsets.only(top: WellnessSpace.xs),
                              child: Text(
                                context.t(WellnessData.cloudHint),
                                style: TextStyle(color: t.text2, height: 1.5),
                              ),
                            ),
                            value: _cloud ?? false,
                            onChanged: _cloud == null || busy ? null : _setCloud,
                          ),
                          if (_cloud == null && !vault.preview) _cloudUnknown(t),
                        ],
                      ),
                    ),
                    Card(
                      child: Padding(
                        padding: const EdgeInsets.all(WellnessSpace.lg),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              context.t(WellnessData.exportHint),
                              style: TextStyle(color: t.text2, height: 1.5),
                            ),
                            const SizedBox(height: WellnessSpace.sm),
                            FilledButton.tonalIcon(
                              key: _exportButton,
                              onPressed: busy || vault.preview ? null : _export,
                              icon: spinner('export', const Icon(LucideIcons.download, size: 16)),
                              label: Text(context.t(WellnessData.export)),
                            ),
                          ],
                        ),
                      ),
                    ),
                    Card(
                      child: Padding(
                        padding: const EdgeInsets.all(WellnessSpace.lg),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Row(
                              children: [
                                Icon(LucideIcons.triangleAlert, size: 16, color: t.clay),
                                const SizedBox(width: WellnessSpace.sm),
                                Text(
                                  context.t(WellnessData.deleteTitle),
                                  style: TextStyle(color: t.text, fontWeight: FontWeight.w600),
                                ),
                              ],
                            ),
                            const SizedBox(height: WellnessSpace.xs),
                            Text(
                              context.t(WellnessData.deleteBody),
                              style: TextStyle(color: t.text2, height: 1.5),
                            ),
                            const SizedBox(height: WellnessSpace.sm),
                            OutlinedButton.icon(
                              key: const ValueKey('data-delete'),
                              style: OutlinedButton.styleFrom(foregroundColor: t.clay),
                              onPressed: busy || vault.preview ? null : _delete,
                              icon: spinner('delete', const Icon(LucideIcons.trash2, size: 16)),
                              label: Text(context.t(WellnessData.delete)),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            );
          },
        ),
      ),
    );
  }
}
