begin;

-- Create scoped roles without assigning or elevating any account.
insert into public.roles(code,name,description) values
  ('catalogue_staff','Catalogue staff','Manage catalogue and inventory'),
  ('warehouse_staff','Warehouse staff','Manage authorised core orders and shipments'),
  ('support_staff','Support staff','View customer support records and review returns'),
  ('reporting_staff','Reporting staff','Read authorised core reporting aggregates')
on conflict(code) do nothing;

insert into public.role_permissions(role_id,permission_id)
select r.id,p.id from public.roles r join public.permissions p on
  (r.code='catalogue_staff' and p.code='catalog.manage') or
  (r.code='warehouse_staff' and p.code='orders.manage') or
  (r.code='support_staff' and p.code='support.manage') or
  (r.code='reporting_staff' and p.code='reports.read')
on conflict do nothing;

-- Keep own-order receipt reads at their existing assurance while require AAL2
-- for staff using broad order policies to read another customer's document.
create policy core_invoice_staff_requires_aal2 on public.invoices
as restrictive for select to authenticated using (
  coalesce(auth.jwt()->>'aal'='aal2',false) or exists (
    select 1 from public.orders o where o.id=public.invoices.order_id and o.user_id=auth.uid()
  )
);

create policy core_invoice_objects_staff_requires_aal2 on storage.objects
as restrictive for select to authenticated using (
  bucket_id<>'invoices' or coalesce(auth.jwt()->>'aal'='aal2',false) or exists (
    select 1 from public.invoices i join public.orders o on o.id=i.order_id
    where i.storage_path=objects.name and o.user_id=auth.uid()
  )
);

-- The trusted invoice issuer owns mutations. Preserve owner and step-up staff reads.
revoke insert,update,delete on public.invoices from public,anon,authenticated;
create policy core_invoice_objects_trusted_insert on storage.objects
as restrictive for insert to authenticated with check (bucket_id<>'invoices');
create policy core_invoice_objects_trusted_update on storage.objects
as restrictive for update to authenticated using (bucket_id<>'invoices') with check (bucket_id<>'invoices');
create policy core_invoice_objects_trusted_delete on storage.objects
as restrictive for delete to authenticated using (bucket_id<>'invoices');

-- Browser catalogue writes can initialize inventory and adjust thresholds.
-- Operational balance changes use the existing audited inventory RPCs.
revoke update,delete on public.inventory from public,anon,authenticated;
grant update(reorder_level) on public.inventory to authenticated;
create policy core_inventory_initial_reservation_zero on public.inventory
as restrictive for insert to authenticated with check (quantity_reserved=0);
revoke update,delete on public.inventory_transactions from public,anon,authenticated;
create policy core_inventory_browser_initial_only on public.inventory_transactions
as restrictive for insert to authenticated with check (
  transaction_type='initial' and quantity_delta>0 and reference_id is null and idempotency_key is null
  and exists(select 1 from public.inventory i where i.variant_id=inventory_transactions.variant_id
    and i.quantity_on_hand=inventory_transactions.quantity_delta and i.quantity_reserved=0)
);

commit;
