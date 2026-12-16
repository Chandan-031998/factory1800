begin;

-- The Edge Function supplies actor only after verifying the caller with Auth.
create function public.vendor_catalog_invoice_path(target uuid, actor uuid)
returns text language sql stable security definer set search_path = '' as $$
  select w.vendor_invoice_path
  from public.vendor_orders w
  join public.vendors v on v.id = w.vendor_id and v.status = 'approved'
  join storage.buckets b on b.id = 'return-attachments' and b.public is false
  join storage.objects o on o.bucket_id = b.id and o.name = w.vendor_invoice_path
  where w.id = target and w.catalog_order_id is not null
    and w.vendor_invoice_number is not null and w.vendor_invoice_received_at is not null
    and o.name like '%.pdf' and o.metadata->>'mimetype' = 'application/pdf'
    and exists (
      select from public.vendor_users u where u.vendor_id = w.vendor_id and u.user_id = actor
    )
$$;

revoke all on function public.vendor_catalog_invoice_path(uuid,uuid) from public,anon,authenticated,service_role;
grant execute on function public.vendor_catalog_invoice_path(uuid,uuid) to service_role;

commit;
