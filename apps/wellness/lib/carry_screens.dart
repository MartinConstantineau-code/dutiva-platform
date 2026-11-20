// Carrying one memory to another Dutiva app, and keeping one that arrived
// (ADR-0002), in Wellness's own look. The words are shared by every app
// (`CarryText`), the mechanism is `package:dutiva_carry`, and the rules are
// the core's: only a confirmed memory not kept on this device only can be
// sent, as its words alone; what arrives is shown in full and kept only by
// "Keep it", as a copy Mira does not read until the member allows it.

import 'package:dutiva_bridge/dutiva_bridge.dart';
import 'package:dutiva_carry/dutiva_carry.dart';
import 'package:dutiva_design/wellness.dart';
import 'package:dutiva_l10n/dutiva_l10n.dart';
import 'package:dutiva_l10n/invest.dart' show InvestCommon;
import 'package:dutiva_l10n/wellness.dart';
import 'package:material_ui/material_ui.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import 'adaptive.dart';
import 'failures.dart';
import 'vault.dart';

/// How the words leave: the share sheet, or a stand-in in tests.
typedef CarryOut = Future<void> Function(String text, Rect? origin);

/// Where the words go: the share sheet (tests stand in for it).
CarryOut carryOut = (text, origin) => carry(text, origin: origin);

/// Shows exactly what would leave, names where to send it, then hands the
/// words to the share sheet.
Future<void> showCarrySheet(BuildContext context, Vault vault, Memory memory) async {
  final String text;
  try {
    text = await vault.carryText(memory.id);
  } on Failure catch (f) {
    if (context.mounted) showFailure(context, f);
    return;
  }
  if (!context.mounted) return;
  await showModalBottomSheet<void>(
    context: context,
    sheetAnimationStyle: motionStyle(context),
    useRootNavigator: true,
    isScrollControlled: true,
    showDragHandle: true,
    builder: (_) => _SendSheet(text: text),
  );
}

class _SendSheet extends StatefulWidget {
  const _SendSheet({required this.text});
  final String text;

  @override
  State<_SendSheet> createState() => _SendSheetState();
}

class _SendSheetState extends State<_SendSheet> {
  final _go = GlobalKey();

  /// True once Send is tapped: the share sheet opens once.
  bool _busy = false;

  Future<void> _send() async {
    if (_busy) return;
    setState(() => _busy = true);
    final box = _go.currentContext?.findRenderObject() as RenderBox?;
    final origin = box == null ? null : box.localToGlobal(Offset.zero) & box.size;
    Feel.commit();
    try {
      await carryOut(widget.text, origin);
      if (!mounted) return;
      final route = ModalRoute.of(context);
      if (route != null && route.isCurrent) Navigator.of(context).pop();
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final text = widget.text;
    final t = WellnessTokens.of(context);
    final names = {
      'app': context.t(WellnessCommon.appName),
      'other': context.t(InvestCommon.appName),
    };
    return SafeArea(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(WellnessSpace.xl, 0, WellnessSpace.xl, WellnessSpace.xl),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(context.t(CarryText.sendTitle), style: wellnessDisplay(size: 22, color: t.text)),
            const SizedBox(height: WellnessSpace.md),
            // Exactly what leaves, nothing more.
            ConstrainedBox(
              constraints: const BoxConstraints(maxHeight: 240),
              child: Container(
                padding: const EdgeInsets.all(WellnessSpace.lg),
                decoration: BoxDecoration(
                  color: t.surface2,
                  borderRadius: BorderRadius.circular(WellnessRadii.control),
                ),
                child: SingleChildScrollView(
                  child: SelectableText(
                    text,
                    key: const ValueKey('carry-out-text'),
                    style: TextStyle(color: t.text, height: 1.6),
                  ),
                ),
              ),
            ),
            const SizedBox(height: WellnessSpace.md),
            Text(
              context.tf(CarryText.sendBody, names),
              style: TextStyle(color: t.text2, height: 1.55),
            ),
            const SizedBox(height: WellnessSpace.sm),
            Text(
              context.tf(CarryText.sendWhere, names),
              style: TextStyle(color: t.text2, height: 1.55),
            ),
            const SizedBox(height: WellnessSpace.lg),
            Wrap(
              alignment: WrapAlignment.end,
              spacing: WellnessSpace.sm,
              children: [
                TextButton(
                  onPressed: () => Navigator.of(context).pop(),
                  child: Text(context.t(WellnessCommon.cancel)),
                ),
                FilledButton.icon(
                  key: _go,
                  onPressed: _busy ? null : _send,
                  icon: const Icon(LucideIcons.send, size: 16),
                  label: Text(context.t(CarryText.sendGo)),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

/// What was shared into Wellness: shown in full, the member's to change,
/// kept only by "Keep it".
class CarryReceiveScreen extends StatefulWidget {
  const CarryReceiveScreen({super.key, required this.vault, required this.text});
  final Vault vault;
  final String text;

  @override
  State<CarryReceiveScreen> createState() => _CarryReceiveScreenState();
}

class _CarryReceiveScreenState extends State<CarryReceiveScreen> {
  late final _text = TextEditingController(text: widget.text);
  bool _deviceOnly = false;
  bool _busy = false;

  /// A memory holds 4,000 characters; the core says no beyond that.
  static const _max = 4000;

  @override
  void initState() {
    super.initState();
    _text.addListener(() => setState(() {}));
  }

  @override
  void dispose() {
    _text.dispose();
    super.dispose();
  }

  Future<void> _keep() async {
    setState(() => _busy = true);
    final nav = Navigator.of(context);
    final messenger = ScaffoldMessenger.of(context);
    final kept = context.t(CarryText.kept);
    try {
      await widget.vault.keepCarried(_text.text, 'fact', deviceOnly: _deviceOnly);
      Feel.commit();
      nav.pop();
      messenger.showSnackBar(SnackBar(content: Text(kept), persist: false));
    } on Failure catch (f) {
      if (mounted) {
        showFailure(context, f);
        setState(() => _busy = false);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final t = WellnessTokens.of(context);
    final words = _text.text.trim();
    final tooLong = words.characters.length > _max;
    return Scaffold(
      appBar: AppBar(leading: const CloseButton(), title: Text(context.t(CarryText.receiveTitle))),
      body: SafeArea(
        child: Align(
          alignment: Alignment.topCenter,
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: wellnessReadingColumn),
            child: ListView(
              padding: const EdgeInsets.all(WellnessSpace.lg),
              children: [
                Text(
                  context.tf(CarryText.receiveBody, {'app': context.t(WellnessCommon.appName)}),
                  style: TextStyle(color: t.text2, height: 1.6),
                ),
                const SizedBox(height: WellnessSpace.lg),
                TextField(
                  key: const ValueKey('carry-text'),
                  controller: _text,
                  enabled: !_busy,
                  minLines: 4,
                  maxLines: 14,
                  textCapitalization: TextCapitalization.sentences,
                ),
                if (tooLong)
                  Padding(
                    padding: const EdgeInsets.only(top: WellnessSpace.sm),
                    child: Text(
                      context.t(CarryText.receiveTooLong),
                      key: const ValueKey('carry-too-long'),
                      style: TextStyle(color: t.clay),
                    ),
                  ),
                SwitchListTile.adaptive(
                  key: const ValueKey('carry-device-only'),
                  contentPadding: EdgeInsets.zero,
                  value: _deviceOnly,
                  onChanged: _busy ? null : (v) => setState(() => _deviceOnly = v),
                  title: Text(context.t(WellnessMemoryText.teachDeviceOnly)),
                ),
                if (!_deviceOnly)
                  Text(
                    context.tf(CarryText.receiveAssistant, {'assistant': 'Mira'}),
                    style: TextStyle(color: t.text3, fontSize: WellnessTypeScale.bodySmall),
                  ),
              ],
            ),
          ),
        ),
      ),
      // The answer stays in reach however long the words are, clear of the
      // keyboard and the system's navigation bar.
      bottomNavigationBar: SafeArea(
        child: Padding(
          padding: EdgeInsets.fromLTRB(
            WellnessSpace.lg,
            WellnessSpace.sm,
            WellnessSpace.lg,
            WellnessSpace.sm + MediaQuery.viewInsetsOf(context).bottom,
          ),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.end,
            children: [
              TextButton(
                key: const ValueKey('carry-let-go'),
                onPressed: _busy ? null : () => Navigator.of(context).pop(),
                child: Text(context.t(CarryText.letGo)),
              ),
              const SizedBox(width: WellnessSpace.sm),
              FilledButton(
                key: const ValueKey('carry-keep'),
                onPressed: _busy || words.isEmpty || tooLong ? null : _keep,
                child: Text(context.t(CarryText.keep)),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
