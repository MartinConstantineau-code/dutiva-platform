-- Close self-promotion to staff. The portal_members RLS policies scope
-- writes to the member's own ROW, but not to COLUMNS — so a member could
-- update (or insert) their own row with is_staff = true and unlock every
-- is_staff() read path: handles, private notes, the queue, invites.
--
-- Fix at the grant layer, below RLS: the authenticated role keeps table
-- SELECT, but INSERT/UPDATE are re-granted only on the columns the client
-- actually writes. is_staff and welcome_posted_at stay service-role only.
-- Client writers today:
--   insert — portalAuth.ts         { user_id }
--   update — portalData.ts         display_name, locale, timezone, focus
--            CommunityPage.tsx     community_hide_bots

revoke insert, update on public.portal_members from authenticated, anon;

grant insert (user_id) on public.portal_members to authenticated;
grant update (display_name, locale, timezone, focus, community_hide_bots)
  on public.portal_members to authenticated;

-- After applying, check whether the hole was ever used:
--   select user_id, display_name from public.portal_members where is_staff;
