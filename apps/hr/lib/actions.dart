// The Advisor's proposed actions (ADR-0020, decision 7): one card per
// action the server proposed with a reply. The member reads what it would
// do and its details, then confirms or declines; nothing runs before that.
// A write runs only through its server-issued proposal: the server rereads
// authority, consumes the proposal once and writes under the member's RLS.
// A card is never kept: a reopened conversation has none.

import 'dart:convert';

import 'package:dutiva_design/hr.dart';
import 'package:dutiva_l10n/dutiva_l10n.dart';
import 'package:dutiva_l10n/hr.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:material_ui/material_ui.dart';

import 'adaptive.dart';
import 'core_port.dart';
import 'documents.dart' show docStatusName;
import 'screens.dart';

/// The member's day, as the core takes it.
String todayIso([DateTime? now]) {
  final d = now ?? DateTime.now();
  String two(int n) => n.toString().padLeft(2, '0');
  return '${d.year}-${two(d.month)}-${two(d.day)}';
}

/// The words for a refused action, by the core's code and the tool.
Msg actionFailure(String tool, Failure f) => switch (f) {
  Failure(kind: FailureKind.offline) => HrActions.offline,
  Failure(code: 'not_allowed' || 'org_ceiling' || 'not_yours') => HrActions.forbidden,
  Failure(code: 'unknown_tool') => HrActions.unknownTool,
  Failure(code: 'bad_param' || 'bad_date') => HrActions.badParam,
  Failure(code: 'bad_email') => HrActions.badEmail,
  Failure(code: 'already_sent') => HrActions.alreadySent,
  Failure(
    code: 'server_proposal_required' ||
        'replayed' ||
        'not_pending' ||
        'stale_authority' ||
        'payload_mismatch' ||
        'authority_unavailable',
  ) =>
    HrActions.staleProposal,
  Failure(code: 'bad_status') =>
    tool == 'documents.approve' ? HrActions.approveNotAllowed : HrActions.needsApproved,
  Failure(code: 'not_found') => switch (tool.split('.').first) {
    'tasks' => HrActions.taskNotFound,
    'communications' => HrActions.messageNotFound,
    _ => HrActions.docNotFound,
  },
  _ => HrActions.failed,
};

/// What an action did, in the member's language: one line, then the
/// records a read found.
List<String> actionOutcome(BuildContext context, String tool, HrActionOutcome o) {
  String one(Msg m, [Map<String, String> v = const {}]) => context.tf(m, v);
  final first = o.items.isEmpty ? '' : o.items.first.title;
  String messageStatus(String? s) =>
      s == null ? '' : context.t(HrFields.label('communication.status.$s'));
  final already = o.status == 'already';
  if (o.status == 'none') {
    return [
      context.t(switch (tool) {
        'tasks.list' => HrActions.tasksNone,
        'communications.list' => HrActions.messagesNone,
        'documents.templates' => HrActions.templatesNone,
        'documents.pending_signatures' => HrActions.signingNone,
        _ => HrActions.docsNone,
      }),
    ];
  }
  switch (tool) {
    case 'tasks.create':
      return [
        one(HrActions.taskCreated, {'x': first}),
      ];
    case 'tasks.complete':
      return [
        one(already ? HrActions.taskAlready : HrActions.taskDone, {'x': first}),
      ];
    case 'communications.log':
      return [
        one(HrActions.logged, {'x': first, 's': messageStatus(o.items.first.detail)}),
      ];
    case 'communications.mark_sent':
      return [
        one(already ? HrActions.sentAlready : HrActions.markedSent, {'x': first}),
      ];
    case 'documents.approve':
      return [
        one(already ? HrActions.approvedAlready : HrActions.approved, {'x': first}),
      ];
    case 'documents.send_for_signature':
      return [
        one(HrActions.sentForSignature, {'x': first, 'y': o.items.first.detail ?? ''}),
      ];
  }
  final n = o.count;
  final head = switch (tool) {
    'tasks.list' => plural(n, HrActions.tasksFound, HrActions.tasksFoundOther),
    'communications.list' => plural(n, HrActions.messagesFound, HrActions.messagesFoundOther),
    'documents.templates' => plural(n, HrActions.templatesFound, HrActions.templatesFoundOther),
    'documents.pending_signatures' => HrActions.signingFound,
    _ => plural(n, HrActions.docsFound, HrActions.docsFoundOther),
  };
  String detail(String d) => switch (tool) {
    'communications.list' => messageStatus(d),
    'documents.list' => context.t(docStatusName(d)),
    _ => d,
  };
  final extra = n - o.items.length;
  return [
    one(head, {'n': '$n'}),
    for (final i in o.items) i.detail == null ? i.title : '${i.title} (${detail(i.detail!)})',
    if (extra > 0) one(plural(extra, HrActions.more, HrActions.moreOther), {'n': '$extra'}),
  ];
}

enum _State { idle, working, done, declined }

/// One proposed action, to confirm or decline.
class ActionCard extends StatefulWidget {
  const ActionCard({super.key, required this.core, required this.action});
  final CorePort core;
  final HrProposedAction action;

  @override
  State<ActionCard> createState() => _ActionCardState();
}

class _ActionCardState extends State<ActionCard> {
  _State _state = _State.idle;
  List<String> _said = const [];
  bool _refused = false;

  Future<void> _run() async {
    final a = widget.action;
    final lang = context.isFrench ? 'fr' : 'en';
    setState(() => _state = _State.working);
    try {
      final o = await widget.core.runAction(a.tool, a.params, lang, todayIso());
      if (!mounted) return;
      Feel.commit();
      setState(() {
        _said = actionOutcome(context, a.tool, o);
        _refused = false;
        _state = _State.done;
      });
    } on Failure catch (f) {
      if (!mounted) return;
      setState(() {
        _said = [context.t(actionFailure(a.tool, f))];
        _refused = true;
        _state = _State.done;
      });
    }
  }

  /// The details as the server sent them, a line each.
  List<(String, String)> get _details {
    try {
      final m = jsonDecode(widget.action.params);
      if (m is! Map<String, dynamic>) return const [];
      return [
        for (final e in m.entries)
          if (e.value != null && !e.key.startsWith('__server')) (e.key, '${e.value}'),
      ];
    } on FormatException {
      return const [];
    }
  }

  @override
  Widget build(BuildContext context) {
    final t = DutivaTokens.of(context);
    final a = widget.action;
    if (_state == _State.declined) {
      return Padding(
        padding: const EdgeInsets.only(bottom: Space.sm),
        child: Row(
          children: [
            Icon(LucideIcons.circleSlash, size: 16, color: t.text3),
            const SizedBox(width: Space.xs),
            Expanded(child: Quiet(context.t(HrActions.declined))),
          ],
        ),
      );
    }
    final working = _state == _State.working;
    return Container(
      key: ValueKey('action-${a.tool}'),
      margin: const EdgeInsets.only(bottom: Space.sm),
      padding: const EdgeInsets.all(Space.md),
      constraints: const BoxConstraints(maxWidth: 560),
      decoration: BoxDecoration(
        color: t.panel,
        borderRadius: BorderRadius.circular(Radii.panel),
        border: Border.all(color: t.line),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(LucideIcons.zap, size: 16, color: t.text2),
              const SizedBox(width: Space.xs),
              Expanded(
                child: Text(
                  context.t(HrActions.eyebrow),
                  style: TextStyle(color: t.text2, fontWeight: FontWeight.w600),
                ),
              ),
              Flexible(
                child: Chip(
                  label: Text(
                    context.t(a.writes ? HrActions.tierWrite : HrActions.tierRead),
                    overflow: TextOverflow.ellipsis,
                  ),
                  visualDensity: VisualDensity.compact,
                ),
              ),
            ],
          ),
          const SizedBox(height: Space.xs),
          Text(context.t(HrActions.label(a.tool)), style: Theme.of(context).textTheme.titleSmall),
          if (a.summary.isNotEmpty) ...[const SizedBox(height: Space.xs), Text(a.summary)],
          for (final (k, v) in _details)
            Padding(
              padding: const EdgeInsets.only(top: Space.xs),
              child: Text('$k: $v', style: TextStyle(color: t.text2)),
            ),
          const SizedBox(height: Space.sm),
          if (_state == _State.done)
            Semantics(
              liveRegion: true,
              child: Row(
                key: const ValueKey('action-outcome'),
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Icon(
                    _refused ? LucideIcons.circleAlert : LucideIcons.circleCheck,
                    size: 16,
                    color: _refused ? t.warn : t.pos,
                  ),
                  const SizedBox(width: Space.xs),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [for (final s in _said) SelectableText(s)],
                    ),
                  ),
                ],
              ),
            )
          else if (!a.allowed)
            Row(
              children: [
                Expanded(
                  child: Text(context.t(HrActions.forbidden), style: TextStyle(color: t.warn)),
                ),
                TextButton(
                  key: const ValueKey('action-decline'),
                  onPressed: () => setState(() => _state = _State.declined),
                  child: Text(context.t(HrActions.decline)),
                ),
              ],
            )
          else
            Wrap(
              spacing: Space.sm,
              runSpacing: Space.sm,
              children: [
                FilledButton(
                  key: const ValueKey('action-confirm'),
                  onPressed: working ? null : _run,
                  child: Text(
                    context.t(
                      working ? HrActions.working : (a.writes ? HrActions.confirm : HrActions.run),
                    ),
                  ),
                ),
                OutlinedButton(
                  key: const ValueKey('action-decline'),
                  onPressed: working ? null : () => setState(() => _state = _State.declined),
                  child: Text(context.t(HrActions.decline)),
                ),
              ],
            ),
        ],
      ),
    );
  }
}
