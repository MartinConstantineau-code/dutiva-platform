// Sentinel's building blocks: a page, a card, quiet words, form helpers, a
// status chip, the core's refusals in words, dates in the person's words,
// and native feel (Cupertino on Apple platforms, haptics on choices and
// commits; AGENTS.md rule 8).

import 'package:dutiva_design/frame.dart';
import 'package:dutiva_design/dutiva_design.dart';
import 'package:dutiva_l10n/dutiva_l10n.dart';
import 'package:dutiva_l10n/sentinel.dart';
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
  FailureKind.invalidSentinel => SentinelRules.codes[f.code] ?? SentinelCommon.failed,
  FailureKind.rejected => SentinelRules.codes[f.code] ?? SentinelCommon.failed,
  FailureKind.offline => SentinelCommon.offline,
  _ => SentinelCommon.failed,
};

/// A top-level page: a title, then a reading column (the shared frame:
/// it scrolls from the whole window, its text selectable).
class SentinelPage extends StatelessWidget {
  const SentinelPage({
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
class SentinelScreen extends StatelessWidget {
  const SentinelScreen({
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
class SentinelCard extends StatelessWidget {
  const SentinelCard({super.key, this.title, required this.children, this.trailing});
  final String? title;
  final List<Widget> children;
  final Widget? trailing;

  @override
  Widget build(BuildContext context) {
    final t = DutivaTokens.of(context);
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

/// A status in words, in the one colour the tokens give it (never by
/// colour alone: the word is always there).
class StatusChip extends StatelessWidget {
  const StatusChip(this.status, this.words, {super.key});

  /// The core's code (`critical`, `verified`, `reopened`…).
  final String status;
  final Msg words;

  @override
  Widget build(BuildContext context) {
    final t = DutivaTokens.of(context);
    final c = t.status(status);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: Space.sm, vertical: 2),
      decoration: BoxDecoration(
        border: Border.all(color: c),
        borderRadius: BorderRadius.circular(Radii.pill),
      ),
      child: Text(
        context.t(words),
        style: Theme.of(context).textTheme.labelMedium?.copyWith(color: c),
      ),
    );
  }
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
            Text(context.t(SentinelCommon.conflict), style: TextStyle(color: t.neg)),
            Wrap(
              spacing: 8,
              runSpacing: 4,
              children: [
                TextButton(
                  key: useServerKey,
                  onPressed: () async {
                    if (!await confirm(
                      context,
                      SentinelCommon.useServerVersion,
                      SentinelCommon.useServerVersionBody,
                      SentinelCommon.useServerVersion,
                    )) {
                      return;
                    }
                    await onUseServer!();
                  },
                  child: Text(context.t(SentinelCommon.useServerVersion)),
                ),
                TextButton(
                  key: tryDeviceKey,
                  onPressed: () async {
                    if (!await confirm(
                      context,
                      SentinelCommon.tryDeviceChange,
                      SentinelCommon.tryDeviceChangeBody,
                      SentinelCommon.tryDeviceChange,
                    )) {
                      return;
                    }
                    await onTryDevice!();
                  },
                  child: Text(context.t(SentinelCommon.tryDeviceChange)),
                ),
              ],
            ),
          ],
        );
      }
      final why = SentinelRules.codes[error];
      return Text(
        why == null ? context.t(SentinelCommon.refused) : context.t(why),
        style: TextStyle(color: t.neg),
      );
    }
    if (!pending) return const SizedBox.shrink();
    return Text(context.t(SentinelCommon.pending), style: TextStyle(color: t.text2));
  }
}

/// A text field with a label and a key.
class Field extends StatelessWidget {
  const Field(
    this.keyName,
    this.label,
    this.controller, {
    super.key,
    this.lines = 1,
    this.type,
    this.help,
  });
  final String keyName;
  final Msg label;
  final TextEditingController controller;
  final int lines;
  final TextInputType? type;
  final Msg? help;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(bottom: Space.md),
    child: TextField(
      key: ValueKey(keyName),
      controller: controller,
      minLines: lines,
      maxLines: lines == 1 ? 1 : lines + 4,
      keyboardType: type ?? (lines > 1 ? TextInputType.multiline : TextInputType.text),
      decoration: InputDecoration(
        labelText: context.t(label),
        helperText: help == null ? null : context.t(help!),
        helperMaxLines: 3,
      ),
    ),
  );
}

/// A choice among the core's codes, each in words.
class Choice<T> extends StatelessWidget {
  const Choice(this.keyName, this.label, this.value, this.options, this.onChanged, {super.key});
  final String keyName;
  final Msg label;
  final T? value;
  final Map<T, Msg> options;
  final ValueChanged<T?>? onChanged;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(bottom: Space.md),
    child: DropdownButtonFormField<T>(
      key: ValueKey(keyName),
      initialValue: value,
      isExpanded: true,
      decoration: InputDecoration(labelText: context.t(label)),
      items: [
        for (final MapEntry(:key, :value) in options.entries)
          DropdownMenuItem(value: key, child: Text(context.t(value))),
      ],
      onChanged: onChanged == null
          ? null
          : (v) {
              Feel.selection();
              onChanged!(v);
            },
    ),
  );
}

/// An on/off row with the platform's own switch.
class Toggle extends StatelessWidget {
  const Toggle(this.keyName, this.label, this.value, this.onChanged, {super.key});
  final String keyName;
  final Msg label;
  final bool value;
  final ValueChanged<bool>? onChanged;

  @override
  Widget build(BuildContext context) => SwitchListTile.adaptive(
    key: ValueKey(keyName),
    contentPadding: EdgeInsets.zero,
    title: Text(context.t(label)),
    value: value,
    onChanged: onChanged == null
        ? null
        : (v) {
            Feel.selection();
            onChanged!(v);
          },
  );
}

/// A plain list row that opens a record.
class RecordTile extends StatelessWidget {
  const RecordTile({
    super.key,
    required this.title,
    this.subtitle,
    this.leading,
    this.trailing,
    this.pending = false,
    this.error,
    this.workspace,
    this.kind,
    this.id,
    required this.onTap,
  });
  final String title;
  final String? subtitle;
  final Widget? leading;
  final Widget? trailing;
  final bool pending;
  final String? error;

  /// The estate and row identity, when a server conflict can be resolved here.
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
      leading: leading,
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
      trailing: trailing ?? Icon(Icons.chevron_right, color: DutivaTokens.of(context).text3),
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

/// A stored time (RFC 3339 or a day) as the person's day.
String when(BuildContext context, String? at) {
  if (at == null || at.length < 10) return '';
  return formatDay(at.substring(0, 10), french: context.isFrench);
}

/// A timestamp as a local day and clock time for expiry-bearing authority.
String whenExact(BuildContext context, String? at) {
  if (at == null) return when(context, at);
  final exact = formatWhen(at, french: context.isFrench);
  return exact.isEmpty ? when(context, at) : exact;
}

/// A short word in a snackbar; it replaces the one showing.
void say(BuildContext context, Msg m) => ScaffoldMessenger.of(context)
  ..hideCurrentSnackBar()
  ..showSnackBar(SnackBar(content: Text(context.t(m))));

/// Runs a change through the core; its refusal shows in a snackbar. True
/// when it went through (then the lists redraw and a sync follows).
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

/// Asks before a destructive or authority-changing act; true when confirmed.
Future<bool> confirm(
  BuildContext context,
  Msg title,
  Msg body,
  Msg yes, {
  bool destructive = true,
}) async =>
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
            child: Text(c.t(SentinelCommon.cancel)),
          ),
          TextButton(
            key: const ValueKey('confirm-yes'),
            style: destructive
                ? TextButton.styleFrom(foregroundColor: DutivaTokens.of(c).neg)
                : null,
            onPressed: () => Navigator.of(c).pop(true),
            child: Text(c.t(yes)),
          ),
        ],
      ),
    ) ==
    true;

/// Asks before deleting; true when confirmed.
Future<bool> confirmDelete(BuildContext context) async =>
    await showAdaptiveDialog<bool>(
      context: context,
      animationStyle: motionStyle(context),
      builder: (c) => AlertDialog.adaptive(
        title: Text(c.t(SentinelCommon.deleteAsk)),
        content: Text(c.t(SentinelCommon.deleteBody)),
        actions: [
          TextButton(
            key: const ValueKey('delete-cancel'),
            onPressed: () => Navigator.of(c).pop(false),
            child: Text(c.t(SentinelCommon.cancel)),
          ),
          TextButton(
            key: const ValueKey('delete-confirm'),
            style: TextButton.styleFrom(foregroundColor: DutivaTokens.of(c).neg),
            onPressed: () => Navigator.of(c).pop(true),
            child: Text(c.t(SentinelCommon.delete)),
          ),
        ],
      ),
    ) ==
    true;

/// A delete button that asks first.
class DeleteButton extends StatelessWidget {
  const DeleteButton({super.key, required this.onDelete});
  final Future<void> Function() onDelete;

  @override
  Widget build(BuildContext context) => IconButton(
    key: const ValueKey('delete'),
    tooltip: context.t(SentinelCommon.delete),
    icon: const Icon(LucideIcons.trash2),
    onPressed: () async {
      if (await confirmDelete(context)) await onDelete();
    },
  );
}

/// Comma-separated words, trimmed, blanks dropped.
List<String> words(String text) => [
  for (final s in text.split(','))
    if (s.trim().isNotEmpty) s.trim(),
];
