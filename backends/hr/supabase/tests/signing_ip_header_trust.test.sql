-- Signing rate limits trust only the platform-set Cloudflare address.
begin;

set local request.headers = '{"cf-connecting-ip":"203.0.113.10","x-forwarded-for":"198.51.100.8"}';
do $$
begin
  assert public._hr_signing_request_ip_hash()
    = '631f08140b24b7274d12df3c37a1a80ce5876dafd7007d772e0114fddf88b682',
    'signing IP hash does not use cf-connecting-ip';
end $$;

set local request.headers = '{"x-forwarded-for":"198.51.100.8","x-real-ip":"192.0.2.8"}';
do $$
begin
  assert public._hr_signing_request_ip_hash() = 'unknown',
    'caller-influenced forwarding headers mint a signing rate-limit identity';
end $$;

rollback;

select 'signing ip header trust passed' as result;
