set role authenticated;
set request.jwt.claim.role = 'authenticated';
set request.jwt.claim.sub = '00000000-0000-4000-8000-0000000000c1';

-- Exactly the same in-flight admission as session A.
select public.portal_journal_sync_write(
  '10000000-0000-4000-8000-0000000003a1',
  '00000000-0000-4000-8000-000000000311',
  'race-same-operation',
  null,
  '2001-01-01T00:00:00Z',
  '2000-12-31',
  false
);

-- A different independent operation for the same row as session A.
select public.portal_journal_sync_write(
  '10000000-0000-4000-8000-0000000003b2',
  '00000000-0000-4000-8000-000000000312',
  'race-device-b',
  null,
  '2001-01-01T00:00:00Z',
  '2000-12-31',
  false
);

-- The update side of the delete/update race.
do $$
begin
  begin
    perform public.portal_journal_sync_write(
      '10000000-0000-4000-8000-0000000003b3',
      '00000000-0000-4000-8000-000000000313',
      'race-update-during-delete',
      null,
      '2026-01-01T00:00:00Z',
      null,
      false
    );
  exception when others then
    -- Delete-first is a valid ordering and makes this update delete-final.
    null;
  end;
end $$;
