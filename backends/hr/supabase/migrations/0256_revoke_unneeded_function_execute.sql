-- 0256: remove execute grants that were never part of the RPC contract.
--
-- Supabase's default privileges can leave every new function executable by
-- both API roles. These functions are either trigger internals or require a
-- signed-in caller/auth.uid(), so anonymous direct execution is unnecessary.
-- The public token-based signing RPCs intentionally remain executable by anon.

revoke execute on function public._health_grant_dutiva_staff() from anon, authenticated;
revoke execute on function public._invest_grant_owner_access() from anon, authenticated;
revoke execute on function public._pr_grant_dutiva_staff() from anon, authenticated;

revoke execute on function public.active_org_member_role(uuid) from anon;
revoke execute on function public.apply_hr_document_signature(text, text, text, text, text) from anon;
revoke execute on function public.claim_org_invitations() from anon;
revoke execute on function public.decline_hr_document_signature(text, text) from anon;
revoke execute on function public.invest_wipe_account() from anon;
revoke execute on function public.org_member_directory(uuid) from anon;
revoke execute on function public.record_hr_document_signature_view(text) from anon;
revoke execute on function public.user_is_dutiva_staff(uuid) from anon;
