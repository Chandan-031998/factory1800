begin;

create function public.core_category_path(target uuid)
returns table(id uuid,slug text,name text,is_active boolean)
language sql stable security definer set search_path='' as $$
  with recursive ancestors as (
    select c.id,c.parent_id,c.slug,c.name,c.is_active,array[c.id] visited
    from public.categories c where c.id=target
    union all
    select c.id,c.parent_id,c.slug,c.name,c.is_active,a.visited||c.id
    from ancestors a join public.categories c on c.id=a.parent_id where not c.id=any(a.visited)
  )
  select id,slug,name,is_active from ancestors
$$;

create function public.core_category_visible(target uuid) returns boolean
language sql stable security definer set search_path='' as $$
  select coalesce(bool_and(is_active),false) from public.core_category_path(target)
$$;

create function public.core_guard_category_parent() returns trigger
language plpgsql security definer set search_path='' as $$
begin
  perform pg_advisory_xact_lock(hashtextextended('storefront.categories.hierarchy',0));
  if new.parent_id is not null and (
    new.parent_id=new.id or exists(select 1 from public.core_category_path(new.parent_id) p where p.id=new.id)
  ) then raise exception 'Category cannot be its own ancestor'; end if;
  return new;
end
$$;
create trigger core_category_parent_guard before insert or update of parent_id on public.categories
  for each row execute function public.core_guard_category_parent();

revoke all on function public.core_category_path(uuid),public.core_category_visible(uuid),
  public.core_guard_category_parent() from public,anon,authenticated;
grant execute on function public.core_category_visible(uuid) to anon,authenticated;

create policy core_public_products_visible_category on public.products as restrictive for select to anon
  using (public.core_category_visible(category_id));
create policy core_products_visible_category on public.products as restrictive for select to authenticated
  using (public.core_category_visible(category_id) or public.is_administrator() or public.has_permission('catalog.manage'));

create or replace function public.catalog_product_routable(product uuid)
returns boolean language sql stable security definer set search_path='' as $$
  select exists(select 1 from public.products p where p.id=product and public.core_category_visible(p.category_id))
    and not exists (
      select 1 from public.catalog_vendor_assignments a join public.products p on p.id=a.product_id
      where a.product_id=product and a.ended_at is null and
        (a.confirmed_at is null or not public.catalog_vendor_eligible(a.vendor_id,p.category_id))
    )
$$;
create or replace function public.search_catalog(
  p_page integer default 1, p_page_size integer default 24, p_query text default null,
  p_category text default null, p_fabric text default null, p_occasion text default null,
  p_colour text default null, p_collection text default null, p_subcategory text default null,
  p_max_price_paise integer default null, p_new_only boolean default false, p_bestsellers_only boolean default false,
  p_sort text default 'recommended', p_slug text default null, p_ids uuid[] default null
) returns jsonb language sql stable security definer set search_path='' as $$
with candidates as (
  select p.*, c.name category_name, c.slug category_slug, f.name fabric_name, o.name occasion_name,
    co.name colour_name, co.hex_code colour_hex, min(v.selling_price_paise) min_price,
    min(v.original_price_paise) filter(where v.original_price_paise is not null) original_price,
    (select min(cp.sort_order) from public.collection_products cp join public.collections cl on cl.id=cp.collection_id
     where p_collection is not null and cp.product_id=p.id and cl.status='published'
       and (cl.starts_at is null or cl.starts_at<=now()) and (cl.ends_at is null or cl.ends_at>now())
       and lower(p_collection) in (lower(cl.name),lower(cl.slug))) collection_position
  from public.products p join public.categories c on c.id=p.category_id
  left join public.fabrics f on f.id=p.fabric_id left join public.occasions o on o.id=p.occasion_id
  left join public.colours co on co.id=p.primary_colour_id
  join public.product_variants v on v.product_id=p.id and v.is_active
  where p.status='published' and p.published_at<=now() and public.core_category_visible(c.id)
    and (p_slug is null or p.slug=p_slug) and (p_ids is null or p.id=any(p_ids))
    and (p_category is null or exists(select 1 from public.core_category_path(c.id) a where a.slug=p_category))
    and (p_fabric is null or lower(f.name)=lower(p_fabric))
    and (p_occasion is null or lower(o.name)=lower(p_occasion))
    and (p_colour is null or lower(co.name)=lower(p_colour))
    and (p_subcategory is null or lower(p.metadata->>'subcategory')=lower(p_subcategory) or
      (c.parent_id is not null and lower(p_subcategory) in (lower(c.name),lower(c.slug))))
    and (not p_new_only or p.is_new) and (not p_bestsellers_only or p.is_bestseller)
    and (p_query is null or trim(p_query)='' or concat_ws(' ',p.name,p.description,p.external_id,f.name,o.name,co.name,p.metadata->>'subcategory') ilike '%'||trim(p_query)||'%')
    and (p_collection is null or exists(select 1 from public.collection_products cp join public.collections cl on cl.id=cp.collection_id where cp.product_id=p.id and cl.status='published' and (cl.starts_at is null or cl.starts_at<=now()) and (cl.ends_at is null or cl.ends_at>now()) and lower(p_collection) in (lower(cl.name),lower(cl.slug))))
  group by p.id,c.name,c.slug,f.name,o.name,co.name,co.hex_code
  having p_max_price_paise is null or min(v.selling_price_paise)<=p_max_price_paise
), ordered as (
  select *, row_number() over(order by
    case when p_sort='low' then min_price end asc,
    case when p_sort='high' then min_price end desc,
    case when p_sort='new' then published_at end desc,
    case when p_sort='recommended' then collection_position end,
    is_featured desc,is_bestseller desc,published_at desc,id) ord
  from candidates
), paged as (
  select *,public.catalog_product_routable(id) as routable from ordered order by ord offset (greatest(p_page,1)-1)*least(greatest(p_page_size,1),60) limit least(greatest(p_page_size,1),60)
)
select jsonb_build_object(
  'total',(select count(*) from candidates),
  'page',greatest(p_page,1),'pageSize',least(greatest(p_page_size,1),60),
  'items',coalesce((select jsonb_agg(jsonb_build_object(
    'id',p.id,'externalId',p.external_id,'slug',p.slug,'name',p.name,'category',coalesce((select a.name from public.core_category_path(p.category_id) a join public.categories ac on ac.id=a.id where ac.parent_id is null),p.category_name),
    'subcategory',coalesce(nullif(p.metadata->>'subcategory',''),(select c.name from public.categories c where c.id=p.category_id and c.parent_id is not null),''),'fabric',coalesce(p.fabric_name,''),'occasion',coalesce(p.occasion_name,''),
    'colour',coalesce(p.colour_name,''),'description',p.description,'care',coalesce(p.care_instructions,''),
    'price',p.min_price,'originalPrice',(select v.original_price_paise from public.product_variants v
      where v.product_id=p.id and v.is_active order by v.selling_price_paise,v.sku limit 1),'isNew',p.is_new,'isBestseller',p.is_bestseller,
    'collection',coalesce((select cl.name from public.collection_products cp join public.collections cl on cl.id=cp.collection_id where cp.product_id=p.id and cl.status='published' and (cl.starts_at is null or cl.starts_at<=now()) and (cl.ends_at is null or cl.ends_at>now()) order by cp.sort_order limit 1),''),
    'images',coalesce((select jsonb_agg(jsonb_build_object('path',pi.storage_path,'alt',pi.alt_text,'variantId',pi.variant_id) order by pi.is_primary desc,pi.sort_order,pi.id) from public.product_images pi where pi.product_id=p.id),'[]'::jsonb),
    'variants',coalesce((select jsonb_agg(jsonb_build_object('id',v.id,'sku',v.sku,'title',v.title,'price',v.selling_price_paise,'originalPrice',v.original_price_paise,'size',s.code,'colour',vc.name,'colourHex',vc.hex_code,'available',p.routable and coalesce(i.quantity_on_hand-i.quantity_reserved,0)>0) order by s.sort_order nulls first,v.sku)
      from public.product_variants v left join public.sizes s on s.id=v.size_id left join public.colours vc on vc.id=v.colour_id left join public.inventory i on i.variant_id=v.id where v.product_id=p.id and v.is_active),'[]'::jsonb),
    'matchingIds',coalesce((select jsonb_agg(mp.matching_product_id order by mp.sort_order) from public.matching_products mp join public.products m on m.id=mp.matching_product_id where mp.product_id=p.id and m.status='published'),'[]'::jsonb)
  ) order by p.ord) from paged p),'[]'::jsonb)
);
$$;

commit;
