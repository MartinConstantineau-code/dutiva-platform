-- ADR-0005 (proposed): a cost per turn, logged.
--
-- portal_ai_prices holds the per-token price of each provider row as
-- data — input/output per million tokens, the currency, the date the
-- price was checked, and the page it came from. Prices live in a
-- migration, not in code, so a re-priced model is a data diff.
--
-- portal_ai_telemetry.est_cost is filled by a BEFORE INSERT trigger:
-- reported tokens x the row's price. A provider with no price row
-- logs NULL — never a guessed figure — and a call that reported no
-- tokens logs NULL too (it can't be priced). A side that reported
-- tokens but has no price nulls the whole estimate: pricing only the
-- known side would understate the call, and an understated cost is a
-- guess. A side with no tokens adds nothing, priced or not.
--
-- ai_cost_daily() is the staff read: per day, per route — calls,
-- tokens, summed cost. Aggregates only: no member ids, no bodies.

create table if not exists public.portal_ai_prices (
  provider_id text primary key references public.portal_ai_providers (id) on delete cascade,
  input_per_mtok numeric(14, 8),       -- per 1M tokens; null = unpriced side
  output_per_mtok numeric(14, 8),
  currency text not null default 'USD',
  checked_on date not null,
  source_url text not null
);
alter table public.portal_ai_prices enable row level security;

comment on table public.portal_ai_prices is
  'Per-provider token prices as data — per 1M tokens, with the date checked and the source page. A missing row means unpriced, and unpriced logs NULL cost, never a guess.';

-- Prices from the AWS Price List API, ca-central-1 offer files
-- (published 2026-11-11, read 2026-11-14). These are the rates for
-- the profile types actually seeded: the 'ca.' geo profile bills at
-- geo standard (global +10%), not the global rate, and in-region
-- ca-central-1 bills at the CAN1 rate — NOT the us-east-1 headline.
-- The marketing page (aws.amazon.com/bedrock/pricing/) shows the same
-- numbers but is JS-rendered; source_url names the file the figure
-- literally came from.
--   haiku 5.5 ca. geo : $0.11 / $0.55 per Mtok   (global: $0.10/$0.50)
--   nova lite ca. geo : $0.064 / $0.256 per Mtok (us-east-1: $0.06/$0.24)
--   cohere embed      : $0.10 in / n/a out — input tokens only
insert into public.portal_ai_prices (provider_id, input_per_mtok, output_per_mtok, currency, checked_on, source_url)
values
  ('bedrock_haiku', 0.11, 0.55, 'USD', '2026-11-14',
   'https://pricing.us-east-1.amazonaws.com/offers/v1.0/aws/AmazonBedrockFoundationModels/current/ca-central-1/index.json'),
  ('bedrock_nova', 0.064, 0.256, 'USD', '2026-11-14',
   'https://pricing.us-east-1.amazonaws.com/offers/v1.0/aws/AmazonBedrock/current/ca-central-1/index.json'),
  ('bedrock_embed', 0.10, null, 'USD', '2026-11-14',
   'https://pricing.us-east-1.amazonaws.com/offers/v1.0/aws/AmazonBedrockFoundationModels/current/ca-central-1/index.json')
on conflict (provider_id) do nothing;

alter table public.portal_ai_telemetry
  add column if not exists est_cost numeric(14, 8);

comment on column public.portal_ai_telemetry.est_cost is
  'Estimated cost of the call in the price row''s currency (USD today), from reported tokens x portal_ai_prices. Null when unpriced or uncounted — never a guess.';

create or replace function public.telemetry_est_cost()
returns trigger
language plpgsql
set search_path = public
as $$
declare
  price record;
begin
  if new.provider_id is null or (new.prompt_tokens is null and new.completion_tokens is null) then
    new.est_cost := null;
    return new;
  end if;
  select input_per_mtok, output_per_mtok into price
    from public.portal_ai_prices
   where provider_id = new.provider_id;
  if not found then
    new.est_cost := null;
  elsif (coalesce(new.prompt_tokens, 0) > 0 and price.input_per_mtok is null)
     or (coalesce(new.completion_tokens, 0) > 0 and price.output_per_mtok is null) then
    -- a side reported tokens but has no price: pricing only the known
    -- side would understate the call. NULL, not a partial sum.
    new.est_cost := null;
  else
    new.est_cost :=
      (coalesce(new.prompt_tokens, 0) * coalesce(price.input_per_mtok, 0)
     + coalesce(new.completion_tokens, 0) * coalesce(price.output_per_mtok, 0)) / 1000000.0;
  end if;
  return new;
end;
$$;

drop trigger if exists portal_ai_telemetry_cost on public.portal_ai_telemetry;
create trigger portal_ai_telemetry_cost
  before insert on public.portal_ai_telemetry
  for each row execute function public.telemetry_est_cost();

create or replace function public.ai_cost_daily(since date default (current_date - 30))
returns table (
  day date,
  route text,
  calls bigint,
  prompt_tokens bigint,
  completion_tokens bigint,
  est_cost numeric
)
language plpgsql
stable
security definer
set search_path = public
as $$
begin
  if not public.is_staff() then
    raise exception 'staff only' using errcode = '42501';
  end if;
  return query
    select t.created_at::date,
           t.route,
           count(*)::bigint,
           coalesce(sum(t.prompt_tokens), 0)::bigint,
           coalesce(sum(t.completion_tokens), 0)::bigint,
           sum(t.est_cost)
      from public.portal_ai_telemetry t
     where t.created_at::date >= since
     group by t.created_at::date, t.route
     order by t.created_at::date desc, t.route;
end;
$$;

revoke all on function public.ai_cost_daily(date) from public, anon;
grant execute on function public.ai_cost_daily(date) to authenticated;
