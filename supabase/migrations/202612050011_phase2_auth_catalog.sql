insert into public.permissions(code,description) values
  ('inventory.manage','Manage stock levels and inventory transactions')
on conflict(code) do update set description=excluded.description;

insert into public.roles(code,name,description) values
  ('super_admin','Super Admin','Full platform and role administration'),
  ('admin','Admin','Full operational administration'),
  ('product_manager','Product Manager','Products, collections and catalogue content'),
  ('inventory_manager','Inventory Manager','Variant stock and inventory history'),
  ('customer_support','Customer Support','Customer messages, tickets and account support')
on conflict(code) do update set name=excluded.name,description=excluded.description;

insert into public.role_permissions(role_id,permission_id)
select r.id,p.id from public.roles r cross join public.permissions p where r.code in ('super_admin','admin')
on conflict do nothing;
insert into public.role_permissions(role_id,permission_id)
select r.id,p.id from public.roles r join public.permissions p on
  (r.code='product_manager' and p.code in ('catalog.manage','content.manage')) or
  (r.code='inventory_manager' and p.code='inventory.manage') or
  (r.code='customer_support' and p.code='support.manage')
on conflict do nothing;

create or replace function public.is_administrator()
returns boolean language sql stable security definer set search_path='' as $$
  select exists(select 1 from public.user_roles ur join public.roles r on r.id=ur.role_id
    where ur.user_id=(select auth.uid()) and r.code::text in ('super_admin','admin','administrator'));
$$;

create or replace function public.get_my_roles()
returns text[] language sql stable security definer set search_path='' as $$
  select coalesce(array_agg(r.code::text order by r.code::text),'{}') from public.user_roles ur
  join public.roles r on r.id=ur.role_id where ur.user_id=(select auth.uid());
$$;
revoke all on function public.get_my_roles() from public;
grant execute on function public.get_my_roles() to authenticated;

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
    min(v.original_price_paise) filter(where v.original_price_paise is not null) original_price
  from public.products p join public.categories c on c.id=p.category_id
  left join public.fabrics f on f.id=p.fabric_id left join public.occasions o on o.id=p.occasion_id
  left join public.colours co on co.id=p.primary_colour_id
  join public.product_variants v on v.product_id=p.id and v.is_active
  where p.status='published' and p.published_at<=now() and c.is_active
    and (p_slug is null or p.slug=p_slug) and (p_ids is null or p.id=any(p_ids))
    and (p_category is null or c.slug=p_category)
    and (p_fabric is null or lower(f.name)=lower(p_fabric))
    and (p_occasion is null or lower(o.name)=lower(p_occasion))
    and (p_colour is null or lower(co.name)=lower(p_colour))
    and (p_subcategory is null or lower(p.metadata->>'subcategory')=lower(p_subcategory))
    and (not p_new_only or p.is_new) and (not p_bestsellers_only or p.is_bestseller)
    and (p_query is null or trim(p_query)='' or concat_ws(' ',p.name,p.description,p.external_id,f.name,o.name,co.name,p.metadata->>'subcategory') ilike '%'||trim(p_query)||'%')
    and (p_collection is null or exists(select 1 from public.collection_products cp join public.collections cl on cl.id=cp.collection_id where cp.product_id=p.id and cl.status='published' and lower(cl.name)=lower(p_collection)))
  group by p.id,c.name,c.slug,f.name,o.name,co.name,co.hex_code
  having p_max_price_paise is null or min(v.selling_price_paise)<=p_max_price_paise
), ordered as (
  select *, row_number() over(order by
    case when p_sort='low' then min_price end asc,
    case when p_sort='high' then min_price end desc,
    case when p_sort='new' then published_at end desc,
    is_featured desc,is_bestseller desc,published_at desc,id) ord
  from candidates
), paged as (
  select * from ordered order by ord offset (greatest(p_page,1)-1)*least(greatest(p_page_size,1),60) limit least(greatest(p_page_size,1),60)
)
select jsonb_build_object(
  'total',(select count(*) from candidates),
  'page',greatest(p_page,1),'pageSize',least(greatest(p_page_size,1),60),
  'items',coalesce((select jsonb_agg(jsonb_build_object(
    'id',p.id,'externalId',p.external_id,'slug',p.slug,'name',p.name,'category',p.category_name,
    'subcategory',coalesce(p.metadata->>'subcategory',''),'fabric',coalesce(p.fabric_name,''),'occasion',coalesce(p.occasion_name,''),
    'colour',coalesce(p.colour_name,''),'description',p.description,'care',coalesce(p.care_instructions,''),
    'price',p.min_price,'originalPrice',p.original_price,'isNew',p.is_new,'isBestseller',p.is_bestseller,
    'collection',coalesce((select cl.name from public.collection_products cp join public.collections cl on cl.id=cp.collection_id where cp.product_id=p.id and cl.status='published' order by cp.sort_order limit 1),''),
    'images',coalesce((select jsonb_agg(jsonb_build_object('path',pi.storage_path,'alt',pi.alt_text) order by pi.sort_order) from public.product_images pi where pi.product_id=p.id),'[]'::jsonb),
    'variants',coalesce((select jsonb_agg(jsonb_build_object('id',v.id,'sku',v.sku,'title',v.title,'price',v.selling_price_paise,'originalPrice',v.original_price_paise,'size',s.code,'colour',vc.name,'colourHex',vc.hex_code,'available',coalesce(i.quantity_on_hand-i.quantity_reserved,0)>0) order by s.sort_order nulls first,v.sku)
      from public.product_variants v left join public.sizes s on s.id=v.size_id left join public.colours vc on vc.id=v.colour_id left join public.inventory i on i.variant_id=v.id where v.product_id=p.id and v.is_active),'[]'::jsonb),
    'matchingIds',coalesce((select jsonb_agg(mp.matching_product_id order by mp.sort_order) from public.matching_products mp join public.products m on m.id=mp.matching_product_id where mp.product_id=p.id and m.status='published'),'[]'::jsonb)
  ) order by p.ord) from paged p),'[]'::jsonb)
);
$$;
revoke all on function public.search_catalog(integer,integer,text,text,text,text,text,text,text,integer,boolean,boolean,text,text,uuid[]) from public;
grant execute on function public.search_catalog(integer,integer,text,text,text,text,text,text,text,integer,boolean,boolean,text,text,uuid[]) to anon,authenticated;
