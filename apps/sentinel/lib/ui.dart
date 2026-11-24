// Sentinel's building blocks: a page, a card, quiet words, form helpers, a
// status chip, the core's refusals in words, dates in the person's words,
// and native feel (Cupertino on Apple platforms, haptics on choices and
// commits; AGENTS.md rule 8).

import 'package:dutiva_design/dutiva_design.dart';
import 'package:dutiva_l10n/dutiva_l10n.dart';
import 'package:dutiva_l10n/sentinel.dart';
import 'package:flutter/services.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:material_ui/material_ui.dart';

import 'core_port.dart';
import 'local_core.dart' show testingBuildCode;
import 'workspace.dart';

/// True on Apple platforms, where Cupertino controls are the native ones.
bool isCupertino(BuildContext context) =>
    const {TargetPlatform.iOS, TargetPlatform.macOS}.contains(Theme.of(context).platform);

/// Haptics, the way native apps use them.
abstract final class Feel {
  static void selection() => HapticFeedback.selectionClick();
  static void commit() => HapticFeedback.mediumImpact();
}

const _column = 720.0;

/// The words for a failure: the core's rule by its code, else plainly.
Msg failureWords(Failure f) => switch (f.kind) {
  _ when f.code == testingBuildCode => SentinelCommon.testingUnavailable,
  FailureKind.invalidSentinel => SentinelRules.codes[f.code] ?? SentinelCommon.failed,
  FailureKind.rejected => SentinelRules.codes[f.code] ?? SentinelCommon.failed,
  FailureKind.offline => SentinelCommon.offline,
  _ => SentinelCommon.failed,
};

/// A top-level page: a title, then a reading column that scrolls.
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
  Widget build(BuildContext context) => Scaffold(
    body: SafeArea(
      bottom: false,
      child: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: _column),
          child: ListView(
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
          ),
        ),
      ),
    ),
  );
}

/// A pushed screen: an app bar, then a reading column.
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
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: Text(title), actions: actions),
    body: SafeArea(
      child: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: _column),
          child: ListView(
            keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
            padding: const EdgeInsets.all(Space.lg),
            children: children,
          ),
        ),
      ),
    ),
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
  const SyncLine({super.key, required this.pending, this.error});
  final bool pending;
  final String? error;

  @override
  Widget build(BuildContext context) {
    final t = DutivaTokens.of(context);
    if (error != null) {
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
    required this.onTap,
  });
  final String title;
  final String? subtitle;
  final Widget? leading;
  final Widget? trailing;
  final bool pending;
  final String? error;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => ListTile(
    contentPadding: EdgeInsets.zero,
    leading: leading,
    title: Text(title),
    subtitle: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (subtitle != null && subtitle!.isNotEmpty) Text(subtitle!),
        SyncLine(pending: pending, error: error),
      ],
    ),
    trailing: trailing ?? Icon(Icons.chevron_right, color: DutivaTokens.of(context).text3),
    onTap: onTap,
  );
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

/// Asks before deleting; true when confirmed.
Future<bool> confirmDelete(BuildContext context) async =>
    await showAdaptiveDialog<bool>(
      context: context,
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

/// The testing build's notice, above every screen while the stand-in core
/// is open: never dismissed, so nobody takes what they try for the real
/// thing. Its colour is a status's, its words always there.
class TestingNotice extends StatelessWidget {
  const TestingNotice({super.key, required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) {
    final t = DutivaTokens.of(context);
    final c = t.status('partial');
    final pad = MediaQuery.paddingOf(context);
    return Column(
      children: [
        Material(
          color: t.panel,
          child: Container(
            key: const ValueKey('testing-notice'),
            width: double.infinity,
            decoration: BoxDecoration(
              border: Border(bottom: BorderSide(color: c, width: 2)),
            ),
            padding: EdgeInsets.fromLTRB(
              pad.left + Space.lg,
              pad.top + Space.sm,
              pad.right + Space.lg,
              Space.sm,
            ),
            child: Semantics(
              container: true,
              child: Row(
                children: [
                  Icon(LucideIcons.flaskConical, size: 18, color: c),
                  const SizedBox(width: Space.sm),
                  Expanded(
                    child: Text(
                      context.t(SentinelCommon.testingNotice),
                      style: Theme.of(context).textTheme.bodySmall?.copyWith(color: t.text1),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
        Expanded(
          child: MediaQuery.removePadding(context: context, removeTop: true, child: child),
        ),
      ],
    );
  }
}
