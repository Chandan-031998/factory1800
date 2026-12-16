-- One supplier per catalogue product. Past supplier versions remain addressable by order items.
begin;

create table public.catalog_vendor_assignments (
  id uuid primary key default gen_random_uuid(),
  product_id uuid not null references public.products(id) on delete restrict,
  vendor_id uuid not null references public.vendors(id) on delete restrict,
  supply_price_paise integer not null check (supply_price_paise > 0),
  proposed_price_paise integer check (proposed_price_paise > 0),
  preparation_days integer not null check (preparation_days between 0 and 365),
  customization_available boolean not null default false,
  confirmed_at timestamptz,
  assigned_by uuid references auth.users(id) on delete set null,
  created_at timestamptz not null default now(),
  ended_at timestamptz
);
create unique index catalog_vendor_one_active on public.catalog_vendor_assignments(product_id) where ended_at is null;
create index catalog_vendor_assignment_vendor on public.catalog_vendor_assignments(vendor_id, created_at desc);
alter table public.catalog_vendor_assignments enable row level security;
revoke all on public.catalog_vendor_assignments from public, anon, authenticated;
grant select on public.catalog_vendor_assignments to authenticated;
create policy catalog_vendor_assignment_read on public.catalog_vendor_assignments for select to authenticated
  using ((select public.vendor_admin_authorized()) or public.is_vendor_member(vendor_id));

create function public.catalog_vendor_eligible(supplier uuid, category uuid)
returns boolean language sql stable security definer set search_path = '' as $$
  select exists (
    select from public.vendors v join public.vendor_categories vc on vc.vendor_id=v.id
    where v.id=supplier and v.status='approved' and vc.category_id=category and vc.approved_at is not null
      and cardinality(public.vendor_category_review_blockers(v.id,category))=0
  )
$$;

create function public.catalog_product_routable(product uuid)
returns boolean language sql stable security definer set search_path = '' as $$
  select not exists (
    select from public.catalog_vendor_assignments a join public.products p on p.id=a.product_id
    where a.product_id=product and a.ended_at is null and
      (a.confirmed_at is null or not public.catalog_vendor_eligible(a.vendor_id,p.category_id))
  )
$$;
revoke all on function public.catalog_product_routable(uuid) from public,anon,authenticated;

create function public.admin_catalog_vendor_choices(product_ids uuid[], search text default '')
returns table(id uuid, store_name text)
language plpgsql stable security definer set search_path = '' as $$
begin
  perform public.require_vendor_admin();
  if coalesce(cardinality(product_ids),0) not between 1 and 100 then raise exception 'Select 1 to 100 products'; end if;
  return query
    select v.id,v.store_name from public.vendors v
    where v.status='approved' and position(lower(trim(coalesce(search,''))) in lower(v.store_name))>0
      and not public.is_vendor_member(v.id) and v.created_by_user_id is distinct from auth.uid()
      and not exists (
        select from unnest(product_ids) as selected(id)
        left join public.products p on p.id=selected.id
        where p.id is null or p.status='archived' or not public.catalog_vendor_eligible(v.id,p.category_id)
      )
    order by v.store_name,v.id limit 50;
end
$$;

-- Keep the existing inventory row as the storefront source of truth. Previously reserved
-- units remain accounted for, even when the product's active supplier changes.
create function public.catalog_set_available_stock(variant uuid, available integer, reason text)
returns void language plpgsql security definer set search_path = '' as $$
declare
  stock public.inventory%rowtype;
  delta integer;
begin
  if available is null or available not between 0 and 10000000 then raise exception 'Invalid available quantity'; end if;
  insert into public.inventory(variant_id) values(variant) on conflict (variant_id) do nothing;
  select * into strict stock from public.inventory i where i.variant_id=variant for update;
  delta := available-(stock.quantity_on_hand-stock.quantity_reserved);
  if delta<>0 then
    update public.inventory i set quantity_on_hand=stock.quantity_reserved+available,updated_at=now() where i.variant_id=variant;
    insert into public.inventory_transactions(variant_id,transaction_type,quantity_delta,reference_type,note,created_by)
      values(variant,'adjustment',delta,'vendor_assignment',reason,auth.uid());
  end if;
end
$$;

create function public.admin_save_catalog_assignments(supplier uuid, assignments jsonb)
returns void language plpgsql security definer set search_path = '' as $$
declare
  entry record;
  p public.products%rowtype;
  active_assignment public.catalog_vendor_assignments%rowtype;
  variant uuid;
  assignment_id uuid;
begin
  perform public.require_vendor_admin(supplier);
  if supplier is null or jsonb_typeof(assignments) is distinct from 'array' then raise exception 'Invalid assignment request'; end if;
  if jsonb_array_length(assignments) not between 1 and 100 then raise exception 'Select 1 to 100 products'; end if;
  if (select count(distinct (value->>'product_id')::uuid) from jsonb_array_elements(assignments))
    <>jsonb_array_length(assignments) then raise exception 'Select each product once'; end if;
  for entry in
    select * from jsonb_to_recordset(assignments) as r(product_id uuid,supply_price_paise integer,
      preparation_days integer,customization_available boolean,notes text,expected_assignment_id uuid)
    order by r.product_id
  loop
    select * into strict p from public.products where id=entry.product_id for update;
    if p.status='archived' or not public.catalog_vendor_eligible(supplier,p.category_id) then
      raise exception 'Vendor is ineligible for product %',p.name using errcode='42501';
    end if;
    if entry.supply_price_paise is null or entry.supply_price_paise<=0 or
       entry.preparation_days is null or entry.preparation_days not between 0 and 365 or length(entry.notes)>2000 then
      raise exception 'Enter a positive supply price, preparation time and up to 2000 characters of notes';
    end if;
    select * into active_assignment from public.catalog_vendor_assignments where product_id=p.id and ended_at is null;
    if active_assignment.id is distinct from entry.expected_assignment_id then
      raise exception 'The assignment for % changed. Reload and try again.',p.name;
    end if;
    if active_assignment.id is not null then perform public.require_vendor_admin(active_assignment.vendor_id); end if;
    if not exists(select from public.product_variants where product_id=p.id and is_active) then
      raise exception 'Add an active variant to % before assigning it',p.name;
    end if;
    if active_assignment.vendor_id=supplier and active_assignment.supply_price_paise=entry.supply_price_paise
      and active_assignment.preparation_days=entry.preparation_days
      and active_assignment.customization_available=coalesce(entry.customization_available,false) then
      assignment_id := active_assignment.id;
    else
      for variant in select id from public.product_variants where product_id=p.id order by id loop
        perform public.catalog_set_available_stock(variant,0,'New vendor assignment pending confirmation');
      end loop;
      update public.catalog_vendor_assignments set ended_at=now() where id=active_assignment.id;
      insert into public.catalog_vendor_assignments(product_id,vendor_id,supply_price_paise,preparation_days,customization_available,assigned_by)
        values(p.id,supplier,entry.supply_price_paise,entry.preparation_days,coalesce(entry.customization_available,false),auth.uid())
        returning id into assignment_id;
      insert into public.vendor_notifications(vendor_id,title,body)
        values(supplier,'Catalogue assignment','Confirm availability for '||p.name||' in Assigned Products.');
      if active_assignment.vendor_id is distinct from supplier and active_assignment.vendor_id is not null then
        insert into public.vendor_notifications(vendor_id,title,body)
          values(active_assignment.vendor_id,'Catalogue assignment ended','Future orders for '||p.name||' use a different assignment.');
      end if;
    end if;
    insert into public.audit_logs(actor_id,action,table_name,record_id,new_data)
      values(auth.uid(),'catalog.vendor_assignment','catalog_vendor_assignments',assignment_id::text,
        jsonb_build_object('product_id',p.id,'vendor_id',supplier,'notes',nullif(btrim(entry.notes),''),'source','admin'));
  end loop;
end
$$;

create function public.admin_end_catalog_assignment(assignment uuid, reason text)
returns void language plpgsql security definer set search_path = '' as $$
declare
  a public.catalog_vendor_assignments%rowtype;
  variant uuid;
begin
  perform public.require_vendor_admin();
  if length(coalesce(btrim(reason),'')) not between 3 and 2000 then raise exception 'A reason is required'; end if;
  select * into strict a from public.catalog_vendor_assignments where id=assignment;
  perform public.require_vendor_admin(a.vendor_id);
  perform from public.products where id=a.product_id for update;
  if exists(select from public.catalog_vendor_assignments where id=a.id and ended_at is not null) then return; end if;
  for variant in select id from public.product_variants where product_id=a.product_id order by id loop
    perform public.catalog_set_available_stock(variant,0,'Vendor assignment ended');
  end loop;
  update public.catalog_vendor_assignments set ended_at=now() where id=a.id;
  insert into public.audit_logs(actor_id,action,table_name,record_id,new_data)
    values(auth.uid(),'catalog.vendor_assignment_ended','catalog_vendor_assignments',a.id::text,
      jsonb_build_object('product_id',a.product_id,'reason',btrim(reason)));
  insert into public.vendor_notifications(vendor_id,title,body)
    values(a.vendor_id,'Catalogue assignment ended','An active catalogue assignment was removed. Existing orders remain assigned.');
end
$$;

create function public.catalog_assignment_admin_notice(kind text, heading text, message text, product uuid)
returns void language sql security definer set search_path = '' as $$
  insert into public.notifications(user_id,type,title,body,data)
    select ur.user_id,kind,heading,message,jsonb_build_object('url','/admin/products/'||product||'/edit')
    from public.user_roles ur join public.roles r on r.id=ur.role_id where r.code='admin'
$$;

create function public.confirm_catalog_assignment(assignment uuid, quantities jsonb)
returns void language plpgsql security definer set search_path = '' as $$
declare
  a public.catalog_vendor_assignments%rowtype;
  p public.products%rowtype;
  variant record;
begin
  select * into strict a from public.catalog_vendor_assignments where id=assignment;
  if not coalesce(public.is_vendor_member(a.vendor_id),false) then raise exception 'Assignment unavailable' using errcode='42501'; end if;
  select * into strict p from public.products where id=a.product_id for update;
  select * into strict a from public.catalog_vendor_assignments where id=assignment;
  if a.ended_at is not null or p.status='archived' or not public.catalog_vendor_eligible(a.vendor_id,p.category_id) then
    raise exception 'Assignment unavailable' using errcode='42501';
  end if;
  if jsonb_typeof(quantities) is distinct from 'array' then raise exception 'Enter stock for each active variant'; end if;
  if jsonb_array_length(quantities)=0 or
    (select count(*) from public.product_variants where product_id=p.id and is_active)<>jsonb_array_length(quantities) or
    (select count(distinct (value->>'variant_id')::uuid) from jsonb_array_elements(quantities))<>jsonb_array_length(quantities) then
    raise exception 'Enter stock for each active variant';
  end if;
  for variant in select * from jsonb_to_recordset(quantities) as r(variant_id uuid,available integer) order by r.variant_id loop
    if not exists (select from public.product_variants v where v.id=variant.variant_id and product_id=p.id and is_active) then
      raise exception 'Invalid assignment variant';
    end if;
    perform public.catalog_set_available_stock(variant.variant_id,variant.available,'Vendor confirmed available stock');
  end loop;
  if a.confirmed_at is null then
    update public.catalog_vendor_assignments set confirmed_at=now() where id=a.id;
    perform public.catalog_assignment_admin_notice('catalog.vendor_confirmed','Vendor confirmed availability',p.name,p.id);
  end if;
end
$$;

create function public.propose_catalog_supply_price(assignment uuid, price_paise integer)
returns void language plpgsql security definer set search_path = '' as $$
declare a public.catalog_vendor_assignments%rowtype;
begin
  if price_paise is null or price_paise<=0 then raise exception 'Enter a positive supply price'; end if;
  select * into strict a from public.catalog_vendor_assignments where id=assignment;
  perform from public.products where id=a.product_id for update;
  if not coalesce(public.is_vendor_member(a.vendor_id),false) or not exists (
    select from public.products p where p.id=a.product_id and public.catalog_vendor_eligible(a.vendor_id,p.category_id)
  ) then raise exception 'Assignment unavailable' using errcode='42501'; end if;
  update public.catalog_vendor_assignments set proposed_price_paise=price_paise
    where id=assignment and ended_at is null and proposed_price_paise is distinct from price_paise;
  if found then
    perform public.catalog_assignment_admin_notice('catalog.vendor_price_proposed','Vendor proposed a supply price',
      'Review the proposal in Vendor Product Assignment.',a.product_id);
  end if;
end
$$;

create function public.admin_review_catalog_supply_price(assignment uuid, proposal integer, approved boolean)
returns void language plpgsql security definer set search_path = '' as $$
declare
  a public.catalog_vendor_assignments%rowtype;
  existing_note text;
begin
  perform public.require_vendor_admin();
  select * into strict a from public.catalog_vendor_assignments where id=assignment;
  perform public.require_vendor_admin(a.vendor_id);
  perform from public.products where id=a.product_id for update;
  select * into strict a from public.catalog_vendor_assignments where id=assignment;
  if a.ended_at is not null or proposal is null or a.proposed_price_paise is distinct from proposal or approved is null then
    raise exception 'Price proposal has changed';
  end if;
  if approved then
    select log.new_data->>'notes' into existing_note from public.audit_logs log
      where log.record_id=a.id::text and log.table_name='catalog_vendor_assignments' and log.action='catalog.vendor_assignment'
      order by log.created_at desc,log.id desc limit 1;
    perform public.admin_save_catalog_assignments(a.vendor_id,jsonb_build_array(jsonb_build_object('product_id',a.product_id,
      'expected_assignment_id',a.id,'supply_price_paise',proposal,'preparation_days',a.preparation_days,
      'customization_available',a.customization_available,'notes',existing_note)));
  end if;
  update public.catalog_vendor_assignments set proposed_price_paise=null where id=a.id;
  insert into public.audit_logs(actor_id,action,table_name,record_id,new_data)
    values(auth.uid(),'catalog.vendor_proposed_price_review','catalog_vendor_assignments',a.id::text,
      jsonb_build_object('approved',approved,'proposal_paise',proposal));
  insert into public.vendor_notifications(vendor_id,title,body)
    values(a.vendor_id,'Supply price proposal reviewed',case when approved then 'The proposed supply price was approved.'
      else 'The proposed supply price was declined.' end);
end
$$;
revoke all on function public.admin_review_catalog_supply_price(uuid,integer,boolean) from public,anon,authenticated;
grant execute on function public.admin_review_catalog_supply_price(uuid,integer,boolean) to authenticated;

create function public.catalog_assignment_products(assignment_ids uuid[])
returns jsonb language sql stable security definer set search_path = '' as $$
  select coalesce(jsonb_agg(jsonb_build_object('assignment_id',a.id,'product_id',p.id,'product_name',p.name,
    'category',c.name,'image_path',(select im.storage_path from public.product_images im where im.product_id=p.id order by im.is_primary desc,im.sort_order,im.id limit 1),
    'variants',coalesce((select jsonb_agg(jsonb_build_object('id',v.id,'sku',v.sku,'title',v.title,
      'retail_price_paise',v.selling_price_paise,'available',coalesce(i.quantity_on_hand-i.quantity_reserved,0)) order by v.sku)
      from public.product_variants v left join public.inventory i on i.variant_id=v.id where v.product_id=p.id and v.is_active),'[]'::jsonb))),
    '[]'::jsonb)
  from public.catalog_vendor_assignments a join public.products p on p.id=a.product_id left join public.categories c on c.id=p.category_id
  where a.id=any(assignment_ids) and (public.vendor_admin_authorized() or
    (public.is_vendor_member(a.vendor_id) and a.ended_at is null))
$$;

create function public.catalog_vendor_manages_stock(variant uuid)
returns boolean language sql stable security definer set search_path = '' as $$
  select exists(select from public.product_variants v join public.catalog_vendor_assignments a
    on a.product_id=v.product_id and a.ended_at is null where v.id=variant)
$$;

create function public.catalog_protect_inventory()
returns trigger language plpgsql set search_path = '' as $$
begin
  if current_user in ('authenticated','anon') then
    if tg_op='DELETE' then
      if public.catalog_vendor_manages_stock(old.variant_id) then raise exception 'Stock is managed by the assigned vendor'; end if;
    elsif tg_op='INSERT' then
      if (new.quantity_on_hand<>0 or new.quantity_reserved<>0) and public.catalog_vendor_manages_stock(new.variant_id) then
        raise exception 'Stock is confirmed by the assigned vendor';
      end if;
    elsif (new.variant_id,new.quantity_on_hand,new.quantity_reserved) is distinct from
      (old.variant_id,old.quantity_on_hand,old.quantity_reserved)
      and (public.catalog_vendor_manages_stock(new.variant_id) or public.catalog_vendor_manages_stock(old.variant_id)) then
      raise exception 'Stock is confirmed by the assigned vendor';
    end if;
  end if;
  if tg_op='DELETE' then return old; end if;
  return new;
end
$$;
create trigger catalog_vendor_inventory_guard before insert or update or delete on public.inventory
  for each row execute function public.catalog_protect_inventory();
revoke all on function public.catalog_vendor_manages_stock(uuid),public.catalog_protect_inventory() from public,anon,authenticated;
grant execute on function public.catalog_vendor_manages_stock(uuid) to authenticated;

create function public.catalog_vendor_reset_variant_stock()
returns trigger language plpgsql security definer set search_path = '' as $$
begin
  if new.is_active is distinct from old.is_active and public.catalog_vendor_manages_stock(new.id) then
    perform public.catalog_set_available_stock(new.id,0,'Assigned variant availability changed');
  end if;
  return new;
end
$$;
create trigger catalog_vendor_variant_availability after update of is_active on public.product_variants
  for each row execute function public.catalog_vendor_reset_variant_stock();
revoke all on function public.catalog_vendor_reset_variant_stock() from public,anon,authenticated;

create or replace function public.adjust_inventory(p_variant_id uuid,p_delta integer,p_reason text,p_type text default 'adjustment')
returns public.inventory language plpgsql security definer set search_path='' as $$
declare current_row public.inventory%rowtype; next_qty integer;
begin
  if not public.is_administrator() and not public.has_permission('inventory.manage') and not public.has_permission('catalog.manage') then raise exception 'insufficient_privilege' using errcode='42501'; end if;
  if p_delta=0 or length(trim(p_reason))<3 or p_type not in ('addition','adjustment','damaged','return') then raise exception 'invalid_adjustment'; end if;
  select * into current_row from public.inventory where variant_id=p_variant_id for update;
  if not found then raise exception 'inventory_not_found'; end if;
  if public.catalog_vendor_manages_stock(p_variant_id) then raise exception 'Stock is confirmed by the assigned vendor'; end if;
  next_qty:=current_row.quantity_on_hand+p_delta;
  if next_qty<current_row.quantity_reserved or next_qty<0 then raise exception 'negative_or_reserved_inventory'; end if;
  update public.inventory set quantity_on_hand=next_qty,updated_at=now() where variant_id=p_variant_id returning * into current_row;
  insert into public.inventory_transactions(variant_id,transaction_type,quantity_delta,note,created_by) values(p_variant_id,case when p_type='return' then 'return' else 'adjustment' end,p_delta,trim(p_reason),(select auth.uid()));
  insert into public.audit_logs(actor_id,action,table_name,record_id,old_data,new_data) values((select auth.uid()),'inventory.adjust','inventory',p_variant_id,jsonb_build_object('quantity_on_hand',current_row.quantity_on_hand-p_delta),to_jsonb(current_row));
  return current_row;
end;$$;
create function public.admin_catalog_assignment_state(product_ids uuid[])
returns jsonb language plpgsql stable security definer set search_path = '' as $$
begin
  perform public.require_vendor_admin();
  return coalesce((
    select jsonb_agg(to_jsonb(a)||jsonb_build_object('vendor_name',v.store_name,
      'notes',(select log.new_data->>'notes' from public.audit_logs log
        where log.record_id=a.id::text and log.table_name='catalog_vendor_assignments' and log.action='catalog.vendor_assignment'
        order by log.created_at desc,log.id desc limit 1))
      order by a.created_at desc,a.id)
    from public.catalog_vendor_assignments a join public.vendors v on v.id=a.vendor_id
    where a.product_id=any(product_ids) and (a.ended_at is null or cardinality(product_ids)=1)
  ),'[]'::jsonb);
end
$$;

create function public.admin_catalog_assignment_filter(mode text, supplier uuid, search text, publication text, page_number integer)
returns jsonb language plpgsql stable security definer set search_path = '' as $$
begin
  perform public.require_vendor_admin();
  if mode not in ('all','assigned','unassigned') or page_number not between 1 and 100000 then raise exception 'Invalid product filter'; end if;
  return (
    with matches as (
      select p.id,p.updated_at from public.products p
      left join public.catalog_vendor_assignments a on a.product_id=p.id and a.ended_at is null
      where (mode='all' or (mode='assigned' and a.id is not null) or (mode='unassigned' and a.id is null))
        and (supplier is null or a.vendor_id=supplier)
        and (publication='all' or p.status::text=publication)
        and position(lower(trim(coalesce(search,''))) in lower(concat_ws(' ',p.name,p.external_id,p.slug)))>0
    ), page_rows as (
      select * from matches order by updated_at desc,id offset (page_number-1)*20 limit 20
    )
    select jsonb_build_object('count',(select count(*) from matches),
      'ids',coalesce((select jsonb_agg(id order by updated_at desc,id) from page_rows),'[]'::jsonb))
  );
end
$$;

create function public.admin_catalog_assignment_vendors()
returns table(id uuid, store_name text) language plpgsql stable security definer set search_path = '' as $$
begin
  perform public.require_vendor_admin();
  return query select v.id,v.store_name from public.vendors v
    where exists(select from public.catalog_vendor_assignments a where a.vendor_id=v.id and a.ended_at is null)
    order by v.store_name,v.id;
end
$$;

revoke all on function public.admin_catalog_assignment_state(uuid[]),public.admin_catalog_assignment_filter(text,uuid,text,text,integer),
  public.admin_catalog_assignment_vendors() from public,anon,authenticated;
grant execute on function public.admin_catalog_assignment_state(uuid[]),public.admin_catalog_assignment_filter(text,uuid,text,text,integer),
  public.admin_catalog_assignment_vendors() to authenticated;

revoke all on function public.catalog_vendor_eligible(uuid,uuid),public.catalog_set_available_stock(uuid,integer,text),
  public.catalog_assignment_admin_notice(text,text,text,uuid) from public,anon,authenticated;
revoke all on function public.admin_catalog_vendor_choices(uuid[],text),public.admin_save_catalog_assignments(uuid,jsonb),
  public.admin_end_catalog_assignment(uuid,text),public.confirm_catalog_assignment(uuid,jsonb),public.propose_catalog_supply_price(uuid,integer),
  public.catalog_assignment_products(uuid[]) from public,anon,authenticated;
grant execute on function public.admin_catalog_vendor_choices(uuid[],text),public.admin_save_catalog_assignments(uuid,jsonb),
  public.admin_end_catalog_assignment(uuid,text),public.confirm_catalog_assignment(uuid,jsonb),public.propose_catalog_supply_price(uuid,integer),
  public.catalog_assignment_products(uuid[]) to authenticated;

commit;
