insert into auth.users (id, email)
values ('7e170021-7e17-47e1-87e1-7e1700210001', 'ops-erase-race@example.test');
insert into public.profiles (id)
values ('7e170021-7e17-47e1-87e1-7e1700210001');
insert into public.organizations (id, name, created_by)
values ('7e170021-7e17-47e1-87e1-7e1700210002', 'Ops Race Co', '7e170021-7e17-47e1-87e1-7e1700210001');
insert into public.organization_members (id, organization_id, user_id, role)
values ('7e170021-7e17-47e1-87e1-7e1700210003', '7e170021-7e17-47e1-87e1-7e1700210002', '7e170021-7e17-47e1-87e1-7e1700210001', 'owner');
