insert into public.website_settings(key,value,is_public,description)
values('storefront_seo','{"pages":{},"redirects":{}}',true,'Public storefront SEO settings')
on conflict(key) do nothing;

create policy storefront_seo_insert_guard on public.website_settings as restrictive for insert to authenticated
with check (key <> 'storefront_seo');
create policy storefront_seo_update_guard on public.website_settings as restrictive for update to authenticated
using (key <> 'storefront_seo') with check (key <> 'storefront_seo');
create policy storefront_seo_delete_guard on public.website_settings as restrictive for delete to authenticated
using (key <> 'storefront_seo');

create function public.save_storefront_seo(payload jsonb, expected_updated_at timestamptz)
returns void language plpgsql security definer set search_path=''
as $$
declare
  previous public.website_settings;
  entry record;
  field record;
  item text;
  route_pattern constant text := '^/[a-z0-9-]+(/[a-z0-9-]+)*$';
  media_pattern constant text := '^(/[a-zA-Z0-9/_-]+|https://[a-zA-Z0-9-]+\.supabase\.co/storage/v1/object/public/[a-zA-Z0-9/%_-]+)\.(png|jpg|jpeg|webp|avif)$';
begin
  if not public.can_manage_business() then raise exception 'SEO settings require administrator verification' using errcode='42501'; end if;
  if jsonb_typeof(payload) is distinct from 'object' or length(payload::text)>100000
    or (payload - array['pages','redirects','socialImage','favicon']) <> '{}'::jsonb
    or jsonb_typeof(payload->'pages') is distinct from 'object'
    or jsonb_typeof(payload->'redirects') is distinct from 'object' then
    raise exception 'Invalid storefront SEO settings';
  end if;
  foreach item in array array['socialImage','favicon'] loop
    if payload ? item and (jsonb_typeof(payload->item) <> 'string' or payload->>item !~ media_pattern
      or (item='favicon' and payload->>item !~ '\.png$')) then raise exception 'Enter a supported public image URL'; end if;
  end loop;
  for entry in select * from jsonb_each(payload->'pages') loop
    if (entry.key<>'/' and entry.key !~ route_pattern) or entry.key ~ '^/(admin|seller|vendor|account|auth)(/|$)'
      or entry.key ~ '^/products/' or jsonb_typeof(entry.value)<>'object' then
      raise exception 'Use a public storefront page or category path';
    end if;
    for field in select * from jsonb_each(entry.value) loop
      if field.key not in ('title','description','image','noindex')
        or (field.key='noindex' and jsonb_typeof(field.value)<>'boolean')
        or (field.key<>'noindex' and jsonb_typeof(field.value)<>'string')
        or (field.key='title' and length(field.value#>>'{}')>160)
        or (field.key='description' and length(field.value#>>'{}')>350)
        or (field.key='image' and field.value#>>'{}' !~ media_pattern) then
        raise exception 'Invalid page SEO field';
      end if;
    end loop;
  end loop;
  for entry in select * from jsonb_each(payload->'redirects') loop
    if entry.key !~ route_pattern or entry.key ~ '^/(admin|seller|vendor|account|auth)(/|$)'
      or jsonb_typeof(entry.value)<>'string' or (entry.value#>>'{}'<>'/' and entry.value#>>'{}' !~ route_pattern)
      or payload->'redirects' ? (entry.value#>>'{}')
      or entry.value#>>'{}' ~ '^/(admin|seller|vendor|account|auth)(/|$)' then
      raise exception 'Use an internal redirect without a chain or cycle';
    end if;
  end loop;
  select * into strict previous from public.website_settings where key='storefront_seo' for update;
  if previous.updated_at is distinct from expected_updated_at then
    raise exception 'SEO settings changed. Reload before saving.' using errcode='40001';
  end if;
  if previous.value is distinct from payload then
    update public.website_settings set value=payload,updated_by=auth.uid() where key='storefront_seo';
  end if;
end;
$$;
revoke all on function public.save_storefront_seo(jsonb,timestamptz) from public,anon;
grant execute on function public.save_storefront_seo(jsonb,timestamptz) to authenticated;

-- Expose public product modification dates without revealing warehouse quantities.
create function public.catalog_seo_modified(product_ids uuid[])
returns jsonb language sql stable security definer set search_path=''
as $$
  select coalesce(jsonb_object_agg(p.id,greatest(p.updated_at,(
    select max(greatest(v.updated_at,i.updated_at)) from public.product_variants v
    left join public.inventory i on i.variant_id=v.id
    where v.product_id=p.id
  ),(
    select max(m.created_at) from public.product_images m where m.product_id=p.id
  ))),'{}'::jsonb)
  from public.products p join public.categories c on c.id=p.category_id
  where cardinality(product_ids)<=60 and p.id=any(product_ids)
    and p.status='published' and p.published_at<=now() and c.is_active;
$$;
revoke all on function public.catalog_seo_modified(uuid[]) from public;
grant execute on function public.catalog_seo_modified(uuid[]) to anon,authenticated;
