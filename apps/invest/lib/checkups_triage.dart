// Check-ups' holdings triage (the web's D42 structure, adapted to the
// native shell): one clear next step, state cards that are both overview
// and filters, fixed collapsible groups, search, compact rows and
// progressive disclosure. The core still owns every status; this file only
// arranges what it returns.

import 'package:dutiva_bridge/invest.dart';
import 'package:dutiva_design/dutiva_design.dart';
import 'package:dutiva_l10n/dutiva_l10n.dart';
import 'package:dutiva_l10n/invest.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:material_ui/material_ui.dart';

import 'book.dart';
import 'settings.dart';
import 'status_chip.dart';
import 'thesis_text.dart';

enum _Bucket { needs, waiting, ontrack }

enum _View { all, needs, waiting, ontrack }

class _Row {
  const _Row({
    required this.checkup,
    required this.bucket,
    required this.waiting,
    required this.action,
    required this.rank,
  });

  final Checkup checkup;
  final _Bucket bucket;
  final int waiting;
  final Msg action;
  final int rank;
}

/// The triage list. [detail] is supplied by the screen so the detailed
/// card can keep owning writes, history, headlines and forms.
class CheckupsTriage extends StatefulWidget {
  const CheckupsTriage({super.key, required this.book, required this.view, required this.detail});

  final Book book;
  final Checkups view;
  final Widget Function(Checkup checkup) detail;

  @override
  State<CheckupsTriage> createState() => _CheckupsTriageState();
}

class _CheckupsTriageState extends State<CheckupsTriage> {
  final _search = TextEditingController();
  _View _view = _View.all;
  bool _showAllNeeds = false;
  String? _expanded;
  final Map<_Bucket, bool> _open = {
    _Bucket.needs: true,
    _Bucket.waiting: false,
    _Bucket.ontrack: false,
  };

  @override
  void didUpdateWidget(covariant CheckupsTriage oldWidget) {
    super.didUpdateWidget(oldWidget);
    final before = oldWidget.view.checkups.map((c) => c.id).toSet();
    final added = widget.view.checkups.where((c) => !before.contains(c.id)).firstOrNull;
    if (added != null) {
      _expanded = added.id;
      _open[_Bucket.waiting] = true;
      _open[_Bucket.needs] = true;
    }
  }

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  Holding? _holdingFor(Checkup c) => widget.book.portfolio?.holdings
      .where((h) => h.symbol == c.symbol && h.assetClass == c.assetClass)
      .firstOrNull;

  double _weight(Checkup c) => double.tryParse(_holdingFor(c)?.sharePct ?? '') ?? -1;

  String _name(Checkup c) => _holdingFor(c)?.name ?? c.symbol;

  bool _attention(String status) => status == 'broken' || status == 'drifting';

  int _rank(Checkup c, int waiting) {
    if (c.shown == 'broken') return 0;
    if (c.shown == 'drifting') return 1;
    if (c.shown == 'not_ready') return 2;
    if (c.shown == 'awaiting' || waiting > 0) return 3;
    return 4;
  }

  List<_Row> _rows() {
    final rows = [
      for (final c in widget.view.checkups)
        () {
          final waiting = c.checks.where((k) => k.due).length;
          final holderTask = c.shown == 'not_ready' || c.shown == 'awaiting' || waiting > 0;
          final bucket = _attention(c.shown) || holderTask
              ? _Bucket.needs
              : c.shown == 'unscanned'
              ? _Bucket.waiting
              : _Bucket.ontrack;
          final action = _attention(c.shown)
              ? InvestCheckups.reviewRow
              : c.shown == 'not_ready'
              ? InvestCheckups.finishRow
              : c.shown == 'awaiting' || waiting > 0
              ? InvestCheckups.answerRow
              : InvestCheckups.openRow;
          return _Row(
            checkup: c,
            bucket: bucket,
            waiting: waiting,
            action: action,
            rank: _rank(c, waiting),
          );
        }(),
    ];
    rows.sort((a, b) {
      final rank = a.rank.compareTo(b.rank);
      if (rank != 0) return rank;
      return _weight(b.checkup).compareTo(_weight(a.checkup));
    });
    return rows;
  }

  String _detailText(BuildContext context, Checkup c) {
    final h = _holdingFor(c);
    if (h == null) return context.t(InvestCheckups.notHeldWatch);
    final parts = <String>[
      if (h.sharePct case final share?) formatPct(share, french: context.isFrench),
      if (h.gainChange case final gain?)
        '${gain.direction == 'up' ? '+' : '−'}${formatPct(gain.pct, french: context.isFrench)}',
    ];
    return parts.isEmpty ? '—' : parts.join(' · ');
  }

  String _searchText(BuildContext context, _Row row) {
    final c = row.checkup;
    final role = InvestCheckups.intent[c.intent];
    return [
      _name(c),
      c.symbol,
      if (role != null) context.t(role),
      if (row.bucket == _Bucket.needs) checkupTriageReason(context, c),
    ].join(' ').toLowerCase();
  }

  bool _matches(BuildContext context, _Row row) {
    if (_view != _View.all && row.bucket.name != _view.name) return false;
    final needle = _search.text.trim().toLowerCase();
    return needle.isEmpty || _searchText(context, row).contains(needle);
  }

  String _count(BuildContext context, int n) => context.tf(
    n == 1 ? InvestCheckups.positionsCountOne : InvestCheckups.positionsCount,
    {'n': '$n'},
  );

  IconData _icon(String status) => switch (status) {
    'healthy' => LucideIcons.check,
    'drifting' => LucideIcons.triangleAlert,
    'broken' => LucideIcons.circleX,
    'not_ready' => LucideIcons.listTodo,
    'awaiting' => LucideIcons.messageCircleQuestion,
    _ => LucideIcons.circleDashed,
  };

  Widget _statusIcon(BuildContext context, String status) {
    final t = DutivaTokens.of(context);
    final color = switch (status) {
      'healthy' => t.pos,
      'drifting' => t.warn,
      'broken' => t.neg,
      _ => t.text3,
    };
    return Container(
      width: 30,
      height: 30,
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.12),
        borderRadius: BorderRadius.circular(Radii.control),
      ),
      child: Icon(_icon(status), size: 16, color: color),
    );
  }

  Widget _summary(BuildContext context, List<_Row> rows) {
    final t = DutivaTokens.of(context);
    final needs = rows.where((r) => r.bucket == _Bucket.needs).toList();
    final waiting = rows.where((r) => r.bucket == _Bucket.waiting).length;
    final ontrack = rows.where((r) => r.bucket == _Bucket.ontrack).length;
    final first = needs.firstOrNull;
    final versions = widget.view.checkups.map((c) => c.lastEvaluatedAt).whereType<String>().toList()
      ..sort();
    final latest = versions.lastOrNull;
    final when = latest == null
        ? null
        : formatDay(
            latest.length >= 10 ? latest.substring(0, 10) : latest,
            french: context.isFrench,
          );
    final cards = [
      (key: _View.all, label: InvestCheckups.allPositions, count: rows.length),
      (key: _View.needs, label: InvestCheckups.needsYou, count: needs.length),
      (key: _View.waiting, label: InvestCheckups.waitingOnApp, count: waiting),
      (key: _View.ontrack, label: InvestCheckups.onTrackCard, count: ontrack),
    ];
    return Card(
      key: const ValueKey('checkups-triage-summary'),
      child: Padding(
        padding: const EdgeInsets.all(Space.lg),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Wrap(
              spacing: Space.lg,
              runSpacing: Space.sm,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 620),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        first == null
                            ? context.t(InvestCheckups.nothingNeedsYou)
                            : context.tf(InvestCheckups.startWith, {'name': _name(first.checkup)}),
                        key: const ValueKey('checkups-next-step'),
                        style: const TextStyle(
                          fontSize: TypeScale.title,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      const SizedBox(height: Space.xs),
                      Text(
                        needs.isEmpty
                            ? context.t(InvestCheckups.sumNothingNeeds)
                            : context.tf(
                                needs.length == 1
                                    ? InvestCheckups.positionsNeedYouOne
                                    : InvestCheckups.positionsNeedYou,
                                {'n': '${needs.length}'},
                              ),
                        style: TextStyle(color: t.text2),
                      ),
                    ],
                  ),
                ),
                Text(
                  when == null
                      ? context.t(InvestCheckups.asOfNever)
                      : context.tf(InvestCheckups.asOf, {'when': when}),
                  style: TextStyle(color: t.text3, fontSize: TypeScale.bodySmall),
                ),
              ],
            ),
            const SizedBox(height: Space.lg),
            LayoutBuilder(
              builder: (context, box) {
                final two = box.maxWidth < 620;
                final width = (box.maxWidth - (two ? Space.sm : Space.sm * 3)) / (two ? 2 : 4);
                return Wrap(
                  spacing: Space.sm,
                  runSpacing: Space.sm,
                  children: [
                    for (final card in cards)
                      SizedBox(
                        width: width,
                        height: 72,
                        child: _StateCard(
                          key: ValueKey('checkups-filter-${card.key.name}'),
                          label: context.t(card.label),
                          count: card.count,
                          selected: _view == card.key,
                          onTap: () => setState(() => _view = card.key),
                        ),
                      ),
                  ],
                );
              },
            ),
          ],
        ),
      ),
    );
  }

  Widget _controls(BuildContext context, int shown, int total) {
    final t = DutivaTokens.of(context);
    final prefs = PrefsScope.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        TextField(
          key: const ValueKey('checkups-search'),
          controller: _search,
          onChanged: (_) => setState(() {}),
          decoration: InputDecoration(
            hintText: context.t(InvestCheckups.searchPositions),
            prefixIcon: const Icon(LucideIcons.search, size: 18),
            suffixIcon: _search.text.isEmpty
                ? null
                : IconButton(
                    tooltip: context.t(InvestCommon.cancel),
                    icon: const Icon(LucideIcons.x, size: 16),
                    onPressed: () => setState(_search.clear),
                  ),
          ),
        ),
        const SizedBox(height: Space.xs),
        Wrap(
          alignment: WrapAlignment.spaceBetween,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            Text(
              shown == total
                  ? context.tf(InvestCheckups.positionsMatchAll, {'n': '$total'})
                  : context.tf(InvestCheckups.positionsMatch, {
                      'shown': '$shown',
                      'total': '$total',
                    }),
              key: const ValueKey('checkups-match-count'),
              style: TextStyle(color: t.text3, fontSize: TypeScale.bodySmall),
            ),
            TextButton(
              key: const ValueKey('checkups-compact-toggle'),
              onPressed: () => prefs.setCheckupsCompact(!prefs.checkupsCompact),
              child: Text(
                context.t(
                  prefs.checkupsCompact
                      ? InvestCheckups.useComfortableRows
                      : InvestCheckups.useCompactRows,
                ),
              ),
            ),
          ],
        ),
      ],
    );
  }

  Widget _group(
    BuildContext context,
    _Bucket bucket,
    Msg title,
    Msg desc,
    List<_Row> rows,
    bool compact,
  ) {
    final t = DutivaTokens.of(context);
    final matching = rows.where((r) => _matches(context, r)).toList();
    final filtering = _view != _View.all || _search.text.trim().isNotEmpty;
    final cap = bucket == _Bucket.needs && !filtering && !_showAllNeeds ? 3 : matching.length;
    final shown = matching.take(cap).toList();
    final hidden = matching.length - shown.length;
    final open = filtering ? matching.isNotEmpty : _open[bucket]!;
    final preview = rows.take(3).map((r) => _name(r.checkup)).join(', ');
    final status = bucket == _Bucket.ontrack
        ? 'healthy'
        : bucket == _Bucket.waiting
        ? 'unscanned'
        : 'drifting';
    return Card(
      key: ValueKey('checkups-group-${bucket.name}'),
      clipBehavior: Clip.antiAlias,
      child: Column(
        children: [
          InkWell(
            key: ValueKey('checkups-group-toggle-${bucket.name}'),
            onTap: () => setState(() => _open[bucket] = !open),
            child: Padding(
              padding: const EdgeInsets.all(Space.md),
              child: Row(
                children: [
                  _statusIcon(context, status),
                  const SizedBox(width: Space.md),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          context.t(title),
                          style: const TextStyle(
                            fontSize: TypeScale.body,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                        Text(
                          context.t(desc),
                          style: TextStyle(color: t.text3, fontSize: TypeScale.bodySmall),
                        ),
                        if (!open && !filtering && preview.isNotEmpty)
                          Text(
                            rows.length > 3 ? '$preview +${rows.length - 3}' : preview,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(color: t.text2, fontSize: TypeScale.bodySmall),
                          ),
                      ],
                    ),
                  ),
                  const SizedBox(width: Space.sm),
                  Text(
                    _count(context, matching.length),
                    style: dataStyle(size: TypeScale.bodySmall, color: t.text2),
                  ),
                  const SizedBox(width: Space.sm),
                  Icon(
                    open ? LucideIcons.chevronDown : LucideIcons.chevronRight,
                    size: 18,
                    color: t.text3,
                  ),
                ],
              ),
            ),
          ),
          if (open) ...[
            Divider(height: 1, color: t.line),
            if (MediaQuery.sizeOf(context).width >= wideBreakpoint)
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: Space.md, vertical: Space.xs),
                child: Row(
                  children: [
                    SizedBox(width: 30 + Space.md),
                    Expanded(
                      flex: 3,
                      child: Text(
                        context.t(InvestCheckups.positionCol).toUpperCase(),
                        style: TextStyle(
                          color: t.text3,
                          fontSize: TypeScale.label,
                          letterSpacing: 0.4,
                        ),
                      ),
                    ),
                    const SizedBox(width: Space.md),
                    Expanded(
                      flex: 2,
                      child: Text(
                        context.t(InvestCheckups.shareSinceCol).toUpperCase(),
                        style: TextStyle(
                          color: t.text3,
                          fontSize: TypeScale.label,
                          letterSpacing: 0.4,
                        ),
                      ),
                    ),
                    const SizedBox(width: Space.md),
                    Expanded(
                      flex: 4,
                      child: Text(
                        context
                            .t(
                              bucket == _Bucket.needs
                                  ? InvestCheckups.checkupCol
                                  : InvestCheckups.roleCol,
                            )
                            .toUpperCase(),
                        style: TextStyle(
                          color: t.text3,
                          fontSize: TypeScale.label,
                          letterSpacing: 0.4,
                        ),
                      ),
                    ),
                    const SizedBox(width: Space.md),
                    SizedBox(
                      width: 72,
                      child: Align(
                        alignment: Alignment.centerRight,
                        child: Text(
                          context.t(InvestCheckups.nextStepCol).toUpperCase(),
                          style: TextStyle(
                            color: t.text3,
                            fontSize: TypeScale.label,
                            letterSpacing: 0.4,
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            if (matching.isEmpty)
              Padding(
                padding: const EdgeInsets.all(Space.lg),
                child: Align(
                  alignment: AlignmentDirectional.centerStart,
                  child: Text(
                    context.t(InvestCheckups.noPositionsHere),
                    style: TextStyle(color: t.text3),
                  ),
                ),
              )
            else
              for (var i = 0; i < shown.length; i++) ...[
                if (i > 0) Divider(height: 1, color: t.line),
                _triageRow(context, shown[i], compact),
              ],
            if (hidden > 0) ...[
              Divider(height: 1, color: t.line),
              TextButton(
                key: const ValueKey('checkups-show-more-needs'),
                onPressed: () => setState(() => _showAllNeeds = true),
                child: Text(
                  hidden == 1
                      ? context.t(InvestCheckups.showOneMoreNeed)
                      : context.tf(InvestCheckups.showMoreNeeds, {'n': '$hidden'}),
                ),
              ),
            ] else if (bucket == _Bucket.needs &&
                !filtering &&
                _showAllNeeds &&
                matching.length > 3) ...[
              Divider(height: 1, color: t.line),
              TextButton(
                key: const ValueKey('checkups-show-fewer-needs'),
                onPressed: () => setState(() => _showAllNeeds = false),
                child: Text(context.t(InvestCheckups.showFewerPositions)),
              ),
            ],
          ],
        ],
      ),
    );
  }

  Widget _triageRow(BuildContext context, _Row row, bool compact) {
    final t = DutivaTokens.of(context);
    final c = row.checkup;
    final expanded = _expanded == c.id;
    final role = InvestCheckups.intent[c.intent];
    final reason = row.bucket == _Bucket.needs
        ? checkupTriageReason(context, c)
        : role == null
        ? ''
        : context.t(role);
    final detail = _detailText(context, c);
    final name = _name(c);
    final wide = MediaQuery.sizeOf(context).width >= wideBreakpoint;

    final title = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          name,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: const TextStyle(fontWeight: FontWeight.w600),
        ),
        Text(
          c.symbol,
          style: dataStyle(size: TypeScale.bodySmall, color: t.text3),
        ),
      ],
    );
    final numbers = Text(
      detail,
      maxLines: 1,
      overflow: TextOverflow.ellipsis,
      style: dataStyle(size: TypeScale.bodySmall, color: t.text2),
    );
    final state = Wrap(
      spacing: Space.xs,
      runSpacing: 2,
      crossAxisAlignment: WrapCrossAlignment.center,
      children: [
        if (row.bucket == _Bucket.needs) StatusChip(c.shown),
        Text(
          reason,
          maxLines: compact ? 1 : 2,
          overflow: TextOverflow.ellipsis,
          style: TextStyle(color: t.text2, fontSize: TypeScale.bodySmall),
        ),
      ],
    );
    final action = Text(
      context.t(row.action),
      style: TextStyle(color: t.signal, fontWeight: FontWeight.w600),
    );

    return Column(
      children: [
        Ink(
          color: expanded ? t.signalSoft : null,
          child: InkWell(
            key: ValueKey('checkup-row-${c.id}'),
            onTap: () => setState(() => _expanded = expanded ? null : c.id),
            child: Padding(
              padding: EdgeInsets.symmetric(
                horizontal: Space.md,
                vertical: compact ? Space.sm : Space.md,
              ),
              child: wide
                  ? Row(
                      children: [
                        _statusIcon(context, c.shown),
                        const SizedBox(width: Space.md),
                        Expanded(flex: 3, child: title),
                        const SizedBox(width: Space.md),
                        Expanded(flex: 2, child: numbers),
                        const SizedBox(width: Space.md),
                        Expanded(flex: 4, child: state),
                        const SizedBox(width: Space.md),
                        SizedBox(
                          width: 72,
                          child: Align(alignment: Alignment.centerRight, child: action),
                        ),
                      ],
                    )
                  : Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            _statusIcon(context, c.shown),
                            const SizedBox(width: Space.md),
                            Expanded(child: title),
                            if (compact) ...[
                              const SizedBox(width: Space.sm),
                              SizedBox(
                                width: 86,
                                child: Align(alignment: Alignment.centerRight, child: numbers),
                              ),
                            ],
                            const SizedBox(width: Space.sm),
                            action,
                          ],
                        ),
                        if (!compact) ...[
                          const SizedBox(height: Space.xs),
                          Padding(
                            padding: const EdgeInsets.only(left: 30 + Space.md),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                numbers,
                                if (reason.isNotEmpty) ...[const SizedBox(height: 2), state],
                              ],
                            ),
                          ),
                        ],
                      ],
                    ),
            ),
          ),
        ),
        if (expanded) ...[
          Divider(height: 1, color: t.line),
          Padding(padding: const EdgeInsets.all(Space.sm), child: widget.detail(c)),
        ],
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final rows = _rows();
    final visible = rows.where((r) => _matches(context, r)).toList();
    final compact = PrefsScope.of(context).checkupsCompact;
    final needs = rows.where((r) => r.bucket == _Bucket.needs).toList();
    final waiting = rows.where((r) => r.bucket == _Bucket.waiting).toList();
    final ontrack = rows.where((r) => r.bucket == _Bucket.ontrack).toList();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _summary(context, rows),
        const SizedBox(height: Space.lg),
        _controls(context, visible.length, rows.length),
        const SizedBox(height: Space.md),
        _group(
          context,
          _Bucket.needs,
          InvestCheckups.needsYou,
          InvestCheckups.groupNeedsYouDesc,
          needs,
          compact,
        ),
        const SizedBox(height: Space.md),
        _group(
          context,
          _Bucket.waiting,
          InvestCheckups.groupWaitingApp,
          InvestCheckups.groupWaitingAppDesc,
          waiting,
          compact,
        ),
        const SizedBox(height: Space.md),
        _group(
          context,
          _Bucket.ontrack,
          InvestCheckups.onTrackCard,
          InvestCheckups.groupOnTrackDesc,
          ontrack,
          compact,
        ),
        if (visible.isEmpty) ...[
          const SizedBox(height: Space.md),
          Card(
            key: const ValueKey('checkups-no-matches'),
            child: Padding(
              padding: const EdgeInsets.all(Space.xl),
              child: Column(
                children: [
                  Text(
                    context.t(InvestCheckups.noPositionsMatch),
                    style: const TextStyle(fontWeight: FontWeight.w600),
                  ),
                  const SizedBox(height: Space.xs),
                  Text(
                    context.t(InvestCheckups.tryDifferentSearch),
                    style: TextStyle(color: DutivaTokens.of(context).text3),
                  ),
                ],
              ),
            ),
          ),
        ],
      ],
    );
  }
}

class _StateCard extends StatelessWidget {
  const _StateCard({
    super.key,
    required this.label,
    required this.count,
    required this.selected,
    required this.onTap,
  });

  final String label;
  final int count;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final t = DutivaTokens.of(context);
    return Material(
      color: selected ? t.signalSoft : t.raised,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(Radii.control),
        side: BorderSide(color: selected ? t.signal : t.line),
      ),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(Radii.control),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: Space.md, vertical: Space.sm),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                '$count',
                style: dataStyle(size: TypeScale.title, weight: FontWeight.w700),
              ),
              Text(
                label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(color: t.text2, fontSize: TypeScale.bodySmall),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
