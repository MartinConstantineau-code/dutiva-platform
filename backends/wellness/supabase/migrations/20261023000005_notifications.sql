-- Notifications: member-configured reminders, neurodivergent-friendly.
--
-- Model inversions vs. typical engagement pings: opt-in only, member-chosen
-- fixed time (never adaptive), skip-if-done before every send, one
-- notification in flight, silent delivery, silent expiry. The member sets
-- the rhythm; the product never decides when.
--
-- TWO MANUAL STEPS before the schedule does anything:
--   1. select vault.create_secret('<NOTIFY_CRON_KEY>', 'portal_notify_key',
--        'Cron key used by the portal-notify trigger');
--      (a random shared secret — also set as the NOTIFY_CRON_KEY function
--       secret; deliberately not the service-role key)
--   2. supabase functions deploy portal-notify + set VAPID_* secrets.
-- Until the secret exists the trigger warns and returns — a missing secret
-- is a no-op, not a 15-minute error loop.

create table if not exists public.portal_notification_prefs (
  user_id uuid not null default auth.uid() references auth.users (id) on delete cascade,
  checkin_enabled boolean not null default false,
  habits_enabled boolean not null default false,
  -- member-local wall-clock time, e.g. 19:30; interpreted in the
  -- portal_members.timezone the member already sets
  time_local time not null default '19:30',
  -- weekday bitmask: Mon=1, Tue=2, Wed=4, Thu=8, Fri=16, Sat=32, Sun=64; 127 = daily
  days smallint not null default 127,
  -- "quiet week": pause through this member-local date (inclusive) without
  -- losing the settings
  quiet_until date,
  -- dedupe: last member-local day a push actually went out — a cron tick
  -- straddling the window edge must never ping twice in one day
  last_sent_on date,
  updated_at timestamptz not null default now(),
  primary key (user_id)
);

alter table public.portal_notification_prefs enable row level security;

create policy portal_notification_prefs_select on public.portal_notification_prefs
  for select using (auth.uid() = user_id);
create policy portal_notification_prefs_insert on public.portal_notification_prefs
  for insert with check (auth.uid() = user_id);
create policy portal_notification_prefs_update on public.portal_notification_prefs
  for update using (auth.uid() = user_id);
create policy portal_notification_prefs_delete on public.portal_notification_prefs
  for delete using (auth.uid() = user_id);

-- Push endpoints — the one server-stored artifact notifications need.
-- An address, not record content: deleted on opt-out, pruned when the
-- browser's push service reports it dead.
create table if not exists public.portal_push_subscriptions (
  id uuid primary key default gen_random_uuid(),
  user_id uuid not null default auth.uid() references auth.users (id) on delete cascade,
  endpoint text not null unique,
  p256dh text not null,
  auth text not null,
  created_at timestamptz not null default now()
);

alter table public.portal_push_subscriptions enable row level security;

create policy portal_push_subscriptions_select on public.portal_push_subscriptions
  for select using (auth.uid() = user_id);
create policy portal_push_subscriptions_insert on public.portal_push_subscriptions
  for insert with check (auth.uid() = user_id);
create policy portal_push_subscriptions_delete on public.portal_push_subscriptions
  for delete using (auth.uid() = user_id);

-- ── Cron → edge function, same pattern as the sibling project's
--    trigger_law_monitor: pg_cron → SECURITY DEFINER → vault key →
--    net.http_post. The schedule lives beside the data it acts on.
create extension if not exists pg_cron;
create extension if not exists pg_net;

create or replace function public.trigger_portal_notify() returns void
language plpgsql
security definer
set search_path = pg_catalog, public
as $$
declare
  v_key text;
begin
  select decrypted_secret into v_key
    from vault.decrypted_secrets
   where name = 'portal_notify_key';

  if v_key is null or length(btrim(v_key)) = 0 then
    raise warning '[portal-notify] vault secret "portal_notify_key" is not set; skipping run';
    return;
  end if;

  -- Two layers: the gateway requires any bearer (the publishable anon
  -- key is public by design — it ships in every bundle), and the
  -- function itself checks x-notify-key against NOTIFY_CRON_KEY.
  perform net.http_post(
    url     := 'https://oxvlggxlovwcdrzfgmcm.supabase.co/functions/v1/portal-notify',
    headers := jsonb_build_object(
      'Content-Type',  'application/json',
      'Authorization', 'Bearer sb_publishable_QKsu3lAn0COaR8RPwr5rXw_OWm02K__',
      'x-notify-key', v_key
    ),
    body    := '{}'::jsonb,
    timeout_milliseconds := 15000
  );
end;
$$;

revoke all on function public.trigger_portal_notify() from public;
revoke all on function public.trigger_portal_notify() from anon, authenticated;
grant execute on function public.trigger_portal_notify() to service_role;

-- Every 15 minutes: the function decides what is due per member-local time,
-- so the schedule itself stays dumb.
select cron.schedule('portal-notify', '*/15 * * * *', $$select public.trigger_portal_notify()$$);
