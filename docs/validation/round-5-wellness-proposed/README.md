# Wellness proposed change — R4-01
GitLab project 87969851 returned HTTP 403 on branch creation. These files
are review artifacts only, not platform migrations or deployed code.
Source snapshot: d495743187e50a83ee750345e5e46d05a36c67aa24235ae8f10c34e290e3a8d8.
An authorized maintainer should add the forward migration in Wellness's
supabase/migrations (choose next unused timestamp) and transplant only the
new regression assertions into its existing supabase/tests/memory_items.test.sql.
Check current source and rebase if necessary. Run npm run test:db against a
disposable database; verify both first confirmation and replay, other-user
and tombstone denials. No production SQL execution is authorized by this artifact.
The explicit stale consent(on) operation remains a separate ordering problem.
For R4-04, retain local June. Before any generated server speech activation,
require trusted server-owned route consent and safety provenance, not a
caller-supplied boolean; verify the handler's auth, membership, direct
request bypass, provider-off behavior, redirect policy and fixed crisis reply
using synthetic tests. A server speech gate design must distinguish locally
authored ordinary text from server-produced safety replies and must not
disable the offline crisis path. No live service configuration was inspected.
