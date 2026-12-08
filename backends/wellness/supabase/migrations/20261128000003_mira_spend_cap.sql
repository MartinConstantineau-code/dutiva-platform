-- 20261128000003: a conservative default monthly AI spend ceiling. The
-- existing ceiling machinery sums portal_ai_telemetry.est_cost in SQL; this
-- migration only ensures a ceiling exists where the founder has not already
-- chosen one. Martin can raise the amount in portal_settings.

insert into public.portal_settings (key, value)
values ('mira_monthly_ceiling', '{"amount": 25, "currency": "USD"}'::jsonb)
on conflict (key) do nothing;
