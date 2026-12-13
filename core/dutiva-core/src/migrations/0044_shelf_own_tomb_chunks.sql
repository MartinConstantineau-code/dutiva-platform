-- 44 — what an `own` forget leaves behind: the chunks the forgotten
-- item's manifest named when the tomb was made. The sweep may remove
-- only those unreferenced objects; an upload whose record has not landed
-- yet must never look like garbage to another device (shelf_own.rs).
ALTER TABLE shelf_own_tombs ADD COLUMN chunks TEXT NOT NULL DEFAULT '[]';
