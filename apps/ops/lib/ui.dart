// Ops's building blocks: a page, a card, quiet words, form helpers, the
// core's refusals in words, the one record form every module uses, and
// native feel (Cupertino on Apple platforms, haptics on choices and
// commits; AGENTS.md rule 8).

import 'dart:convert';

import 'package:dutiva_design/frame.dart';
import 'package:dutiva_design/dutiva_design.dart';
import 'package:dutiva_l10n/dutiva_l10n.dart';
import 'package:dutiva_l10n/ops.dart';
import 'package:flutter/services.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:material_ui/material_ui.dart';
import 'package:share_plus/share_plus.dart';
import 'package:url_launcher/url_launcher.dart';

import 'core_port.dart';
import 'records.dart' show DocumentForm;
import 'workspace.dart';

/// Opens a link outside the app (the member's own mail for a `mailto:`);
/// a test replaces it.
Future<bool> Function(Uri) openLink = launchUrl;

/// Hands files to the platform's share sheet (a download in the browser):
/// each a name, a media type and its text. A test replaces it.
Future<void> Function(List<(String, String, String)> files, String subject) shareFiles =
    (files, subject) => SharePlus.instance.share(
      ShareParams(
        files: [
          for (final (name, mime, text) in files)
            XFile.fromData(utf8.encode(text), mimeType: mime, name: name),
        ],
        fileNameOverrides: [for (final (name, _, _) in files) name],
        subject: subject,
      ),
    );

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
  FailureKind.invalidOps => OpsRules.codes[f.code] ?? OpsCommon.failed,
  FailureKind.rejected when f.code == 'delete_incomplete' => ErasureText.serverFinishing,
  FailureKind.offline => OpsCommon.offline,
  _ => OpsCommon.failed,
};

/// An amount the core gave, in the reader's words; never parsed to a
/// number (AGENTS.md rule 6).
String money(BuildContext context, String? amount, String currency) =>
    amount == null || amount.isEmpty ? '' : formatMoney(amount, currency, french: context.isFrench);

/// A day the core gave (`YYYY-MM-DD` or RFC 3339), in the reader's words.
String day(BuildContext context, String? at) {
  final d = dayPart(at);
  return d == null ? '' : formatDay(d, french: context.isFrench);
}

/// A top-level page: a title, then a reading column (the shared frame:
/// it scrolls from the whole window, its text selectable).
class OpsPage extends StatelessWidget {
  const OpsPage({super.key, required this.title, required this.children, this.actions = const []});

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
class OpsScreen extends StatelessWidget {
  const OpsScreen({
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
class OpsCard extends StatelessWidget {
  const OpsCard({super.key, this.title, required this.children, this.trailing});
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

/// The add button on a card, offered only to a member who writes [kind].
Widget? addButton(
  BuildContext context,
  Workspace w,
  String kind,
  String key,
  Msg tip,
  Widget Function() page,
) => w.writesKind(kind)
    ? IconButton(
        key: ValueKey(key),
        tooltip: context.t(tip),
        icon: const Icon(LucideIcons.plus),
        onPressed: () => open(context, page()),
      )
    : null;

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
        final words = OpsRules.codes[error];
        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              words == null ? context.t(OpsCommon.conflict) : context.t(words),
              style: TextStyle(color: t.neg),
            ),
            Wrap(
              spacing: 8,
              runSpacing: 4,
              children: [
                TextButton(
                  key: useServerKey,
                  onPressed: () async {
                    if (!await confirm(
                      context,
                      title: context.t(OpsCommon.useServerVersion),
                      body: context.t(OpsCommon.useServerVersionBody),
                      action: OpsCommon.useServerVersion,
                      key: 'use-server-confirm',
                    )) {
                      return;
                    }
                    await onUseServer!();
                  },
                  child: Text(context.t(OpsCommon.useServerVersion)),
                ),
                TextButton(
                  key: tryDeviceKey,
                  onPressed: () async {
                    if (!await confirm(
                      context,
                      title: context.t(OpsCommon.tryDeviceChange),
                      body: context.t(OpsCommon.tryDeviceChangeBody),
                      action: OpsCommon.tryDeviceChange,
                      key: 'try-device-confirm',
                    )) {
                      return;
                    }
                    await onTryDevice!();
                  },
                  child: Text(context.t(OpsCommon.tryDeviceChange)),
                ),
              ],
            ),
          ],
        );
      }
      final words = OpsRules.codes[error];
      return Text(
        words == null ? context.t(OpsCommon.refused) : context.t(words),
        style: TextStyle(color: t.neg),
      );
    }
    if (!pending) return const SizedBox.shrink();
    return Text(context.t(OpsCommon.pending), style: TextStyle(color: t.text2));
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
    this.note,
  });
  final String keyName;
  final Msg label;
  final TextEditingController controller;
  final int lines;
  final TextInputType? type;

  /// A line under the field.
  final Msg? note;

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
        helperText: note == null ? null : context.t(note!),
        helperMaxLines: 3,
      ),
    ),
  );
}

/// An amount typed as the person writes it; the core reads it exactly.
class MoneyField extends StatelessWidget {
  const MoneyField(this.keyName, this.label, this.controller, {super.key, this.signed = false});
  final String keyName;
  final Msg label;
  final TextEditingController controller;
  final bool signed;

  @override
  Widget build(BuildContext context) => Field(
    keyName,
    label,
    controller,
    type: TextInputType.numberWithOptions(decimal: true, signed: signed),
  );
}

/// A date picked from the platform's calendar, kept in [controller] as
/// `YYYY-MM-DD` (what the core reads); shown in the person's words.
class DateField extends StatelessWidget {
  const DateField(this.keyName, this.label, this.controller, {super.key, this.note});
  final String keyName;
  final Msg label;
  final TextEditingController controller;
  final Msg? note;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(bottom: Space.md),
    child: ListenableBuilder(
      listenable: controller,
      builder: (context, _) {
        final value = controller.text.trim();
        return InkWell(
          key: ValueKey(keyName),
          onTap: () async {
            final picked = await pickDay(context, initial: value);
            if (picked != null) controller.text = picked;
          },
          borderRadius: BorderRadius.circular(Radii.panel),
          child: InputDecorator(
            decoration: InputDecoration(
              labelText: context.t(label),
              helperText: note == null ? null : context.t(note!),
              helperMaxLines: 3,
              suffixIcon: value.isEmpty
                  ? const Icon(LucideIcons.calendar)
                  : IconButton(
                      key: ValueKey('$keyName-clear'),
                      tooltip: context.t(OpsCommon.clearDate),
                      icon: const Icon(LucideIcons.x),
                      onPressed: controller.clear,
                    ),
            ),
            child: Text(
              value.isEmpty
                  ? context.t(OpsCommon.pickDate)
                  : formatDay(value, french: context.isFrench),
            ),
          ),
        );
      },
    ),
  );
}

/// The platform's calendar; the day chosen as `YYYY-MM-DD`, or null.
Future<String?> pickDay(BuildContext context, {String? initial, String? help}) async {
  final now = DateTime.now();
  final picked = await showAccessibleDatePicker(
    context: context,
    helpText: help,
    initialDate: DateTime.tryParse(initial ?? '') ?? now,
    firstDate: DateTime(now.year - 30),
    lastDate: DateTime(now.year + 30),
  );
  if (picked == null) return null;
  Feel.selection();
  return dayOf(picked);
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
      initialValue: options.containsKey(value) ? value : null,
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

/// A choice among stored records, by what a person calls them.
class RecordChoice extends StatelessWidget {
  const RecordChoice(
    this.keyName,
    this.label,
    this.value,
    this.records,
    this.onChanged, {
    super.key,
    this.required = false,
  });
  final String keyName;
  final Msg label;
  final String? value;
  final List<(String, String)> records;
  final ValueChanged<String?> onChanged;

  /// No "None" offered.
  final bool required;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(bottom: Space.md),
    child: DropdownButtonFormField<String?>(
      key: ValueKey(keyName),
      initialValue: records.any((r) => r.$1 == value) ? value : null,
      isExpanded: true,
      decoration: InputDecoration(labelText: context.t(label)),
      items: [
        if (!required) DropdownMenuItem(value: null, child: Text(context.t(OpsCommon.none))),
        for (final (id, title) in records) DropdownMenuItem(value: id, child: Text(title)),
      ],
      onChanged: onChanged,
    ),
  );
}

/// What a team member goes by: the name they gave, else the address they
/// sign in with, else their role; "You" for the member themself.
String personWords(OpsTeamMember m) => m.displayName.isNotEmpty ? m.displayName : m.email;

/// A team member in a line: "You", or their name (or address) and role.
String memberWords(BuildContext context, Workspace w, String? id) {
  if (id == null) return '';
  if (w.isMe(id)) return context.t(OpsCommon.you);
  final m = w.member(id);
  if (m == null) return context.t(OpsCommon.someone);
  final role = context.t(OpsRoles.names[m.role] ?? OpsCommon.someone);
  final who = personWords(m);
  return who.isEmpty ? role : '$who · $role';
}

/// A choice of team member.
class MemberChoice extends StatelessWidget {
  const MemberChoice(
    this.keyName,
    this.label,
    this.value,
    this.workspace,
    this.onChanged, {
    super.key,
  });
  final String keyName;
  final Msg label;
  final String? value;
  final Workspace workspace;
  final ValueChanged<String?> onChanged;

  @override
  Widget build(BuildContext context) => RecordChoice(keyName, label, value, [
    for (final m in workspace.team) (m.id, memberWords(context, workspace, m.id)),
  ], onChanged);
}

/// A plain list row that opens a record.
class RecordTile extends StatelessWidget {
  const RecordTile({
    super.key,
    required this.title,
    this.subtitle,
    this.pending = false,
    this.error,
    this.leading,
    this.workspace,
    this.kind,
    this.id,
    required this.onTap,
  });
  final String title;
  final String? subtitle;
  final bool pending;
  final String? error;
  final Widget? leading;

  /// The records and row identity, when a server conflict can be resolved here.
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
                    if (await attempt(context, () => w.core.useServerRow(kind, id))) {
                      await w.changed();
                    }
                  },
            onTryDevice: !resolvable
                ? null
                : () async {
                    if (await attempt(context, () => w.core.keepLocalRow(kind, id))) {
                      await w.changed();
                    }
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

/// Tags typed with commas, as the core keeps them.
List<String> tagsOf(TextEditingController c) => [
  for (final t in c.text.split(','))
    if (t.trim().isNotEmpty) t.trim(),
];

/// Asks before an act that cannot be undone; true when confirmed.
Future<bool> confirm(
  BuildContext context, {
  required String title,
  required String body,
  required Msg action,
  String key = 'confirm',
}) async =>
    await showAdaptiveDialog<bool>(
      context: context,
      animationStyle: motionStyle(context),
      builder: (c) => AlertDialog.adaptive(
        title: Text(title),
        content: Text(body),
        actions: [
          TextButton(
            key: ValueKey('$key-cancel'),
            onPressed: () => Navigator.of(c).pop(false),
            child: Text(c.t(OpsCommon.cancel)),
          ),
          TextButton(
            key: ValueKey('$key-confirm'),
            onPressed: () => Navigator.of(c).pop(true),
            child: Text(c.t(action)),
          ),
        ],
      ),
    ) ==
    true;

/// Deletes a record after asking; the screen closes once it is gone, and
/// the core's reason shows in a snackbar.
class DeleteAction extends StatelessWidget {
  const DeleteAction({super.key, required this.workspace, required this.kind, required this.id});
  final Workspace workspace;

  /// The core's kind code (`company`, `filing`, …).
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
        title: Text(c.t(OpsDelete.ask)),
        content: Text(c.t(OpsDelete.body)),
        actions: [
          TextButton(
            key: const ValueKey('delete-cancel'),
            onPressed: () => Navigator.of(c).pop(false),
            child: Text(c.t(OpsCommon.cancel)),
          ),
          TextButton(
            key: const ValueKey('delete-confirm'),
            style: TextButton.styleFrom(foregroundColor: DutivaTokens.of(c).neg),
            onPressed: () => Navigator.of(c).pop(true),
            child: Text(c.t(OpsDelete.action)),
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
      messenger
        ..hideCurrentSnackBar()
        ..showSnackBar(SnackBar(content: Text(words(failureWords(f)))));
    }
  }

  @override
  Widget build(BuildContext context) => IconButton(
    key: const ValueKey('delete'),
    tooltip: context.t(OpsDelete.action),
    icon: const Icon(LucideIcons.trash2),
    onPressed: () => _delete(context),
  );
}

/// A short word in a snackbar; it replaces the one showing, so the
/// newest word is never queued behind an older one.
void say(BuildContext context, Msg m) => ScaffoldMessenger.of(context)
  ..hideCurrentSnackBar()
  ..showSnackBar(SnackBar(content: Text(context.t(m))));

/// Runs an act on the core; its refusal is said in a snackbar. True when
/// it went through.
Future<bool> attempt(BuildContext context, Future<void> Function() act) async {
  final messenger = ScaffoldMessenger.of(context);
  final words = context.t;
  try {
    await act();
    Feel.commit();
    return true;
  } on Failure catch (f) {
    messenger
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(words(failureWords(f)))));
    return false;
  }
}

/// The one record form: its fields, Save (for a member who writes its
/// kind), Delete (for one who deletes it), the core's refusal in words,
/// then what the record offers once it exists: its own acts, asking for an
/// approval, the documents linked to it. A member who only reads sees the
/// fields as they are, with no button to change them.
class OpsForm extends StatefulWidget {
  const OpsForm({
    super.key,
    required this.workspace,
    required this.title,
    required this.kind,
    required this.id,
    required this.save,
    required this.fields,
    this.after = const [],
    this.approvalSubject,
    this.linkType,
    this.locked,
    this.reopen,
    this.allowDelete = true,
  });

  final Workspace workspace;
  final String title;

  /// The core's kind code: reach and deletion go by it.
  final String kind;

  /// The record's id; null for a new one.
  final String? id;

  /// Saves through the core (throwing its [Failure]); the record's id.
  final Future<String> Function() save;
  final List<Widget> fields;

  /// Below Save: the record's own acts and parts.
  final List<Widget> after;

  /// The table an approval of this record names, when it may be asked for.
  final String? approvalSubject;

  /// The table documents link to this record by, when they may.
  final String? linkType;

  /// A final record: read only, with the words that say why.
  final String? locked;

  /// A new record opens again once saved (to add its parts), from its id.
  final Widget Function(String id)? reopen;

  /// Whether the record may be deleted from here. A provisional record can
  /// be read-only even though final records may still be deleted.
  final bool allowDelete;

  @override
  State<OpsForm> createState() => _OpsFormState();
}

class _OpsFormState extends State<OpsForm> {
  Msg? _error;

  Future<void> _save() async {
    final navigator = Navigator.of(context);
    try {
      final id = await widget.save();
      Feel.commit();
      await widget.workspace.changed();
      if (widget.id == null && widget.reopen != null) {
        await navigator.pushReplacement(
          MaterialPageRoute<void>(builder: (_) => widget.reopen!(id)),
        );
      } else {
        navigator.pop();
      }
    } on Failure catch (f) {
      if (mounted) setState(() => _error = failureWords(f));
    }
  }

  @override
  Widget build(BuildContext context) {
    final w = widget.workspace;
    final id = widget.id;
    final writes = w.writesKind(widget.kind) && widget.locked == null;
    return ListenableBuilder(
      listenable: w,
      builder: (context, _) => OpsScreen(
        title: widget.title,
        actions: [
          if (id != null && widget.allowDelete && w.deletesKind(widget.kind))
            DeleteAction(workspace: w, kind: widget.kind, id: id),
        ],
        children: [
          if (widget.locked case final l?) ...[
            Quiet(l),
            const SizedBox(height: Space.md),
          ] else if (!writes) ...[
            Quiet(context.t(OpsCommon.readOnly)),
            const SizedBox(height: Space.md),
          ],
          ExcludeFocus(
            excluding: !writes,
            child: IgnorePointer(
              ignoring: !writes,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: widget.fields,
              ),
            ),
          ),
          if (_error != null) FormError(context.t(_error!)),
          if (writes) ...[
            const SizedBox(height: Space.md),
            FilledButton(
              key: const ValueKey('save'),
              onPressed: _save,
              child: Text(context.t(OpsCommon.save)),
            ),
          ],
          if (id != null) ...[
            const SizedBox(height: Space.lg),
            ...widget.after,
            if (widget.approvalSubject case final s? when w.writes('work'))
              ApprovalButton(workspace: w, subjectType: s, subjectId: id),
            if (widget.linkType case final t? when w.reads('records'))
              LinkedDocuments(workspace: w, entityType: t, entityId: id),
          ],
        ],
      ),
    );
  }
}

/// Asks for an approval of a record, with a note for whoever decides.
class ApprovalButton extends StatelessWidget {
  const ApprovalButton({
    super.key,
    required this.workspace,
    required this.subjectType,
    required this.subjectId,
  });
  final Workspace workspace;
  final String subjectType;
  final String subjectId;

  Future<void> _ask(BuildContext context) async {
    final text = await showAdaptiveDialog<String>(
      context: context,
      animationStyle: motionStyle(context),
      builder: (_) => const _AskDialog(),
    );
    if (text == null || !context.mounted) return;
    final ok = await attempt(
      context,
      () => workspace.core.requestApproval(subjectType, subjectId, text),
    );
    if (ok && context.mounted) {
      say(context, OpsApprovals.asked);
      await workspace.changed();
    }
  }

  @override
  Widget build(BuildContext context) => Align(
    alignment: AlignmentDirectional.centerStart,
    child: TextButton.icon(
      key: const ValueKey('ask-approval'),
      icon: const Icon(LucideIcons.badgeCheck),
      label: Text(context.t(OpsApprovals.ask)),
      onPressed: () => _ask(context),
    ),
  );
}

/// The documents linked to a record (`ops_documents_for`): records
/// surface their documents by link.
class LinkedDocuments extends StatefulWidget {
  const LinkedDocuments({
    super.key,
    required this.workspace,
    required this.entityType,
    required this.entityId,
  });
  final Workspace workspace;
  final String entityType;
  final String entityId;

  @override
  State<LinkedDocuments> createState() => _LinkedDocumentsState();
}

class _LinkedDocumentsState extends State<LinkedDocuments> {
  List<OpsDocument> _docs = const [];

  @override
  void initState() {
    super.initState();
    widget.workspace.addListener(_read);
    _read();
  }

  @override
  void dispose() {
    widget.workspace.removeListener(_read);
    super.dispose();
  }

  Future<void> _read() async {
    final docs = await widget.workspace.core.documentsFor(widget.entityType, widget.entityId);
    if (mounted) setState(() => _docs = docs);
  }

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(top: Space.md),
    child: OpsCard(
      key: const ValueKey('linked-documents'),
      title: context.t(OpsDocuments.documentsHere),
      children: [
        if (_docs.isEmpty) Quiet(context.t(OpsDocuments.noDocumentsHere)),
        for (final d in _docs)
          RecordTile(
            key: ValueKey('linked-${d.id}'),
            title: d.title,
            subtitle: context.t(OpsDocuments.statuses[d.status] ?? OpsDocuments.statuses['draft']!),
            pending: d.pendingSync,
            error: d.syncError,
            workspace: widget.workspace,
            kind: 'document',
            id: d.id,
            onTap: () => open(context, DocumentForm(workspace: widget.workspace, document: d)),
          ),
      ],
    ),
  );
}

/// A lifecycle's moves as pills: the current one marked, each other one
/// offered (the core refuses a move its rules don't allow).
class Moves extends StatelessWidget {
  const Moves({
    super.key,
    required this.keyName,
    required this.label,
    required this.current,
    required this.options,
    required this.onMove,
    this.enabled = true,
  });
  final String keyName;
  final Msg label;
  final String current;
  final Map<String, Msg> options;
  final ValueChanged<String> onMove;
  final bool enabled;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(bottom: Space.md),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Quiet(context.t(label)),
        const SizedBox(height: Space.xs),
        Wrap(
          spacing: Space.sm,
          runSpacing: Space.sm,
          children: [
            for (final MapEntry(:key, :value) in options.entries)
              ChoiceChip(
                key: ValueKey('$keyName-$key'),
                label: Text(context.t(value)),
                selected: key == current,
                onSelected: !enabled || key == current
                    ? null
                    : (_) {
                        Feel.selection();
                        onMove(key);
                      },
              ),
          ],
        ),
      ],
    ),
  );
}

/// A moment from a day field: blank is none (the core's now), the same day
/// as before keeps the time it was, another day is that day (its noon in
/// UTC, as the core reads a bare day).
String? keptInstant(TextEditingController c, String? before) {
  final d = c.text.trim();
  if (d.isEmpty) return null;
  return d == dayPart(before) ? before : d;
}

/// A form whose fields show the organization's records as they change (a
/// commitment's received sum, a workflow's runs) redraws with them.
mixin Redraws<T extends StatefulWidget> on State<T> {
  Workspace get redrawOn;

  @override
  void initState() {
    super.initState();
    redrawOn.addListener(_redraw);
  }

  void _redraw() {
    if (mounted) setState(() {});
  }

  @override
  void dispose() {
    redrawOn.removeListener(_redraw);
    super.dispose();
  }
}

/// Asks for an approval's note; the note, or null when cancelled. The
/// field's controller lives as long as the dialog does.
class _AskDialog extends StatefulWidget {
  const _AskDialog();

  @override
  State<_AskDialog> createState() => _AskDialogState();
}

class _AskDialogState extends State<_AskDialog> {
  final _note = TextEditingController();

  @override
  void dispose() {
    _note.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AlertDialog.adaptive(
    title: Text(context.t(OpsApprovals.ask)),
    content: Material(
      type: MaterialType.transparency,
      child: TextField(
        key: const ValueKey('approval-note'),
        controller: _note,
        minLines: 2,
        maxLines: 5,
        decoration: InputDecoration(labelText: context.t(OpsApprovals.askNote)),
      ),
    ),
    actions: [
      TextButton(
        key: const ValueKey('approval-cancel'),
        onPressed: () => Navigator.of(context).pop(),
        child: Text(context.t(OpsCommon.cancel)),
      ),
      TextButton(
        key: const ValueKey('approval-send'),
        onPressed: () => Navigator.of(context).pop(_note.text),
        child: Text(context.t(OpsApprovals.ask)),
      ),
    ],
  );
}
