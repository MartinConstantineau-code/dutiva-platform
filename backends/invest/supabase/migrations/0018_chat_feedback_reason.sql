-- 0018_chat_feedback_reason — why a reply was marked down (AI audit
-- 2026-11-02 §3.6). "incorrect", "unclear" and "risky" all saved as
-- feedback = 'down', so the eval and the training corpus couldn't tell a
-- wrong figure from a confusing sentence. The reason rides beside the
-- up/down flag; 'helpful' stays up with no reason.

begin;

alter table public.invest_chat_messages
  add column if not exists feedback_reason text
  check (feedback_reason in ('incorrect', 'unclear', 'risky'));

commit;
