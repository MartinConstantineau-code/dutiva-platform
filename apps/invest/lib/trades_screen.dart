// Trades: every trade from draft to done (phase 3 of
// docs/archive/plans/invest-native.md), the watchlist, recurring contributions,
// "what if prices moved?" and this year's gains on sales. Only the holder
// makes a trade, at their broker; the app records it, and the server
// settles the book. A trade the Charter flags waits for the holder's
// reason, then for the end of the cooling-off (D34); the server says so
// and the screen says what it said. "Sleep on it" sits beside every yes.
// Watchlist, recurring and kept “what if” writes land on the device first
// and sync; order writes still need a connection because the server settles them.

import 'package:dutiva_access/dutiva_access.dart';
import 'package:dutiva_bridge/invest.dart';
import 'package:dutiva_carry/dutiva_carry.dart';
import 'package:dutiva_design/frame.dart';
import 'package:dutiva_design/dutiva_design.dart';
import 'package:dutiva_l10n/dutiva_l10n.dart';
import 'package:dutiva_l10n/invest.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:material_ui/material_ui.dart';

import 'adaptive.dart';
import 'amounts.dart';
import 'book.dart';
import 'failures.dart';
import 'strings.dart';

/// Opens Trades over the current tab.
Future<void> openTrades(BuildContext context, Book book) =>
    Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => TradesScreen(book: book)));

/// A day and time in the holder's words, on the device's clock.
String _when(BuildContext context, String iso) => formatWhen(iso, french: context.isFrench);

String _day(BuildContext context, String day) => formatDay(day, french: context.isFrench);

/// A price in its quote's currency, or the number alone when the feed
/// has no currency for it (never guessed).
String _priceText(BuildContext context, Book book, String price, String? currency) =>
    currency == null ? price : shownMoney(context, book, price, currency);

/// "Buy 10 iShares Core Equity ETF Portfolio".
String tradeName(BuildContext context, Trade o) => context.tf(
  o.side == 'sell' ? InvestTrades.sellName : InvestTrades.buyName,
  {'qty': o.quantity, 'name': o.name},
);

/// Why something didn't go through: in the open sheet or dialog, where it
/// can be seen (a snackbar would sit behind it), else at the screen's foot.
void _explain(BuildContext context, Failure f) {
  final msg = f.kind == FailureKind.offline ? InvestTrades.offline : failureMessage(f);
  _note(context, context.t(msg));
}

/// A line for the holder while a sheet stays open.
void _note(BuildContext context, String text) {
  final note = context.getInheritedWidgetOfExactType<_SheetNote>()?.note;
  if (note != null) {
    note.value = text;
  } else {
    _say(context, text);
  }
}

class _SheetNote extends InheritedWidget {
  const _SheetNote({required this.note, required super.child});
  final ValueNotifier<String?> note;

  @override
  bool updateShouldNotify(_SheetNote old) => note != old.note;
}

/// A sheet or dialog with a line at its foot for what the holder should
/// know while it stays open.
class _Noted extends StatefulWidget {
  const _Noted({required this.child});
  final Widget child;

  @override
  State<_Noted> createState() => _NotedState();
}

class _NotedState extends State<_Noted> {
  final _note = ValueNotifier<String?>(null);

  @override
  void dispose() {
    _note.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => _SheetNote(
    note: _note,
    child: Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        widget.child,
        ValueListenableBuilder<String?>(
          valueListenable: _note,
          builder: (context, text, _) => text == null
              ? const SizedBox.shrink()
              : Padding(
                  padding: const EdgeInsets.fromLTRB(Space.xl, 0, Space.xl, Space.xl),
                  child: Text(
                    text,
                    key: const ValueKey('sheet-note'),
                    style: TextStyle(color: DutivaTokens.of(context).warn),
                  ),
                ),
        ),
      ],
    ),
  );
}

void _say(BuildContext context, String text) =>
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(text)));

/// A form: a sheet on phones, a dialog when wide.
Future<T?> _showForm<T>(BuildContext context, Widget child) {
  final form = _Noted(child: child);
  if (MediaQuery.sizeOf(context).width >= wideBreakpoint) {
    return showDialog<T>(
      context: context,
      animationStyle: motionStyle(context),
      builder: (_) => Dialog(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 520),
          child: SingleChildScrollView(child: form),
        ),
      ),
    );
  }
  return showModalBottomSheet<T>(
    context: context,
    sheetAnimationStyle: motionStyle(context),
    useRootNavigator: true,
    isScrollControlled: true,
    showDragHandle: true,
    builder: (sheet) => Padding(
      padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(sheet).bottom),
      child: SafeArea(top: false, child: SingleChildScrollView(child: form)),
    ),
  );
}

/// The sentence at the top: what waits, what ends soon, what is approved.
String tradesSummary(BuildContext context, Trades v) {
  if (AccessScope.of(context).hideCounts) {
    if (v.waiting.isNotEmpty) {
      return context.t(v.endingSoon > 0 ? S.tradesWaitingSomeEnding : S.tradesWaitingSome);
    }
    if (v.approved.isNotEmpty) return context.t(S.tradesQueuedSome);
    return context.t(InvestTrades.sumNothing);
  }
  String count(int n, Msg one, Msg many) =>
      n == 1 ? context.tf(one, {'n': '$n'}) : context.tf(many, {'n': '$n'});
  if (v.waiting.isNotEmpty) {
    final base = count(v.waiting.length, InvestTrades.sumWaitingOne, InvestTrades.sumWaiting);
    return v.endingSoon > 0
        ? '$base ${count(v.endingSoon, InvestTrades.sumEndingOne, InvestTrades.sumEnding)}'
        : base;
  }
  if (v.approved.isNotEmpty) {
    return count(v.approved.length, InvestTrades.sumQueuedOne, InvestTrades.sumQueued);
  }
  return context.t(InvestTrades.sumNothing);
}

/// Portfolio's way in: what waits, and Trades.
class TradesCard extends StatelessWidget {
  const TradesCard({super.key, required this.book});
  final Book book;

  @override
  Widget build(BuildContext context) {
    final t = DutivaTokens.of(context);
    final v = book.trades;
    if (v == null) return const SizedBox.shrink();
    final waiting = v.waiting.isNotEmpty;
    return Card(
      key: const ValueKey('trades-card'),
      margin: const EdgeInsets.only(bottom: Space.lg),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(Radii.panel),
        side: BorderSide(color: waiting ? t.warn : t.line),
      ),
      child: InkWell(
        borderRadius: BorderRadius.circular(Radii.panel),
        onTap: () => openTrades(context, book),
        child: Padding(
          padding: const EdgeInsets.all(Space.lg),
          child: Row(
            children: [
              Icon(LucideIcons.arrowLeftRight, color: t.text2),
              const SizedBox(width: Space.md),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      context.t(InvestTrades.title),
                      style: const TextStyle(fontWeight: FontWeight.w600),
                    ),
                    Text(tradesSummary(context, v), style: TextStyle(color: t.text2)),
                  ],
                ),
              ),
              Icon(LucideIcons.chevronRight, color: t.text3),
            ],
          ),
        ),
      ),
    );
  }
}

class TradesScreen extends StatelessWidget {
  const TradesScreen({super.key, required this.book});
  final Book book;

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: book,
      builder: (context, _) {
        final t = DutivaTokens.of(context);
        final v = book.trades;
        return DutivaPage(
          title: context.t(InvestTrades.title),
          floatingActionButton: FloatingActionButton.extended(
            key: const ValueKey('trade-draft'),
            onPressed: () => _showForm<void>(context, _DraftForm(book: book)),
            icon: const Icon(LucideIcons.plus),
            label: Text(context.t(InvestTrades.draftTrade)),
          ),
          selectable: false,
          body: RefreshIndicator.adaptive(
            onRefresh: book.sync,
            child: ListView(
              padding: const EdgeInsets.fromLTRB(Space.lg, Space.lg, Space.lg, 96),
              children: [
                Text(context.t(InvestTrades.subLine), style: TextStyle(color: t.text2)),
                const SizedBox(height: Space.md),
                if (v == null ||
                    v.waiting.isEmpty && v.approved.isEmpty && v.done.isEmpty && v.closed.isEmpty)
                  _Empty()
                else ...[
                  Text(
                    tradesSummary(context, v),
                    key: const ValueKey('trades-summary'),
                    style: const TextStyle(fontWeight: FontWeight.w600),
                  ),
                  _Group(book: book, label: InvestTrades.waiting, list: v.waiting, all: true),
                  _Group(book: book, label: InvestTrades.approved, list: v.approved, all: true),
                  _Group(book: book, label: InvestTrades.done, list: v.done),
                  _Group(book: book, label: InvestTrades.closed, list: v.closed),
                ],
                _RejectedRows(book: book),
                _RecordSomething(book: book),
                _Watchlist(book: book),
                _RecurringList(book: book),
                _WhatIf(book: book),
                _Gains(book: book),
              ],
            ),
          ),
        );
      },
    );
  }
}

class _Empty extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    final t = DutivaTokens.of(context);
    return Card(
      margin: const EdgeInsets.only(bottom: Space.lg),
      child: Padding(
        padding: const EdgeInsets.all(Space.xl),
        child: Column(
          children: [
            Icon(LucideIcons.arrowLeftRight, color: t.text3),
            const SizedBox(height: Space.sm),
            Text(
              context.t(InvestTrades.empty),
              style: const TextStyle(fontWeight: FontWeight.w600),
            ),
            const SizedBox(height: Space.xs),
            Text(
              context.t(InvestTrades.emptyBody),
              textAlign: TextAlign.center,
              style: TextStyle(color: t.text2),
            ),
          ],
        ),
      ),
    );
  }
}

Widget _heading(BuildContext context, Msg label, {int? count}) {
  final t = DutivaTokens.of(context);
  return Padding(
    padding: const EdgeInsets.only(top: Space.xl, bottom: Space.sm),
    child: Row(
      children: [
        Flexible(
          child: Text(
            context.t(label),
            style: TextStyle(fontWeight: FontWeight.w600, color: t.text2),
          ),
        ),
        if (count != null) ...[
          const SizedBox(width: Space.sm),
          Chip(label: Text('$count', style: tabularFigures)),
        ],
      ],
    ),
  );
}

/// The figures money and quantities are set in.
const tabularFigures = TextStyle(fontFeatures: [FontFeature.tabularFigures()]);

class _Group extends StatefulWidget {
  const _Group({required this.book, required this.label, required this.list, this.all = false});
  final Book book;
  final Msg label;
  final List<Trade> list;

  /// Waiting and approved trades are shown whole; the rest, five first.
  final bool all;

  @override
  State<_Group> createState() => _GroupState();
}

class _GroupState extends State<_Group> {
  bool _more = false;

  @override
  Widget build(BuildContext context) {
    if (widget.list.isEmpty) return const SizedBox.shrink();
    final shown = widget.all || _more ? widget.list : widget.list.take(5).toList();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _heading(context, widget.label, count: widget.list.length),
        Card(
          margin: EdgeInsets.zero,
          clipBehavior: Clip.antiAlias,
          child: Column(
            children: [
              for (final (i, o) in shown.indexed) ...[
                if (i > 0) const Divider(height: 1),
                _TradeRow(book: widget.book, trade: o, review: widget.all),
              ],
              if (shown.length < widget.list.length)
                TextButton(
                  onPressed: () => setState(() => _more = true),
                  child: Text(context.tf(InvestTrades.showAll, {'n': '${widget.list.length}'})),
                ),
            ],
          ),
        ),
      ],
    );
  }
}

class _TradeRow extends StatelessWidget {
  const _TradeRow({required this.book, required this.trade, required this.review});
  final Book book;
  final Trade trade;
  final bool review;

  @override
  Widget build(BuildContext context) {
    final t = DutivaTokens.of(context);
    final o = trade;
    final created = DateTime.tryParse(o.createdAt);
    final bits = [
      context.t(o.mode == 'live' ? InvestTrades.modeLive : InvestTrades.modePaper),
      if (created != null) context.tf(InvestTrades.ago, {'when': _when(context, o.createdAt)}),
    ];
    final name = tradeName(context, o);
    return ListTile(
      key: ValueKey('trade-${o.id}'),
      onTap: () => showTrade(context, book, o),
      title: Text(name, style: const TextStyle(fontWeight: FontWeight.w600)),
      subtitle: Text.rich(
        TextSpan(
          children: [
            TextSpan(text: bits.join(' · ')),
            if (o.endsSoon)
              TextSpan(
                text: ' · ${context.t(InvestTrades.expiring)}',
                style: TextStyle(color: t.warn),
              ),
            if (o.cooling || o.reason != null)
              TextSpan(
                text: ' · ${context.t(InvestTrades.outOfPlanFlag)}',
                style: TextStyle(color: t.warn),
              ),
          ],
        ),
        style: TextStyle(color: t.text2),
      ),
      trailing: review
          ? FilledButton.tonal(
              onPressed: () => showTrade(context, book, o),
              child: Text(context.t(InvestTrades.review)),
            )
          : Icon(LucideIcons.chevronRight, color: t.text3),
    );
  }
}

/// One trade: what it is, where it came from, and what the holder can do.
Future<void> showTrade(BuildContext context, Book book, Trade trade) =>
    _showForm<void>(context, _TradeSheet(book: book, trade: trade));

class _TradeSheet extends StatefulWidget {
  const _TradeSheet({required this.book, required this.trade});
  final Book book;
  final Trade trade;

  @override
  State<_TradeSheet> createState() => _TradeSheetState();
}

class _TradeSheetState extends State<_TradeSheet> {
  final _price = TextEditingController();
  final _reason = TextEditingController();
  final _expected = TextEditingController();
  bool _busy = false;

  /// The Charter's last answer, while it asks for something.
  TradeOutcome? _asked;

  Book get book => widget.book;

  /// The trade as the book now has it (it moves as the server answers).
  Trade get o {
    final v = book.trades;
    if (v == null) return widget.trade;
    for (final l in [v.waiting, v.approved, v.done, v.closed]) {
      for (final x in l) {
        if (x.id == widget.trade.id) return x;
      }
    }
    return widget.trade;
  }

  bool get _open => o.stage == 'waiting' || o.stage == 'approved';

  @override
  void dispose() {
    _price.dispose();
    _reason.dispose();
    _expected.dispose();
    super.dispose();
  }

  String _origin(BuildContext context) => switch (o.origin) {
    'alert' when o.strategyName != null => context.tf(InvestTrades.fromAlert, {
      'name': o.strategyName!,
    }),
    'alert' => context.t(InvestTrades.fromAlertUnknown),
    'import' => context.t(InvestTrades.noteImport),
    'rebalance' => context.tf(InvestTrades.noteRebalance, {
      'pct': formatPct(o.rebalancePct ?? '', french: context.isFrench),
    }),
    'note' => o.note ?? '',
    _ => context.t(InvestTrades.fromYou),
  };

  void _sleep() {
    Navigator.of(context).pop();
    _say(context, context.t(InvestTrades.sleptOn));
  }

  Future<void> _approve() async {
    setState(() => _busy = true);
    try {
      await book.approveTrade(o.id);
      Feel.commit();
      if (mounted) {
        Navigator.of(context).pop();
        _say(context, context.t(InvestTrades.approvedNote));
      }
    } on Failure catch (f) {
      if (mounted) _explain(context, f);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _cancel() async {
    final name = tradeName(context, o);
    final ok = await confirm(
      context,
      title: context.t(InvestTrades.cancelTrade),
      body: context.t(InvestTrades.cancelBody),
      confirmLabel: context.t(InvestTrades.cancelTrade),
      cancelLabel: context.t(InvestTrades.keepTrade),
      destructive: true,
    );
    if (!ok || !mounted) return;
    try {
      await book.cancelTrade(o.id);
      Feel.commit();
      if (mounted) {
        Navigator.of(context).pop();
        _say(context, context.tf(InvestTrades.cancelled, {'name': name}));
      }
    } on Failure catch (f) {
      if (mounted) _explain(context, f);
    }
  }

  /// "I made this trade": a calm confirm with "Sleep on it" beside the
  /// yes, then the server, which may ask for a reason or a wait.
  Future<void> _record({bool glass = false}) async {
    final price = _price.text.trim();
    final name = tradeName(context, o);
    if (_asked == null) {
      final ok = await confirm(
        context,
        title: context.t(
          o.mode == 'live' ? InvestTrades.confirmLive : InvestTrades.confirmPractice,
        ),
        body: price.isEmpty
            ? context.tf(InvestTrades.confirmBodyAsked, {'name': name})
            : context.tf(InvestTrades.confirmBody, {
                'name': name,
                'price': _priceText(context, book, price, o.currency),
              }),
        confirmLabel: context.t(InvestTrades.execute),
        cancelLabel: context.t(InvestTrades.sleepOnIt),
      );
      if (!ok) {
        if (mounted) _sleep();
        return;
      }
    }
    if (!mounted) return;
    setState(() => _busy = true);
    try {
      final asked = _asked;
      final reason = _reason.text.trim();
      final outcome = await book.recordTrade(
        o.id,
        RecordTrade(
          price: price.isEmpty ? null : price,
          reason: !glass && reason.isNotEmpty ? reason : null,
          expected: _expected.text.trim().isEmpty ? null : _expected.text.trim(),
          glassReason: glass && reason.isNotEmpty ? reason : null,
          glass: glass ? (asked?.needs ?? const []) : const [],
        ),
      );
      if (!mounted) return;
      switch (outcome.kind) {
        case 'done':
          Feel.commit();
          Navigator.of(context).pop();
          _say(context, context.t(InvestTrades.recorded));
        case 'cooling':
          Feel.commit();
          setState(() => _asked = null);
          _reason.clear();
          _note(
            context,
            context.tf(InvestTrades.oopStarted, {
              'date': _when(context, outcome.coolingUntil ?? ''),
            }),
          );
        default:
          Feel.warning();
          setState(() => _asked = outcome);
      }
    } on Failure catch (f) {
      if (mounted) _explain(context, f);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: book,
      builder: (context, _) {
        final t = DutivaTokens.of(context);
        final o = this.o;
        final asked = _asked;
        final rows = <(Msg, String)>[
          (InvestTrades.account, o.accountName),
          (InvestTrades.qty, o.quantity),
          if (o.orderType == 'limit' && o.limitPrice != null)
            (InvestTrades.limitPrice, _priceText(context, book, o.limitPrice!, o.currency))
          else if (o.requestedPrice != null)
            (InvestTrades.priceAsked, _priceText(context, book, o.requestedPrice!, o.currency)),
          if (o.averagePrice != null)
            (InvestTrades.vwap, _priceText(context, book, o.averagePrice!, o.currency)),
        ];
        return Padding(
          padding: const EdgeInsets.fromLTRB(Space.xl, Space.sm, Space.xl, Space.xl),
          child: Column(
            key: const ValueKey('trade-sheet'),
            crossAxisAlignment: CrossAxisAlignment.stretch,
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                tradeName(context, o),
                style: const TextStyle(fontSize: TypeScale.title, fontWeight: FontWeight.w600),
              ),
              if (o.name != o.symbol) Text(o.symbol, style: TextStyle(color: t.text2)),
              const SizedBox(height: Space.sm),
              Text(
                '${context.t(o.mode == 'live' ? InvestTrades.modeLive : InvestTrades.modePaper)}'
                ' · ${context.t(o.orderType == 'limit' ? InvestTrades.typeLimit : InvestTrades.typeMarket)}',
                style: TextStyle(color: t.text2),
              ),
              const SizedBox(height: Space.sm),
              Text(_origin(context)),
              const SizedBox(height: Space.md),
              for (final (label, value) in rows)
                Padding(
                  padding: const EdgeInsets.only(bottom: Space.xs),
                  child: Row(
                    children: [
                      Expanded(
                        child: Text(context.t(label), style: TextStyle(color: t.text2)),
                      ),
                      Text(value, style: tabularFigures),
                    ],
                  ),
                ),
              if (o.endsSoon) ...[
                const SizedBox(height: Space.sm),
                Text(context.t(InvestTrades.expiringLine), style: TextStyle(color: t.warn)),
              ],
              if (o.error != null) ...[
                const SizedBox(height: Space.sm),
                Text(
                  context.tf(InvestTrades.failed, {'step': o.error!}),
                  style: TextStyle(color: t.neg),
                ),
              ],
              if (o.fills.isNotEmpty) ...[
                const SizedBox(height: Space.md),
                Text(
                  context.t(InvestTrades.fills),
                  style: const TextStyle(fontWeight: FontWeight.w600),
                ),
                for (final f in o.fills)
                  Text(
                    '${f.quantity} × ${_priceText(context, book, f.price, o.currency)}'
                    ' · ${_when(context, f.filledAt)}',
                    style: tabularFigures.copyWith(color: t.text2),
                  ),
              ],
              if (_open) ...[
                const SizedBox(height: Space.lg),
                Text(context.t(InvestTrades.humanOnly), style: TextStyle(color: t.text2)),
                if (o.reason != null) ...[
                  const SizedBox(height: Space.md),
                  Text(
                    context.t(InvestTrades.oopYourReason),
                    style: const TextStyle(fontWeight: FontWeight.w600),
                  ),
                  Text(o.reason!, style: TextStyle(color: t.text2)),
                ],
                if (o.cooling) ...[
                  const SizedBox(height: Space.md),
                  Text(
                    context.tf(InvestTrades.oopWaiting, {
                      'date': _when(context, o.coolingUntil ?? ''),
                    }),
                    key: const ValueKey('trade-cooling'),
                  ),
                ] else ...[
                  if (o.reason != null) ...[
                    const SizedBox(height: Space.sm),
                    Text(context.t(InvestTrades.oopReady)),
                  ],
                  if (asked != null) _Asked(sheet: this, asked: asked),
                  if (asked == null) ...[
                    const SizedBox(height: Space.md),
                    TextField(
                      key: const ValueKey('trade-price'),
                      controller: _price,
                      keyboardType: const TextInputType.numberWithOptions(decimal: true),
                      decoration: InputDecoration(
                        labelText: context.t(InvestTrades.fillPrice),
                        helperText: context.t(InvestTrades.fillPriceHint),
                      ),
                    ),
                    const SizedBox(height: Space.lg),
                    FilledButton(
                      key: const ValueKey('trade-record'),
                      onPressed: _busy ? null : _record,
                      child: Text(context.t(InvestTrades.execute)),
                    ),
                  ],
                ],
                const SizedBox(height: Space.sm),
                Wrap(
                  spacing: Space.sm,
                  runSpacing: Space.sm,
                  alignment: WrapAlignment.center,
                  children: [
                    if (o.stage == 'waiting' && !o.cooling)
                      OutlinedButton(
                        key: const ValueKey('trade-approve'),
                        onPressed: _busy ? null : _approve,
                        child: Text(context.t(InvestTrades.approve)),
                      ),
                    TextButton(
                      key: const ValueKey('trade-sleep'),
                      onPressed: _sleep,
                      child: Text(context.t(InvestTrades.sleepOnIt)),
                    ),
                    TextButton(
                      key: const ValueKey('trade-cancel'),
                      onPressed: _busy ? null : _cancel,
                      style: TextButton.styleFrom(foregroundColor: t.neg),
                      child: Text(context.t(InvestTrades.cancelTrade)),
                    ),
                  ],
                ),
              ],
            ],
          ),
        );
      },
    );
  }
}

/// What the Charter asked for: a reason for a trade outside the plan, or
/// for going past a rule the holder set.
class _Asked extends StatefulWidget {
  const _Asked({required this.sheet, required this.asked});
  final _TradeSheetState sheet;
  final TradeOutcome asked;

  @override
  State<_Asked> createState() => _AskedState();
}

class _AskedState extends State<_Asked> {
  @override
  void initState() {
    super.initState();
    widget.sheet._reason.addListener(_changed);
  }

  @override
  void dispose() {
    widget.sheet._reason.removeListener(_changed);
    super.dispose();
  }

  void _changed() => setState(() {});

  String _line(BuildContext context, TradeBreak b) {
    final name = b.symbol ?? '';
    String pct(String? p) => formatPct(p ?? '', french: context.isFrench);
    return switch (b.key) {
      'tier_cap' => context.tf(InvestTrades.oopTier, {
        'name': name,
        'after': pct(b.afterPct),
        'limit': pct(b.limitPct),
      }),
      'unchecked' => context.tf(InvestTrades.oopUnchecked, {'name': name}),
      'drawdown_sell' => context.tf(InvestTrades.oopDrawdown, {'pct': pct(b.drawdownPct)}),
      'monthly_limit' => context.tf(InvestTrades.glassMonthly, {
        'used': '${b.used ?? 0}',
        'limit': '${b.limit ?? 0}',
      }),
      'momentum' => context.tf(InvestTrades.glassMomentum, {
        'name': name,
        'rose': pct(b.rosePct),
        'days': '${b.days ?? 0}',
      }),
      'momentum_unknown' => context.tf(InvestTrades.glassMomentumUnknown, {'name': name}),
      'headline' => context.tf(InvestTrades.glassHeadline, {'name': name, 'h': '${b.hours ?? 0}'}),
      'quiet_hours' => context.tf(InvestTrades.glassQuiet, {
        'from': b.from ?? '',
        'to': b.to ?? '',
      }),
      _ => b.key,
    };
  }

  @override
  Widget build(BuildContext context) {
    final t = DutivaTokens.of(context);
    final a = widget.asked;
    final sheet = widget.sheet;
    final glass = a.kind == 'guardrail';
    final words = sheet.book.reasonWords(sheet._reason.text);
    final enough = words >= a.minWords;
    return Card(
      key: const ValueKey('trade-asked'),
      margin: const EdgeInsets.only(top: Space.md),
      color: t.raised,
      child: Padding(
        padding: const EdgeInsets.all(Space.lg),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              context.t(glass ? InvestTrades.glassTitle : InvestTrades.oopTitle),
              style: const TextStyle(fontWeight: FontWeight.w600),
            ),
            const SizedBox(height: Space.sm),
            for (final b in [...a.breaks, ...a.glass]) Text(_line(context, b)),
            if (a.words.isNotEmpty) ...[
              const SizedBox(height: Space.md),
              Text(
                context.t(InvestTrades.oopWords),
                style: const TextStyle(fontWeight: FontWeight.w600),
              ),
              for (final w in a.words) Text('“$w”', style: TextStyle(color: t.text2)),
            ],
            if (a.kind == 'waiting')
              Padding(
                padding: const EdgeInsets.only(top: Space.md),
                child: Text(
                  context.tf(InvestTrades.oopWaiting, {
                    'date': _when(context, a.coolingUntil ?? ''),
                  }),
                ),
              )
            else ...[
              const SizedBox(height: Space.md),
              TextField(
                key: const ValueKey('trade-reason'),
                controller: sheet._reason,
                minLines: 3,
                maxLines: 6,
                decoration: InputDecoration(
                  labelText: context.tf(InvestTrades.oopReason, {'n': '${a.minWords}'}),
                  helperText: context.tf(InvestTrades.oopCount, {
                    'n': '$words',
                    'min': '${a.minWords}',
                  }),
                ),
              ),
              if (!glass) ...[
                const SizedBox(height: Space.sm),
                TextField(
                  controller: sheet._expected,
                  decoration: InputDecoration(labelText: context.t(InvestTrades.oopExpected)),
                ),
              ],
              const SizedBox(height: Space.sm),
              Text(
                context.t(glass ? InvestTrades.glassLogged : InvestTrades.oopStartHint),
                style: TextStyle(color: t.text2, fontSize: TypeScale.bodySmall),
              ),
              const SizedBox(height: Space.md),
              FilledButton(
                key: const ValueKey('trade-reason-send'),
                onPressed: enough && !sheet._busy ? () => sheet._record(glass: glass) : null,
                child: Text(context.t(glass ? InvestTrades.glassGo : InvestTrades.oopStart)),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

// ── drafting and recording ─────────────────────────────────────────────

Map<String, String> _classes(BuildContext context) => {
  'etf': context.t(InvestTrades.classFund),
  'equity': context.t(InvestTrades.classStock),
  'crypto': context.t(InvestTrades.classCrypto),
  'bond': context.t(InvestTrades.classBond),
};

/// The active accounts a trade can be for.
List<Account> _accounts(Book book) => book.accounts;

class _Field extends StatelessWidget {
  const _Field(this.controller, this.label, {this.hint, this.number = false, this.fieldKey});
  final TextEditingController controller;
  final String label;
  final String? hint;
  final bool number;
  final Key? fieldKey;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(bottom: Space.md),
    child: TextField(
      key: fieldKey,
      controller: controller,
      keyboardType: number ? const TextInputType.numberWithOptions(decimal: true) : null,
      decoration: InputDecoration(labelText: label, hintText: hint),
    ),
  );
}

Widget _formTitle(BuildContext context, Msg title, {Msg? hint}) {
  final t = DutivaTokens.of(context);
  return Padding(
    padding: const EdgeInsets.only(bottom: Space.md),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          context.t(title),
          style: const TextStyle(fontSize: TypeScale.title, fontWeight: FontWeight.w600),
        ),
        if (hint != null) Text(context.t(hint), style: TextStyle(color: t.text2)),
      ],
    ),
  );
}

Widget _choice<T extends Object>(
  BuildContext context,
  Msg label,
  Map<T, String> options,
  T selected,
  ValueChanged<T> onChanged,
) {
  final t = DutivaTokens.of(context);
  return Padding(
    padding: const EdgeInsets.only(bottom: Space.md),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(context.t(label), style: TextStyle(color: t.text2)),
        const SizedBox(height: Space.xs),
        SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          child: AdaptiveChoice<T>(options: options, selected: selected, onChanged: onChanged),
        ),
      ],
    ),
  );
}

Widget _accountChoice(BuildContext context, Book book, String? selected, ValueChanged<String> on) {
  final accounts = _accounts(book);
  if (accounts.length < 2) return const SizedBox.shrink();
  return _choice<String>(
    context,
    InvestTrades.account,
    {for (final a in accounts) a.id: a.name},
    selected ?? accounts.first.id,
    on,
  );
}

Widget _formActions(BuildContext context, {required bool busy, required VoidCallback onSave}) =>
    Row(
      mainAxisAlignment: MainAxisAlignment.end,
      children: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: Text(context.t(InvestTrades.cancel)),
        ),
        const SizedBox(width: Space.sm),
        FilledButton(
          key: const ValueKey('form-save'),
          onPressed: busy ? null : onSave,
          child: Text(context.t(InvestTrades.save)),
        ),
      ],
    );

/// Runs a write from a form: closes it and says [done] once the server
/// answered, or explains the failure and keeps the form.
Future<void> _submit(
  State state,
  void Function(bool) busy,
  Future<void> Function() write,
  String done,
) async {
  final ctx = state.context;
  busy(true);
  try {
    await write();
    Feel.commit();
    if (ctx.mounted) {
      Navigator.of(ctx).pop();
      _say(ctx, done);
    }
  } on Failure catch (f) {
    if (ctx.mounted) _explain(ctx, f);
  } finally {
    if (state.mounted) busy(false);
  }
}

class _DraftForm extends StatefulWidget {
  const _DraftForm({required this.book});
  final Book book;

  @override
  State<_DraftForm> createState() => _DraftFormState();
}

class _DraftFormState extends State<_DraftForm> {
  final _symbol = TextEditingController();
  final _qty = TextEditingController();
  final _price = TextEditingController();
  final _note = TextEditingController();
  String? _account;
  String _class = 'etf';
  String _side = 'buy';
  String _mode = 'live';
  String _type = 'market';
  bool _busy = false;

  @override
  void dispose() {
    for (final c in [_symbol, _qty, _price, _note]) {
      c.dispose();
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final book = widget.book;
    final accounts = _accounts(book);
    return Padding(
      padding: const EdgeInsets.all(Space.xl),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: [
          _formTitle(context, InvestTrades.draftTrade, hint: InvestTrades.draftHint),
          _accountChoice(context, book, _account, (v) => setState(() => _account = v)),
          _choice<String>(
            context,
            InvestTrades.side,
            {'buy': context.t(InvestTrades.sideBuy), 'sell': context.t(InvestTrades.sideSell)},
            _side,
            (v) => setState(() => _side = v),
          ),
          _Field(
            _symbol,
            context.t(InvestTrades.symbol),
            hint: context.t(InvestTrades.symbolHint),
            fieldKey: const ValueKey('draft-symbol'),
          ),
          _choice<String>(context, InvestTrades.assetClass, _classes(context), _class, (v) {
            setState(() => _class = v);
          }),
          _Field(
            _qty,
            context.t(InvestTrades.qty),
            number: true,
            fieldKey: const ValueKey('draft-qty'),
          ),
          _choice<String>(
            context,
            InvestTrades.orderType,
            {
              'market': context.t(InvestTrades.typeMarketLabel),
              'limit': context.t(InvestTrades.typeLimitLabel),
            },
            _type,
            (v) => setState(() => _type = v),
          ),
          _Field(
            _price,
            context.t(_type == 'limit' ? InvestTrades.limitPrice : InvestTrades.priceAsked),
            number: true,
            fieldKey: const ValueKey('draft-price'),
          ),
          _choice<String>(
            context,
            InvestTrades.mode,
            {
              'live': context.t(InvestTrades.modeLiveLabel),
              'paper': context.t(InvestTrades.modePaperLabel),
            },
            _mode,
            (v) => setState(() => _mode = v),
          ),
          _Field(_note, context.t(InvestTrades.noteField)),
          _formActions(
            context,
            busy: _busy || accounts.isEmpty,
            onSave: () {
              final price = _price.text.trim();
              _submit(
                this,
                (b) => setState(() => _busy = b),
                () => book.draftTrade(
                  NewTrade(
                    accountId: _account ?? accounts.first.id,
                    symbol: _symbol.text,
                    assetClass: _class,
                    side: _side,
                    quantity: _qty.text,
                    mode: _mode,
                    orderType: _type,
                    limitPrice: _type == 'limit' && price.isNotEmpty ? price : null,
                    requestedPrice: _type == 'market' && price.isNotEmpty ? price : null,
                    note: _note.text.trim().isEmpty ? null : _note.text.trim(),
                  ),
                ),
                context.t(InvestTrades.drafted),
              );
            },
          ),
        ],
      ),
    );
  }
}

class _RecordSomething extends StatelessWidget {
  const _RecordSomething({required this.book});
  final Book book;

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      _heading(context, InvestTrades.recordSomething),
      Wrap(
        spacing: Space.sm,
        runSpacing: Space.sm,
        children: [
          OutlinedButton.icon(
            key: const ValueKey('record-past'),
            onPressed: () => _showForm<void>(context, _PastTradeForm(book: book)),
            icon: const Icon(LucideIcons.history, size: 18),
            label: Text(context.t(InvestTrades.pastTrade)),
          ),
          OutlinedButton.icon(
            key: const ValueKey('record-dividend'),
            onPressed: () => _showForm<void>(context, _HoldingForm(book: book, split: false)),
            icon: const Icon(LucideIcons.coins, size: 18),
            label: Text(context.t(InvestTrades.dividend)),
          ),
          OutlinedButton.icon(
            key: const ValueKey('record-split'),
            onPressed: () => _showForm<void>(context, _HoldingForm(book: book, split: true)),
            icon: const Icon(LucideIcons.split, size: 18),
            label: Text(context.t(InvestTrades.split)),
          ),
        ],
      ),
    ],
  );
}

class _PastTradeForm extends StatefulWidget {
  const _PastTradeForm({required this.book});
  final Book book;

  @override
  State<_PastTradeForm> createState() => _PastTradeFormState();
}

class _PastTradeFormState extends State<_PastTradeForm> {
  final _symbol = TextEditingController();
  final _qty = TextEditingController();
  final _price = TextEditingController();
  final _day = TextEditingController();
  String? _account;
  String _class = 'etf';
  String _side = 'buy';
  bool _busy = false;

  @override
  void dispose() {
    for (final c in [_symbol, _qty, _price, _day]) {
      c.dispose();
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final book = widget.book;
    final accounts = _accounts(book);
    return Padding(
      padding: const EdgeInsets.all(Space.xl),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: [
          _formTitle(context, InvestTrades.pastTrade, hint: InvestTrades.pastTradeHint),
          _accountChoice(context, book, _account, (v) => setState(() => _account = v)),
          _choice<String>(
            context,
            InvestTrades.side,
            {'buy': context.t(InvestTrades.sideBuy), 'sell': context.t(InvestTrades.sideSell)},
            _side,
            (v) => setState(() => _side = v),
          ),
          _Field(_symbol, context.t(InvestTrades.symbol), hint: context.t(InvestTrades.symbolHint)),
          _choice<String>(context, InvestTrades.assetClass, _classes(context), _class, (v) {
            setState(() => _class = v);
          }),
          _Field(_qty, context.t(InvestTrades.qty), number: true),
          _Field(_price, context.t(InvestTrades.price), number: true),
          _Field(_day, context.t(InvestTrades.filledOn)),
          _formActions(
            context,
            busy: _busy || accounts.isEmpty,
            onSave: () => _submit(
              this,
              (b) => setState(() => _busy = b),
              () => book.recordPastTrade(
                NewPastTrade(
                  accountId: _account ?? accounts.first.id,
                  symbol: _symbol.text,
                  assetClass: _class,
                  side: _side,
                  quantity: _qty.text,
                  price: _price.text,
                  filledOn: _day.text.trim().isEmpty ? null : _day.text.trim(),
                ),
              ),
              context.t(InvestTrades.recordedSomething),
            ),
          ),
        ],
      ),
    );
  }
}

/// A dividend or a split, on one holding.
class _HoldingForm extends StatefulWidget {
  const _HoldingForm({required this.book, required this.split});
  final Book book;
  final bool split;

  @override
  State<_HoldingForm> createState() => _HoldingFormState();
}

class _HoldingFormState extends State<_HoldingForm> {
  final _value = TextEditingController();
  String? _holding;
  bool _busy = false;

  @override
  void dispose() {
    _value.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final t = DutivaTokens.of(context);
    final book = widget.book;
    final held = book.portfolio?.holdings ?? const <Holding>[];
    final chosen = held.where((h) => h.id == _holding).firstOrNull ?? held.firstOrNull;
    return Padding(
      padding: const EdgeInsets.all(Space.xl),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: [
          _formTitle(context, widget.split ? InvestTrades.split : InvestTrades.dividend),
          if (chosen == null)
            Text(context.t(InvestTrades.noHoldings), style: TextStyle(color: t.text2))
          else ...[
            Text(context.t(InvestTrades.holding), style: TextStyle(color: t.text2)),
            const SizedBox(height: Space.xs),
            DropdownButton<String>(
              isExpanded: true,
              value: chosen.id,
              items: [
                for (final h in held)
                  DropdownMenuItem(
                    value: h.id,
                    child: Text('${h.name} · ${h.accountName}', overflow: TextOverflow.ellipsis),
                  ),
              ],
              onChanged: (v) => setState(() => _holding = v),
            ),
            const SizedBox(height: Space.md),
            _Field(
              _value,
              context.t(widget.split ? InvestTrades.splitRatio : InvestTrades.dividendAmount),
              number: true,
              fieldKey: const ValueKey('holding-value'),
            ),
          ],
          _formActions(
            context,
            busy: _busy || chosen == null,
            onSave: () => _submit(
              this,
              (b) => setState(() => _busy = b),
              () => widget.split
                  ? book.recordSplit(chosen!.accountId, chosen.symbol, _value.text)
                  : book.recordDividend(chosen!.accountId, chosen.symbol, _value.text),
              context.t(InvestTrades.recordedSomething),
            ),
          ),
        ],
      ),
    );
  }
}

// ── refused row writes ───────────────────────────────────────────────

class _RejectedRows extends StatelessWidget {
  const _RejectedRows({required this.book});
  final Book book;

  Msg _place(String table) => switch (table) {
    'invest_watchlist' => InvestTrades.rowRefusedWatchlist,
    'invest_recurring_contributions' => InvestTrades.rowRefusedRecurring,
    _ => InvestTrades.rowRefusedScenario,
  };

  Future<void> _dismiss(BuildContext context, RejectedRowWrite row) async {
    try {
      await book.dismissRowWrite(row.seq);
    } on Failure catch (f) {
      if (context.mounted) _explain(context, f);
    }
  }

  @override
  Widget build(BuildContext context) {
    final rows = book.rejectedRowWrites;
    if (rows.isEmpty) return const SizedBox.shrink();
    final t = DutivaTokens.of(context);
    return Card(
      key: const ValueKey('rejected-row-writes'),
      margin: const EdgeInsets.only(bottom: Space.lg),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(Radii.panel),
        side: BorderSide(color: t.warn),
      ),
      child: Column(
        children: [
          for (final row in rows)
            ListTile(
              key: ValueKey('rejected-row-${row.seq}'),
              leading: Icon(LucideIcons.triangleAlert, color: t.warn),
              title: Text(
                context.tf(InvestTrades.rowRefused, {
                  'place': context.t(_place(row.table)),
                  'reason': context.t(investErrorMessage(row.error)),
                }),
              ),
              trailing: TextButton(
                key: ValueKey('dismiss-row-${row.seq}'),
                onPressed: () => _dismiss(context, row),
                child: Text(context.t(InvestTrades.rowRefusedDismiss)),
              ),
            ),
        ],
      ),
    );
  }
}

// ── the watchlist ──────────────────────────────────────────────────────

class _Watchlist extends StatelessWidget {
  const _Watchlist({required this.book});
  final Book book;

  Future<void> _remove(BuildContext context, WatchItem w) async {
    try {
      await book.unwatch(w.id);
      Feel.commit();
    } on Failure catch (f) {
      if (context.mounted) _explain(context, f);
    }
  }

  @override
  Widget build(BuildContext context) {
    final t = DutivaTokens.of(context);
    final list = book.trades?.watchlist ?? const <WatchItem>[];
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _heading(context, InvestTrades.watchlist),
        Card(
          margin: EdgeInsets.zero,
          clipBehavior: Clip.antiAlias,
          child: Column(
            children: [
              if (list.isEmpty)
                Padding(
                  padding: const EdgeInsets.all(Space.lg),
                  child: Text(
                    context.t(InvestTrades.watchlistEmpty),
                    style: TextStyle(color: t.text2),
                  ),
                ),
              for (final w in list)
                Dismissible(
                  key: ValueKey('watch-${w.id}'),
                  direction: DismissDirection.endToStart,
                  background: Container(
                    color: t.raised,
                    alignment: AlignmentDirectional.centerEnd,
                    padding: const EdgeInsets.symmetric(horizontal: Space.lg),
                    child: Icon(LucideIcons.trash2, color: t.neg),
                  ),
                  onDismissed: (_) => _remove(context, w),
                  child: ListTile(
                    title: Text(w.name),
                    subtitle: Text(
                      [
                        if (w.name != w.symbol) w.symbol,
                        if (w.held) context.t(InvestTrades.held),
                        // A ticker the feed has no name for says its kind instead.
                        if (w.name == w.symbol && !w.held)
                          _classes(context)[w.assetClass] ?? w.assetClass,
                      ].join(' · '),
                      style: TextStyle(color: t.text2),
                    ),
                    trailing: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(
                          w.price == null
                              ? context.t(InvestTrades.noPrice)
                              : _priceText(context, book, w.price!, w.currency),
                          style: tabularFigures,
                        ),
                        IconButton(
                          tooltip: context.tf(InvestTrades.watchRemove, {'name': w.name}),
                          onPressed: () => _remove(context, w),
                          icon: Icon(LucideIcons.x, color: t.text3, size: 18),
                        ),
                      ],
                    ),
                  ),
                ),
              ListTile(
                key: const ValueKey('watch-add'),
                leading: const Icon(LucideIcons.plus),
                title: Text(context.t(InvestTrades.watchAdd)),
                onTap: () => _showForm<void>(context, _WatchForm(book: book)),
              ),
            ],
          ),
        ),
      ],
    );
  }
}

/// Opens "Add to watchlist" with [symbol] filled in (a local Tally's
/// proposal, ADR-0015); [onSaved] runs once the server has it.
Future<void> showWatchForm(
  BuildContext context,
  Book book, {
  String symbol = '',
  Future<void> Function()? onSaved,
}) => _showForm<void>(context, _WatchForm(book: book, symbol: symbol, onSaved: onSaved));

class _WatchForm extends StatefulWidget {
  const _WatchForm({required this.book, this.symbol = '', this.onSaved});
  final Book book;
  final String symbol;
  final Future<void> Function()? onSaved;

  @override
  State<_WatchForm> createState() => _WatchFormState();
}

class _WatchFormState extends State<_WatchForm> {
  late final _symbol = TextEditingController(text: widget.symbol);
  String _class = 'etf';
  bool _busy = false;

  @override
  void dispose() {
    _symbol.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.all(Space.xl),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: [
        _formTitle(context, InvestTrades.watchAdd),
        _Field(
          _symbol,
          context.t(InvestTrades.symbol),
          hint: context.t(InvestTrades.symbolHint),
          fieldKey: const ValueKey('watch-symbol'),
        ),
        _choice<String>(context, InvestTrades.assetClass, _classes(context), _class, (v) {
          setState(() => _class = v);
        }),
        _formActions(
          context,
          busy: _busy,
          onSave: () => _submit(this, (b) => setState(() => _busy = b), () async {
            await widget.book.watch(_symbol.text, _class);
            await widget.onSaved?.call();
          }, context.t(InvestTrades.recordedSomething)),
        ),
      ],
    ),
  );
}

// ── recurring contributions ────────────────────────────────────────────

class _RecurringList extends StatelessWidget {
  const _RecurringList({required this.book});
  final Book book;

  Future<void> _toggle(BuildContext context, Recurring r, bool on) async {
    Feel.selection();
    try {
      await book.saveRecurring(
        RecurringInput(
          id: r.id,
          accountId: r.accountId,
          amount: r.amount,
          cadence: r.cadence,
          enabled: on,
        ),
      );
    } on Failure catch (f) {
      if (context.mounted) _explain(context, f);
    }
  }

  @override
  Widget build(BuildContext context) {
    final t = DutivaTokens.of(context);
    final list = book.trades?.recurring ?? const <Recurring>[];
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _heading(context, InvestTrades.recurring),
        Card(
          margin: EdgeInsets.zero,
          clipBehavior: Clip.antiAlias,
          child: Column(
            children: [
              if (list.isEmpty)
                Padding(
                  padding: const EdgeInsets.all(Space.lg),
                  child: Text(
                    context.t(InvestTrades.recurringEmpty),
                    style: TextStyle(color: t.text2),
                  ),
                ),
              for (final r in list)
                ListTile(
                  key: ValueKey('recurring-${r.id}'),
                  onTap: () => _showForm<void>(context, _RecurringForm(book: book, existing: r)),
                  title: Text(r.accountName),
                  subtitle: Text(
                    context.tf(InvestTrades.recurringLine, {
                      'amount': shownMoney(context, book, r.amount, r.currency),
                      'cadence': context.t(
                        r.cadence == 'weekly' ? InvestTrades.weekly : InvestTrades.monthly,
                      ),
                      'date': _day(context, r.nextRunOn),
                    }),
                    style: TextStyle(color: r.enabled ? t.text2 : t.text3),
                  ),
                  trailing: Switch.adaptive(
                    value: r.enabled,
                    onChanged: (on) => _toggle(context, r, on),
                  ),
                ),
              ListTile(
                key: const ValueKey('recurring-add'),
                leading: const Icon(LucideIcons.plus),
                title: Text(context.t(InvestTrades.recurringAdd)),
                onTap: () => _showForm<void>(context, _RecurringForm(book: book)),
              ),
            ],
          ),
        ),
      ],
    );
  }
}

class _RecurringForm extends StatefulWidget {
  const _RecurringForm({required this.book, this.existing});
  final Book book;
  final Recurring? existing;

  @override
  State<_RecurringForm> createState() => _RecurringFormState();
}

class _RecurringFormState extends State<_RecurringForm> {
  late final _amount = TextEditingController(text: widget.existing?.amount ?? '');
  final _day = TextEditingController();
  late String? _account = widget.existing?.accountId;
  late String _cadence = widget.existing?.cadence ?? 'monthly';
  bool _busy = false;

  @override
  void dispose() {
    _amount.dispose();
    _day.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final book = widget.book;
    final r = widget.existing;
    final accounts = _accounts(book);
    return Padding(
      padding: const EdgeInsets.all(Space.xl),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: [
          _formTitle(context, InvestTrades.recurring),
          _accountChoice(context, book, _account, (v) => setState(() => _account = v)),
          _Field(
            _amount,
            context.t(InvestTrades.amount),
            number: true,
            fieldKey: const ValueKey('recurring-amount'),
          ),
          _choice<String>(
            context,
            InvestTrades.recurring,
            {
              'monthly': context.t(InvestTrades.monthlyLabel),
              'weekly': context.t(InvestTrades.weeklyLabel),
            },
            _cadence,
            (v) => setState(() => _cadence = v),
          ),
          _Field(_day, context.t(r == null ? InvestTrades.firstDay : InvestTrades.nextDay)),
          if (r != null)
            Align(
              alignment: AlignmentDirectional.centerStart,
              child: TextButton(
                key: const ValueKey('recurring-stop'),
                style: TextButton.styleFrom(foregroundColor: DutivaTokens.of(context).neg),
                onPressed: _busy
                    ? null
                    : () => _submit(
                        this,
                        (b) => setState(() => _busy = b),
                        () => book.deleteRecurring(r.id),
                        context.t(InvestTrades.recordedSomething),
                      ),
                child: Text(context.t(InvestTrades.recurringStop)),
              ),
            ),
          _formActions(
            context,
            busy: _busy || accounts.isEmpty,
            onSave: () => _submit(
              this,
              (b) => setState(() => _busy = b),
              () => book.saveRecurring(
                RecurringInput(
                  id: r?.id,
                  accountId: _account ?? accounts.first.id,
                  amount: _amount.text,
                  cadence: _cadence,
                  nextRunOn: _day.text.trim().isEmpty ? null : _day.text.trim(),
                  enabled: r?.enabled ?? true,
                ),
              ),
              context.t(InvestTrades.recordedSomething),
            ),
          ),
        ],
      ),
    );
  }
}

// ── what if prices moved? ──────────────────────────────────────────────

class _WhatIf extends StatefulWidget {
  const _WhatIf({required this.book});
  final Book book;

  @override
  State<_WhatIf> createState() => _WhatIfState();
}

class _WhatIfState extends State<_WhatIf> {
  List<StressShock>? _shocks;
  Stress? _result;

  static List<StressShock> _all(int pct) => [StressShock(symbol: 'ALL', pct: '$pct', fx: false)];

  Future<void> _run(List<StressShock> shocks) async {
    Feel.selection();
    try {
      final r = await widget.book.stress(shocks);
      if (mounted) {
        setState(() {
          _shocks = shocks;
          _result = r;
        });
      }
    } on Failure catch (f) {
      if (mounted) _explain(context, f);
    }
  }

  Future<void> _keep() async {
    final shocks = _shocks;
    if (shocks == null) return;
    final name = await showAdaptiveDialog<String>(
      context: context,
      animationStyle: motionStyle(context),
      builder: (_) => const _NameDialog(),
    );
    if (name == null || name.trim().isEmpty || !mounted) return;
    try {
      await widget.book.saveScenario(name, shocks);
      Feel.commit();
    } on Failure catch (f) {
      if (mounted) _explain(context, f);
    }
  }

  String _money(String? v, String ccy) =>
      v == null ? '—' : shownMoney(context, widget.book, v, ccy);

  @override
  Widget build(BuildContext context) {
    final t = DutivaTokens.of(context);
    final r = _result;
    final kept = widget.book.trades?.scenarios ?? const <Scenario>[];
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _heading(context, InvestTrades.whatIf),
        Card(
          margin: EdgeInsets.zero,
          child: Padding(
            padding: const EdgeInsets.all(Space.lg),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(context.t(InvestTrades.whatIfHint), style: TextStyle(color: t.text2)),
                const SizedBox(height: Space.md),
                Wrap(
                  spacing: Space.sm,
                  runSpacing: Space.sm,
                  children: [
                    for (final pct in const [-10, -20, -30])
                      ActionChip(
                        key: ValueKey('whatif-$pct'),
                        label: Text(
                          context.tf(InvestTrades.presetAll, {
                            'pct': formatPct('$pct', french: context.isFrench),
                          }),
                        ),
                        onPressed: () => _run(_all(pct)),
                      ),
                    for (final s in kept)
                      InputChip(
                        key: ValueKey('scenario-${s.id}'),
                        label: Text(s.name),
                        tooltip: context.tf(InvestTrades.scenarioRun, {'name': s.name}),
                        onPressed: () => _run(s.shocks),
                        onDeleted: () => widget.book.deleteScenario(s.id).catchError((Object e) {
                          if (e is Failure && context.mounted) _explain(context, e);
                        }),
                        deleteButtonTooltipMessage: context.tf(InvestTrades.scenarioForget, {
                          'name': s.name,
                        }),
                      ),
                  ],
                ),
                if (r != null) ...[
                  const SizedBox(height: Space.lg),
                  Text(
                    r.before == null || r.after == null
                        ? context.t(InvestTrades.whatIfUnknown)
                        : context.tf(InvestTrades.whatIfResult, {
                            'before': _money(r.before, r.baseCurrency),
                            'after': _money(r.after, r.baseCurrency),
                            'change': formatPct(r.changePct ?? '', french: context.isFrench),
                          }),
                    key: const ValueKey('whatif-result'),
                    style: const TextStyle(fontWeight: FontWeight.w600),
                  ),
                  const SizedBox(height: Space.sm),
                  for (final l in r.legs)
                    Row(
                      children: [
                        Expanded(child: Text(l.name, overflow: TextOverflow.ellipsis)),
                        Text(_money(l.after, r.baseCurrency), style: tabularFigures),
                      ],
                    ),
                  const SizedBox(height: Space.sm),
                  TextButton.icon(
                    key: const ValueKey('whatif-keep'),
                    onPressed: _keep,
                    icon: const Icon(LucideIcons.bookmark, size: 18),
                    label: Text(context.t(InvestTrades.saveScenario)),
                  ),
                ],
              ],
            ),
          ),
        ),
      ],
    );
  }
}

class _NameDialog extends StatefulWidget {
  const _NameDialog();

  @override
  State<_NameDialog> createState() => _NameDialogState();
}

class _NameDialogState extends State<_NameDialog> {
  final _name = TextEditingController();

  @override
  void dispose() {
    _name.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AlertDialog.adaptive(
    title: Text(context.t(InvestTrades.saveScenario)),
    content: Material(
      type: MaterialType.transparency,
      child: TextField(
        key: const ValueKey('scenario-name'),
        controller: _name,
        autofocus: true,
        decoration: InputDecoration(labelText: context.t(InvestTrades.scenarioName)),
      ),
    ),
    actions: [
      TextButton(
        onPressed: () => Navigator.of(context).pop(),
        child: Text(context.t(InvestTrades.cancel)),
      ),
      TextButton(
        key: const ValueKey('scenario-save'),
        onPressed: () => Navigator.of(context).pop(_name.text),
        child: Text(context.t(InvestTrades.save)),
      ),
    ],
  );
}

// ── this year's gains ──────────────────────────────────────────────────

class _Gains extends StatefulWidget {
  const _Gains({required this.book});
  final Book book;

  @override
  State<_Gains> createState() => _GainsState();
}

class _GainsState extends State<_Gains> {
  // Empty for the device's zone; otherwise the member's explicit IANA zone
  // for the next export only. Never stored: it is a choice, not member data.
  String _zone = '';

  Future<void> _share(BuildContext context) async {
    final box = context.findRenderObject() as RenderBox?;
    final origin = box == null ? null : box.localToGlobal(Offset.zero) & box.size;
    try {
      final csv = await widget.book.realizedCsv(zone: _zone);
      if (!context.mounted) return;
      if (!csv.trim().contains('\n')) {
        _say(context, context.t(InvestTrades.gainsNone));
        return;
      }
      await carry(csv, origin: origin);
    } on Failure catch (f) {
      if (!context.mounted) return;
      // With an explicit zone the only invalid input in this flow is the
      // zone itself; say so rather than the generic failure.
      if (f.kind == FailureKind.invalidMessage && _zone.trim().isNotEmpty) {
        _note(context, context.t(InvestTrades.gainsZoneInvalid));
      } else {
        _explain(context, f);
      }
    }
  }

  Future<void> _chooseZone() async {
    final chosen = await showDialog<String>(
      context: context,
      builder: (context) => const _ZoneDialog(),
    );
    if (chosen != null && mounted) setState(() => _zone = chosen);
  }

  @override
  Widget build(BuildContext context) {
    final t = DutivaTokens.of(context);
    final zoneLabel = _zone.trim().isEmpty
        ? context.t(InvestTrades.gainsZoneDevice)
        : context.tf(InvestTrades.gainsZoneNamed, {'zone': _zone.trim()});
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _heading(context, InvestTrades.gains),
        Text(context.t(InvestTrades.gainsHint), style: TextStyle(color: t.text2)),
        const SizedBox(height: Space.sm),
        OutlinedButton.icon(
          key: const ValueKey('gains-share'),
          onPressed: () => _share(context),
          icon: const Icon(LucideIcons.share2, size: 18),
          label: Text(context.t(InvestTrades.gainsExport)),
        ),
        const SizedBox(height: Space.xs),
        TextButton.icon(
          key: const ValueKey('gains-zone'),
          onPressed: _chooseZone,
          icon: const Icon(LucideIcons.globe, size: 16),
          label: Text(zoneLabel, key: const ValueKey('gains-zone-label')),
        ),
      ],
    );
  }
}

/// The export-time zone choice: the device's zone by default, or one named
/// IANA zone for this export only.
class _ZoneDialog extends StatefulWidget {
  const _ZoneDialog();

  @override
  State<_ZoneDialog> createState() => _ZoneDialogState();
}

class _ZoneDialogState extends State<_ZoneDialog> {
  final _field = TextEditingController();

  @override
  void dispose() {
    _field.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final t = DutivaTokens.of(context);
    return AlertDialog(
      title: Text(context.t(InvestTrades.gainsZoneTitle)),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(context.t(InvestTrades.gainsZoneBody), style: TextStyle(color: t.text2)),
          const SizedBox(height: Space.sm),
          TextField(
            key: const ValueKey('gains-zone-field'),
            controller: _field,
            autofocus: true,
            decoration: InputDecoration(
              labelText: context.t(InvestTrades.gainsZoneField),
              hintText: 'America/Toronto',
            ),
          ),
        ],
      ),
      actions: [
        TextButton(
          key: const ValueKey('gains-zone-device'),
          onPressed: () => Navigator.of(context).pop(''),
          child: Text(context.t(InvestTrades.gainsZoneUseDevice)),
        ),
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: Text(context.t(InvestTrades.cancel)),
        ),
        FilledButton(
          key: const ValueKey('gains-zone-use'),
          onPressed: () => Navigator.of(context).pop(_field.text.trim()),
          child: Text(context.t(InvestTrades.gainsZoneUseNamed)),
        ),
      ],
    );
  }
}
