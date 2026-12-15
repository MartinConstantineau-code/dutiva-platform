// Careers' building blocks: a page, a card, quiet words, form helpers, a
// status chip, the core's refusals in words, dates in the person's words,
// and native feel (Cupertino on Apple platforms, haptics on choices and
// commits; AGENTS.md rule 8).

import 'package:dutiva_design/frame.dart';
import 'package:dutiva_design/hr.dart';
import 'package:dutiva_design/wellness.dart' show WellnessRadii;
import 'package:dutiva_l10n/dutiva_l10n.dart';
import 'package:dutiva_l10n/careers.dart';
import 'package:flutter/services.dart';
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

/// Only a real HTTPS address may be opened; a malformed or script-scheme
/// value in an old or hostile row is not offered as a link.
Uri? safeHttpsUri(String raw) {
  final uri = Uri.tryParse(raw);
  return uri != null && uri.scheme == 'https' && uri.host.isNotEmpty ? uri : null;
}

/// The words for a failure: the core's rule by its code, else plainly.
Msg failureWords(Failure f) => switch (f.kind) {
  FailureKind.invalidCareers => CareersRules.codes[f.code] ?? CareersCommon.failed,
  FailureKind.rejected when f.code == 'daily_limit' => CareersClaire.errLimit,
  FailureKind.rejected when f.code == 'delete_incomplete' => ErasureText.serverFinishing,
  FailureKind.rejected => CareersRules.codes[f.code] ?? CareersCommon.failed,
  FailureKind.offline => CareersCommon.offline,
  _ => CareersCommon.failed,
};

/// A top-level page: a title, then a reading column (the shared frame:
/// it scrolls from the whole window, its text selectable).
class CareersPage extends StatelessWidget {
  const CareersPage({
    super.key,
    required this.title,
    required this.children,
    this.actions = const [],
    this.header = const [],
  });

  final String title;
  final List<Widget> children;
  final List<Widget> actions;

  /// What opens the page above its title (the board's brand and welcome).
  final List<Widget> header;

  @override
  Widget build(BuildContext context) => DutivaPage(
    appBar: false,
    padding: const EdgeInsets.fromLTRB(Space.lg, Space.lg, Space.lg, Space.xl),
    children: [
      ...header,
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
class CareersScreen extends StatelessWidget {
  const CareersScreen({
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

/// Wellness's soft card: the panel on the page, rounded as Wellness's
/// cards are, a faint edge and a long, low shadow (none under low
/// stimulation, whose theme has no shadow colour).
BoxDecoration softCard(BuildContext context) {
  final t = DutivaTokens.of(context);
  final shadow = Theme.of(context).shadowColor == Colors.transparent ? null : t.shadow;
  return BoxDecoration(
    color: t.panel,
    borderRadius: BorderRadius.circular(WellnessRadii.panel),
    border: Border.all(color: t.line.withValues(alpha: 0.7)),
    boxShadow: [
      if (shadow != null) ...[
        BoxShadow(color: shadow.withValues(alpha: 0.03), offset: const Offset(0, 1), blurRadius: 2),
        BoxShadow(
          color: shadow.withValues(alpha: 0.12),
          offset: const Offset(0, 18),
          blurRadius: 40,
          spreadRadius: -24,
        ),
      ],
    ],
  );
}

/// A card with an optional title.
class CareersCard extends StatelessWidget {
  const CareersCard({super.key, this.title, required this.children, this.trailing});
  final String? title;
  final List<Widget> children;
  final Widget? trailing;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: Space.md),
      child: Container(
        decoration: softCard(context),
        clipBehavior: Clip.antiAlias,
        // Ink from the card's rows draws on the card, not under it.
        child: Material(
          type: MaterialType.transparency,
          child: Padding(
            padding: const EdgeInsets.all(Space.xl),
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
                            child: Text(
                              title!,
                              style: hrDisplay(
                                size: TypeScale.bodyLarge,
                                color: DutivaTokens.of(context).text1,
                              ),
                            ),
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
    this.onKeepLocal,
    this.useServerKey = const ValueKey('use-server-row'),
    this.keepLocalKey = const ValueKey('keep-local-row'),
  });
  final bool pending;
  final String? error;
  final Future<void> Function()? onUseServer;
  final Future<void> Function()? onKeepLocal;
  final Key useServerKey;
  final Key keepLocalKey;

  @override
  Widget build(BuildContext context) {
    final t = DutivaTokens.of(context);
    if (error != null) {
      final conflicted =
          (error == 'sync_conflict' || error == 'key_conflict') &&
          onUseServer != null &&
          onKeepLocal != null;
      if (conflicted) {
        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(context.t(CareersCommon.conflict), style: TextStyle(color: t.neg)),
            Wrap(
              spacing: 8,
              runSpacing: 4,
              children: [
                TextButton(
                  key: useServerKey,
                  onPressed: () async {
                    if (!await confirm(
                      context,
                      CareersCommon.useServerVersion,
                      CareersCommon.useServerVersionBody,
                      CareersCommon.useServerVersion,
                    )) {
                      return;
                    }
                    await onUseServer!();
                  },
                  child: Text(context.t(CareersCommon.useServerVersion)),
                ),
                TextButton(
                  key: keepLocalKey,
                  onPressed: () async {
                    if (!await confirm(
                      context,
                      CareersCommon.keepDeviceVersion,
                      CareersCommon.keepDeviceVersionBody,
                      CareersCommon.keepDeviceVersion,
                    )) {
                      return;
                    }
                    await onKeepLocal!();
                  },
                  child: Text(context.t(CareersCommon.keepDeviceVersion)),
                ),
              ],
            ),
          ],
        );
      }
      final why = CareersRules.codes[error];
      return Text(
        why == null ? context.t(CareersCommon.refused) : context.t(why),
        style: TextStyle(color: t.neg),
      );
    }
    if (!pending) return const SizedBox.shrink();
    return Text(context.t(CareersCommon.pending), style: TextStyle(color: t.text2));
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

/// Asks before a change that cannot be undone; true when confirmed.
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
            child: Text(c.t(CareersCommon.cancel)),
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

/// Comma-separated words, trimmed, blanks dropped.
List<String> words(String text) => [
  for (final s in text.split(','))
    if (s.trim().isNotEmpty) s.trim(),
];
