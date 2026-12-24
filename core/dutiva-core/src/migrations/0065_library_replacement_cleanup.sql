-- Migration 64 predates replacement-upload cleanup. Existing live rows have no
-- captured replacement evidence to drain, so mark them complete rather than
-- causing a meaningless cleanup call for every pre-existing item. Tombstones
-- remain pending because their object cleanup was already exact evidence.
UPDATE shelf_hosted_items
SET object_cleanup_done = 1
WHERE deleted = 0;
