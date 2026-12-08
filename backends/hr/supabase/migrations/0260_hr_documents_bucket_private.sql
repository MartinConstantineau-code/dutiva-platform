-- 0260: the hr-documents storage bucket stops being public.
--
-- It was created public, holds no files, and nothing in the apps or the
-- functions reads or writes it (generated documents live in tables, exports
-- in hr-document-exports). A public bucket serves any object by URL with no
-- sign-in, so an upload made there by mistake later would be readable by
-- anyone. Applied to production on 2026-12-01 during the security audit.

update storage.buckets set public = false where id = 'hr-documents';
