-- ADR-0009: Held, the feed's one gesture, and Save, the private shelf.
--
-- The rules the schema carries:
-- - a hold is quiet: no notification, no list of who, no count beside
--   the action. The only number is for the post's own author ("4 people
--   held this"), through community_hold_count, which answers null for
--   anyone else;
-- - one hold per member per post; unholding is a delete;
-- - a save is the member's private shelf in Story: nobody else ever
--   reads it, not even the post's author;
-- - holding asks the same standing as posting: an active handle, and
--   never across a block in either direction.

CREATE TABLE community_holds (
  post_id    uuid NOT NULL REFERENCES community_posts (id) ON DELETE CASCADE,
  member_id  uuid NOT NULL REFERENCES auth.users (id) ON DELETE CASCADE,
  created_at timestamptz NOT NULL DEFAULT now(),
  PRIMARY KEY (post_id, member_id)
);

ALTER TABLE community_holds ENABLE ROW LEVEL SECURITY;

-- A member reads only their own holds. There is no way to read who held
-- a post — the count below is the single exception, and only for the
-- author.
CREATE POLICY ch_select_own ON community_holds
  FOR SELECT TO authenticated
  USING (member_id = auth.uid());

CREATE POLICY ch_insert_own ON community_holds
  FOR INSERT TO authenticated
  WITH CHECK (
    member_id = auth.uid()
    AND EXISTS (
      SELECT 1 FROM community_handles h
      WHERE h.user_id = auth.uid() AND h.status = 'active'
    )
    AND NOT is_blocked_pair(
      auth.uid(),
      (SELECT p.author_id FROM community_posts p WHERE p.id = post_id)
    )
  );

CREATE POLICY ch_delete_own ON community_holds
  FOR DELETE TO authenticated
  USING (member_id = auth.uid());

-- The author-only count: the post's author gets how many held it;
-- anyone else gets null. Never a list, never public.
CREATE OR REPLACE FUNCTION community_hold_count(p_post uuid)
RETURNS bigint
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = pg_catalog, public
AS $$
  SELECT CASE WHEN EXISTS (
    SELECT 1 FROM community_posts p
    WHERE p.id = p_post AND p.author_id = auth.uid()
  ) THEN (
    SELECT count(*) FROM community_holds h WHERE h.post_id = p_post
  ) END
$$;

REVOKE ALL ON FUNCTION community_hold_count(uuid) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION community_hold_count(uuid) TO authenticated;

CREATE TABLE community_saves (
  post_id    uuid NOT NULL REFERENCES community_posts (id) ON DELETE CASCADE,
  member_id  uuid NOT NULL REFERENCES auth.users (id) ON DELETE CASCADE,
  created_at timestamptz NOT NULL DEFAULT now(),
  PRIMARY KEY (post_id, member_id)
);

ALTER TABLE community_saves ENABLE ROW LEVEL SECURITY;

-- The shelf is private: only the member ever reads it. Save and unsave
-- are their own rows, nothing more.
CREATE POLICY cs_select_own ON community_saves
  FOR SELECT TO authenticated
  USING (member_id = auth.uid());

CREATE POLICY cs_insert_own ON community_saves
  FOR INSERT TO authenticated
  WITH CHECK (member_id = auth.uid());

CREATE POLICY cs_delete_own ON community_saves
  FOR DELETE TO authenticated
  USING (member_id = auth.uid());

-- Newest first is the shelf's order; the index carries it.
CREATE INDEX community_saves_member_recent
  ON community_saves (member_id, created_at DESC);
