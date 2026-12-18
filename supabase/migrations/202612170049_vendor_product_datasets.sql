begin;

create table public.vendor_dataset_events (
  id bigint generated always as identity primary key,
  product_id uuid not null,
  vendor_id uuid not null,
  event text not null check (event in ('submitted','resubmitted','start','corrections','approve','reject','deactivate','archive')),
  from_status text,
  to_status text not null,
  note text,
  correction_topics text[] not null default '{}',
  actor_id uuid references auth.users(id) on delete set null,
  occurred_at timestamptz not null default clock_timestamp(),
  snapshot jsonb
);
create index vendor_dataset_events_product on public.vendor_dataset_events(product_id,id desc);
alter table public.vendor_dataset_events enable row level security;
revoke all on public.vendor_dataset_events from public, anon, authenticated;

-- Evidence resolution remains on the 029 private bucket and ownership contract.
create function public.vendor_dataset_image_summary(target uuid, legacy_path text)
returns jsonb language sql stable set search_path = '' as $$
  with linked as (
    select count(*)::integer as total,
      count(*) filter (where media_type='image' or media_type like 'image/%')::integer as images
    from public.vendor_product_media where product_id=target
  ), reviewable as (
    select count(*)::integer as total,
      count(*) filter (where mimetype like 'image/%')::integer as images,
      (array_agg(id order by is_primary desc nulls last,display_order,id)
        filter (where mimetype like 'image/%'))[1] as thumbnail
    from public.vendor_reviewable_media(target)
  )
  select jsonb_build_object('linked_count',linked.total,'image_count',greatest(linked.images,reviewable.images),
    'available_images',reviewable.images,'available_count',reviewable.total,'thumbnail_id',reviewable.thumbnail,
    'state',case
      when reviewable.images>0 then 'available'
      when linked.total=0 and nullif(btrim(legacy_path),'') is not null then 'legacy_unlinked'
      when linked.total=0 then 'no_media'
      when linked.total=reviewable.total then 'no_image'
      else 'unavailable'
    end)
  from linked cross join reviewable
$$;

create function public.admin_vendor_dataset_list(
  q text default '', supplier uuid default null, category uuid default null,
  review_status text default null, stock text default null, images text default null, page_number integer default 1
)
returns jsonb language plpgsql stable security definer set search_path = '' as $$
declare result jsonb;
begin
  perform public.require_vendor_admin();
  if length(coalesce(q,''))>120 or not coalesce(page_number between 1 and 100000,false)
    or (stock is not null and stock not in ('available','out','low'))
    or (images is not null and images not in ('available','missing')) then
    raise exception 'Invalid dataset filters' using errcode='22023';
  end if;
  with candidates as materialized (
    select p.id,p.vendor_id,v.store_name,p.name,p.sku,p.vendor_price,p.available_quantity,p.low_stock_threshold,
      p.approval_status,p.submitted_at,p.updated_at,coalesce(parent.name,c.name) as category_name,
      coalesce(p.approval_status='draft' and last_event.event='corrections',false) as corrections_requested,
      case when parent.id is not null then c.name end as subcategory_name,p.primary_image_path
    from public.vendor_products p
    join public.vendors v on v.id=p.vendor_id
    left join public.categories c on c.id=p.category_id
    left join public.categories parent on parent.id=c.parent_id
    left join lateral (
      select e.event from public.vendor_dataset_events e where e.product_id=p.id order by e.id desc limit 1
    ) last_event on true
    where (supplier is null or p.vendor_id=supplier)
      and (category is null or category in (c.id,c.parent_id))
      and (review_status is null or p.approval_status=review_status
        or (review_status='corrections_requested' and p.approval_status='draft' and last_event.event='corrections'))
      and (stock is null or case stock when 'available' then p.available_quantity>0
        when 'out' then p.available_quantity=0 else p.available_quantity>0 and p.available_quantity<=p.low_stock_threshold end)
      and strpos(lower(concat_ws(' ',p.name,p.sku,v.store_name, c.name,parent.name)),lower(coalesce(btrim(q),'')))>0
  ), filtered as materialized (
    select * from candidates p
    where images is null
      or (images='available') = exists (
        select from public.vendor_reviewable_media(p.id) where mimetype like 'image/%'
      )
  ), page as (
    select * from filtered order by updated_at desc nulls last,id offset (page_number-1)*25 limit 25
  )
  select jsonb_build_object(
    'count',(select count(*) from filtered),
    'rows',coalesce((select jsonb_agg(to_jsonb(p)-'primary_image_path'||jsonb_build_object(
      'media',public.vendor_dataset_image_summary(p.id,p.primary_image_path),
      'variants',(select jsonb_build_object('total',count(*),'in_stock',count(*) filter(where is_active and available_quantity>0),
        'available_units',coalesce(sum(available_quantity) filter(where is_active),0))
        from public.vendor_product_variants where product_id=p.id))
      order by p.updated_at desc nulls last,p.id) from page p),'[]'::jsonb),
    'vendors',coalesce((select jsonb_agg(jsonb_build_object('id',v.id,'name',v.store_name) order by v.store_name,v.id)
      from public.vendors v where exists(select from public.vendor_products p where p.vendor_id=v.id)),'[]'::jsonb),
    'categories',coalesce((select jsonb_agg(jsonb_build_object('id',c.id,'name',concat_ws(' / ',parent.name,c.name))
      order by coalesce(parent.name,c.name),parent.id nulls first,c.name,c.id)
      from public.categories c left join public.categories parent on parent.id=c.parent_id
      where exists(select from public.vendor_products p join public.categories assigned on assigned.id=p.category_id
        where c.id in (assigned.id,assigned.parent_id))),'[]'::jsonb)
  ) into result;
  return result;
end
$$;

create function public.admin_vendor_dataset_gallery(target uuid)
returns jsonb language plpgsql stable security definer set search_path = '' as $$
declare result jsonb;
begin
  perform public.require_vendor_admin();
  select coalesce(jsonb_agg(jsonb_build_object(
    'id',m.id,'primary',m.is_primary,'label',coalesce(nullif(btrim(m.alt_text),''),'Submitted file'),
    'available',r.id is not null,'type',r.mimetype,
    'filename',case when r.id is not null then coalesce(
      nullif(to_jsonb(o)->'user_metadata'->>'original_filename',''),regexp_replace(r.object_name,'^.*/','')) end,
    'size',o.metadata->>'size',
    'width',coalesce(o.metadata->>'width',to_jsonb(o)->'user_metadata'->>'width'),
    'height',coalesce(o.metadata->>'height',to_jsonb(o)->'user_metadata'->>'height'),
    'unavailable_reason',case when r.id is not null then null
      when not public.vendor_document_object(p.vendor_id,m.storage_path) or m.storage_path is null then 'invalid_path'
      when public.vendor_media_bucket() is null and public.vendor_review_bucket() is null then 'bucket_unconfigured'
      else 'private_object_unavailable' end
  ) order by m.is_primary desc nulls last,m.display_order,m.id),'[]'::jsonb)
  into result
  from public.vendor_products p join public.vendor_product_media m on m.product_id=p.id
  left join public.vendor_reviewable_media(target) r on r.id=m.id
  left join storage.objects o on o.bucket_id=public.vendor_product_media_bucket_for_object(r.object_name)
    and o.name=r.object_name
  where p.id=target;
  return result;
end
$$;

-- Accept linked UUIDs only. Storage independently checks the same private evidence policy.
create function public.admin_vendor_dataset_media_locations(media_ids uuid[])
returns jsonb language plpgsql stable security definer set search_path = '' as $$
declare result jsonb;
begin
  perform public.require_vendor_admin();
  if media_ids is null or cardinality(media_ids)>100 then
    raise exception 'Provide up to 100 linked media identifiers' using errcode='22023';
  end if;
  select coalesce(jsonb_agg(jsonb_build_object('id',m.id,'bucket',resolved.bucket_id,'path',m.storage_path) order by m.id),'[]'::jsonb)
  into result
  from public.vendor_product_media m join public.vendor_products p on p.id=m.product_id
  cross join lateral (select public.vendor_product_media_bucket_for_object(m.storage_path) as bucket_id) resolved
  where m.id=any(media_ids) and public.vendor_document_object(p.vendor_id,m.storage_path) and resolved.bucket_id is not null;
  return result;
end
$$;

create function public.vendor_dataset_snapshot(target uuid)
returns jsonb language sql stable set search_path = '' as $$
  select jsonb_build_object(
    'product',to_jsonb(p)-'primary_image_path',
    'attributes',coalesce((select jsonb_agg(to_jsonb(a) order by a.attribute_id)
      from public.vendor_product_attributes a where a.product_id=p.id),'[]'::jsonb),
    'variants',coalesce((select jsonb_agg(to_jsonb(v) order by v.id)
      from public.vendor_product_variants v where v.product_id=p.id),'[]'::jsonb),
    'media',coalesce((select jsonb_agg(to_jsonb(m)-'storage_path' order by m.display_order,m.id)
      from public.vendor_product_media m where m.product_id=p.id),'[]'::jsonb))
  from public.vendor_products p where p.id=target
$$;

create function public.record_vendor_dataset_submission()
returns trigger language plpgsql security definer set search_path = '' as $$
declare previous_status text;
begin
  if tg_op='UPDATE' then previous_status:=old.approval_status; end if;
  if new.approval_status='submitted' and previous_status is distinct from 'submitted' then
    insert into public.vendor_dataset_events(product_id,vendor_id,event,from_status,to_status,actor_id,snapshot)
    values(new.id,new.vendor_id,case when exists(select from public.vendor_dataset_events
      where product_id=new.id and vendor_id=new.vendor_id and event in ('submitted','resubmitted','corrections','reject')) then 'resubmitted'
      else 'submitted' end,previous_status,'submitted',auth.uid(),public.vendor_dataset_snapshot(new.id));
  end if;
  return new;
end
$$;

create trigger vendor_dataset_submission_history
after insert or update of approval_status on public.vendor_products
for each row execute function public.record_vendor_dataset_submission();

create function public.vendor_dataset_history(target uuid)
returns jsonb language plpgsql stable security definer set search_path = '' as $$
declare owner_id uuid;
begin
  select p.vendor_id into owner_id from public.vendor_products p where p.id=target;
  if owner_id is null or not coalesce(public.vendor_operational_member(owner_id),false) then
    raise exception 'Dataset unavailable' using errcode='42501';
  end if;
  return coalesce((select jsonb_agg(entry order by (entry->>'occurred_at')::timestamptz desc,(entry->>'id')::bigint desc) from (
    select to_jsonb(e)-'actor_id'-'snapshot'-'vendor_id' as entry
    from public.vendor_dataset_events e where e.product_id=target and e.vendor_id=owner_id
    order by e.id desc limit 100
  ) events),'[]'::jsonb);
end
$$;

create function public.admin_vendor_dataset_detail(target uuid)
returns jsonb language plpgsql stable security definer set search_path = '' as $$
declare result jsonb;
begin
  result:=public.admin_vendor_product_detail(target);
  return result||jsonb_build_object(
    'media_state',(select public.vendor_dataset_image_summary(p.id,p.primary_image_path)->>'state' from public.vendor_products p where p.id=target),
    'parent_category',(select parent.name from public.vendor_products p join public.categories c on c.id=p.category_id
      join public.categories parent on parent.id=c.parent_id where p.id=target),
    'history',coalesce((select jsonb_agg(event order by entry_time desc,entry_id desc) from (
      select to_jsonb(e)-'snapshot' as event,e.occurred_at as entry_time,e.id as entry_id
      from public.vendor_dataset_events e where e.product_id=target
      union all
      select jsonb_build_object('id',-a.id,'event',substring(a.action from 16),'actor_id',a.actor_id,
        'occurred_at',a.created_at,'note',a.new_data->>'note','from_status',a.old_data->>'status','to_status',a.new_data->>'status',
        'correction_topics','[]'::jsonb),a.created_at,-a.id
      from public.audit_logs a where a.table_name='vendor_products' and a.record_id=target::text
        and a.action in ('vendor.product_start','vendor.product_corrections','vendor.product_approve','vendor.product_reject',
          'vendor.product_deactivate','vendor.product_archive') and not coalesce(a.new_data ? 'dataset_event_id',false)
      order by entry_time desc,entry_id desc limit 100
    ) events),'[]'::jsonb)
  );
end
$$;

create function public.apply_vendor_dataset_review(
  target uuid, operation text, note text, price_paise integer, topics text[], expected_updated_at timestamptz
)
returns void language plpgsql security definer set search_path = ''
as $$
declare
  submission public.vendor_products;
  owner_id uuid;
  account_status text;
  next_status text;
  event_id bigint;
begin
  perform public.require_vendor_admin();
  select vendor_id into strict owner_id from public.vendor_products where id=target;
  perform public.require_vendor_admin(owner_id);
  select status into strict account_status from public.vendors where id=owner_id for update;
  select * into strict submission from public.vendor_products where id=target and vendor_id=owner_id for update;
  if expected_updated_at is not null and expected_updated_at is distinct from submission.updated_at then
    raise exception 'The dataset changed. Refresh it before reviewing.' using errcode='40001';
  end if;
  if topics is null or cardinality(topics)>4 or not topics <@ array['images','specifications','price','variants']::text[]
    or (operation<>'corrections' and cardinality(topics)>0) then
    raise exception 'Invalid correction topics' using errcode='22023';
  end if;
  note := nullif(btrim(note),'');
  if length(note)>2000 or (operation<>'start' and note is null) then
    raise exception 'Enter review remarks of up to 2,000 characters' using errcode='22023';
  end if;
  if operation='start' and submission.approval_status='submitted' then
    next_status := 'under_review';
  elsif operation in ('corrections','reject') and submission.approval_status in ('submitted','under_review') then
    next_status := case when operation='corrections' then 'draft' else 'rejected' end;
  elsif operation='approve' and submission.approval_status='under_review' then
    if account_status<>'approved' or not exists (
      select from public.vendor_categories vc join public.categories c on c.id=vc.category_id
      where vc.vendor_id=owner_id and vc.category_id=submission.category_id and vc.approved_at is not null and c.is_active
    ) then raise exception 'Seller and category permission must be approved'; end if;
    if coalesce(price_paise,1)<=0 or nullif(btrim(submission.name),'') is null
      or nullif(btrim(submission.sku),'') is null or coalesce(submission.vendor_price,0)<=0 then
      raise exception 'Product name, SKU and a positive vendor supply price are required';
    end if;
    if not exists (select from public.vendor_reviewable_media(target) where mimetype like 'image/%')
      or exists (select from public.vendor_product_media m where m.product_id=target and not exists (
        select from public.vendor_reviewable_media(target) a where a.id=m.id
      )) then raise exception 'Reviewable media in private storage is required'; end if;
    if exists (
      select from public.category_attributes a
      join public.categories c on c.id=submission.category_id where a.category_id in (c.id,c.parent_id)
        and a.is_active and a.is_required and (
          (not a.is_variant_attribute and not exists (
            select from public.vendor_product_attributes pa where pa.product_id=target and pa.attribute_id=a.id
              and pa.value not in ('null','""','[]','{}')
          )) or (a.is_variant_attribute and (
            not exists (select from public.vendor_product_variants vp where vp.product_id=target and vp.is_active)
            or exists (select from public.vendor_product_variants vp where vp.product_id=target and vp.is_active
              and coalesce(vp.attribute_values->a.attribute_key,'null') in ('null','""','[]','{}'))
          ))
        )
    ) then raise exception 'Complete all required product and variant specifications'; end if;
    next_status := 'approved';
  elsif operation='archive' and submission.approval_status in ('approved','inactive','rejected') then
    next_status := 'archived';
  elsif operation='deactivate' and submission.approval_status='approved' then
    next_status := 'inactive';
  else raise exception 'This product review action is unavailable for the current status'; end if;

  update public.vendor_products p set approval_status=next_status,approval_notes=note,updated_at=clock_timestamp(),
    approved_by=case when operation='approve' then auth.uid() else p.approved_by end,
    approved_at=case when operation='approve' then now() else p.approved_at end,
    marketplace_price_paise=case when operation='approve' and price_paise is not null then price_paise else p.marketplace_price_paise end
  where p.id=target;
  insert into public.vendor_dataset_events(product_id,vendor_id,event,from_status,to_status,note,correction_topics,actor_id,snapshot)
    values(target,owner_id,operation,submission.approval_status,next_status,note,topics,auth.uid(),
      case when operation in ('start','approve') then public.vendor_dataset_snapshot(target) end)
    returning id into event_id;
  insert into public.vendor_notifications(vendor_id,title,body,destination)
    values(owner_id,case when operation='corrections' then 'Product dataset corrections requested' else 'Product dataset review update' end,
      submission.name || ' · ' || replace(next_status,'_',' ') ||
      case when cardinality(topics)>0 then chr(10)||'Review: '||array_to_string(topics,', ') else '' end ||
      coalesce(chr(10)||note,''),'/products/'||target);
  insert into public.audit_logs(actor_id,action,table_name,record_id,old_data,new_data)
    values(auth.uid(),'vendor.product_'||operation,'vendor_products',target::text,
      jsonb_build_object('status',submission.approval_status,'marketplace_price_paise',submission.marketplace_price_paise),
      jsonb_build_object('vendor_id',owner_id,'status',next_status,'marketplace_price_paise',
        case when operation='approve' then coalesce(price_paise,submission.marketplace_price_paise) else submission.marketplace_price_paise end,
        'note',note,'correction_topics',topics,'dataset_event_id',event_id));
end
$$;

-- Existing callers keep the same RPC and may continue to pass a legacy price.
create or replace function public.admin_review_vendor_product(target uuid, operation text, note text, price_paise integer default null)
returns void language sql security definer set search_path = '' as $$
  select public.apply_vendor_dataset_review(target,operation,note,price_paise,'{}'::text[],null)
$$;

create function public.admin_review_vendor_dataset(
  target uuid, operation text, note text, correction_topics text[], expected_updated_at timestamptz
)
returns void language plpgsql security definer set search_path = '' as $$
begin
  perform public.require_vendor_admin();
  if expected_updated_at is null then
    raise exception 'Reload the dataset before reviewing' using errcode='22023';
  end if;
  if operation='corrections' and coalesce(cardinality(correction_topics),0)=0 then
    raise exception 'Select at least one correction topic' using errcode='22023';
  end if;
  perform public.apply_vendor_dataset_review(target,operation,note,null,correction_topics,expected_updated_at);
end
$$;

revoke all on function public.vendor_dataset_image_summary(uuid,text),public.vendor_dataset_snapshot(uuid),
  public.record_vendor_dataset_submission(),public.apply_vendor_dataset_review(uuid,text,text,integer,text[],timestamptz)
  from public,anon,authenticated;
revoke all on function public.admin_vendor_dataset_list(text,uuid,uuid,text,text,text,integer),
  public.admin_vendor_dataset_gallery(uuid),public.admin_vendor_dataset_media_locations(uuid[]),
  public.admin_vendor_dataset_detail(uuid),public.vendor_dataset_history(uuid),
  public.admin_review_vendor_dataset(uuid,text,text,text[],timestamptz) from public,anon,authenticated;
grant execute on function public.admin_vendor_dataset_list(text,uuid,uuid,text,text,text,integer),
  public.admin_vendor_dataset_gallery(uuid),public.admin_vendor_dataset_media_locations(uuid[]),
  public.admin_vendor_dataset_detail(uuid),public.vendor_dataset_history(uuid),
  public.admin_review_vendor_dataset(uuid,text,text,text[],timestamptz) to authenticated;

commit;
