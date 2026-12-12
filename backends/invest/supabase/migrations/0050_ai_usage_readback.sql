-- 0050_ai_usage_readback — the holder's copy can include their AI usage and
-- telemetry rows. These tables record route, latency, tokens, cost metadata,
-- provider rung and outcome — never message text — so owner readback is a
-- transparency boundary, not a new exposure of content. Writes stay service-only.
begin;

create policy ai_usage_claims_owner_read on public.ai_usage_claims
  for select to authenticated
  using (user_id = (select auth.uid()) and (select public.invest_has_access()));

create policy ai_telemetry_events_owner_read on public.ai_telemetry_events
  for select to authenticated
  using (user_id = (select auth.uid()) and (select public.invest_has_access()));

revoke insert, update, delete on public.ai_usage_claims from authenticated, anon;
revoke insert, update, delete on public.ai_telemetry_events from authenticated, anon;

commit;
