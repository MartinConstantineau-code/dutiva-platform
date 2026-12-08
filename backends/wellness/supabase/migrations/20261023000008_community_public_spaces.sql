-- Public spaces: open to every member, no join step — a town square
-- inside the membership. is_public spaces are readable/postable by any
-- member with an active handle; private rooms keep the join mechanic.
-- Still member-gated at the product edge (invite → sign-in); "public"
-- here means public *to members*, never anonymous traffic.

alter table public.community_spaces
  add column is_public boolean not null default false;

-- The general room is the public square.
update public.community_spaces set is_public = true where slug = 'open-floor';

-- Published posts readable when the space is public OR the member joined.
drop policy cp_select on public.community_posts;
create policy cp_select
  on public.community_posts for select to authenticated
  using (
    public.is_staff()
    or author_id = auth.uid()
    or (
      status = 'published'
      and (
        exists (
          select 1 from public.community_spaces s
          where s.id = community_posts.space_id and s.is_public and s.active
        )
        or exists (
          select 1 from public.community_space_members m
          where m.space_id = community_posts.space_id
            and m.member_id = auth.uid()
        )
      )
    )
  );
