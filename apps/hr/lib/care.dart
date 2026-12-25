// Export, help and the Advisor's memory (ADR-0020). The export is the
// core's one JSON document, shared through the platform's share sheet (a
// download in the browser); help is a request to Dutiva with a reference
// back; memory is what the Advisor keeps, confirmed, corrected or forgotten
// by owners and admins (an inferred fact waits for a person; a fact under
// legal hold stays).

import 'dart:convert';
import 'dart:typed_data';

import 'package:dutiva_design/frame.dart';
import 'package:dutiva_design/hr.dart';
import 'package:dutiva_l10n/dutiva_l10n.dart';
import 'package:dutiva_l10n/hr.dart';
import 'package:material_ui/material_ui.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:share_plus/share_plus.dart';

import 'adaptive.dart';
import 'core_port.dart';
import 'records.dart' show ChoiceField, SyncLine, resolveConflict;
import 'screens.dart';
import 'sections.dart';
import 'sign_in.dart' show FormError;
import 'workspace.dart';

Widget _page(BuildContext context, String title, List<Widget> children) =>
    DutivaPage(title: title, padding: const EdgeInsets.all(Space.lg), children: children);

/// Shares a file the way the platform shares one; tests replace it.
typedef ShareFile = Future<void> Function(String name, String text, String subject);

Future<void> shareJson(String name, String text, String subject) => SharePlus.instance.share(
  ShareParams(
    files: [XFile.fromData(utf8.encode(text), mimeType: 'application/json', name: name)],
    fileNameOverrides: [name],
    subject: subject,
  ),
);

/// Shares bytes the way the platform shares a file; tests replace it.
typedef ShareBytes = Future<void> Function(String name, Uint8List bytes, String mime);

Future<void> shareBytes(String name, Uint8List bytes, String mime) => SharePlus.instance.share(
  ShareParams(
    files: [XFile.fromData(bytes, mimeType: mime, name: name)],
    fileNameOverrides: [name],
  ),
);

class ExportScreen extends StatelessWidget {
  const ExportScreen({super.key, required this.workspace, this.share = shareJson});
  final Workspace workspace;
  final ShareFile share;

  @override
  Widget build(BuildContext context) => _page(context, context.t(HrCare.export), [
    Quiet(context.t(HrCare.exportNote)),
    const SizedBox(height: Space.lg),
    FilledButton.icon(
      key: const ValueKey('export-now'),
      onPressed: () async {
        final text = await workspace.core.export();
        final day = DateTime.now().toIso8601String().substring(0, 10);
        Feel.commit();
        if (!context.mounted) return;
        await share('dutiva-hr-$day.json', text, context.t(HrCare.exportSubject));
      },
      icon: const Icon(LucideIcons.download),
      label: Text(context.t(HrCare.exportNow)),
    ),
  ]);
}

const _topics = [
  ('technical', HrCare.topicTechnical),
  ('product_question', HrCare.topicQuestion),
  ('account_access', HrCare.topicAccount),
  ('billing', HrCare.topicBilling),
  ('privacy', HrCare.topicPrivacy),
  ('security', HrCare.topicSecurity),
  ('accessibility', HrCare.topicAccessibility),
  ('complaint', HrCare.topicComplaint),
  ('other', HrCare.topicOther),
];

class HelpScreen extends StatefulWidget {
  const HelpScreen({super.key, required this.workspace});
  final Workspace workspace;

  @override
  State<HelpScreen> createState() => _HelpScreenState();
}

class _HelpScreenState extends State<HelpScreen> {
  final _subject = TextEditingController();
  final _details = TextEditingController();
  String _topic = 'technical';
  Msg? _error;
  String? _reference;

  @override
  void dispose() {
    _subject.dispose();
    _details.dispose();
    super.dispose();
  }

  Future<void> _send() async {
    try {
      final t = await widget.workspace.core.supportRequest(
        _topic,
        _subject.text,
        _details.text,
        context.isFrench ? 'fr' : 'en',
      );
      Feel.commit();
      setState(() {
        _reference = t.reference;
        _error = null;
      });
    } on Failure catch (f) {
      setState(
        () => _error = switch (f) {
          Failure(kind: FailureKind.offline) => HrCare.helpNeedsNetwork,
          Failure(kind: FailureKind.invalidHr) => ruleMessage(f),
          _ => HrAccess.serverError,
        },
      );
    }
  }

  @override
  Widget build(BuildContext context) => _page(context, context.t(HrCare.help), [
    Quiet(context.t(HrCare.helpNote)),
    const SizedBox(height: Space.md),
    if (_reference case final r?)
      HrCard(
        children: [
          Text(context.tf(HrCare.helpSent, {'ref': r}), key: const ValueKey('help-sent')),
        ],
      )
    else ...[
      ChoiceField(
        label: HrCare.topic,
        value: _topic,
        options: [for (final (code, _) in _topics) code],
        name: (v) => _topics.firstWhere((x) => x.$1 == v).$2,
        onChanged: (v) => setState(() => _topic = v!),
      ),
      const SizedBox(height: Space.md),
      TextField(
        key: const ValueKey('help-subject'),
        controller: _subject,
        decoration: InputDecoration(labelText: context.t(HrCare.subject)),
      ),
      const SizedBox(height: Space.md),
      TextField(
        key: const ValueKey('help-details'),
        controller: _details,
        minLines: 4,
        maxLines: 12,
        decoration: InputDecoration(labelText: context.t(HrCare.details)),
      ),
      if (_error != null) FormError(context.t(_error!)),
      const SizedBox(height: Space.md),
      FilledButton(
        key: const ValueKey('help-send'),
        onPressed: _send,
        child: Text(context.t(HrCare.sendHelp)),
      ),
    ],
  ]);
}

class MemoryScreen extends StatefulWidget {
  const MemoryScreen({super.key, required this.workspace, this.scope, this.entityId});
  final Workspace workspace;
  final String? scope;
  final String? entityId;

  @override
  State<MemoryScreen> createState() => _MemoryScreenState();
}

class _MemoryScreenState extends State<MemoryScreen> {
  List<HrMemoryFact> _facts = const [];
  Msg? _error;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _load();
  }

  Future<void> _load() async {
    final f = await widget.workspace.core.memoryFacts(
      widget.scope,
      widget.entityId,
      context.isFrench ? 'fr' : 'en',
    );
    if (mounted) setState(() => _facts = f);
  }

  Future<void> _resolveRow(HrMemoryFact f, bool useServer) async {
    await resolveConflict(context, widget.workspace, 'memory_fact', f.id, useServer: useServer);
    await _load();
  }

  Future<void> _do(Future<void> Function() change) async {
    try {
      await change();
      Feel.commit();
      widget.workspace.changed();
      setState(() => _error = null);
    } on Failure catch (f) {
      setState(() => _error = f.code == 'legal_hold' ? HrCare.held : ruleMessage(f));
    }
    await _load();
  }

  Future<void> _correct(HrMemoryFact f) async {
    final c = TextEditingController(text: f.statement);
    final words = await showDialog<String>(
      context: context,
      animationStyle: motionStyle(context),
      builder: (context) => AlertDialog.adaptive(
        title: Text(context.t(HrCare.correctTitle)),
        content: Material(
          color: Colors.transparent,
          child: TextField(
            key: const ValueKey('memory-words'),
            controller: c,
            minLines: 2,
            maxLines: 6,
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(),
            child: Text(context.t(HrAccess.cancel)),
          ),
          TextButton(
            key: const ValueKey('memory-save'),
            onPressed: () => Navigator.of(context).pop(c.text),
            child: Text(context.t(HrAccess.save)),
          ),
        ],
      ),
    );
    c.dispose();
    if (words != null) await _do(() => widget.workspace.core.correctMemory(f.id, words));
  }

  @override
  Widget build(BuildContext context) {
    final t = DutivaTokens.of(context);
    final writes = widget.workspace.writes;
    return _page(context, context.t(HrCare.memory), [
      Quiet(context.t(HrCare.memoryNote)),
      if (_error != null) FormError(context.t(_error!)),
      const SizedBox(height: Space.md),
      if (_facts.isEmpty)
        HrCard(children: [Quiet(context.t(HrCare.memoryEmpty))])
      else
        Builder(
          builder: (context) {
            Widget card(f) => HrCard(
              care: !f.confirmed,
              children: [
                Text(f.statement, key: ValueKey('fact-${f.id}')),
                const SizedBox(height: Space.xs),
                Text(
                  [
                    context.t(f.confirmed ? HrCare.confirmed : HrCare.inferred),
                    if (f.sensitive) context.t(HrCare.sensitive),
                    if (f.learnedAt != null) f.learnedAt!.substring(0, 10),
                  ].join(' · '),
                  style: TextStyle(color: f.confirmed ? t.text2 : t.warn),
                ),
                if (f.legalHoldSince != null) Quiet(context.t(HrCare.held)),
                SyncLine(
                  pending: f.pendingSync,
                  error: f.syncError,
                  workspace: widget.workspace,
                  kind: 'memory_fact',
                  id: f.id,
                  onUseServer: () => _resolveRow(f, true),
                  onTryDevice: () => _resolveRow(f, false),
                ),
                if (writes)
                  Wrap(
                    spacing: Space.sm,
                    children: [
                      if (!f.confirmed)
                        FilledButton(
                          key: ValueKey('confirm-${f.id}'),
                          onPressed: () => _do(() => widget.workspace.core.confirmMemory(f.id)),
                          child: Text(context.t(HrCare.confirm)),
                        ),
                      TextButton(
                        key: ValueKey('correct-${f.id}'),
                        onPressed: () => _correct(f),
                        child: Text(context.t(HrCare.correct)),
                      ),
                      if (f.legalHoldSince == null)
                        TextButton.icon(
                          key: ValueKey('forget-${f.id}'),
                          onPressed: () => _do(() => widget.workspace.core.forgetMemory(f.id)),
                          icon: const Icon(LucideIcons.eraser),
                          label: Text(context.t(HrCare.forget)),
                        ),
                    ],
                  ),
              ],
            );
            final inferred = [
              for (final f in _facts)
                if (!f.confirmed) f,
            ];
            final confirmed = [
              for (final f in _facts)
                if (f.confirmed) f,
            ];
            Widget capped(List facts, String key) => CappedList(
              count: facts.length,
              cap: 3,
              toggleKey: key,
              row: (i) => card(facts[i]),
              showAllLabel: () => context.tf(HrCommon.showAll, {'n': '${facts.length}'}),
              showFewerLabel: context.t(HrCommon.showFewer),
            );
            return Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                if (inferred.isNotEmpty)
                  Disclosure(
                    title: context.t(HrCommon.needsYou),
                    count: inferred.length,
                    toggleKey: 'memory-inferred',
                    open: true,
                    child: capped(inferred, 'memory-inferred-cap'),
                  ),
                if (confirmed.isNotEmpty)
                  Disclosure(
                    title: context.t(HrCare.confirmed),
                    count: confirmed.length,
                    toggleKey: 'memory-confirmed',
                    child: capped(confirmed, 'memory-confirmed-cap'),
                  ),
              ],
            );
          },
        ),
    ]);
  }
}
