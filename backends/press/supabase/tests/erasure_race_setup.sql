insert into auth.users (id, email)
values ('7e170021-7e17-47e1-87e1-7e1700210001', 'press-erase-race@example.test');
insert into public.profiles (id)
values ('7e170021-7e17-47e1-87e1-7e1700210001');
insert into public.press_orgs (id, name, slug, created_by)
values ('7e170021-7e17-47e1-87e1-7e1700210002', 'Race Co', 'race-co', '7e170021-7e17-47e1-87e1-7e1700210001');
insert into public.press_access (org_id, user_id, role)
values ('7e170021-7e17-47e1-87e1-7e1700210002', '7e170021-7e17-47e1-87e1-7e1700210001', 'owner');
