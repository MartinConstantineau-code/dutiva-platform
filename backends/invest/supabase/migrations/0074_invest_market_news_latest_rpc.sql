-- Server-scoped latest Invest headlines. A holder's symbol scope can be
-- thousands of entries; encoding it in a PostgREST `in.(...)` URL makes the
-- request line grow until intermediaries or the HTTP server reject it. The
-- scope is therefore posted to one member-authenticated RPC, while RLS on
-- the underlying shared table still decides readability. The function returns
-- the same global newest-first top slice the direct table read intended.

create or replace function public.invest_market_news_latest(
  p_symbols text[] default array[]::text[],
  p_limit integer default 100
) returns table (
  id uuid,
  symbol text,
  title text,
  url text,
  source text,
  published_at timestamptz,
  via_theme text,
  kind text
)
language sql
stable
security invoker
set search_path = public
as $$
  select
    n.id,
    n.symbol,
    n.title,
    n.url,
    n.source,
    n.published_at,
    n.via_theme,
    n.kind
  from public.invest_market_news n
  where n.symbol = ''
     or n.symbol = any(coalesce(p_symbols, array[]::text[]))
  order by n.published_at desc nulls last, n.id
  limit least(greatest(coalesce(p_limit, 100), 0), 100)
$$;

revoke execute on function public.invest_market_news_latest(text[], integer)
  from public, anon, authenticated;
grant execute on function public.invest_market_news_latest(text[], integer)
  to authenticated;

comment on function public.invest_market_news_latest(text[], integer) is
  'Latest global-market and member-scoped Invest headlines as one bounded server-side set; the symbol scope is posted because encoding it in a request URL does not scale.';
