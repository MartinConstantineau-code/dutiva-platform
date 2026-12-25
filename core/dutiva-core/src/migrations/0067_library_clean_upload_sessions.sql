-- 67 — clean pulled items never needed the duplicate upload sessions earlier
-- clients prepared merely because the item was `synced`. Remove only local
-- sessions with no durable commit intent: their server manifests can still be
-- open, but they expire without becoming independent object evidence. Dirty
-- items keep their sessions because their metadata write still needs one;
-- sessions with commit intent stay because their network effect is uncertain
-- and must be resolved exactly.
DELETE FROM shelf_hosted_upload_chunks
WHERE item_id IN (
  SELECT u.item_id
  FROM shelf_hosted_uploads u
  JOIN shelf_hosted_items h ON h.id = u.item_id
  WHERE h.dirty = 0 AND u.committed = 0 AND u.commit_started = 0
);

DELETE FROM shelf_hosted_uploads
WHERE item_id IN (
  SELECT u.item_id
  FROM shelf_hosted_uploads u
  JOIN shelf_hosted_items h ON h.id = u.item_id
  WHERE h.dirty = 0 AND u.committed = 0 AND u.commit_started = 0
);
