-- 0044_server_owned_book_rows — close the remaining direct-write paths
-- into server-owned ledger and valuation rows.
--
-- Clients record intent and their own inputs; fills, positions and daily
-- valuations are the server's ledger/verdicts. invest_order_fills and
-- invest_cash_events were already read-only in 0012. Positions and book
-- snapshots still carried the broad owner write policy from 0002, so a
-- client could forge inventory or portfolio history directly. Account
-- deletion is removed too: dropping an account cascades positions, fills
-- and cash events, erasing the ledger outside the server path.
--
-- The service role is unaffected; edge functions continue to write these
-- rows through the atomic settlement path.

begin;

revoke insert, update, delete on public.invest_positions from authenticated, anon;
revoke insert, update, delete on public.invest_book_snapshots from authenticated, anon;
revoke delete on public.invest_accounts from authenticated, anon;

commit;
