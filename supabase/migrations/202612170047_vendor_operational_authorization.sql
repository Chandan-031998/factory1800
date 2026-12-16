begin;

-- Keep baseline membership semantics for onboarding, evidence, and support.
create function public.vendor_operational_member(target uuid)
returns boolean language sql stable security definer set search_path = '' as $$
  select exists (
    select from public.vendor_users u
    join public.vendors v on v.id = u.vendor_id
    where u.user_id = auth.uid() and u.vendor_id = target and v.status = 'approved'
  )
$$;
revoke all on function public.vendor_operational_member(uuid) from public, anon, authenticated;
grant execute on function public.vendor_operational_member(uuid) to authenticated;

alter policy catalog_vendor_assignment_read on public.catalog_vendor_assignments
  using ((select public.vendor_admin_authorized()) or public.vendor_operational_member(vendor_id));

create or replace function public.catalog_assignment_products(assignment_ids uuid[])
returns jsonb language sql stable security definer set search_path = '' as $$
  select coalesce(jsonb_agg(jsonb_build_object('assignment_id',a.id,'product_id',p.id,'product_name',p.name,
    'category',c.name,'image_path',(select im.storage_path from public.product_images im where im.product_id=p.id order by im.is_primary desc,im.sort_order,im.id limit 1),
    'variants',coalesce((select jsonb_agg(jsonb_build_object('id',v.id,'sku',v.sku,'title',v.title,
      'retail_price_paise',v.selling_price_paise,'available',coalesce(i.quantity_on_hand-i.quantity_reserved,0)) order by v.sku)
      from public.product_variants v left join public.inventory i on i.variant_id=v.id where v.product_id=p.id and v.is_active),'[]'::jsonb))),
    '[]'::jsonb)
  from public.catalog_vendor_assignments a join public.products p on p.id=a.product_id left join public.categories c on c.id=p.category_id
  where a.id=any(assignment_ids) and (public.vendor_admin_authorized() or
    (public.vendor_operational_member(a.vendor_id) and a.ended_at is null))
$$;

-- Restrictive policies narrow existing grants without opening any new read path.
do $$
declare relation text;
begin
  foreach relation in array array['vendor_products','vendor_orders','vendor_return_cases','vendor_transactions','vendor_settlements']
  loop
    execute format('alter table public.%I enable row level security',relation);
    execute format('create policy approved_vendor_operational_scope on public.%I as restrictive for all to authenticated
      using ((select public.vendor_admin_authorized()) or public.vendor_operational_member(vendor_id))
      with check ((select public.vendor_admin_authorized()) or public.vendor_operational_member(vendor_id))',relation);
  end loop;

  foreach relation in array array['vendor_order_items','vendor_order_status_history','vendor_shipments']
  loop
    execute format('alter table public.%I enable row level security',relation);
    execute format('create policy approved_vendor_order_scope on public.%1$I as restrictive for select to authenticated
      using ((select public.vendor_admin_authorized()) or exists (
        select from public.vendor_orders o where o.id = %1$I.vendor_order_id and public.vendor_operational_member(o.vendor_id)
      ))',relation);
  end loop;

  foreach relation in array array['vendor_product_variants','vendor_product_attributes','vendor_product_media','vendor_inventory_movements']
  loop
    execute format('alter table public.%I enable row level security',relation);
    execute format('create policy approved_vendor_product_scope on public.%1$I as restrictive for all to authenticated
      using ((select public.vendor_admin_authorized()) or exists (
        select from public.vendor_products p where p.id = %1$I.product_id and public.vendor_operational_member(p.vendor_id)
      ))
      with check ((select public.vendor_admin_authorized()) or exists (
        select from public.vendor_products p where p.id = %1$I.product_id and public.vendor_operational_member(p.vendor_id)
      ))',relation);
  end loop;
end $$;

-- These records are written by trusted operations. The observed Seller baseline gives members read access.
revoke insert, update, delete on public.vendor_return_cases, public.vendor_transactions,
  public.vendor_settlements, public.vendor_inventory_movements from public, anon, authenticated;

commit;
