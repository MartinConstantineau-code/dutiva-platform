-- 30 — shelf@2's transforms (ADR-0029, step 3; shelf_transform.rs): how an
-- item's stored stream was made from its file. 0 none, 1 jpeg_jxl (a JPEG
-- repacked as JPEG XL, its bytes given back), 2 png_jxl_pixels (a PNG's
-- pixels as lossless JPEG XL). The sealed manifest says it too; this copy
-- lets the app know, without opening it, that reading the item whole goes
-- through the core.
ALTER TABLE shelf_items ADD COLUMN transform INTEGER NOT NULL DEFAULT 0
  CHECK (transform IN (0, 1, 2));
