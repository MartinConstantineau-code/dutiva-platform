-- Block list needs a display name — handles aren't member-readable
-- by user_id, so the block row snapshots the blocked handle text at
-- block time (same snapshot pattern as posts/messages).
alter table public.community_note_blocks
  add column if not exists blocked_handle text;
