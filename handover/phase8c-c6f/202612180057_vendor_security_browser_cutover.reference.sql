begin;

-- Apply only after the Admin and Seller clients have switched to 056 and the
-- verification signer is serving both portals. See the Phase 8C rollout plan.
do $$
declare
  relation text;
  columns text;
begin
  foreach relation in array array[
    'vendor_orders','vendor_order_items','vendor_order_status_history','vendor_shipments',
    'vendor_shipment_tracking','vendor_return_cases','vendor_bank_accounts','vendor_documents',
    'vendor_users','vendors'
  ] loop
    select string_agg(quote_ident(a.attname),',' order by a.attnum) into strict columns
    from pg_attribute a where a.attrelid=to_regclass('public.'||relation) and a.attnum>0 and not a.attisdropped;
    execute format('alter table public.%I enable row level security',relation);
    execute format('revoke all on table public.%I from public,anon,authenticated',relation);
    -- A column-level grant can survive revocation of the table privilege.
    execute format('revoke all (%s) on public.%I from public,anon,authenticated',columns,relation);
  end loop;
end
$$;

-- Preserve narrow IDs and ordinary status/count queries, including child RLS
-- predicates. The new fulfilment RPC is the entry point for list/detail.
grant select(id,vendor_id,order_number,status,payment_status,currency,vendor_earnings,
  accepted_at,shipped_at,delivered_at,created_at,updated_at,vendor_invoice_number,vendor_invoice_received_at)
  on public.vendor_orders to authenticated;
grant select(id,vendor_order_id,vendor_product_id,product_name,variant_description,quantity,unit_price,
  vendor_earnings,return_eligible,status,supply_price_paise) on public.vendor_order_items to authenticated;
grant select(id,vendor_order_id,from_status,to_status,created_at) on public.vendor_order_status_history to authenticated;
grant select(id,vendor_order_id,fulfilment_type,status,dispatch_at,expected_delivery_at,created_at,
  pickup_scheduled_at,picked_up_at,inspection_result) on public.vendor_shipments to authenticated;
grant select(id,shipment_id,status,event_at,created_at) on public.vendor_shipment_tracking to authenticated;
grant select(id,vendor_id,vendor_order_item_id,status,reason,recommendation,created_at,updated_at)
  on public.vendor_return_cases to authenticated;

create policy approved_vendor_shipment_event_scope on public.vendor_shipment_tracking as restrictive for select to authenticated
using (exists (
  select from public.vendor_shipments s join public.vendor_orders o on o.id=s.vendor_order_id
  where s.id=vendor_shipment_tracking.shipment_id and public.vendor_operational_member(o.vendor_id)
));

-- These account fields are needed by the existing bootstrap/onboarding client.
-- Workflow status and completion are written via the Phase 4 commands.
grant select(id,business_name,store_name,business_description,business_type,year_established,website_url,business_email,
  business_phone,logo_url,banner_url,status,onboarding_step,onboarding_completed,approved_at,created_at,updated_at,created_by_user_id)
  on public.vendors to authenticated;
grant insert(id,business_name,store_name,business_description,business_type,year_established,website_url,business_email,
  business_phone,logo_url,banner_url,status,onboarding_step,created_by_user_id),
  update(business_name,store_name,business_description,business_type,year_established,website_url,business_email,
  business_phone,logo_url,banner_url,onboarding_step) on public.vendors to authenticated;

create policy vendor_browser_account_select on public.vendors as restrictive for select to authenticated
using (created_by_user_id=(select auth.uid()) or public.is_vendor_member(id));
create policy vendor_browser_account_insert on public.vendors as restrictive for insert to authenticated
with check (created_by_user_id=(select auth.uid()) and status='draft' and not onboarding_completed);
create policy vendor_browser_account_update on public.vendors as restrictive for update to authenticated
using (status in ('draft','rejected','pending_verification') and
  (created_by_user_id=(select auth.uid()) or public.is_vendor_member(id)))
with check (status in ('draft','rejected','pending_verification') and
  (created_by_user_id=(select auth.uid()) or public.is_vendor_member(id)));

grant select on public.vendor_users to authenticated;
grant insert(vendor_id,user_id,role) on public.vendor_users to authenticated;

create function public.vendor_can_bootstrap_owner(target uuid)
returns boolean language sql stable security definer set search_path = ''
as $$
  select auth.uid() is not null and exists (
    select from public.vendors v where v.id=target and v.created_by_user_id=auth.uid() and v.status='draft'
  ) and not exists (select from public.vendor_users m where m.vendor_id=target)
$$;
revoke all on function public.vendor_can_bootstrap_owner(uuid) from public,anon,authenticated,service_role;
grant execute on function public.vendor_can_bootstrap_owner(uuid) to authenticated;

create policy vendor_browser_membership_read on public.vendor_users as restrictive for select to authenticated
using (user_id=(select auth.uid()));
create policy vendor_browser_membership_bootstrap on public.vendor_users as restrictive for insert to authenticated
with check (user_id=(select auth.uid()) and role='owner' and public.vendor_can_bootstrap_owner(vendor_id));

-- Registered verification evidence is served by the authorized signer.
-- Upload and registration still use the Phase 4 ownership and bucket rules.
create function public.vendor_verification_bucket_browser_read(bucket text, object_name text)
returns boolean language sql stable security definer set search_path = ''
as $$
  select bucket is distinct from public.vendor_review_bucket() or (
    (public.vendor_private_storage_access(bucket,object_name,false) or public.vendor_admin_can_read_media(bucket,object_name))
    and not exists(select from public.vendor_documents d where d.storage_path=object_name)
    and not exists(select from public.vendor_bank_accounts b where b.verification_document_path=object_name)
    and not exists(select from public.vendor_bank_verification_history h where h.storage_path=object_name)
  )
$$;
revoke all on function public.vendor_verification_bucket_browser_read(text,text) from public,anon,authenticated,service_role;
grant execute on function public.vendor_verification_bucket_browser_read(text,text) to anon,authenticated;
create policy vendor_registered_verification_signer_only on storage.objects as restrictive for select to anon,authenticated
using (coalesce(public.vendor_verification_bucket_browser_read(bucket_id,name),false));

revoke execute on function public.vendor_document_location(uuid,uuid),public.admin_vendor_document_location(uuid)
  from public,anon,authenticated;

commit;
