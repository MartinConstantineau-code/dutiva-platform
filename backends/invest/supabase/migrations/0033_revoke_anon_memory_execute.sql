-- 0033: memory RPCs and the access helper require a signed-in holder.
-- They remain executable by authenticated callers; anonymous execution was only
-- an accidental consequence of Supabase's broad default function grants.

revoke execute on function public.invest_has_access() from anon;
revoke execute on function public.invest_memory_confirm(uuid) from anon;
revoke execute on function public.invest_memory_revoke_all() from anon;
revoke execute on function public.invest_memory_set_consent(uuid, boolean) from anon;
