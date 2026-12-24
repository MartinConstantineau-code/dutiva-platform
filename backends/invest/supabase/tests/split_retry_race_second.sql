select split_quantity, split_avg_cost, replayed
  from public.invest_apply_split(
    '11111111-1111-4111-8111-111111111111',
    'aaaaaaaa-7777-4777-8777-777777777777', null, 'SPLITRACE.TO', 2,
    'abababab-0000-4000-8000-000000000060');
