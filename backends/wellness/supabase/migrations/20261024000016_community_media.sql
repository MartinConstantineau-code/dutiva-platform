-- Community media (DECISIONS B4) — images on posts, replies, note
-- requests, and note messages. Founder-gated by design: the text judge
-- can't see an image, so any row carrying media lands 'held' in the
-- digest queue until a person publishes it. Uploads are client-side
-- EXIF-stripped before they reach the bucket; paths are
-- member/<uid>/<uuid>.<ext> so a member can only ever reference their
-- own objects.

alter table public.community_posts
  add column if not exists media_path text;
alter table public.community_note_requests
  add column if not exists media_path text;
alter table public.community_note_messages
  add column if not exists media_path text;

insert into storage.buckets (id, name, public, file_size_limit, allowed_mime_types)
values (
  'community-media', 'community-media', false, 5242880,
  array['image/jpeg', 'image/png', 'image/webp']
)
on conflict (id) do nothing;

-- Uploads: your own prefix only, mime/size enforced by the bucket.
create policy cm_insert_own
  on storage.objects for insert to authenticated
  with check (
    bucket_id = 'community-media'
    and (storage.foldername(name))[1] = 'member'
    and (storage.foldername(name))[2] = auth.uid()::text
  );

create policy cm_delete_own
  on storage.objects for delete to authenticated
  using (
    bucket_id = 'community-media'
    and (storage.foldername(name))[1] = 'member'
    and (storage.foldername(name))[2] = auth.uid()::text
  );

-- Reads compose with table RLS: an object is visible iff a row the
-- member can already read references it. A held post's image is then
-- visible to exactly its author and staff — no status checks needed,
-- the referenced row's own policy does the work. Staff see all objects
-- for the review queue regardless.
create policy cm_select_referenced
  on storage.objects for select to authenticated
  using (
    bucket_id = 'community-media'
    and (
      public.is_staff()
      or (
        (storage.foldername(name))[1] = 'member'
        and (storage.foldername(name))[2] = auth.uid()::text
      )
      or exists (
        select 1 from public.community_posts p
        where p.media_path = objects.name
      )
      or exists (
        select 1 from public.community_note_messages m
        where m.media_path = objects.name
      )
      or exists (
        select 1 from public.community_note_requests r
        where r.media_path = objects.name
      )
    )
  );
