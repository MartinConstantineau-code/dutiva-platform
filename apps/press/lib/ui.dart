// Press's building blocks: a page, a card, quiet words, form helpers, the
// core's refusals in words, and native feel (Cupertino on Apple platforms,
// haptics on choices and commits; AGENTS.md rule 8).

import 'package:dutiva_design/frame.dart';
import 'package:dutiva_design/dutiva_design.dart';
import 'package:dutiva_l10n/dutiva_l10n.dart';
import 'package:dutiva_l10n/press.dart';
import 'package:flutter/services.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:material_ui/material_ui.dart';

import 'core_port.dart';
import 'workspace.dart';

/// True on Apple platforms, where Cupertino controls are the native ones.
bool isCupertino(BuildContext context) =>
    const {TargetPlatform.iOS, TargetPlatform.macOS}.contains(Theme.of(context).platform);

/// Haptics, the way native apps use them.
abstract final class Feel {
  static void selection() => HapticFeedback.selectionClick();
  static void commit() => HapticFeedback.mediumImpact();
}

/// The words for a failure: the core's rule by its code, else plainly.
Msg failureWords(Failure f) => switch (f.kind) {
  FailureKind.invalidPress => PressRules.codes[f.code] ?? PressCommon.failed,
  FailureKind.rejected when f.code == 'delete_incomplete' => ErasureText.serverFinishing,
  FailureKind.offline => PressCommon.offline,
  _ => PressCommon.failed,
};

/// A top-level page: a title, then a reading column (the shared frame:
/// it scrolls from the whole window, its text selectable).
class PressPage extends StatelessWidget {
  const PressPage({
    super.key,
    required this.title,
    required this.children,
    this.actions = const [],
  });

  final String title;
  final List<Widget> children;
  final List<Widget> actions;

  @override
  Widget build(BuildContext context) => DutivaPage(
    appBar: false,
    padding: const EdgeInsets.fromLTRB(Space.lg, Space.lg, Space.lg, Space.xl),
    children: [
      Row(
        children: [
          Expanded(
            child: Semantics(
              header: true,
              child: Text(title, style: Theme.of(context).textTheme.headlineSmall),
            ),
          ),
          ...actions,
        ],
      ),
      const SizedBox(height: Space.md),
      ...children,
    ],
  );
}

/// A pushed screen: an app bar over the column, then the column.
class PressScreen extends StatelessWidget {
  const PressScreen({
    super.key,
    required this.title,
    required this.children,
    this.actions = const [],
  });

  final String title;
  final List<Widget> children;
  final List<Widget> actions;

  @override
  Widget build(BuildContext context) => DutivaPage(
    title: title,
    actions: actions,
    padding: const EdgeInsets.all(Space.lg),
    children: children,
  );
}

/// A card with an optional title.
class PressCard extends StatelessWidget {
  const PressCard({super.key, this.title, required this.children, this.trailing});
  final String? title;
  final List<Widget> children;
  final Widget? trailing;

  @override
  Widget build(BuildContext context) {
    final t = DutivaTokens.of(context);
    // A Material, so the rows on it ripple on it, not under it.
    return Padding(
      padding: const EdgeInsets.only(bottom: Space.md),
      child: Material(
        color: t.panel,
        shape: RoundedRectangleBorder(
          side: BorderSide(color: t.line),
          borderRadius: BorderRadius.circular(Radii.panel),
        ),
        child: Padding(
          padding: const EdgeInsets.all(Space.lg),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (title != null)
                Padding(
                  padding: const EdgeInsets.only(bottom: Space.sm),
                  child: Row(
                    children: [
                      Expanded(
                        child: Semantics(
                          header: true,
                          child: Text(title!, style: Theme.of(context).textTheme.titleMedium),
                        ),
                      ),
                      ?trailing,
                    ],
                  ),
                ),
              ...children,
            ],
          ),
        ),
      ),
    );
  }
}

/// Secondary words.
class Quiet extends StatelessWidget {
  const Quiet(this.text, {super.key});
  final String text;

  @override
  Widget build(BuildContext context) => Text(
    text,
    style: Theme.of(context).textTheme.bodyMedium?.copyWith(color: DutivaTokens.of(context).text2),
  );
}

/// An error line under a form, announced to screen readers.
class FormError extends StatelessWidget {
  const FormError(this.text, {super.key});
  final String text;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(top: Space.sm),
    child: Semantics(
      liveRegion: true,
      child: Text(text, style: TextStyle(color: DutivaTokens.of(context).neg)),
    ),
  );
}

/// A record not yet accepted, or refused, said under it.
class SyncLine extends StatelessWidget {
  const SyncLine({
    super.key,
    required this.pending,
    this.error,
    this.onUseServer,
    this.onTryDevice,
    this.useServerKey = const ValueKey('use-server-row'),
    this.tryDeviceKey = const ValueKey('try-device-change'),
  });
  final bool pending;
  final String? error;
  final Future<void> Function()? onUseServer;
  final Future<void> Function()? onTryDevice;
  final Key useServerKey;
  final Key tryDeviceKey;

  @override
  Widget build(BuildContext context) {
    final t = DutivaTokens.of(context);
    if (error != null) {
      final conflicted =
          (error == 'sync_conflict' || error == 'key_conflict') &&
          onUseServer != null &&
          onTryDevice != null;
      if (conflicted) {
        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(context.t(PressCommon.conflict), style: TextStyle(color: t.neg)),
            Wrap(
              spacing: 8,
              runSpacing: 4,
              children: [
                TextButton(
                  key: useServerKey,
                  onPressed: () async {
                    if (!await confirm(
                      context,
                      PressCommon.useServerVersion,
                      PressCommon.useServerVersionBody,
                      PressCommon.useServerVersion,
                    )) {
                      return;
                    }
                    await onUseServer!();
                  },
                  child: Text(context.t(PressCommon.useServerVersion)),
                ),
                TextButton(
                  key: tryDeviceKey,
                  onPressed: () async {
                    if (!await confirm(
                      context,
                      PressCommon.tryDeviceChange,
                      PressCommon.tryDeviceChangeBody,
                      PressCommon.tryDeviceChange,
                    )) {
                      return;
                    }
                    await onTryDevice!();
                  },
                  child: Text(context.t(PressCommon.tryDeviceChange)),
                ),
              ],
            ),
          ],
        );
      }
      final why = PressRules.codes[error];
      return Text(
        why == null ? context.t(PressCommon.refused) : context.t(why),
        style: TextStyle(color: t.neg),
      );
    }
    if (!pending) return const SizedBox.shrink();
    return Text(context.t(PressCommon.pending), style: TextStyle(color: t.text2));
  }
}

/// A text field with a label and a key.
class Field extends StatelessWidget {
  const Field(this.keyName, this.label, this.controller, {super.key, this.lines = 1, this.type});
  final String keyName;
  final Msg label;
  final TextEditingController controller;
  final int lines;
  final TextInputType? type;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(bottom: Space.md),
    child: TextField(
      key: ValueKey(keyName),
      controller: controller,
      minLines: lines,
      maxLines: lines == 1 ? 1 : lines + 4,
      keyboardType: type ?? (lines > 1 ? TextInputType.multiline : TextInputType.text),
      decoration: InputDecoration(labelText: context.t(label)),
    ),
  );
}

/// A date picked from the platform's calendar, kept in [controller] as
/// `YYYY-MM-DD` (what the core reads); shown in the person's words.
class DateField extends StatelessWidget {
  const DateField(this.keyName, this.label, this.controller, {super.key});
  final String keyName;
  final Msg label;
  final TextEditingController controller;

  Future<void> _pick(BuildContext context) async {
    final now = DateTime.now();
    final picked = await showAccessibleDatePicker(
      context: context,
      initialDate: DateTime.tryParse(controller.text) ?? now,
      firstDate: DateTime(now.year - 10),
      lastDate: DateTime(now.year + 10),
    );
    if (picked == null) return;
    Feel.selection();
    controller.text = dayOf(picked);
  }

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(bottom: Space.md),
    child: ListenableBuilder(
      listenable: controller,
      builder: (context, _) {
        final value = controller.text.trim();
        return InkWell(
          key: ValueKey(keyName),
          onTap: () => _pick(context),
          borderRadius: BorderRadius.circular(Radii.panel),
          child: InputDecorator(
            decoration: InputDecoration(
              labelText: context.t(label),
              suffixIcon: value.isEmpty
                  ? const Icon(LucideIcons.calendar)
                  : IconButton(
                      key: ValueKey('$keyName-clear'),
                      tooltip: context.t(PressCommon.clearDate),
                      icon: const Icon(LucideIcons.x),
                      onPressed: controller.clear,
                    ),
            ),
            child: Text(
              value.isEmpty
                  ? context.t(PressCommon.pickDate)
                  : formatDay(value, french: context.isFrench),
            ),
          ),
        );
      },
    ),
  );
}

/// A choice among the core's codes, each in words.
class Choice extends StatelessWidget {
  const Choice(
    this.keyName,
    this.label,
    this.value,
    this.options,
    this.onChanged, {
    super.key,
    this.empty,
  });
  final String keyName;
  final Msg label;
  final String? value;
  final Map<String, Msg> options;
  final ValueChanged<String?> onChanged;

  /// The words for no choice, when none may be made.
  final Msg? empty;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(bottom: Space.md),
    child: DropdownButtonFormField<String?>(
      key: ValueKey(keyName),
      initialValue: value,
      isExpanded: true,
      decoration: InputDecoration(labelText: context.t(label)),
      items: [
        if (empty != null) DropdownMenuItem(value: null, child: Text(context.t(empty!))),
        for (final MapEntry(:key, :value) in options.entries)
          DropdownMenuItem(value: key, child: Text(context.t(value))),
      ],
      onChanged: onChanged,
    ),
  );
}

/// A plain list row that opens a record.
class RecordTile extends StatelessWidget {
  const RecordTile({
    super.key,
    required this.title,
    this.subtitle,
    this.pending = false,
    this.error,
    this.workspace,
    this.kind,
    this.id,
    required this.onTap,
  });
  final String title;
  final String? subtitle;
  final bool pending;
  final String? error;

  /// The desk and row identity, when a server conflict can be resolved here.
  final Workspace? workspace;
  final String? kind;
  final String? id;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final w = workspace;
    final kind = this.kind;
    final id = this.id;
    final resolvable = w != null && kind != null && id != null;
    return ListTile(
      contentPadding: EdgeInsets.zero,
      title: Text(title),
      subtitle: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (subtitle != null && subtitle!.isNotEmpty) Text(subtitle!),
          SyncLine(
            pending: pending,
            error: error,
            useServerKey: ValueKey('use-server-$kind-$id'),
            tryDeviceKey: ValueKey('try-device-$kind-$id'),
            onUseServer: !resolvable
                ? null
                : () async {
                    await attempt(context, w, () => w.core.useServerRow(kind, id));
                  },
            onTryDevice: !resolvable
                ? null
                : () async {
                    await attempt(context, w, () => w.core.keepLocalRow(kind, id));
                  },
          ),
        ],
      ),
      trailing: Icon(Icons.chevron_right, color: DutivaTokens.of(context).text3),
      onTap: onTap,
    );
  }
}

/// Pushes a screen in the current tab.
Future<T?> open<T>(BuildContext context, Widget page) =>
    Navigator.of(context).push(MaterialPageRoute<T>(builder: (_) => page));

/// The words in the member's language, else the other's.
String inLang(BuildContext context, String en, String fr) {
  final (a, b) = context.isFrench ? (fr, en) : (en, fr);
  return a.trim().isEmpty ? b : a;
}

/// An optional field's text, or null when blank.
String? orNull(TextEditingController c) => c.text.trim().isEmpty ? null : c.text.trim();

/// Makes a change and says the core's refusal in a snackbar; true when it
/// was accepted.
Future<bool> attempt(BuildContext context, Workspace w, Future<void> Function() change) async {
  final messenger = ScaffoldMessenger.of(context);
  final words = context.t;
  try {
    await change();
    Feel.commit();
    await w.changed();
    return true;
  } on Failure catch (f) {
    messenger
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(words(failureWords(f)))));
    return false;
  }
}

/// Asks before a conflict resolution; true when confirmed.
Future<bool> confirm(BuildContext context, Msg title, Msg body, Msg yes) async =>
    await showAdaptiveDialog<bool>(
      context: context,
      animationStyle: motionStyle(context),
      builder: (c) => AlertDialog.adaptive(
        title: Text(c.t(title)),
        content: Text(c.t(body)),
        actions: [
          TextButton(
            key: const ValueKey('confirm-cancel'),
            onPressed: () => Navigator.of(c).pop(false),
            child: Text(c.t(PressCommon.cancel)),
          ),
          TextButton(
            key: const ValueKey('confirm-yes'),
            style: TextButton.styleFrom(foregroundColor: DutivaTokens.of(c).neg),
            onPressed: () => Navigator.of(c).pop(true),
            child: Text(c.t(yes)),
          ),
        ],
      ),
    ) ==
    true;

/// Deletes a record after asking; the screen closes once it is gone. What
/// went out is kept, and the core's reason shows in a snackbar.
class DeleteAction extends StatelessWidget {
  const DeleteAction({super.key, required this.workspace, required this.kind, required this.id});
  final Workspace workspace;

  /// The core's kind code (`campaign`, `asset`, …).
  final String kind;
  final String id;

  Future<void> _delete(BuildContext context) async {
    final navigator = Navigator.of(context);
    final messenger = ScaffoldMessenger.of(context);
    final words = context.t;
    final yes = await showAdaptiveDialog<bool>(
      context: context,
      animationStyle: motionStyle(context),
      builder: (c) => AlertDialog.adaptive(
        title: Text(c.t(PressDelete.ask)),
        content: Text(c.t(PressDelete.body)),
        actions: [
          TextButton(
            key: const ValueKey('delete-cancel'),
            onPressed: () => Navigator.of(c).pop(false),
            child: Text(c.t(PressCommon.cancel)),
          ),
          TextButton(
            key: const ValueKey('delete-confirm'),
            style: TextButton.styleFrom(foregroundColor: DutivaTokens.of(c).neg),
            onPressed: () => Navigator.of(c).pop(true),
            child: Text(c.t(PressDelete.action)),
          ),
        ],
      ),
    );
    if (yes != true) return;
    try {
      await workspace.core.deleteRecord(kind, id);
      Feel.commit();
      await workspace.changed();
      navigator.pop();
    } on Failure catch (f) {
      // Said by the button that was pressed, wherever the form is scrolled.
      messenger.showSnackBar(SnackBar(content: Text(words(failureWords(f)))));
    }
  }

  @override
  Widget build(BuildContext context) => IconButton(
    key: const ValueKey('delete'),
    tooltip: context.t(PressDelete.action),
    icon: const Icon(LucideIcons.trash2),
    onPressed: () => _delete(context),
  );
}

/// Asks Paige for help in a form; when she cannot, says so in a snackbar
/// and gives back null.
Future<T?> withPaige<T>(BuildContext context, Future<T> Function() ask) async {
  final messenger = ScaffoldMessenger.of(context);
  final words = context.t;
  try {
    return await ask();
  } on Failure catch (f) {
    final msg = f.kind == FailureKind.offline ? PressCommon.offline : PressHelp.failed;
    messenger
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(words(msg))));
    return null;
  }
}

/// A short word in a snackbar; it replaces the one showing, so the
/// newest word is never queued behind an older one.
void say(BuildContext context, Msg m) => ScaffoldMessenger.of(context)
  ..hideCurrentSnackBar()
  ..showSnackBar(SnackBar(content: Text(context.t(m))));
