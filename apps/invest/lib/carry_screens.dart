// Carrying one memory to another Dutiva app, and keeping one that arrived
// (ADR-0002), in Invest's own look. The words are shared by every app
// (`CarryText`), the mechanism is `package:dutiva_carry`, and the rules are
// the core's: only a confirmed memory not kept on this device only can be
// sent, as its words alone; what arrives is shown in full and kept only by
// "Keep it", as a copy Tally does not read until the holder allows it.

import 'package:dutiva_bridge/invest.dart';
import 'package:dutiva_carry/dutiva_carry.dart';
import 'package:dutiva_design/copy_text.dart';
import 'package:dutiva_design/dutiva_design.dart';
import 'package:dutiva_l10n/dutiva_l10n.dart';
import 'package:dutiva_l10n/invest.dart' show InvestCommon;
import 'package:dutiva_l10n/wellness.dart' show WellnessCommon;
import 'package:material_ui/material_ui.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import 'adaptive.dart';
import 'book.dart';
import 'failures.dart';
import 'memories_screen.dart' show kindLabel;
import 'strings.dart';

/// How the words leave: the share sheet, or a stand-in in tests.
typedef CarryOut = Future<void> Function(String text, Rect? origin);

/// Where the words go: the share sheet (tests stand in for it).
CarryOut carryOut = (text, origin) => carry(text, origin: origin);

/// Shows exactly what would leave, names where to send it, then hands the
/// words to the share sheet.
Future<void> showCarrySheet(BuildContext context, Book book, Memory memory) async {
  final String text;
  try {
    text = await book.carryText(memory.id);
  } on Failure catch (f) {
    if (context.mounted) {
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text(context.t(failureMessage(f)))));
    }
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

class _SendSheet extends StatelessWidget {
  _SendSheet({required this.text});
  final String text;
  final _go = GlobalKey();

  @override
  Widget build(BuildContext context) {
    final t = DutivaTokens.of(context);
    final names = {
      'app': context.t(InvestCommon.appName),
      'other': context.t(WellnessCommon.appName),
    };
    return SafeArea(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(Space.xl, 0, Space.xl, Space.xl),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(context.t(CarryText.sendTitle), style: Theme.of(context).textTheme.titleLarge),
            const SizedBox(height: Space.md),
            // Exactly what leaves, nothing more.
            ConstrainedBox(
              constraints: const BoxConstraints(maxHeight: 240),
              child: Container(
                padding: const EdgeInsets.all(Space.md),
                decoration: BoxDecoration(
                  border: Border.all(color: t.lineStrong),
                  borderRadius: BorderRadius.circular(Radii.panel),
                ),
                child: SingleChildScrollView(
                  child: CopyableText(text, textKey: const ValueKey('carry-out-text')),
                ),
              ),
            ),
            const SizedBox(height: Space.md),
            Text(context.tf(CarryText.sendBody, names), style: TextStyle(color: t.text2)),
            const SizedBox(height: Space.sm),
            Text(context.tf(CarryText.sendWhere, names), style: TextStyle(color: t.text2)),
            const SizedBox(height: Space.lg),
            Wrap(
              alignment: WrapAlignment.end,
              spacing: Space.sm,
              children: [
                TextButton(
                  onPressed: () => Navigator.of(context).pop(),
                  child: Text(context.t(S.cancel)),
                ),
                FilledButton.icon(
                  key: _go,
                  onPressed: () async {
                    final box = _go.currentContext?.findRenderObject() as RenderBox?;
                    final origin = box == null ? null : box.localToGlobal(Offset.zero) & box.size;
                    Feel.commit();
                    await carryOut(text, origin);
                    if (context.mounted) Navigator.of(context).pop();
                  },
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

/// What was shared into Invest: shown in full, the holder's to change and
/// to file under a kind, kept only by "Keep it".
class CarryReceiveScreen extends StatefulWidget {
  const CarryReceiveScreen({super.key, required this.book, required this.text});
  final Book book;
  final String text;

  @override
  State<CarryReceiveScreen> createState() => _CarryReceiveScreenState();
}

class _CarryReceiveScreenState extends State<CarryReceiveScreen> {
  late final _text = TextEditingController(text: widget.text);
  String _kind = 'fact';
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
      await widget.book.keepCarried(_text.text, _kind, deviceOnly: _deviceOnly);
      Feel.commit();
      nav.pop();
      messenger.showSnackBar(SnackBar(content: Text(kept), persist: false));
    } on Failure catch (f) {
      if (mounted) {
        messenger.showSnackBar(SnackBar(content: Text(context.t(failureMessage(f)))));
        setState(() => _busy = false);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final t = DutivaTokens.of(context);
    final words = _text.text.trim();
    final tooLong = words.characters.length > _max;
    return Scaffold(
      appBar: AppBar(leading: const CloseButton(), title: Text(context.t(CarryText.receiveTitle))),
      body: SafeArea(
        child: Align(
          alignment: Alignment.topCenter,
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 720),
            child: ListView(
              padding: const EdgeInsets.all(Space.lg),
              children: [
                Text(
                  context.tf(CarryText.receiveBody, {'app': context.t(InvestCommon.appName)}),
                  style: TextStyle(color: t.text2),
                ),
                const SizedBox(height: Space.lg),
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
                    padding: const EdgeInsets.only(top: Space.sm),
                    child: Text(
                      context.t(CarryText.receiveTooLong),
                      key: const ValueKey('carry-too-long'),
                      style: TextStyle(color: t.neg),
                    ),
                  ),
                const SizedBox(height: Space.md),
                Wrap(
                  spacing: Space.sm,
                  runSpacing: Space.xs,
                  children: [
                    for (final k in S.memoryKinds.keys)
                      ChoiceChip(
                        key: ValueKey('carry-kind-$k'),
                        label: Text(context.t(kindLabel(k))),
                        selected: _kind == k,
                        onSelected: _busy
                            ? null
                            : (_) {
                                Feel.selection();
                                setState(() => _kind = k);
                              },
                      ),
                  ],
                ),
                SwitchListTile.adaptive(
                  key: const ValueKey('carry-device-only'),
                  contentPadding: EdgeInsets.zero,
                  title: Text(context.t(S.deviceOnly)),
                  value: _deviceOnly,
                  onChanged: _busy ? null : (v) => setState(() => _deviceOnly = v),
                ),
                if (!_deviceOnly)
                  Text(
                    context.tf(CarryText.receiveAssistant, {
                      'assistant': context.t(InvestCommon.tally),
                    }),
                    style: TextStyle(color: t.text3, fontSize: TypeScale.label),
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
            Space.lg,
            Space.sm,
            Space.lg,
            Space.sm + MediaQuery.viewInsetsOf(context).bottom,
          ),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.end,
            children: [
              TextButton(
                key: const ValueKey('carry-let-go'),
                onPressed: _busy ? null : () => Navigator.of(context).pop(),
                child: Text(context.t(CarryText.letGo)),
              ),
              const SizedBox(width: Space.sm),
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
