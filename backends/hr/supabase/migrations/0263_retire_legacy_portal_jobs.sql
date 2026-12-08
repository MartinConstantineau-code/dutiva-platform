-- 0263: stop the old Invest, Wellness and PR portals' scheduled jobs.
--
-- Invest and Wellness run on their own projects now, and the HR web app no
-- longer has those portals (or PR's). Their jobs kept calling the copies of
-- invest-bot, invest-market-sync, health-habit-notify, pr-mentions-feed and
-- pr-geo-check left in this project: market fetches every 15 minutes on
-- weekdays, for nobody. The functions themselves were retired the same day
-- (they answer 410) and removed from this repo. The trigger_* SQL helpers and
-- the portals' tables are left as they are; nothing calls the helpers now.

do $retire$
declare
  j text;
begin
  foreach j in array array[
    'invest-bot-daily', 'invest-bot-midday',
    'invest-market-sync-daily', 'invest-market-sync-hour-news', 'invest-market-sync-quarter-hour',
    'health-streak-notify',
    'pr-mentions-sync', 'pr-geo-check'
  ] loop
    if exists (select 1 from cron.job where jobname = j) then
      perform cron.unschedule(j);
    end if;
  end loop;
end
$retire$;
