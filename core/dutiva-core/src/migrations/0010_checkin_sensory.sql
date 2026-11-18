-- 10 — sensory load on the daily check-in (Wellness): one more 1-to-5
-- scale beside mood and energy, words in the app, never the number
-- (checkin.rs). Existing rows keep no sensory load (null).
ALTER TABLE checkins ADD COLUMN sensory_load INTEGER CHECK (sensory_load BETWEEN 1 AND 5);
