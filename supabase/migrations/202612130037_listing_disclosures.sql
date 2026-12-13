create table public.catalog_price_history (
  id bigint generated always as identity primary key,
  variant_id uuid not null references public.product_variants(id) on delete cascade,
  price_paise integer not null check (price_paise >= 0),
  recorded_at timestamptz not null default clock_timestamp()
);
create index catalog_price_history_variant on public.catalog_price_history(variant_id, recorded_at desc, id desc);
alter table public.catalog_price_history enable row level security;
revoke all on public.catalog_price_history from anon,authenticated;

insert into public.catalog_price_history(variant_id,price_paise)
select v.id,v.selling_price_paise from public.product_variants v join public.products p on p.id=v.product_id
where v.is_active and p.status='published' and p.published_at<=now();

create function public.capture_catalog_price(variant uuid, amount integer)
returns void language sql security definer set search_path = ''
as $$
  insert into public.catalog_price_history(variant_id,price_paise)
  select variant,amount
  where amount is distinct from (select price_paise from public.catalog_price_history
    where variant_id=variant order by recorded_at desc,id desc limit 1);
$$;

create function public.track_catalog_variant_price()
returns trigger language plpgsql security definer set search_path = ''
as $$
begin
  if new.is_active and exists (select 1 from public.products
    where id=new.product_id and status='published' and published_at<=now()) then
    perform public.capture_catalog_price(new.id,new.selling_price_paise);
  end if;
  return new;
end;
$$;

create function public.track_catalog_publish_price()
returns trigger language plpgsql security definer set search_path = ''
as $$
begin
  if new.status='published' and new.published_at<=now() then
    perform public.capture_catalog_price(v.id,v.selling_price_paise)
    from public.product_variants v where v.product_id=new.id and v.is_active;
  end if;
  return new;
end;
$$;
create trigger track_catalog_variant_price after insert or update of selling_price_paise,is_active on public.product_variants
for each row execute function public.track_catalog_variant_price();
create trigger track_catalog_publish_price after update of status,published_at on public.products
for each row execute function public.track_catalog_publish_price();

create function public.catalog_listing_disclosures(product_ids uuid[])
returns jsonb language sql stable security definer set search_path = ''
as $$
  select coalesce(jsonb_object_agg(p.id,jsonb_strip_nulls(jsonb_build_object(
    'sponsored',p.metadata->'sponsored_listing'='true'::jsonb,
    'countryOfOrigin',nullif(btrim(p.metadata->>'country_of_origin'),''),
    'importerName',nullif(btrim(p.metadata->>'importer_name'),''),
    'importerDetails',nullif(btrim(p.metadata->>'importer_details'),''),
    'priorPrices',coalesce((
      select jsonb_object_agg(v.id,prior.price)
      from public.product_variants v
      cross join lateral (
        select h.price_paise,h.recorded_at,h.id from public.catalog_price_history h
        where h.variant_id=v.id order by h.recorded_at desc,h.id desc limit 1
      ) sale
      cross join lateral (
        select h.price_paise from public.catalog_price_history h where h.variant_id=v.id
          and h.recorded_at<=sale.recorded_at-interval '30 days'
        order by h.recorded_at desc,h.id desc limit 1
      ) opening
      cross join lateral (
        select least(opening.price_paise,min(h.price_paise)) price from public.catalog_price_history h
        where h.variant_id=v.id and h.recorded_at>sale.recorded_at-interval '30 days'
          and (h.recorded_at,h.id)<(sale.recorded_at,sale.id)
      ) prior
      where v.product_id=p.id and v.is_active
        and v.original_price_paise>v.selling_price_paise
        and sale.price_paise=v.selling_price_paise and prior.price>v.selling_price_paise
    ),'{}'::jsonb)
  ))),'{}'::jsonb)
  from public.products p
  where p.id=any(product_ids) and cardinality(product_ids)<=60 and p.status='published' and p.published_at<=now();
$$;
revoke all on function public.capture_catalog_price(uuid,integer),public.track_catalog_variant_price(),
  public.track_catalog_publish_price(),public.catalog_listing_disclosures(uuid[]) from public,anon,authenticated;
grant execute on function public.catalog_listing_disclosures(uuid[]) to anon,authenticated;
