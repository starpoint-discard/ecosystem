-- Storage buckets and their policies.
--
-- Every bucket is private. Access is granted per object by path convention:
-- the first path segment is the owning user's id, which lets a policy decide
-- ownership from the path alone without a lookup table.
--
--   avatars/<user_id>/<file>
--   pickup-photos/<user_id>/<pickup_id>/<file>
--   rider-documents/<user_id>/<file>
--   app-media/<anything>            (admin managed, readable by all)

insert into storage.buckets (id, name, public, file_size_limit, allowed_mime_types)
values
  ('avatars', 'avatars', false, 5242880,
   array['image/jpeg', 'image/png', 'image/webp']),
  ('pickup-photos', 'pickup-photos', false, 10485760,
   array['image/jpeg', 'image/png', 'image/webp', 'image/heic']),
  ('rider-documents', 'rider-documents', false, 10485760,
   array['image/jpeg', 'image/png', 'image/webp', 'application/pdf']),
  ('app-media', 'app-media', false, 10485760,
   array['image/jpeg', 'image/png', 'image/webp', 'image/svg+xml'])
on conflict (id) do update
  set file_size_limit = excluded.file_size_limit,
      allowed_mime_types = excluded.allowed_mime_types;

-- ---------------------------------------------------------------------------
-- Avatars
-- ---------------------------------------------------------------------------

create policy avatars_owner_all on storage.objects
  for all to authenticated
  using (bucket_id = 'avatars' and (storage.foldername(name))[1] = (select auth.uid())::text)
  with check (bucket_id = 'avatars' and (storage.foldername(name))[1] = (select auth.uid())::text);

-- A rider seeing who they are collecting from, and the other way round, is part
-- of the job. Restricting it to a live pickup keeps it from being a directory.
create policy avatars_counterparty_read on storage.objects
  for select to authenticated
  using (
    bucket_id = 'avatars'
    and exists (
      select 1 from public.pickup_requests p
       where p.status in ('claimed', 'en_route', 'arrived', 'collecting')
         and (
           (p.user_id::text = (storage.foldername(name))[1] and p.rider_id = (select auth.uid()))
           or (p.rider_id::text = (storage.foldername(name))[1] and p.user_id = (select auth.uid()))
         )
    )
  );

-- ---------------------------------------------------------------------------
-- Pickup photos
-- ---------------------------------------------------------------------------

create policy pickup_photos_owner_all on storage.objects
  for all to authenticated
  using (bucket_id = 'pickup-photos' and (storage.foldername(name))[1] = (select auth.uid())::text)
  with check (bucket_id = 'pickup-photos' and (storage.foldername(name))[1] = (select auth.uid())::text);

-- The assigned rider needs to see what they are collecting.
create policy pickup_photos_rider_read on storage.objects
  for select to authenticated
  using (
    bucket_id = 'pickup-photos'
    and exists (
      select 1 from public.pickup_requests p
       where p.user_id::text = (storage.foldername(name))[1]
         and p.rider_id = (select auth.uid())
         and p.status in ('claimed', 'en_route', 'arrived', 'collecting', 'completed')
    )
  );

create policy pickup_photos_admin_read on storage.objects
  for select to authenticated
  using (bucket_id = 'pickup-photos' and public.is_admin());

-- ---------------------------------------------------------------------------
-- Rider documents
--
-- Identity documents. The rider may upload and replace their own; only an admin
-- may read them, because verification is the only reason to look.
-- ---------------------------------------------------------------------------

create policy rider_documents_owner_write on storage.objects
  for insert to authenticated
  with check (
    bucket_id = 'rider-documents'
    and (storage.foldername(name))[1] = (select auth.uid())::text
  );

create policy rider_documents_owner_update on storage.objects
  for update to authenticated
  using (
    bucket_id = 'rider-documents'
    and (storage.foldername(name))[1] = (select auth.uid())::text
  );

create policy rider_documents_owner_read on storage.objects
  for select to authenticated
  using (
    bucket_id = 'rider-documents'
    and ((storage.foldername(name))[1] = (select auth.uid())::text or public.is_admin())
  );

create policy rider_documents_admin_delete on storage.objects
  for delete to authenticated
  using (bucket_id = 'rider-documents' and public.is_admin());

-- ---------------------------------------------------------------------------
-- App media: content images managed by admins, readable by every signed in user
-- ---------------------------------------------------------------------------

create policy app_media_read on storage.objects
  for select to authenticated
  using (bucket_id = 'app-media');

create policy app_media_admin_write on storage.objects
  for all to authenticated
  using (bucket_id = 'app-media' and public.is_admin())
  with check (bucket_id = 'app-media' and public.is_admin());
