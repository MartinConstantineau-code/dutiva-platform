set role authenticated;
set request.jwt.claim.role = 'authenticated';
set request.jwt.claim.sub = '00000000-0000-4000-8000-0000000000c1';

-- Two sessions retry exactly the same first admission while it is in flight.
select public.portal_journal_sync_write(
  '10000000-0000-4000-8000-0000000003a1',
  '00000000-0000-4000-8000-000000000311',
  'race-same-operation',
  null,
  '2001-01-01T00:00:00Z',
  '2000-12-31',
  false
);

-- Two devices then race different edits to one new row. One device claims a
-- far-future creation stamp and the other a past stamp; neither is ordering
-- authority.
select public.portal_journal_sync_write(
  '10000000-0000-4000-8000-0000000003a2',
  '00000000-0000-4000-8000-000000000312',
  'race-device-a',
  null,
  '2999-01-01T00:00:00Z',
  '2998-12-31',
  false
);

-- One device deletes while another updates the pre-existing row.
do $$
begin
  begin
    perform public.portal_journal_sync_write(
      '10000000-0000-4000-8000-0000000003a3',
      '00000000-0000-4000-8000-000000000313',
      'race-initial',
      null,
      '2026-01-01T00:00:00Z',
      null,
      true
    );
  exception when others then
    -- The final-state assertions classify whether this ordering was valid.
    null;
  end;
end $$;
