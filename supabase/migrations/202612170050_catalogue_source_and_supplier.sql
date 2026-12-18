begin;

create table public.catalogue_product_sources (
  id uuid primary key default gen_random_uuid(),
  product_id uuid not null references public.products(id) on delete restrict,
  dataset_event_id bigint not null references public.vendor_dataset_events(id) on delete restrict,
  submission_id uuid not null,
  vendor_id uuid not null references public.vendors(id) on delete restrict,
  media_ids uuid[] not null check (cardinality(media_ids) between 1 and 100),
  linked_by uuid references auth.users(id) on delete set null,
  linked_at timestamptz not null default clock_timestamp(),
  ended_at timestamptz,
  revision_reason text
);
create unique index catalogue_product_sources_current on public.catalogue_product_sources(product_id) where ended_at is null;
create index catalogue_product_sources_submission on public.catalogue_product_sources(submission_id,linked_at desc);
alter table public.catalogue_product_sources enable row level security;
revoke all on public.catalogue_product_sources from public,anon,authenticated;

alter table public.catalog_vendor_assignments
  add column vendor_notes text check (length(vendor_notes)<=2000),
  add column end_reason text check (length(end_reason)<=2000);

create function public.admin_catalogue_source_options(submission uuid)
returns jsonb language plpgsql stable security definer set search_path=''
as $$
declare owner_id uuid; approved public.vendor_dataset_events;
begin
  select p.vendor_id into owner_id from public.vendor_products p join public.vendors v on v.id=p.vendor_id
  where p.id=submission and p.approval_status='approved' and v.status='approved';
  perform public.require_vendor_admin(owner_id);
  if owner_id is null then return null; end if;
  select * into approved from public.vendor_dataset_events e where e.product_id=submission and e.vendor_id=owner_id
    and e.event='approve' order by e.id desc limit 1;
  if approved.id is null then return null; end if;
  return jsonb_build_object('event_id',approved.id::text,'approved_at',approved.occurred_at,'media',coalesce((
    select jsonb_agg(item order by ordinality)
    from jsonb_array_elements(public.admin_vendor_dataset_gallery(submission)) with ordinality as g(item,ordinality)
    where (item->>'available')::boolean and exists (
      select from jsonb_array_elements(approved.snapshot->'media') s where s->>'id'=item->>'id'
    )
  ),'[]'::jsonb));
end
$$;

create function public.admin_catalogue_sources(product uuid default null, submission uuid default null)
returns jsonb language plpgsql stable security definer set search_path=''
as $$
begin
  perform public.require_vendor_admin();
  if (product is null)=(submission is null) then raise exception 'Choose a catalogue product or a submission'; end if;
  return coalesce((select jsonb_agg(to_jsonb(s)||jsonb_build_object('dataset_event_id',s.dataset_event_id::text,
    'product_name',p.name,'vendor_name',v.store_name,'submission_name',e.snapshot#>>'{product,name}',
    'submission_sku',e.snapshot#>>'{product,sku}','approved_at',e.occurred_at,
    'current_assignment',(select jsonb_build_object('id',a.id,'vendor_name',seller.store_name,'confirmed_at',a.confirmed_at)
      from public.catalog_vendor_assignments a join public.vendors seller on seller.id=a.vendor_id
      where a.product_id=s.product_id and a.ended_at is null))
    order by s.linked_at desc,s.id)
    from public.catalogue_product_sources s join public.products p on p.id=s.product_id
    join public.vendors v on v.id=s.vendor_id join public.vendor_dataset_events e on e.id=s.dataset_event_id
    where s.product_id=product or s.submission_id=submission),'[]'::jsonb);
end
$$;

create function public.admin_link_catalogue_source(product uuid, submission uuid, approved_event bigint,
  selected_media uuid[], expected_source uuid, reason text default null)
returns uuid language plpgsql security definer set search_path=''
as $$
declare owner_id uuid; previous public.catalogue_product_sources; choices jsonb; new_id uuid;
begin
  perform public.require_vendor_admin();
  if not coalesce(cardinality(selected_media) between 1 and 100,false)
    or (select count(distinct id) from unnest(selected_media) id)<>cardinality(selected_media) then
    raise exception 'Select 1 to 100 distinct original files' using errcode='22023';
  end if;
  select p.vendor_id into strict owner_id from public.vendor_products p where p.id=submission;
  perform public.require_vendor_admin(owner_id);
  perform from public.vendors where id=owner_id for update;
  perform from public.vendor_products where id=submission and vendor_id=owner_id for update;
  perform from public.products where id=product and status<>'archived' for update;
  if not found then raise exception 'Catalogue product is unavailable'; end if;
  select * into previous from public.catalogue_product_sources s where s.product_id=product and s.ended_at is null;
  if previous.id is not null then perform public.require_vendor_admin(previous.vendor_id); end if;
  if previous.id is distinct from expected_source then
    raise exception 'The source changed. Refresh before linking.' using errcode='40001';
  end if;
  choices:=public.admin_catalogue_source_options(submission);
  if choices->>'event_id' is distinct from approved_event::text or approved_event is null
    or exists (select from unnest(selected_media) id where not exists (
      select from jsonb_array_elements(choices->'media') m where (m->>'id')::uuid=id
    )) then raise exception 'Choose the approved dataset version and its authorized originals' using errcode='22023'; end if;
  if previous.dataset_event_id=approved_event and previous.media_ids @> selected_media and previous.media_ids <@ selected_media then
    return previous.id;
  end if;
  reason:=nullif(btrim(reason),'');
  if length(reason)>2000 or (previous.id is not null and coalesce(length(reason),0)<3) then
    raise exception 'Enter a source revision reason (3 to 2,000 characters)' using errcode='22023';
  end if;
  update public.catalogue_product_sources set ended_at=clock_timestamp() where id=previous.id;
  insert into public.catalogue_product_sources(product_id,dataset_event_id,submission_id,vendor_id,media_ids,linked_by,revision_reason)
  values(product,approved_event,submission,owner_id,selected_media,auth.uid(),reason) returning id into new_id;
  insert into public.audit_logs(actor_id,action,table_name,record_id,old_data,new_data)
    values(auth.uid(),'catalog.source_linked','catalogue_product_sources',new_id::text,to_jsonb(previous),
      jsonb_build_object('product_id',product,'submission_id',submission,'approved_event_id',approved_event,'media_ids',selected_media,'reason',reason));
  return new_id;
end
$$;

create or replace function public.admin_save_catalog_assignments(supplier uuid, assignments jsonb)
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
      preparation_days integer,customization_available boolean,notes text,expected_assignment_id uuid,vendor_notes text,replacement_reason text)
    order by r.product_id
  loop
    select * into strict p from public.products where id=entry.product_id for update;
    if p.status='archived' or not public.catalog_vendor_eligible(supplier,p.category_id) then
      raise exception 'Vendor is ineligible for product %',p.name using errcode='42501';
    end if;
    if entry.supply_price_paise is null or entry.supply_price_paise<=0 or
       entry.preparation_days is null or entry.preparation_days not between 0 and 365 or length(entry.notes)>2000 or length(entry.vendor_notes)>2000 or length(entry.replacement_reason)>2000 then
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
      if entry.vendor_notes is not null and active_assignment.vendor_notes is distinct from nullif(btrim(entry.vendor_notes),'') then
        update public.catalog_vendor_assignments set vendor_notes=nullif(btrim(entry.vendor_notes),'') where id=assignment_id;
        insert into public.vendor_notifications(vendor_id,title,body,destination)
          values(supplier,'Assignment note updated',p.name,'/assigned-products/'||assignment_id);
      end if;
    else
      if active_assignment.id is not null and entry.replacement_reason is not null
        and length(btrim(entry.replacement_reason))<3 then
        raise exception 'A replacement reason must contain at least three characters' using errcode='22023';
      end if;
      for variant in select id from public.product_variants where product_id=p.id order by id loop
        perform public.catalog_set_available_stock(variant,0,'New vendor assignment pending confirmation');
      end loop;
      update public.catalog_vendor_assignments set ended_at=now(),end_reason=coalesce(nullif(btrim(entry.replacement_reason),''),'Assignment terms or supplier changed')
        where id=active_assignment.id;
      insert into public.catalog_vendor_assignments(product_id,vendor_id,supply_price_paise,preparation_days,customization_available,assigned_by,vendor_notes)
        values(p.id,supplier,entry.supply_price_paise,entry.preparation_days,coalesce(entry.customization_available,false),auth.uid(),
          case when entry.vendor_notes is not null then nullif(btrim(entry.vendor_notes),'')
            when supplier=active_assignment.vendor_id then active_assignment.vendor_notes end)
        returning id into assignment_id;
      insert into public.vendor_notifications(vendor_id,title,body,destination)
        values(supplier,case when active_assignment.vendor_id=supplier then 'Catalogue terms changed' else 'Catalogue assignment' end,
          'Confirm terms and availability for '||p.name||'.','/assigned-products/'||assignment_id);
      if active_assignment.id is not null then
        insert into public.vendor_notifications(vendor_id,title,body,destination)
          values(active_assignment.vendor_id,'Catalogue assignment replaced','Future orders use a new assignment for '||p.name||'.',
            '/assigned-products/'||active_assignment.id);
      end if;
    end if;
    insert into public.audit_logs(actor_id,action,table_name,record_id,new_data)
      values(auth.uid(),'catalog.vendor_assignment','catalog_vendor_assignments',assignment_id::text,
        jsonb_build_object('product_id',p.id,'vendor_id',supplier,'notes',nullif(btrim(entry.notes),''),'source','admin'));
  end loop;
end
$$;


create or replace function public.admin_end_catalog_assignment(assignment uuid, reason text)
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
  update public.catalog_vendor_assignments set ended_at=now(),end_reason=btrim(reason) where id=a.id;
  insert into public.audit_logs(actor_id,action,table_name,record_id,new_data)
    values(auth.uid(),'catalog.vendor_assignment_ended','catalog_vendor_assignments',a.id::text,
      jsonb_build_object('product_id',a.product_id,'reason',btrim(reason)));
  insert into public.vendor_notifications(vendor_id,title,body,destination)
    values(a.vendor_id,'Catalogue assignment ended','An active catalogue assignment was removed. Existing orders remain assigned.','/assigned-products/'||a.id);
end
$$;


create or replace function public.confirm_catalog_assignment(assignment uuid, quantities jsonb)
returns void language plpgsql security definer set search_path = '' as $$
declare
  a public.catalog_vendor_assignments%rowtype;
  p public.products%rowtype;
  variant record;
  changed boolean:=false;
begin
  select * into strict a from public.catalog_vendor_assignments where id=assignment;
  if not public.vendor_operational_member(a.vendor_id) then raise exception 'Assignment unavailable' using errcode='42501'; end if;
  select * into strict p from public.products where id=a.product_id for update;
  select * into strict a from public.catalog_vendor_assignments where id=assignment;
  if a.ended_at is not null or p.status='archived' or not public.vendor_operational_member(a.vendor_id)
    or not public.catalog_vendor_eligible(a.vendor_id,p.category_id) then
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
    perform from public.inventory where variant_id=variant.variant_id for update;
    changed:=changed or coalesce((select quantity_on_hand-quantity_reserved from public.inventory
      where variant_id=variant.variant_id),0) is distinct from variant.available;
    perform public.catalog_set_available_stock(variant.variant_id,variant.available,'Vendor confirmed available stock');
  end loop;
  if a.confirmed_at is null then
    update public.catalog_vendor_assignments set confirmed_at=now() where id=a.id;
    perform public.catalog_assignment_admin_notice('catalog.vendor_confirmed','Vendor confirmed availability',p.name,p.id);
  elsif changed then
    perform public.catalog_assignment_admin_notice('catalog.vendor_stock_adjusted','Vendor updated catalogue availability',p.name,p.id);
  end if;
end
$$;


create or replace function public.admin_adjust_vendor_inventory(target uuid, delta integer, reason text)
returns integer language plpgsql security definer set search_path=''
as $$
declare
  owner_id uuid;
  submission public.vendor_products;
  total bigint;
begin
  perform public.require_vendor_admin();
  select vendor_id into strict owner_id from public.vendor_products where id=target;
  perform public.require_vendor_admin(owner_id);
  perform 1 from public.vendors where id=owner_id for update;
  select * into strict submission from public.vendor_products where id=target and vendor_id=owner_id for update;
  reason := nullif(btrim(reason),'');
  if delta is null or delta=0 or reason is null or length(reason)>2000 then
    raise exception 'Enter a nonzero stock change and a reason of up to 2,000 characters' using errcode='22023';
  end if;
  if submission.approval_status='archived' then raise exception 'Archived stock cannot be adjusted'; end if;
  total := submission.available_quantity::bigint+delta;
  if total<0 or total>2147483647 then raise exception 'The adjusted stock level is out of range'; end if;
  update public.vendor_products set available_quantity=total::integer,updated_at=now() where id=target;
  insert into public.vendor_inventory_movements(product_id,quantity_delta,reason,created_by)
    values(target,delta,reason,auth.uid());
  insert into public.audit_logs(actor_id,action,table_name,record_id,old_data,new_data)
    values(auth.uid(),'vendor.inventory_adjusted','vendor_products',target::text,
      jsonb_build_object('available_quantity',submission.available_quantity),
      jsonb_build_object('vendor_id',owner_id,'available_quantity',total,'note',reason));
  insert into public.vendor_notifications(vendor_id,title,body,destination)
    values(owner_id,'Submission stock adjusted','Admin recorded a stock adjustment for '||submission.name||'.','/products/'||target);
  return total::integer;
end
$$;

-- The same product then inventory lock order as assignment saves. Checkout keeps its existing reservation lock.
create function public.adjust_assigned_catalogue_stock(assignment uuid, variant uuid, delta integer,
  expected_available integer, reason text, request_id uuid)
returns jsonb language plpgsql security definer set search_path=''
as $$
declare a public.catalog_vendor_assignments; p public.products; stock public.inventory;
  prior public.inventory_transactions; available integer; next_available bigint; result jsonb; movement uuid; request_key text;
begin
  reason:=nullif(btrim(reason),'');
  if delta is null or delta=0 or not coalesce(expected_available between 0 and 10000000,false)
    or not coalesce(length(reason) between 3 and 2000,false) or request_id is null then
    raise exception 'Enter a nonzero adjustment, current availability, request ID and reason' using errcode='22023';
  end if;
  select * into a from public.catalog_vendor_assignments where id=assignment;
  if not found or not public.vendor_operational_member(a.vendor_id) then
    raise exception 'Assignment unavailable' using errcode='42501';
  end if;
  select * into strict p from public.products where id=a.product_id for update;
  select * into strict a from public.catalog_vendor_assignments where id=assignment;
  if a.ended_at is not null or a.confirmed_at is null or p.status='archived'
    or not public.vendor_operational_member(a.vendor_id) or not public.catalog_vendor_eligible(a.vendor_id,p.category_id) then
    raise exception 'Assignment unavailable' using errcode='42501';
  end if;
  if not exists(select from public.product_variants v where v.id=variant and v.product_id=p.id and v.is_active) then
    raise exception 'Assignment variant unavailable' using errcode='42501';
  end if;
  request_key:='assigned-stock:'||assignment||':'||request_id;
  select * into prior from public.inventory_transactions where idempotency_key=request_key;
  if found then
    select log.new_data->'result' into result from public.audit_logs log where log.table_name='inventory_transactions'
      and log.record_id=prior.id::text and log.action='catalog.vendor_stock_adjusted';
    if prior.variant_id is distinct from variant or prior.quantity_delta is distinct from delta or prior.note is distinct from reason
      or (result->>'previous_available')::integer is distinct from expected_available or result is null then
      raise exception 'Request ID was already used with different details' using errcode='22023';
    end if;
    return result;
  end if;
  insert into public.inventory(variant_id) values(variant) on conflict (variant_id) do nothing;
  select * into strict stock from public.inventory where variant_id=variant for update;
  available:=stock.quantity_on_hand-stock.quantity_reserved;
  if available is distinct from expected_available then raise exception 'Availability changed. Refresh and retry.' using errcode='40001'; end if;
  next_available:=available::bigint+delta;
  if next_available not between 0 and 10000000 then raise exception 'Adjusted availability is out of range' using errcode='22023'; end if;
  update public.inventory set quantity_on_hand=stock.quantity_reserved+next_available,updated_at=clock_timestamp() where variant_id=variant;
  insert into public.inventory_transactions(variant_id,transaction_type,quantity_delta,reference_type,reference_id,idempotency_key,note,created_by)
    values(variant,'adjustment',delta,'vendor_assignment',assignment,request_key,reason,auth.uid()) returning id into movement;
  result:=jsonb_build_object('assignment_id',assignment,'variant_id',variant,'previous_available',available,
    'available',next_available,'movement_id',movement);
  insert into public.audit_logs(actor_id,action,table_name,record_id,new_data)
    values(auth.uid(),'catalog.vendor_stock_adjusted','inventory_transactions',movement::text,jsonb_build_object('result',result,'reason',reason));
  perform public.catalog_assignment_admin_notice('catalog.vendor_stock_adjusted','Vendor adjusted catalogue availability',p.name,p.id);
  return result;
end
$$;

create function public.catalog_assignment_projection(assignment uuid)
returns jsonb language sql stable set search_path=''
as $$
  select jsonb_build_object('assignment_id',a.id,'product_id',p.id,'product_name',p.name,'category',c.name,
    'image_path',(select im.storage_path from public.product_images im where im.product_id=p.id order by im.is_primary desc,im.sort_order,im.id limit 1),
    'supply_price_paise',a.supply_price_paise,'preparation_days',a.preparation_days,'customization_available',a.customization_available,
    'notes',a.vendor_notes,'created_at',a.created_at,'confirmed_at',a.confirmed_at,'ended_at',a.ended_at,
    'end_reason',coalesce(a.end_reason,(select log.new_data->>'reason' from public.audit_logs log
      where log.action='catalog.vendor_assignment_ended' and log.table_name='catalog_vendor_assignments' and log.record_id=a.id::text
      order by log.id desc limit 1)),
    'state',case when a.ended_at is not null then 'ended' when a.confirmed_at is null then 'awaiting_confirmation' else 'confirmed' end,
    'can_update_availability',a.ended_at is null and a.confirmed_at is not null and p.status<>'archived' and public.catalog_vendor_eligible(a.vendor_id,p.category_id),
    'can_confirm',a.ended_at is null and a.confirmed_at is null and p.status<>'archived' and public.catalog_vendor_eligible(a.vendor_id,p.category_id),
    'originating_submission',(select jsonb_build_object('id',s.submission_id,'event_id',s.dataset_event_id::text) from public.catalogue_product_sources s
      where s.product_id=p.id and s.vendor_id=a.vendor_id and s.ended_at is null),
    'variants',case when a.ended_at is not null then '[]'::jsonb else coalesce((
      select jsonb_agg(jsonb_build_object('id',v.id,'sku',v.sku,'title',v.title,
        'retail_price_paise',v.selling_price_paise,'available',coalesce(i.quantity_on_hand-i.quantity_reserved,0)) order by v.sku,v.id)
      from public.product_variants v left join public.inventory i on i.variant_id=v.id where v.product_id=p.id and v.is_active),'[]'::jsonb) end)
  from public.catalog_vendor_assignments a join public.products p on p.id=a.product_id left join public.categories c on c.id=p.category_id
  where a.id=assignment
$$;

create or replace function public.catalog_assignment_products(assignment_ids uuid[])
returns jsonb language sql stable security definer set search_path=''
as $$
  select coalesce(jsonb_agg(public.catalog_assignment_projection(a.id) order by a.created_at desc,a.id),'[]'::jsonb)
  from public.catalog_vendor_assignments a where a.id=any(assignment_ids)
    and (public.vendor_admin_authorized() or (public.vendor_operational_member(a.vendor_id) and a.ended_at is null))
$$;

create function public.vendor_catalogue_assignments(supplier uuid, page_number integer default 1)
returns jsonb language plpgsql stable security definer set search_path=''
as $$
begin
  if not public.vendor_operational_member(supplier) then raise exception 'Supplier unavailable' using errcode='42501'; end if;
  if not coalesce(page_number between 1 and 100000,false) then raise exception 'Invalid page'; end if;
  return jsonb_build_object('count',(select count(*) from public.catalog_vendor_assignments where vendor_id=supplier),
    'rows',coalesce((select jsonb_agg(public.catalog_assignment_projection(page.id) order by page.created_at desc,page.id)
      from (select a.id,a.created_at from public.catalog_vendor_assignments a where a.vendor_id=supplier
        order by a.created_at desc,a.id limit 25 offset (page_number-1)*25) page),'[]'::jsonb));
end
$$;

create function public.vendor_catalogue_assignment(assignment uuid)
returns jsonb language plpgsql stable security definer set search_path=''
as $$
begin
  if not exists(select from public.catalog_vendor_assignments a where a.id=assignment and public.vendor_operational_member(a.vendor_id)) then
    raise exception 'Assignment unavailable' using errcode='42501';
  end if;
  return public.catalog_assignment_projection(assignment);
end
$$;

-- The locator intersects an approved tenant, a linked image and the caller's existing Storage rights.
create function public.vendor_dataset_thumbnail_locations(supplier uuid, media_ids uuid[])
returns jsonb language plpgsql stable security definer set search_path=''
as $$
begin
  if not public.vendor_operational_member(supplier) then raise exception 'Supplier unavailable' using errcode='42501'; end if;
  if not coalesce(cardinality(media_ids)<=100,false) then raise exception 'Select at most 100 media IDs'; end if;
  return coalesce((select jsonb_agg(jsonb_build_object('id',r.id,'bucket',o.bucket_id,'path',o.name) order by r.id)
    from public.vendor_products p join public.vendor_product_media m on m.product_id=p.id
    join lateral public.vendor_reviewable_media(p.id) r on r.id=m.id and r.mimetype like 'image/%'
    join storage.objects o on o.bucket_id=public.vendor_product_media_bucket_for_object(r.object_name) and o.name=r.object_name
    where p.vendor_id=supplier and m.id=any(media_ids) and public.vendor_private_storage_access(o.bucket_id,o.name,false)),'[]'::jsonb);
end
$$;

create function public.vendor_submission_inventory(supplier uuid, page_number integer default 1, search text default '')
returns jsonb language plpgsql stable security definer set search_path=''
as $$
begin
  if not public.vendor_operational_member(supplier) then raise exception 'Supplier unavailable' using errcode='42501'; end if;
  if not coalesce(page_number between 1 and 100000,false) or length(coalesce(search,''))>120 then raise exception 'Invalid filters'; end if;
  return (with candidates as materialized (
    select p.id,p.name,p.sku,p.vendor_price,p.available_quantity,p.approval_status,p.updated_at,p.submitted_at,
      coalesce(parent.name,c.name) category_name,case when parent.id is not null then c.name end subcategory_name
    from public.vendor_products p left join public.categories c on c.id=p.category_id
      left join public.categories parent on parent.id=c.parent_id
    where p.vendor_id=supplier and strpos(lower(concat_ws(' ',p.name,p.sku)),lower(coalesce(btrim(search),'')))>0
  ), page as (select * from candidates order by updated_at desc nulls last,id limit 25 offset (page_number-1)*25)
  select jsonb_build_object('count',(select count(*) from candidates),'rows',coalesce((select jsonb_agg(to_jsonb(p)||jsonb_build_object(
      'media',public.vendor_dataset_image_summary(p.id,null)-'thumbnail_id',
      'thumbnail_id',(select r.id from public.vendor_reviewable_media(p.id) r
        where r.mimetype like 'image/%' and public.vendor_private_storage_access(
          public.vendor_product_media_bucket_for_object(r.object_name),r.object_name,false)
        order by r.is_primary desc nulls last,r.display_order,r.id limit 1),
      'corrections_requested',coalesce(p.approval_status='draft' and (select e.event from public.vendor_dataset_events e
        where e.product_id=p.id and e.vendor_id=supplier order by e.id desc limit 1)='corrections',false),
      'variants',coalesce((select jsonb_agg(jsonb_build_object('id',v.id,'sku',v.sku,'options',v.attribute_values,
        'available',v.available_quantity,'active',v.is_active) order by v.sku,v.id)
        from public.vendor_product_variants v where v.product_id=p.id),'[]'::jsonb),
      'catalogue_links',coalesce((select jsonb_agg(jsonb_build_object('product_id',s.product_id,'name',cp.name,
        'assignment_id',a.id,'assignment_state',case when a.id is null then null when a.confirmed_at is null then 'awaiting_confirmation' else 'confirmed' end)
        order by cp.name,s.product_id) from public.catalogue_product_sources s join public.products cp on cp.id=s.product_id
        left join public.catalog_vendor_assignments a on a.product_id=s.product_id and a.vendor_id=supplier and a.ended_at is null
        where s.submission_id=p.id and s.vendor_id=supplier and s.ended_at is null),'[]'::jsonb)
    ) order by p.updated_at desc nulls last,p.id) from page p),'[]'::jsonb)));
end
$$;

revoke all on function public.catalog_assignment_projection(uuid) from public,anon,authenticated;
revoke all on function public.admin_catalogue_source_options(uuid),public.admin_catalogue_sources(uuid,uuid),
  public.admin_link_catalogue_source(uuid,uuid,bigint,uuid[],uuid,text),
  public.adjust_assigned_catalogue_stock(uuid,uuid,integer,integer,text,uuid),public.vendor_catalogue_assignments(uuid,integer),
  public.vendor_catalogue_assignment(uuid),public.vendor_submission_inventory(uuid,integer,text),public.vendor_dataset_thumbnail_locations(uuid,uuid[])
  from public,anon,authenticated;
grant execute on function public.admin_catalogue_source_options(uuid),public.admin_catalogue_sources(uuid,uuid),
  public.admin_link_catalogue_source(uuid,uuid,bigint,uuid[],uuid,text),
  public.adjust_assigned_catalogue_stock(uuid,uuid,integer,integer,text,uuid),public.vendor_catalogue_assignments(uuid,integer),
  public.vendor_catalogue_assignment(uuid),public.vendor_submission_inventory(uuid,integer,text),public.vendor_dataset_thumbnail_locations(uuid,uuid[])
  to authenticated;

commit;
