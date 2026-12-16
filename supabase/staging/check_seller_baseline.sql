-- Read-only staging preflight. Run after 001–022 and the canonical Seller
-- Central baseline, before 023. This is not a schema import or a migration.
do $$
declare missing text[];
begin
  select array_agg(name order by name) into missing
  from unnest(array[
    'auth.users', 'storage.objects', 'storage.buckets', 'public.categories', 'public.products',
    'public.vendors', 'public.vendor_users', 'public.vendor_categories', 'public.vendor_addresses',
    'public.vendor_documents', 'public.vendor_bank_accounts', 'public.vendor_agreements',
    'public.vendor_products', 'public.vendor_product_variants', 'public.vendor_product_attributes',
    'public.vendor_product_media', 'public.vendor_inventory_movements', 'public.category_attribute_groups',
    'public.category_attributes', 'public.attribute_options', 'public.vendor_orders', 'public.vendor_order_items',
    'public.vendor_order_status_history', 'public.vendor_shipments', 'public.vendor_return_cases',
    'public.vendor_custom_requests', 'public.vendor_quotes', 'public.commission_rules',
    'public.vendor_transactions', 'public.vendor_settlements', 'public.vendor_notifications',
    'public.vendor_promotion_requests', 'public.vendor_support_tickets', 'public.vendor_support_messages'
  ]) as relations(name)
  where to_regclass(name) is null;

  if to_regprocedure('public.is_vendor_member(uuid)') is null then
    missing := array_append(missing, 'public.is_vendor_member(uuid)');
  end if;

  if coalesce(cardinality(missing), 0) > 0 then
    raise exception 'Install the canonical Seller Central baseline before migration 023'
      using errcode = '55000', detail = array_to_string(missing, ', ');
  end if;

  if exists (
    select from information_schema.columns
    where table_schema = 'public' and table_name = 'vendors' and column_name = 'reviewed_by'
  ) then
    raise exception 'Admin vendor review columns already exist'
      using errcode = '55000', hint = 'Compare the baseline and migration history before replaying migration 023.';
  end if;

  if not exists (
    select from information_schema.columns
    where table_schema = 'storage' and table_name = 'buckets' and column_name = 'versioning_status'
  ) then
    raise exception 'Storage baseline is missing storage.buckets.versioning_status required by migration 028'
      using errcode = '55000', hint = 'Use the compatible Storage schema or review a separate compatibility migration before replay.';
  end if;
end $$;
