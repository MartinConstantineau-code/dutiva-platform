-- 0058 — Charter unsent working copies move to the `charter.unsent_draft`
-- meta sidecar. There is no table change; the version boundary keeps an
-- older build, which would not read that sidecar, from silently treating
-- the server row as the member's unsent work.
select 1;
