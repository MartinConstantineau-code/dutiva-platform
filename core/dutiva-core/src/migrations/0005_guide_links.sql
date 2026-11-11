-- 5 — the field guide's links and sign pairs (guide.rs), as the server's
-- portal_guide_lines has them: a line may point at one thing (a pause, an
-- exercise, a path, a read, a habit or a record item), and a move in s5 may
-- answer one sign in s5. Both go out with the line, like its words.
ALTER TABLE guide_lines ADD COLUMN link_type TEXT
  CHECK (link_type IN ('habit','practice','exercise','path','read','record'));
ALTER TABLE guide_lines ADD COLUMN link_ref TEXT;
ALTER TABLE guide_lines ADD COLUMN pair_id TEXT;
