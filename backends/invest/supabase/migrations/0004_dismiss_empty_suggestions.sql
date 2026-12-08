-- 0004_dismiss_empty_suggestions.sql
--
-- Repair: an older chat grammar filed pending suggestions with generic titles
-- ("Strategy", "Tally: draft_strategy") and payloads holding only routing
-- metadata (messageId, model) — unreviewable cards. The parse gate now drops
-- these at filing; this migration retires the rows already queued.
--
-- A row survives only if its title carries real content OR its payload holds
-- at least one meaningful field. Rows failing both are dismissed, not
-- deleted — status is reversible and the audit trail survives.

update public.agent_suggestions
set status = 'dismissed',
    resolved_at = coalesce(resolved_at, now())
where status = 'pending'
  -- Generic title: a kind label or legacy "Tally: <kind>" prefix only.
  and (
    lower(btrim(title)) in (
      'strategy', 'goal', 'thesis', 'scan', 'swot', 'profile', 'memory',
      'recurring', 'stress test', 'order cross', 'exit', 'extraction',
      'watchlist', 'cash', 'order', 'rule', 'scope', 'rule tune',
      'strategy draft', 'thesis draft', 'goal draft', 'scan draft',
      'swot draft', 'watchlist draft', 'memory draft', 'cash draft',
      'order draft', 'extraction draft', 'profile draft', 'recurring draft',
      'stress test draft', 'order cross draft', 'exit draft', 'rule draft',
      'scope draft', 'rule tune draft'
    )
    or title ~* '^\s*tally:\s*'
  )
  -- No meaningful payload content (messageId/model never count).
  and not (
    coalesce(
      nullif(btrim(payload->>'name'), ''), nullif(btrim(payload->>'title'), ''),
      nullif(btrim(payload->>'symbol'), ''), nullif(btrim(payload->>'ticker'), ''),
      nullif(btrim(payload->>'theme'), ''), nullif(btrim(payload->>'description'), ''),
      nullif(btrim(payload->>'thesis'), ''), nullif(btrim(payload->>'note'), ''),
      nullif(btrim(payload->>'text'), ''), nullif(btrim(payload->>'memory'), ''),
      nullif(btrim(payload->>'cadence'), ''), nullif(btrim(payload->>'direction'), ''),
      nullif(btrim(payload->>'metric'), ''), nullif(btrim(payload->>'op'), ''),
      nullif(btrim(payload->>'operator'), ''), nullif(btrim(payload->>'assetClass'), ''),
      nullif(btrim(payload->>'intent'), ''), nullif(btrim(payload->>'side'), ''),
      nullif(btrim(payload->>'currency'), ''), nullif(btrim(payload->>'code'), ''),
      nullif(btrim(payload->>'detail'), ''), nullif(btrim(payload->>'severity'), ''),
      nullif(btrim(payload->>'warning'), ''), nullif(btrim(payload->>'message'), ''),
      nullif(btrim(payload->>'accountId'), ''), nullif(btrim(payload->>'strategyId'), ''),
      nullif(btrim(payload->>'thesisId'), ''), nullif(btrim(payload->>'goalId'), ''),
      payload->>'amount', payload->>'quantity', payload->>'target',
      payload->>'value', payload->>'price', payload->>'units'
    ) is not null
    or (jsonb_typeof(payload->'rules') = 'array' and jsonb_array_length(payload->'rules') > 0)
    or (jsonb_typeof(payload->'positions') = 'array' and jsonb_array_length(payload->'positions') > 0)
    or (jsonb_typeof(payload->'symbols') = 'array' and jsonb_array_length(payload->'symbols') > 0)
    or (jsonb_typeof(payload->'breakRules') = 'array' and jsonb_array_length(payload->'breakRules') > 0)
    or (jsonb_typeof(payload->'driftRules') = 'array' and jsonb_array_length(payload->'driftRules') > 0)
    or (jsonb_typeof(payload->'fields') = 'object' and payload->'fields' <> '{}'::jsonb)
    or (jsonb_typeof(payload->'swot') = 'object' and payload->'swot' <> '{}'::jsonb)
    or (jsonb_typeof(payload->'scope') = 'object' and payload->'scope' <> '{}'::jsonb)
  );
