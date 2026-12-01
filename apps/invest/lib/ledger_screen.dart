import 'package:dutiva_bridge/dutiva_bridge.dart';
import 'package:dutiva_design/dutiva_design.dart';
import 'package:dutiva_l10n/dutiva_l10n.dart';
import 'package:dutiva_l10n/invest.dart';
import 'package:material_ui/material_ui.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import 'account_form.dart';
import 'book.dart';
import 'portfolio_view.dart';
import 'failures.dart';
import 'record_sheet.dart';
import 'adaptive.dart';
import 'amounts.dart';
import 'strings.dart';
import 'trades_screen.dart';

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
            title: Text(context.t(S.portfolioTab)),
            actions: [if (!book.preview) _SyncButton(book: book)],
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
          ? const SizedBox.square(
              dimension: 18,
              child: CircularProgressIndicator.adaptive(strokeWidth: 2),
            )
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
    if (book.preview) {
      return Container(
        margin: const EdgeInsets.only(bottom: Space.md),
        padding: const EdgeInsets.all(Space.md),
        decoration: BoxDecoration(
          color: t.raised,
          borderRadius: BorderRadius.circular(Radii.panel),
          border: Border.all(color: t.line),
        ),
        child: Row(
          children: [
            Icon(LucideIcons.eye, size: 18, color: t.text2),
            const SizedBox(width: Space.sm),
            Expanded(
              child: Text(context.t(S.previewBanner), style: TextStyle(color: t.text2)),
            ),
          ],
        ),
      );
    }
    final failure = book.syncFailure;
    if (failure != null) {
      // A degraded sync is a chip, not a banner: Invest's brand keeps
      // full-width banners for states that block the member.
      final offline = failure.kind == FailureKind.offline;
      final tone = offline ? t.text2 : t.warn;
      return Padding(
        padding: const EdgeInsets.only(bottom: Space.md),
        child: Align(
          alignment: AlignmentDirectional.centerStart,
          child: Container(
            key: const ValueKey('sync-chip'),
            padding: const EdgeInsets.symmetric(horizontal: Space.md, vertical: Space.xs + 2),
            decoration: BoxDecoration(
              color: offline ? null : t.warn.withValues(alpha: 0.11),
              borderRadius: BorderRadius.circular(Radii.pill),
              border: Border.all(color: offline ? t.lineStrong : tone),
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(
                  offline ? LucideIcons.cloudOff : LucideIcons.circleAlert,
                  size: 14,
                  color: tone,
                ),
                const SizedBox(width: Space.sm),
                Flexible(
                  child: Text(
                    context.t(failureMessage(failure)),
                    style: TextStyle(color: tone, fontSize: TypeScale.bodySmall),
                  ),
                ),
              ],
            ),
          ),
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
      child: Text(
        context.tf(msg, values),
        style: TextStyle(color: t.text3, fontSize: TypeScale.bodySmall),
      ),
    );
  }
}

/// Cash per currency across accounts. Shown only with two or more accounts;
/// with one, the account card already says it.
class _Totals extends StatelessWidget {
  const _Totals({required this.book});
  final Book book;

  @override
  Widget build(BuildContext context) {
    final t = DutivaTokens.of(context);
    return Padding(
      padding: const EdgeInsets.only(bottom: Space.lg),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(context.t(S.totalCash), style: TextStyle(color: t.text2)),
          for (final total in book.totals) ...[
            Text(
              shownMoney(context, book, total.synced, total.currency),
              style: dataStyle(size: TypeScale.heroSmall, weight: FontWeight.w600),
            ),
            Text(
              [
                context.tf(plural(total.accounts, S.totalAccountsOne, S.totalAccounts), {
                  'count': '${total.accounts}',
                }),
                if (total.pendingCount > 0)
                  context.tf(S.afterPending, {
                    'amount': shownMoney(context, book, total.projected, total.currency),
                    'count': '${total.pendingCount}',
                  }),
              ].join(' · '),
              style: dataStyle(
                size: TypeScale.bodySmall,
                color: total.pendingCount > 0 ? t.status('pending') : t.text3,
              ),
            ),
            const SizedBox(height: Space.sm),
          ],
        ],
      ),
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
    return RefreshIndicator.adaptive(
      onRefresh: book.sync,
      child: ListView(
        padding: const EdgeInsets.all(Space.lg),
        children: [
          _SyncStatus(book: book),
          PortfolioHero(book: book),
          HoldingsCard(book: book),
          TradesCard(book: book),
          Padding(
            padding: const EdgeInsets.only(bottom: Space.sm),
            child: Text(
              context.t(S.ledgerTitle),
              style: const TextStyle(fontWeight: FontWeight.w600),
            ),
          ),
          if (book.accounts.length > 1) _Totals(book: book),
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
                              if (a.kind == 'paper')
                                Text(
                                  context.t(S.practice),
                                  style: TextStyle(color: t.text3, fontSize: TypeScale.bodySmall),
                                ),
                              if (a.pendingCount > 0)
                                Text(
                                  context.tf(S.afterPending, {
                                    'amount': shownMoney(
                                      context,
                                      book,
                                      a.projectedBalance,
                                      a.currency,
                                    ),
                                    'count': '${a.pendingCount}',
                                  }),
                                  style: dataStyle(
                                    size: TypeScale.bodySmall,
                                    color: t.status('pending'),
                                  ),
                                ),
                            ],
                          ),
                        ),
                        Text(
                          shownMoney(context, book, a.syncedBalance, a.currency),
                          style: dataStyle(size: TypeScale.dataLarge),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          if (!book.preview)
            Align(
              alignment: AlignmentDirectional.centerStart,
              child: TextButton.icon(
                key: const ValueKey('account-add'),
                onPressed: () => showAccountForm(context, book),
                icon: const Icon(LucideIcons.plus, size: 16),
                label: Text(context.t(S.addAccount)),
              ),
            ),
          const SizedBox(height: Space.lg),
          Text(
            context.t(S.ledgerFootnote),
            style: TextStyle(color: t.text3, fontSize: TypeScale.label),
          ),
          const SizedBox(height: Space.sm),
          Text(
            context.t(S.disclaimer),
            style: TextStyle(color: t.text3, fontSize: TypeScale.label),
          ),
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
            actions: [if (!book.preview) _SyncButton(book: book)],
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
            return RefreshIndicator.adaptive(
              onRefresh: book.sync,
              child: ListView(
                padding: const EdgeInsets.fromLTRB(Space.lg, Space.lg, Space.lg, 96),
                children: [
                  Row(
                    children: [
                      Expanded(
                        child: Text(context.t(S.balance), style: TextStyle(color: t.text2)),
                      ),
                      if (!book.preview)
                        TextButton.icon(
                          key: const ValueKey('account-rename'),
                          onPressed: () => showAccountForm(context, book, existing: account),
                          icon: const Icon(LucideIcons.pencil, size: 16),
                          label: Text(context.t(S.renameAccount)),
                        ),
                    ],
                  ),
                  Text(
                    shownMoney(context, book, account.syncedBalance, account.currency),
                    style: dataStyle(size: TypeScale.hero, weight: FontWeight.w600),
                  ),
                  if (account.pendingCount > 0)
                    Text(
                      context.tf(S.afterPending, {
                        'amount': shownMoney(
                          context,
                          book,
                          account.projectedBalance,
                          account.currency,
                        ),
                        'count': '${account.pendingCount}',
                      }),
                      style: dataStyle(color: t.status('pending')),
                    ),
                  const SizedBox(height: Space.xl),
                  if (snap.hasData && entries.isEmpty)
                    Text(context.t(S.noEntries), style: TextStyle(color: t.text2)),
                  for (final (i, e) in entries.indexed) ...[
                    // A month header wherever the month changes (newest first).
                    if (i == 0 ||
                        formatMonth(entries[i - 1].createdAt, french: fr) !=
                            formatMonth(e.createdAt, french: fr))
                      Padding(
                        padding: EdgeInsets.only(top: i == 0 ? 0 : Space.lg, bottom: Space.xs),
                        child: Text(
                          formatMonth(e.createdAt, french: fr),
                          style: TextStyle(
                            color: t.text3,
                            fontSize: TypeScale.label,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ),
                    _EntryTile(book: book, entry: e),
                  ],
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

  static final _compact = TextButton.styleFrom(
    padding: const EdgeInsets.symmetric(horizontal: Space.sm),
    visualDensity: VisualDensity.compact,
  );

  Future<void> _cancel(BuildContext context) async {
    final ok = await confirm(
      context,
      title: context.t(S.cancelEntry),
      body: context.t(S.cancelEntryBody),
      confirmLabel: context.t(S.cancelEntry),
      cancelLabel: context.t(S.keepEntry),
      destructive: true,
    );
    if (!ok || !context.mounted) return;
    Feel.commit();
    // The tile is gone once the book reloads: read what the snack bar
    // needs before awaiting.
    final messenger = ScaffoldMessenger.of(context);
    final locale = Localizations.localeOf(context);
    try {
      await book.cancel(entry.id);
      messenger.showSnackBar(SnackBar(content: Text(S.entryCancelled.of(locale))));
    } on Failure catch (f) {
      messenger.showSnackBar(SnackBar(content: Text(failureMessage(f).of(locale))));
    }
  }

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
    final amount = shownMoney(context, book, entry.amount, entry.currency);

    final subtitle = <Widget>[
      Text(
        formatWhen(entry.createdAt, french: fr),
        style: TextStyle(color: t.text3, fontSize: TypeScale.label),
      ),
      if (entry.note != null) Text(entry.note!, style: TextStyle(color: t.text2)),
      if (pending)
        Row(
          children: [
            Icon(LucideIcons.clock, size: 14, color: t.status('pending')),
            const SizedBox(width: Space.xs),
            Flexible(
              child: Text(
                context.t(S.pending),
                style: TextStyle(color: t.status('pending'), fontSize: TypeScale.bodySmall),
              ),
            ),
          ],
        ),
      if (rejected)
        Text(
          context.tf(S.rejected, {'reason': context.t(investErrorMessage(entry.error))}),
          style: TextStyle(color: t.status('rejected'), fontSize: TypeScale.bodySmall),
        ),
      // Actions sit under the text, not beside the amount: a long French
      // label there would squeeze the description to a word per line.
      if (entry.cancellable || rejected)
        Align(
          alignment: AlignmentDirectional.centerStart,
          child: entry.cancellable
              ? TextButton(
                  onPressed: () => _cancel(context),
                  style: _compact,
                  child: Text(context.t(S.cancelEntry)),
                )
              : TextButton.icon(
                  onPressed: () => book.dismiss(entry.id),
                  style: _compact,
                  icon: const Icon(LucideIcons.x, size: 16),
                  label: Text(context.t(S.dismiss)),
                ),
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
                // A move always carries its sign: hue never shows direction alone.
                Text(
                  out ? '−$amount' : '+$amount',
                  style: dataStyle().copyWith(
                    decoration: rejected ? TextDecoration.lineThrough : null,
                  ),
                ),
                if (entry.balanceAfter != null)
                  Text(
                    context.tf(S.balanceAfter, {
                      'amount': shownMoney(context, book, entry.balanceAfter!, entry.currency),
                    }),
                    style: dataStyle(size: TypeScale.label, color: t.text3),
                  ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}
