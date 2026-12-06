-- Storage buckets, limits and policies.
insert into storage.buckets(id, name, public, file_size_limit, allowed_mime_types) values
  ('product-images','product-images',true,10485760,array['image/jpeg','image/png','image/webp','image/avif']),
  ('category-images','category-images',true,10485760,array['image/jpeg','image/png','image/webp','image/avif']),
  ('collection-images','collection-images',true,10485760,array['image/jpeg','image/png','image/webp','image/avif']),
  ('website-banners','website-banners',true,15728640,array['image/jpeg','image/png','image/webp','image/avif']),
  ('customer-avatars','customer-avatars',false,5242880,array['image/jpeg','image/png','image/webp']),
  ('invoices','invoices',false,10485760,array['application/pdf']),
  ('return-attachments','return-attachments',false,15728640,array['image/jpeg','image/png','image/webp','application/pdf'])
on conflict(id) do update set public = excluded.public, file_size_limit = excluded.file_size_limit, allowed_mime_types = excluded.allowed_mime_types;

create policy catalogue_images_public_read on storage.objects for select to anon, authenticated
using (bucket_id in ('product-images','category-images','collection-images','website-banners'));

create policy catalogue_images_staff_insert on storage.objects for insert to authenticated
with check (bucket_id in ('product-images','category-images','collection-images','website-banners') and
  ((select public.has_permission('catalog.manage')) or (select public.has_permission('content.manage')) or (select public.is_administrator())));
create policy catalogue_images_staff_update on storage.objects for update to authenticated
using (bucket_id in ('product-images','category-images','collection-images','website-banners') and
  ((select public.has_permission('catalog.manage')) or (select public.has_permission('content.manage')) or (select public.is_administrator())))
with check (bucket_id in ('product-images','category-images','collection-images','website-banners'));
create policy catalogue_images_staff_delete on storage.objects for delete to authenticated
using (bucket_id in ('product-images','category-images','collection-images','website-banners') and
  ((select public.has_permission('catalog.manage')) or (select public.has_permission('content.manage')) or (select public.is_administrator())));

create policy avatars_owner_read on storage.objects for select to authenticated
using (bucket_id = 'customer-avatars' and (storage.foldername(name))[1] = (select auth.uid())::text);
create policy avatars_owner_insert on storage.objects for insert to authenticated
with check (bucket_id = 'customer-avatars' and (storage.foldername(name))[1] = (select auth.uid())::text);
create policy avatars_owner_update on storage.objects for update to authenticated
using (bucket_id = 'customer-avatars' and (storage.foldername(name))[1] = (select auth.uid())::text)
with check (bucket_id = 'customer-avatars' and (storage.foldername(name))[1] = (select auth.uid())::text);
create policy avatars_owner_delete on storage.objects for delete to authenticated
using (bucket_id = 'customer-avatars' and (storage.foldername(name))[1] = (select auth.uid())::text);

-- Private object paths must begin with the owning user's UUID. Trusted functions may issue signed URLs.
create policy invoices_owner_read on storage.objects for select to authenticated
using (bucket_id = 'invoices' and ((storage.foldername(name))[1] = (select auth.uid())::text or
  (select public.has_permission('orders.manage')) or (select public.is_administrator())));
create policy invoices_staff_manage on storage.objects for all to authenticated
using (bucket_id = 'invoices' and ((select public.has_permission('orders.manage')) or (select public.is_administrator())))
with check (bucket_id = 'invoices' and ((select public.has_permission('orders.manage')) or (select public.is_administrator())));

create policy return_attachments_owner_read on storage.objects for select to authenticated
using (bucket_id = 'return-attachments' and ((storage.foldername(name))[1] = (select auth.uid())::text or
  (select public.has_permission('orders.manage')) or (select public.is_administrator())));
create policy return_attachments_owner_insert on storage.objects for insert to authenticated
with check (bucket_id = 'return-attachments' and (storage.foldername(name))[1] = (select auth.uid())::text);
create policy return_attachments_owner_delete on storage.objects for delete to authenticated
using (bucket_id = 'return-attachments' and (storage.foldername(name))[1] = (select auth.uid())::text);
create policy return_attachments_staff_manage on storage.objects for all to authenticated
using (bucket_id = 'return-attachments' and ((select public.has_permission('orders.manage')) or (select public.is_administrator())))
with check (bucket_id = 'return-attachments' and ((select public.has_permission('orders.manage')) or (select public.is_administrator())));
