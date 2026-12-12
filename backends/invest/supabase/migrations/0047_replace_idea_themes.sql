-- 0047_replace_idea_themes — replacing the internal research theme list is
-- one database transaction. The edge used to delete the holder's rows and
-- then insert the new list; a failed insert left the list empty.
begin;

create or replace function public.invest_replace_idea_themes(
  p_user uuid,
  p_themes text[]
) returns void
language plpgsql security definer set search_path = public as $$
begin
  if p_themes is null or cardinality(p_themes) = 0 or cardinality(p_themes) > 8 then
    raise exception 'invalid_theme';
  end if;
  if exists (
    select 1 from unnest(p_themes) theme
    where char_length(btrim(theme)) < 2 or char_length(btrim(theme)) > 80
  ) then
    raise exception 'invalid_theme';
  end if;
  delete from public.invest_idea_themes where user_id = p_user;
  insert into public.invest_idea_themes (user_id, theme, enabled)
  select p_user, btrim(theme), true from unnest(p_themes) theme;
end;
$$;

revoke execute on function public.invest_replace_idea_themes(uuid, text[])
  from public, anon, authenticated;

commit;
