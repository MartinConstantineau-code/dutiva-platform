// The library key's recovery and device-transfer screens (ADR-0028,
// decision 3). The cryptography and vault acceptance rules are the core's;
// the human code comparison is here because only the person can witness it.
// This screen carries the public/encrypted codes, scans or renders them,
// and persists an adopted key through the platform callback in Workspace.

import 'package:dutiva_design/dutiva_design.dart';
import 'package:dutiva_l10n/dutiva_l10n.dart';
import 'package:dutiva_l10n/library.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mobile_scanner/mobile_scanner.dart';
import 'package:qr_flutter/qr_flutter.dart';

import 'barcode_stub.dart' if (dart.library.js_interop) 'barcode_web.dart';
import 'ui.dart';
import 'workspace.dart';

/// Scanning is implemented for mobile and browsers with their own
/// BarcodeDetector. mobile_scanner's third-party script fallback is not
/// offered in a vault; Linux and those browsers keep the same paste path.
bool transferScanningAvailable() {
  if (kIsWeb) return nativeBarcodeDetectorAvailable();
  return const {TargetPlatform.android, TargetPlatform.iOS}.contains(defaultTargetPlatform);
}

/// The short human comparison for an invitation's public key: enough of
/// its random encoding that a substituted invitation cannot pass unnoticed.
/// It is presentation of the key the core already decoded, not a second
/// cryptographic rule.
String transferFingerprint(String code) {
  final compact = code.toUpperCase().replaceAll(RegExp('[^A-Z0-9]'), '');
  if (compact.length <= 24) return compact;
  return '${compact.substring(4, 14)} · ${compact.substring(compact.length - 10)}';
}

/// Shows the recovery code once the person asks. It is never written by
/// the app; copying is their explicit action.
Future<void> showRecoveryCode(BuildContext context, Workspace workspace) =>
    showAdaptiveDialog<void>(
      context: context,
      animationStyle: motionStyle(context),
      builder: (_) => _RecoveryDialog(workspace: workspace),
    );

class _RecoveryDialog extends StatefulWidget {
  const _RecoveryDialog({required this.workspace});
  final Workspace workspace;

  @override
  State<_RecoveryDialog> createState() => _RecoveryDialogState();
}

class _RecoveryDialogState extends State<_RecoveryDialog> {
  late final Future<String> _code = widget.workspace.recoveryCode();

  @override
  Widget build(BuildContext context) => AlertDialog.adaptive(
    title: Text(context.t(LibraryCommon.recoveryCode)),
    content: FutureBuilder<String>(
      future: _code,
      builder: (context, snap) {
        final code = snap.data;
        if (snap.hasError) return Text(context.t(failureWords(snap.error ?? LibraryCommon.failed)));
        if (code == null) return const Center(child: CircularProgressIndicator.adaptive());
        return Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(context.t(LibraryCommon.recoveryIntro)),
            const SizedBox(height: Space.md),
            Container(
              key: const ValueKey('recovery-code'),
              width: double.infinity,
              decoration: card(context),
              padding: const EdgeInsets.all(Space.md),
              child: SelectionArea(
                child: Text(code, style: Theme.of(context).textTheme.bodyMedium),
              ),
            ),
          ],
        );
      },
    ),
    actions: [
      TextButton(
        onPressed: () => Navigator.pop(context),
        child: Text(context.t(LibraryCommon.close)),
      ),
      FutureBuilder<String>(
        future: _code,
        builder: (context, snap) => FilledButton.tonalIcon(
          key: const ValueKey('copy-recovery'),
          onPressed: snap.data == null
              ? null
              : () async {
                  await Clipboard.setData(ClipboardData(text: snap.data!));
                  if (context.mounted) say(context, context.t(LibraryCommon.copied));
                },
          icon: const Icon(LucideIcons.copy),
          label: Text(context.t(LibraryCommon.copy)),
        ),
      ),
    ],
  );
}

/// Recovery and device transfer, in Settings under Your key.
class LibraryKeyScreen extends StatefulWidget {
  const LibraryKeyScreen({super.key, required this.workspace});
  final Workspace workspace;

  @override
  State<LibraryKeyScreen> createState() => _LibraryKeyScreenState();
}

enum _TransferSide { send, receive }

class _LibraryKeyScreenState extends State<LibraryKeyScreen> {
  final _recovery = TextEditingController();
  final _invitationInput = TextEditingController();
  final _offerInput = TextEditingController();
  _TransferSide _side = _TransferSide.send;
  String? _invitation;
  String? _reply;
  bool _invitationVerified = false;
  bool _offerVerified = false;
  bool _busy = false;

  @override
  void dispose() {
    _recovery.dispose();
    _invitationInput.dispose();
    _offerInput.dispose();
    super.dispose();
  }

  Future<void> _run(Future<void> Function() work, {Msg? done}) async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      await work();
      Feel.commit();
      if (done != null && mounted) say(context, context.t(done));
    } on Object catch (e) {
      if (mounted) say(context, context.t(failureWords(e)));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _scanInto(TextEditingController target) async {
    final code = await Navigator.of(context)
        .push<String>(MaterialPageRoute<String>(builder: (_) => const ScanTransferCodeScreen()));
    if (code != null && mounted) {
      setState(() {
        target.text = code;
        if (target == _invitationInput) {
          _invitationVerified = false;
          _reply = null;
        }
        if (target == _offerInput) _offerVerified = false;
      });
    }
  }

  Widget _scanButton(TextEditingController target) => IconButton(
    key: ValueKey('scan-${target == _invitationInput ? 'invitation' : 'offer'}'),
    tooltip: context.t(LibraryCommon.scanCode),
    onPressed: _busy ? null : () => _scanInto(target),
    icon: const Icon(LucideIcons.scanLine),
  );

  Widget _codeField({
    required TextEditingController controller,
    required Msg label,
    required String keyName,
    TextInputAction action = TextInputAction.done,
    ValueChanged<String>? onChanged,
  }) => TextField(
    onChanged: onChanged,
    key: ValueKey(keyName),
    controller: controller,
    minLines: 2,
    maxLines: 4,
    autocorrect: false,
    enableSuggestions: false,
    textInputAction: action,
    decoration: InputDecoration(labelText: context.t(label)),
  );

  Future<void> _beginTransfer() => _run(() async {
    final invitation = await widget.workspace.transferBegin();
    if (mounted) setState(() => _invitation = invitation);
  });

  Future<void> _adoptRecovery() => _run(() async {
    await widget.workspace.adoptRecoveryCode(_recovery.text);
    if (mounted) _recovery.clear();
  }, done: LibraryCommon.recoveryDone);

  @override
  Widget build(BuildContext context) => LibraryScreen(
    title: context.t(LibraryCommon.aboutKey),
    children: [
      _Panel(
        icon: LucideIcons.keyRound,
        title: LibraryCommon.recoveryCode,
        children: [
          Text(context.t(LibraryCommon.recoveryIntro)),
          const SizedBox(height: Space.md),
          Wrap(
            spacing: Space.sm,
            runSpacing: Space.sm,
            children: [
              FilledButton.tonalIcon(
                key: const ValueKey('show-recovery'),
                onPressed: () => showRecoveryCode(context, widget.workspace),
                icon: const Icon(LucideIcons.eye),
                label: Text(context.t(LibraryCommon.showRecovery)),
              ),
            ],
          ),
          const SizedBox(height: Space.lg),
          Text(context.t(LibraryCommon.useRecoveryBody)),
          const SizedBox(height: Space.sm),
          _codeField(
            controller: _recovery,
            label: LibraryCommon.recoveryCode,
            keyName: 'recovery-input',
          ),
          const SizedBox(height: Space.sm),
          Align(
            alignment: AlignmentDirectional.centerEnd,
            child: FilledButton(
              key: const ValueKey('use-recovery'),
              onPressed: _busy ? null : _adoptRecovery,
              child: Text(context.t(LibraryCommon.recover)),
            ),
          ),
        ],
      ),
      const SizedBox(height: Space.lg),
      _Panel(
        icon: LucideIcons.smartphone,
        title: LibraryCommon.addDevice,
        children: [
          Text(context.t(LibraryCommon.transferIntro)),
          const SizedBox(height: Space.md),
          SegmentedButton<_TransferSide>(
            key: const ValueKey('transfer-side'),
            segments: [
              ButtonSegment(
                value: _TransferSide.send,
                label: Text(context.t(LibraryCommon.sendTransfer)),
              ),
              ButtonSegment(
                value: _TransferSide.receive,
                label: Text(context.t(LibraryCommon.receiveTransfer)),
              ),
            ],
            selected: {_side},
            onSelectionChanged: (s) {
              Feel.selection();
              setState(() => _side = s.first);
            },
          ),
          const SizedBox(height: Space.lg),
          if (_side == _TransferSide.send) ..._send(context) else ..._receive(context),
        ],
      ),
    ],
  );

  List<Widget> _send(BuildContext context) => [
    Text(context.t(LibraryCommon.scanInvitation)),
    const SizedBox(height: Space.sm),
    Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Expanded(
          child: _codeField(
            controller: _invitationInput,
            label: LibraryCommon.invitationLabel,
            keyName: 'invitation-input',
            onChanged: (_) => setState(() {
              _invitationVerified = false;
              _reply = null;
            }),
          ),
        ),
        if (transferScanningAvailable()) _scanButton(_invitationInput),
      ],
    ),
    if (_invitationInput.text.trim().isNotEmpty) ...[
      const SizedBox(height: Space.sm),
      _CheckConfirmation(
        keyName: 'invitation-verified',
        code: transferFingerprint(_invitationInput.text),
        label: LibraryCommon.invitationCheck,
        matches: LibraryCommon.invitationMatches,
        value: _invitationVerified,
        onChanged: (v) => setState(() => _invitationVerified = v),
      ),
    ],
    const SizedBox(height: Space.sm),
    Align(
      alignment: AlignmentDirectional.centerEnd,
      child: FilledButton(
        key: const ValueKey('make-transfer'),
        onPressed: _busy || !_invitationVerified || _invitationInput.text.trim().isEmpty
            ? null
            : () => _run(() async {
                final reply = await widget.workspace.transferOffer(_invitationInput.text);
                if (mounted) setState(() => _reply = reply);
              }),
        child: Text(context.t(LibraryCommon.makeTransfer)),
      ),
    ),
    if (_reply case final reply?) ...[
      const SizedBox(height: Space.lg),
      Text(context.t(LibraryCommon.transferReady)),
      const SizedBox(height: Space.sm),
      TransferCodePanel(
        code: reply,
        label: context.t(LibraryCommon.replyLabel),
        check: transferFingerprint(reply),
        checkLabel: LibraryCommon.transferCheck,
      ),
    ],
  ];

  List<Widget> _receive(BuildContext context) => [
    if (_invitation == null)
      Align(
        alignment: AlignmentDirectional.centerStart,
        child: FilledButton.tonalIcon(
          key: const ValueKey('start-transfer'),
          onPressed: _busy ? null : _beginTransfer,
          icon: const Icon(LucideIcons.qrCode),
          label: Text(context.t(LibraryCommon.startTransfer)),
        ),
      )
    else ...[
      Text(context.t(LibraryCommon.invitationReady)),
      const SizedBox(height: Space.sm),
      TransferCodePanel(
        code: _invitation!,
        label: context.t(LibraryCommon.invitationLabel),
        check: transferFingerprint(_invitation!),
        checkLabel: LibraryCommon.invitationCheck,
      ),
      const SizedBox(height: Space.sm),
      Align(
        alignment: AlignmentDirectional.centerStart,
        child: TextButton.icon(
          key: const ValueKey('new-invitation'),
          onPressed: _busy ? null : _beginTransfer,
          icon: const Icon(LucideIcons.refreshCw),
          label: Text(context.t(LibraryCommon.newInvitation)),
        ),
      ),
    ],
    const SizedBox(height: Space.lg),
    Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Expanded(
          child: _codeField(
            controller: _offerInput,
            label: LibraryCommon.replyLabel,
            keyName: 'offer-input',
            onChanged: (_) => setState(() => _offerVerified = false),
          ),
        ),
        if (transferScanningAvailable()) _scanButton(_offerInput),
      ],
    ),
    if (_offerInput.text.trim().isNotEmpty) ...[
      const SizedBox(height: Space.sm),
      _CheckConfirmation(
        keyName: 'offer-verified',
        code: transferFingerprint(_offerInput.text),
        label: LibraryCommon.transferCheck,
        matches: LibraryCommon.transferMatches,
        value: _offerVerified,
        onChanged: (v) => setState(() => _offerVerified = v),
      ),
    ],
    const SizedBox(height: Space.sm),
    Align(
      alignment: AlignmentDirectional.centerEnd,
      child: FilledButton(
        key: const ValueKey('accept-transfer'),
        onPressed: _busy || !_offerVerified || _offerInput.text.trim().isEmpty
            ? null
            : () => _run(() async {
                await widget.workspace.transferAccept(_offerInput.text);
                if (mounted) {
                  _offerInput.clear();
                  _offerVerified = false;
                  _invitation = null;
                }
              }, done: LibraryCommon.transferDone),
        child: Text(context.t(LibraryCommon.acceptTransfer)),
      ),
    ),
  ];
}

class _CheckConfirmation extends StatelessWidget {
  const _CheckConfirmation({
    required this.keyName,
    required this.code,
    required this.label,
    required this.matches,
    required this.value,
    required this.onChanged,
  });
  final String keyName;
  final String code;
  final Msg label;
  final Msg matches;
  final bool value;
  final ValueChanged<bool> onChanged;

  @override
  Widget build(BuildContext context) => Container(
    width: double.infinity,
    decoration: card(context),
    padding: const EdgeInsets.all(Space.md),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(context.tf(label, {'code': code})),
        Material(
          type: MaterialType.transparency,
          child: CheckboxListTile.adaptive(
            key: ValueKey(keyName),
            contentPadding: EdgeInsets.zero,
            controlAffinity: ListTileControlAffinity.leading,
            title: Text(context.t(matches)),
            value: value,
            onChanged: (v) => onChanged(v ?? false),
          ),
        ),
      ],
    ),
  );
}

class _Panel extends StatelessWidget {
  const _Panel({required this.icon, required this.title, required this.children});
  final IconData icon;
  final Msg title;
  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    final t = DutivaTokens.of(context);
    return Container(
      decoration: card(context),
      padding: const EdgeInsets.all(Space.lg),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(icon, size: 20, color: t.navy),
              const SizedBox(width: Space.sm),
              Expanded(
                child: Semantics(
                  header: true,
                  child: Text(context.t(title), style: Theme.of(context).textTheme.titleMedium),
                ),
              ),
            ],
          ),
          const SizedBox(height: Space.sm),
          ...children,
        ],
      ),
    );
  }
}

/// A QR rendering plus the same code as copyable text. The fixed light
/// backing and dark modules are a scanner requirement, not theming.
class TransferCodePanel extends StatelessWidget {
  const TransferCodePanel({
    super.key,
    required this.code,
    required this.label,
    this.check,
    this.checkLabel = LibraryCommon.invitationCheck,
  });
  final String code;
  final String label;
  final String? check;
  final Msg checkLabel;

  @override
  Widget build(BuildContext context) => Container(
    width: double.infinity,
    decoration: card(context),
    padding: const EdgeInsets.all(Space.md),
    child: Column(
      children: [
        Semantics(
          label: label,
          child: Container(
            color: DutivaTokens.light.floor,
            child: QrImageView(data: code, size: 232, semanticsLabel: label),
          ),
        ),
        if (check case final check?) ...[
          const SizedBox(height: Space.sm),
          Text(
            context.tf(checkLabel, {'code': check}),
            style: Theme.of(context).textTheme.titleSmall,
          ),
        ],
        const SizedBox(height: Space.sm),
        Text(code, style: Theme.of(context).textTheme.bodySmall),
        const SizedBox(height: Space.sm),
        FilledButton.tonalIcon(
          key: const ValueKey('copy-transfer-code'),
          onPressed: () async {
            await Clipboard.setData(ClipboardData(text: code));
            if (context.mounted) say(context, context.t(LibraryCommon.copied));
          },
          icon: const Icon(LucideIcons.copy),
          label: Text(context.t(LibraryCommon.copy)),
        ),
      ],
    ),
  );
}

/// The camera sheet. It returns the first QR code's text; no frame or
/// image leaves the scanner plugin.
class ScanTransferCodeScreen extends StatefulWidget {
  const ScanTransferCodeScreen({super.key});

  @override
  State<ScanTransferCodeScreen> createState() => _ScanTransferCodeScreenState();
}

class _ScanTransferCodeScreenState extends State<ScanTransferCodeScreen> {
  @override
  void initState() {
    // The web backend stays the browser's own detector. The plugin's
    // script fallback would execute third-party code in the vault's origin.
    if (kIsWeb) {
      MobileScannerPlatform.instance.setWebBarcodeReader(WebBarcodeReader.barcodeDetector);
    }
    super.initState();
  }

  late final MobileScannerController _controller = MobileScannerController(
    formats: [BarcodeFormat.qrCode],
    detectionSpeed: DetectionSpeed.noDuplicates,
  );
  bool _done = false;

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: Text(context.t(LibraryCommon.scanCode))),
    body: MobileScanner(
      controller: _controller,
      errorBuilder: (context, error) => Center(
        child: Padding(
          padding: const EdgeInsets.all(Space.lg),
          child: Quiet(context.t(LibraryCommon.cameraUnavailable), center: true),
        ),
      ),
      onDetect: (capture) {
        if (_done) return;
        for (final barcode in capture.barcodes) {
          final raw = barcode.rawValue;
          if (raw == null || raw.isEmpty) continue;
          _done = true;
          Feel.commit();
          Navigator.of(context).pop(raw);
          return;
        }
      },
    ),
  );
}
