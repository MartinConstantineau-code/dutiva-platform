-- 0053_guidance_documents — shared, source-cited official-guidance document
-- excerpts used by research-only evidence atoms. The rows contain public
-- market/issuer evidence only: no holder thesis, position, note, or account
-- fact. Internal holders read; the service role writes.

begin;

create table if not exists public.invest_guidance_documents (
  id text not null,
  extractor_version text not null,
  asset_class text not null default 'equity' check (asset_class in ('equity','etf','crypto','bond','cash','other')),
  symbol text not null,
  source text not null check (source in ('sec_edgar','globenewswire')),
  title text not null,
  url text not null check (url ~ '^https://'),
  published_at timestamptz not null,
  excerpt text not null check (length(trim(excerpt)) between 30 and 4000),
  fetched_at timestamptz not null default now(),
  primary key (id, extractor_version)
);

create index if not exists invest_guidance_documents_symbol_date_idx
  on public.invest_guidance_documents (symbol, published_at desc);

alter table public.invest_guidance_documents enable row level security;

create policy invest_guidance_documents_internal_read
  on public.invest_guidance_documents
  for select to authenticated
  using (
    (select public.invest_has_access())
    and (select public.invest_is_internal())
  );

revoke all on public.invest_guidance_documents from anon;
revoke insert, update, delete on public.invest_guidance_documents from authenticated;

commit;
