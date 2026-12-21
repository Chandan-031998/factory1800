begin;

create function public.core_require_catalogue_editor() returns void
language plpgsql stable security definer set search_path='' as $$
begin
  if auth.uid() is null or coalesce(auth.jwt()->>'aal','')<>'aal2'
    or not (public.is_administrator() or public.has_permission('catalog.manage')) then
    raise exception 'Catalogue editing requires authorized MFA' using errcode='42501';
  end if;
end
$$;

create function public.core_validate_product_publication(entry public.products) returns void
language plpgsql stable security definer set search_path='' as $$
begin
  if length(btrim(regexp_replace(entry.description,'<[^>]*>','','g')))=0
    or not public.core_category_visible(entry.category_id)
    or not exists(select 1 from public.product_images where product_id=entry.id)
    or not exists(select 1 from public.product_variants where product_id=entry.id and is_active)
  then raise exception 'Publishing requires an active category, description, image and active variant'; end if;
  if exists(select 1 from public.product_variants v where v.product_id=entry.id and v.is_active and
    (v.selling_price_paise<=0 or btrim(v.sku)='' or not exists(select 1 from public.inventory i where i.variant_id=v.id)))
  then raise exception 'Every active variant needs a SKU, positive price and inventory record'; end if;
  if exists(
    select 1 from public.product_attributes a where a.is_required
      and (a.category_id is null or exists(select 1 from public.core_category_path(entry.category_id) p where p.id=a.category_id))
      and not exists(select 1 from public.product_attribute_values av where av.attribute_id=a.id and av.product_id=entry.id
        and av.value not in ('null'::jsonb,'""'::jsonb))
      and exists(select 1 from public.product_variants v where v.product_id=entry.id and v.is_active
        and not exists(select 1 from public.product_attribute_values av where av.attribute_id=a.id and av.variant_id=v.id
          and av.value not in ('null'::jsonb,'""'::jsonb)))
  ) then raise exception 'Required product attributes are missing'; end if;
end
$$;

create function public.core_guard_sku() returns trigger
language plpgsql security definer set search_path='' as $$
declare normalized text:=upper(btrim(new.sku));
begin
  if tg_op='UPDATE' and new.sku=old.sku then return new; end if;
  if normalized='' then raise exception 'SKU is required'; end if;
  perform pg_advisory_xact_lock(hashtextextended('catalogue.sku:'||normalized,0));
  if exists(select 1 from public.product_variants where upper(btrim(sku))=normalized and id<>new.id) then
    raise exception 'SKU already exists' using errcode='23505';
  end if;
  return new;
end
$$;
create trigger core_variant_sku_guard before insert or update of sku on public.product_variants
  for each row execute function public.core_guard_sku();
create index core_variant_sku_search on public.product_variants(upper(btrim(sku)));
revoke all on function public.core_guard_sku() from public,anon,authenticated;

create function public.core_guard_browser_publication() returns trigger
language plpgsql set search_path='' as $$
begin
  if current_user='authenticated' and (new.status='published' or tg_op='UPDATE' and new.status is distinct from old.status)
    and (tg_op='INSERT' or new.status is distinct from old.status or new.published_at is distinct from old.published_at)
  then raise exception 'Use the catalogue publication operation'; end if;
  return new;
end
$$;
create trigger core_browser_publication_guard before insert or update of status,published_at on public.products
  for each row execute function public.core_guard_browser_publication();

create function public.set_catalogue_product_status(targets uuid[],next_status public.product_status) returns void
language plpgsql security definer set search_path='' as $$
declare entry public.products;
begin
  perform public.core_require_catalogue_editor();
  if next_status is null or coalesce(cardinality(targets),0) not between 1 and 500 then raise exception 'Select eligible products'; end if;
  for entry in select * from public.products where id=any(targets) order by id for update loop
    if next_status='published' then perform public.core_validate_product_publication(entry); end if;
  end loop;
  if (select count(*) from public.products where id=any(targets))<>(select count(distinct id) from unnest(targets) id)
  then raise exception 'Product unavailable'; end if;
  update public.products set status=next_status,
    published_at=case when next_status='published' then coalesce(published_at,now()) end,
    archived_at=case when next_status='archived' then coalesce(archived_at,now()) end where id=any(targets);
end
$$;

create or replace function public.archive_product(target_product_id uuid) returns void
language sql security definer set search_path='' as $$
  select public.set_catalogue_product_status(array[target_product_id],'archived')
$$;

create or replace function public.adjust_inventory(p_variant_id uuid,p_delta integer,p_reason text,p_type text default 'adjustment')
returns public.inventory language plpgsql security definer set search_path='' as $$
declare current_row public.inventory%rowtype; next_qty integer;
begin
  if auth.uid() is null or coalesce(auth.jwt()->>'aal','')<>'aal2' then
    raise exception 'Inventory adjustment requires authorized MFA' using errcode='42501';
  end if;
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

create function public.save_catalogue_product(target uuid,body jsonb) returns uuid
language plpgsql security definer set search_path='' as $$
declare
  entry public.products;
  desired public.products;
  original public.products;
  variant public.product_variants;
  stock public.inventory;
  raw jsonb;
  seen uuid[]:='{}';
  saved_variant_id uuid;
  quantity integer;
  threshold integer;
  expected integer;
  path text;
  image_id uuid;
  image_variant uuid;
  managed boolean;
  previous_version timestamptz;
begin
  perform public.core_require_catalogue_editor();
  if target is null or jsonb_typeof(body) is distinct from 'object' or octet_length(body::text)>400000
    or jsonb_typeof(body->'product') is distinct from 'object'
    or jsonb_typeof(body->'variants') is distinct from 'array'
    or jsonb_typeof(body->'collections') is distinct from 'array'
    or jsonb_typeof(body->'matches') is distinct from 'array'
    or jsonb_typeof(body->'images') is distinct from 'array'
  then raise exception 'Invalid product payload'; end if;
  desired:=jsonb_populate_record(null::public.products,body->'product');
  previous_version:=(body->>'version')::timestamptz;
  if coalesce(length(btrim(desired.name)),0)=0 or coalesce(desired.slug,'') !~ '^[a-z0-9]+(-[a-z0-9]+)*$'
    or desired.category_id is null or desired.status is null then raise exception 'Product name, slug, category and status are required'; end if;
  select * into original from public.products where id=target for update;
  if found then
    if original.updated_at is distinct from previous_version then raise exception 'Product changed since it was opened. Reload before saving.' using errcode='PT409'; end if;
    update public.products set category_id=desired.category_id, fabric_id=desired.fabric_id, occasion_id=desired.occasion_id,
      primary_colour_id=desired.primary_colour_id,name=btrim(desired.name),slug=desired.slug,description=coalesce(desired.description,''),
      care_instructions=desired.care_instructions,external_id=desired.external_id,seo_title=desired.seo_title,
      seo_description=desired.seo_description,is_featured=coalesce(desired.is_featured,false),is_new=coalesce(desired.is_new,false),
      is_bestseller=coalesce(desired.is_bestseller,false),metadata=coalesce(desired.metadata,'{}') where id=target;
  elsif previous_version is not null then raise exception 'Product unavailable';
  else
    insert into public.products(id,category_id,fabric_id,occasion_id,primary_colour_id,name,slug,description,care_instructions,
      external_id,seo_title,seo_description,is_featured,is_new,is_bestseller,metadata)
    values(target,desired.category_id,desired.fabric_id,desired.occasion_id,desired.primary_colour_id,btrim(desired.name),desired.slug,
      coalesce(desired.description,''),desired.care_instructions,desired.external_id,desired.seo_title,desired.seo_description,
      coalesce(desired.is_featured,false),coalesce(desired.is_new,false),coalesce(desired.is_bestseller,false),coalesce(desired.metadata,'{}'));
  end if;
  -- Product lock serializes variant changes with checkout and managed stock assignment.
  perform 1 from public.inventory i join public.product_variants v on v.id=i.variant_id
    where v.product_id=target order by i.variant_id for update of i;
  for raw in select * from jsonb_array_elements(body->'variants') loop
    variant:=jsonb_populate_record(null::public.product_variants,raw);
    quantity:=(raw->>'quantity_on_hand')::integer;
    threshold:=(raw->>'reorder_level')::integer;
    expected:=(raw->>'expected_quantity')::integer;
    if length(coalesce(btrim(variant.sku),'')) not between 1 and 150 or variant.selling_price_paise is null
      or variant.selling_price_paise<0 or quantity is null or quantity<0 or threshold is null or threshold<0
    then raise exception 'Invalid SKU, variant price or stock quantity'; end if;
    if variant.id is null then
      insert into public.product_variants(product_id,sku,title,colour_id,size_id,selling_price_paise,original_price_paise,
        weight_grams,attributes,is_active)
      values(target,btrim(variant.sku),variant.title,variant.colour_id,variant.size_id,variant.selling_price_paise,
        variant.original_price_paise,variant.weight_grams,coalesce(variant.attributes,'{}'),coalesce(variant.is_active,true))
      returning id into saved_variant_id;
    else
      update public.product_variants set sku=btrim(variant.sku),title=variant.title,colour_id=variant.colour_id,
        size_id=variant.size_id,selling_price_paise=variant.selling_price_paise,original_price_paise=variant.original_price_paise,
        weight_grams=variant.weight_grams,attributes=coalesce(variant.attributes,'{}'),is_active=coalesce(variant.is_active,true)
        where id=variant.id and product_id=target returning id into saved_variant_id;
      if not found then raise exception 'Variant unavailable'; end if;
    end if;
    if saved_variant_id=any(seen) then raise exception 'Duplicate variant'; end if;
    seen:=array_append(seen,saved_variant_id);
    managed:=public.catalog_vendor_manages_stock(saved_variant_id);
    insert into public.inventory(variant_id,quantity_on_hand,quantity_reserved,reorder_level)
      values(saved_variant_id,0,0,threshold) on conflict on constraint inventory_pkey do update set reorder_level=excluded.reorder_level returning * into stock;
    if not managed and (expected is distinct from quantity or variant.id is null) and stock.quantity_on_hand<>quantity then
      if variant.id is not null and expected is distinct from stock.quantity_on_hand then
        raise exception 'Stock changed since the editor loaded. Refresh before adjusting.' using errcode='PT409';
      end if;
      perform public.adjust_inventory(saved_variant_id,quantity-stock.quantity_on_hand,'Product editor stock adjustment','adjustment');
    end if;
  end loop;
  update public.product_variants set is_active=false where product_id=target and is_active and not id=any(seen);

  delete from public.collection_products where product_id=target and not exists(
    select 1 from jsonb_array_elements_text(body->'collections') j where j::uuid=collection_id);
  insert into public.collection_products(collection_id,product_id,sort_order)
    select j.value::uuid,target,coalesce((select max(sort_order)+1 from public.collection_products where collection_id=j.value::uuid),0)
    from jsonb_array_elements_text(body->'collections') j on conflict(collection_id,product_id) do nothing;
  delete from public.matching_products where product_id=target;
  insert into public.matching_products(product_id,matching_product_id,sort_order)
    select target,j.value::uuid,j.ordinality-1 from jsonb_array_elements_text(body->'matches') with ordinality j where j.value::uuid<>target;

  for raw in select * from jsonb_array_elements(body->'images') loop
    image_id:=(raw->>'id')::uuid;
    path:=raw->>'storage_path';
    image_variant:=(raw->>'variant_id')::uuid;
    if image_variant is not null and not exists(select 1 from public.product_variants where id=image_variant and product_id=target)
    then raise exception 'Image variant unavailable'; end if;
    if image_id is null then
      if coalesce(path,'') !~ ('^'||target::text||'/[a-f0-9-]{36}\.(jpg|png|webp|avif)$')
        or not exists(select 1 from storage.objects where bucket_id='product-images' and name=path
          and metadata->>'mimetype' in ('image/jpeg','image/png','image/webp','image/avif')
          and (metadata->>'size')::bigint between 1 and 10485760)
      then raise exception 'Staged product image unavailable'; end if;
      insert into public.product_images(product_id,storage_path,alt_text,sort_order,variant_id)
        values(target,path,coalesce(raw->>'alt_text',''),(raw->>'sort_order')::integer,image_variant);
    else
      update public.product_images set alt_text=coalesce(raw->>'alt_text',''),sort_order=(raw->>'sort_order')::integer,
        variant_id=image_variant,is_primary=is_primary and image_variant is null where id=image_id and product_id=target;
      if not found then raise exception 'Image unavailable'; end if;
    end if;
  end loop;
  if not exists(select 1 from public.product_images where product_id=target and is_primary and variant_id is null) then
    update public.product_images set is_primary=true where id=(
      select id from public.product_images where product_id=target and variant_id is null order by sort_order,id limit 1);
  end if;

  select * into entry from public.products where id=target;
  if desired.status='published' then perform public.core_validate_product_publication(entry); end if;
  update public.products set status=desired.status,
    published_at=case when desired.status='published' then coalesce(original.published_at,now()) end,
    archived_at=case when desired.status='archived' then coalesce(original.archived_at,now()) end where id=target;
  return target;
end
$$;

create function public.set_catalogue_primary_image(target uuid,image uuid) returns void
language plpgsql security definer set search_path='' as $$
begin
  perform public.core_require_catalogue_editor();
  perform 1 from public.products where id=target for update;
  if not exists(select 1 from public.product_images where id=image and product_id=target and variant_id is null) then
    raise exception 'Choose a product-level image'; end if;
  update public.product_images set is_primary=false where product_id=target and is_primary and variant_id is null and id<>image;
  update public.product_images set is_primary=true where id=image;
end
$$;

create function public.manage_catalogue_image(target uuid,image uuid,replacement text default null) returns void
language plpgsql security definer set search_path='' as $$
declare
  entry public.product_images;
  product_status public.product_status;
begin
  perform public.core_require_catalogue_editor();
  select status into product_status from public.products where id=target for update;
  select * into entry from public.product_images where id=image and product_id=target for update;
  if not found then raise exception 'Image unavailable'; end if;
  if replacement is not null then
    if replacement !~ ('^'||target::text||'/[a-f0-9-]{36}\.(jpg|png|webp|avif)$')
      or not exists(select 1 from storage.objects where bucket_id='product-images' and name=replacement
        and metadata->>'mimetype' in ('image/jpeg','image/png','image/webp','image/avif')
        and (metadata->>'size')::bigint between 1 and 10485760)
    then raise exception 'Replacement image unavailable'; end if;
    update public.product_images set storage_path=replacement where id=image;
  else
    if product_status='published' and not exists(select 1 from public.product_images where product_id=target and id<>image)
    then raise exception 'A published product must retain at least one image'; end if;
    delete from public.product_images where id=image;
    if entry.is_primary and entry.variant_id is null then
      update public.product_images set is_primary=true where id=(
        select id from public.product_images where product_id=target and variant_id is null order by sort_order,id limit 1);
    end if;
  end if;
end
$$;
revoke all on function public.manage_catalogue_image(uuid,uuid,text) from public,anon,authenticated;
grant execute on function public.manage_catalogue_image(uuid,uuid,text) to authenticated;

create function public.duplicate_catalogue_product(source uuid) returns uuid
language plpgsql security definer set search_path='' as $$
declare
  entry public.products;
  copy_id uuid:=gen_random_uuid();
  suffix text:=left(replace(copy_id::text,'-',''),12);
  variant public.product_variants;
  copied_variant uuid;
begin
  perform public.core_require_catalogue_editor();
  select * into entry from public.products where id=source for share;
  if not found then raise exception 'Product unavailable'; end if;
  insert into public.products(id,category_id,fabric_id,occasion_id,primary_colour_id,name,slug,description,
    care_instructions,seo_title,seo_description,metadata)
  values(copy_id,entry.category_id,entry.fabric_id,entry.occasion_id,entry.primary_colour_id,entry.name||' Copy',
    entry.slug||'-copy-'||suffix,entry.description,entry.care_instructions,entry.seo_title,entry.seo_description,entry.metadata);
  insert into public.product_images(product_id,storage_path,alt_text,sort_order,is_primary)
    select copy_id,storage_path,alt_text,sort_order,is_primary from public.product_images where product_id=source and variant_id is null;
  for variant in select * from public.product_variants where product_id=source order by id loop
    insert into public.product_variants(product_id,sku,title,colour_id,size_id,selling_price_paise,original_price_paise,
      weight_grams,attributes,is_active)
    values(copy_id,left(variant.sku,130)||'-COPY-'||suffix,variant.title,variant.colour_id,variant.size_id,
      variant.selling_price_paise,variant.original_price_paise,variant.weight_grams,variant.attributes,variant.is_active)
    returning id into copied_variant;
    insert into public.inventory(variant_id,quantity_on_hand,quantity_reserved,reorder_level)
      select copied_variant,0,0,coalesce((select reorder_level from public.inventory where variant_id=variant.id),0);
    insert into public.product_images(product_id,variant_id,storage_path,alt_text,sort_order,is_primary)
      select copy_id,copied_variant,storage_path,alt_text,sort_order,is_primary from public.product_images
      where product_id=source and variant_id=variant.id on conflict(product_id,storage_path) do nothing;
  end loop;
  return copy_id;
end
$$;

create function public.core_product_storage_unreferenced(path text) returns boolean
language sql stable security definer set search_path='' as $$
  select not exists(select 1 from public.product_images where storage_path=path)
    and not exists(select 1 from public.order_items where product_snapshot->>'image_path'=path)
$$;

create policy core_product_storage_upload_mfa on storage.objects as restrictive for insert to authenticated
  with check (bucket_id<>'product-images' or (select auth.jwt()->>'aal')='aal2');
create policy core_product_storage_keep_referenced on storage.objects as restrictive for delete to authenticated
  using (bucket_id<>'product-images' or ((select auth.jwt()->>'aal')='aal2' and public.core_product_storage_unreferenced(name)));
create policy core_product_storage_immutable_upload on storage.objects as restrictive for update to authenticated
  using (bucket_id<>'product-images') with check (bucket_id<>'product-images');

revoke all on function public.duplicate_catalogue_product(uuid),public.core_product_storage_unreferenced(text)
  from public,anon,authenticated;
grant execute on function public.duplicate_catalogue_product(uuid),public.core_product_storage_unreferenced(text)
  to authenticated;

revoke all on function public.core_require_catalogue_editor(),public.core_validate_product_publication(public.products),
  public.core_guard_browser_publication(),public.set_catalogue_product_status(uuid[],public.product_status),
  public.save_catalogue_product(uuid,jsonb),public.set_catalogue_primary_image(uuid,uuid) from public,anon,authenticated;
grant execute on function public.set_catalogue_product_status(uuid[],public.product_status),
  public.save_catalogue_product(uuid,jsonb),public.set_catalogue_primary_image(uuid,uuid) to authenticated;
commit;
