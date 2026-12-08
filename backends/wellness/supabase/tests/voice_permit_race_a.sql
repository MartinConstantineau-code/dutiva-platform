set role service_role;
begin;
select public.portal_voice_consume_permit(
  '88888888-8888-4888-8888-888888888888',
  '78787878-7878-4878-8878-787878787878',
  'parts','june@1','en',
  '53d09f108df629abf7741f9328f7d0d2c3655437ca5399da3b452c4dd162284a',
  '12fec37cb209eedc4a4f5bc4af09f8d05ad40064101c186e77935ffc4a582e92');
select pg_sleep(1.2);
commit;
