import 'package:dutiva_bridge/dutiva_bridge.dart';
import 'package:dutiva_design/dutiva_design.dart';
import 'package:dutiva_l10n/dutiva_l10n.dart';
import 'package:flutter/material.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import 'book.dart';
import 'failures.dart';
import 'format.dart';
import 'record_sheet.dart';
import 'strings.dart';

/// The cash ledger. Phone: account list, tap through to its ledger.
/// Wide (tablet, laptop window, desktop): list and ledger side by side.
class LedgerScreen extends StatefulWidget {
  const LedgerScreen({super.key, required this.book});
  final Book book;

  @override
  State<LedgerScreen> createState() => _LedgerScreenState();
}

class _LedgerScreenState extends State<LedgerScreen> {
  String? _selectedId;

  Book get book => widget.book;

  Future<void> _confirmSignOut() async {
    final pending = book.pendingCount;
    final ok = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        title: Text(c.t(S.signOut)),
        content: Text(
          pending > 0 ? c.tf(S.signOutPending, {'count': '$pending'}) : c.t(S.signOutConfirm),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(c, false), child: Text(c.t(S.cancel))),
          FilledButton(onPressed: () => Navigator.pop(c, true), child: Text(c.t(S.signOut))),
        ],
      ),
    );
    if (ok == true) await book.signOut();
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: book,
      builder: (context, _) {
        final wide = MediaQuery.sizeOf(context).width >= wideBreakpoint;
        final accounts = book.accounts;
        final selected =
            accounts.where((a) => a.id == _selectedId).firstOrNull ??
            (wide ? accounts.firstOrNull : null);

        final list = _AccountList(
          book: book,
          selectedId: wide ? selected?.id : null,
          onSelect: (a) {
            if (wide) {
              setState(() => _selectedId = a.id);
            } else {
              Navigator.of(context).push(
                MaterialPageRoute<void>(
                  builder: (_) => _AccountPage(book: book, accountId: a.id),
                ),
              );
            }
          },
        );

        return Scaffold(
          appBar: AppBar(
            title: Text(context.t(S.ledgerTitle)),
            actions: [
              _SyncButton(book: book),
              IconButton(
                tooltip: context.t(S.signOut),
                icon: const Icon(LucideIcons.logOut),
                onPressed: _confirmSignOut,
              ),
            ],
          ),
          body: SafeArea(
            child: wide
                ? Row(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      SizedBox(width: 360, child: list),
                      VerticalDivider(width: 1, color: DutivaTokens.of(context).line),
                      Expanded(
                        child: selected == null
                            ? Center(child: Text(context.t(S.pickAccount)))
                            : _AccountLedger(book: book, account: selected),
                      ),
                    ],
                  )
                : list,
          ),
        );
      },
    );
  }
}

class _SyncButton extends StatelessWidget {
  const _SyncButton({required this.book});
  final Book book;

  @override
  Widget build(BuildContext context) {
    return IconButton(
      tooltip: context.t(book.syncing ? S.syncing : S.syncNow),
      onPressed: book.syncing ? null : book.sync,
      icon: book.syncing
          ? const SizedBox.square(dimension: 18, child: CircularProgressIndicator(strokeWidth: 2))
          : const Icon(LucideIcons.refreshCw),
    );
  }
}

class _SyncStatus extends StatelessWidget {
  const _SyncStatus({required this.book});
  final Book book;

  @override
  Widget build(BuildContext context) {
    final t = DutivaTokens.of(context);
    final failure = book.syncFailure;
    if (failure != null) {
      final offline = failure.kind == FailureKind.offline;
      return Container(
        margin: const EdgeInsets.only(bottom: Space.md),
        padding: const EdgeInsets.all(Space.md),
        decoration: BoxDecoration(
          color: t.raised,
          borderRadius: BorderRadius.circular(8),
          border: Border.all(color: offline ? t.line : t.warn),
        ),
        child: Row(
          children: [
            Icon(
              offline ? LucideIcons.cloudOff : LucideIcons.circleAlert,
              size: 18,
              color: offline ? t.text2 : t.warn,
            ),
            const SizedBox(width: Space.sm),
            Expanded(
              child: Text(context.t(failureMessage(failure)), style: TextStyle(color: t.text2)),
            ),
          ],
        ),
      );
    }
    final at = book.lastSyncAt;
    final when = at == null ? null : DateTime.tryParse(at);
    final Msg msg;
    final values = <String, String>{};
    if (when == null) {
      msg = S.neverSynced;
    } else {
      final mins = DateTime.now().difference(when).inMinutes;
      if (mins < 1) {
        msg = S.syncedJustNow;
      } else if (mins < 60) {
        msg = S.syncedMinutes;
        values['n'] = '$mins';
      } else {
        msg = S.syncedAt;
        values['time'] = formatWhen(at!, french: context.isFrench);
      }
    }
    return Padding(
      padding: const EdgeInsets.only(bottom: Space.md),
      child: Text(context.tf(msg, values), style: TextStyle(color: t.text3, fontSize: 13)),
    );
  }
}

class _AccountList extends StatelessWidget {
  const _AccountList({required this.book, required this.onSelect, this.selectedId});
  final Book book;
  final ValueChanged<Account> onSelect;
  final String? selectedId;

  @override
  Widget build(BuildContext context) {
    final t = DutivaTokens.of(context);
    final fr = context.isFrench;
    return RefreshIndicator(
      onRefresh: book.sync,
      child: ListView(
        padding: const EdgeInsets.all(Space.lg),
        children: [
          _SyncStatus(book: book),
          if (book.accounts.isEmpty)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: Space.xxl),
              child: Text(context.t(S.noAccounts), style: TextStyle(color: t.text2, height: 1.4)),
            ),
          for (final a in book.accounts)
            Padding(
              padding: const EdgeInsets.only(bottom: Space.md),
              child: Card(
                color: a.id == selectedId ? t.signalSoft : null,
                clipBehavior: Clip.antiAlias,
                child: InkWell(
                  onTap: () => onSelect(a),
                  child: Padding(
                    padding: const EdgeInsets.all(Space.lg),
                    child: Row(
                      children: [
                        Icon(LucideIcons.wallet, color: t.text2),
                        const SizedBox(width: Space.md),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(a.name, style: const TextStyle(fontWeight: FontWeight.w600)),
                              if (a.pendingCount > 0)
                                Text(
                                  context.tf(S.afterPending, {
                                    'amount': formatMoney(
                                      a.projectedBalance,
                                      a.currency,
                                      french: fr,
                                    ),
                                    'count': '${a.pendingCount}',
                                  }),
                                  style: TextStyle(
                                    color: t.warn,
                                    fontSize: 13,
                                    fontFeatures: moneyFigures,
                                  ),
                                ),
                            ],
                          ),
                        ),
                        Text(
                          formatMoney(a.syncedBalance, a.currency, french: fr),
                          style: const TextStyle(fontSize: 17, fontFeatures: moneyFigures),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          const SizedBox(height: Space.lg),
          Text(context.t(S.ledgerFootnote), style: TextStyle(color: t.text3, fontSize: 12)),
        ],
      ),
    );
  }
}

/// Phone: one account's ledger as its own page.
class _AccountPage extends StatelessWidget {
  const _AccountPage({required this.book, required this.accountId});
  final Book book;
  final String accountId;

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: book,
      builder: (context, _) {
        final account = book.accounts.where((a) => a.id == accountId).firstOrNull;
        return Scaffold(
          appBar: AppBar(
            title: Text(account?.name ?? ''),
            actions: [_SyncButton(book: book)],
          ),
          body: SafeArea(
            child: account == null
                ? Center(child: Text(context.t(S.errAccount)))
                : _AccountLedger(book: book, account: account),
          ),
        );
      },
    );
  }
}

class _AccountLedger extends StatelessWidget {
  const _AccountLedger({required this.book, required this.account});
  final Book book;
  final Account account;

  @override
  Widget build(BuildContext context) {
    final t = DutivaTokens.of(context);
    final fr = context.isFrench;
    return Stack(
      children: [
        FutureBuilder<List<Entry>>(
          // Keyed on the book's revision: reloads after every record or sync.
          key: ValueKey('${account.id}:${book.revision}'),
          future: book.entries(account.id),
          builder: (context, snap) {
            final entries = snap.data ?? const <Entry>[];
            return RefreshIndicator(
              onRefresh: book.sync,
              child: ListView(
                padding: const EdgeInsets.fromLTRB(Space.lg, Space.lg, Space.lg, 96),
                children: [
                  Text(context.t(S.balance), style: TextStyle(color: t.text2)),
                  Text(
                    formatMoney(account.syncedBalance, account.currency, french: fr),
                    style: const TextStyle(
                      fontSize: 34,
                      fontWeight: FontWeight.w600,
                      fontFeatures: moneyFigures,
                    ),
                  ),
                  if (account.pendingCount > 0)
                    Text(
                      context.tf(S.afterPending, {
                        'amount': formatMoney(
                          account.projectedBalance,
                          account.currency,
                          french: fr,
                        ),
                        'count': '${account.pendingCount}',
                      }),
                      style: TextStyle(color: t.warn, fontFeatures: moneyFigures),
                    ),
                  const SizedBox(height: Space.xl),
                  if (snap.hasData && entries.isEmpty)
                    Text(context.t(S.noEntries), style: TextStyle(color: t.text2)),
                  for (final e in entries) _EntryTile(book: book, entry: e),
                ],
              ),
            );
          },
        ),
        Positioned(
          right: Space.lg,
          bottom: Space.lg,
          child: FloatingActionButton.extended(
            onPressed: () => showRecordSheet(context, book, account),
            icon: const Icon(LucideIcons.plus),
            label: Text(context.t(S.record)),
          ),
        ),
      ],
    );
  }
}

class _EntryTile extends StatelessWidget {
  const _EntryTile({required this.book, required this.entry});
  final Book book;
  final Entry entry;

  @override
  Widget build(BuildContext context) {
    final t = DutivaTokens.of(context);
    final fr = context.isFrench;
    final out = entry.kind == 'withdrawal';
    final label = switch (entry.kind) {
      'withdrawal' => S.withdrawal,
      'dividend' => S.dividend,
      _ => S.deposit,
    };
    final pending = entry.state == 'pending';
    final rejected = entry.state == 'rejected';
    final amount = formatMoney(entry.amount, entry.currency, french: fr);

    final subtitle = <Widget>[
      Text(
        formatWhen(entry.createdAt, french: fr),
        style: TextStyle(color: t.text3, fontSize: 12),
      ),
      if (entry.note != null) Text(entry.note!, style: TextStyle(color: t.text2)),
      if (pending)
        Row(
          children: [
            Icon(LucideIcons.clock, size: 14, color: t.warn),
            const SizedBox(width: Space.xs),
            Text(context.t(S.pending), style: TextStyle(color: t.warn, fontSize: 13)),
          ],
        ),
      if (rejected)
        Text(
          context.tf(S.rejected, {'reason': context.t(rejectedMessage(entry.error ?? ''))}),
          style: TextStyle(color: t.neg, fontSize: 13),
        ),
    ];

    return Opacity(
      opacity: rejected ? 0.75 : 1,
      child: Container(
        padding: const EdgeInsets.symmetric(vertical: Space.md),
        decoration: BoxDecoration(
          border: Border(bottom: BorderSide(color: t.line)),
        ),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Icon(
              out ? LucideIcons.arrowUpRight : LucideIcons.arrowDownLeft,
              size: 20,
              color: out ? t.text2 : t.pos,
            ),
            const SizedBox(width: Space.md),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(context.t(label), style: const TextStyle(fontWeight: FontWeight.w500)),
                  ...subtitle,
                ],
              ),
            ),
            Column(
              crossAxisAlignment: CrossAxisAlignment.end,
              children: [
                Text(
                  out ? '−$amount' : amount,
                  style: TextStyle(
                    fontFeatures: moneyFigures,
                    decoration: rejected ? TextDecoration.lineThrough : null,
                  ),
                ),
                if (entry.balanceAfter != null)
                  Text(
                    context.tf(S.balanceAfter, {
                      'amount': formatMoney(entry.balanceAfter!, entry.currency, french: fr),
                    }),
                    style: TextStyle(color: t.text3, fontSize: 12, fontFeatures: moneyFigures),
                  ),
                if (rejected)
                  TextButton.icon(
                    onPressed: () => book.dismiss(entry.id),
                    icon: const Icon(LucideIcons.x, size: 16),
                    label: Text(context.t(S.dismiss)),
                  ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}
