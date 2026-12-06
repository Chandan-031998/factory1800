-- Product catalogue, flexible attributes and variant-level inventory.
create table public.categories (
  id uuid primary key default gen_random_uuid(),
  parent_id uuid references public.categories(id) on delete restrict,
  name text not null,
  slug text not null unique,
  description text,
  image_path text,
  sort_order integer not null default 0,
  is_active boolean not null default true,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);
create index categories_parent_id_idx on public.categories(parent_id);

create table public.fabrics (
  id uuid primary key default gen_random_uuid(), name text not null unique, slug text not null unique,
  description text, is_active boolean not null default true, created_at timestamptz not null default now(), updated_at timestamptz not null default now()
);
create table public.occasions (
  id uuid primary key default gen_random_uuid(), name text not null unique, slug text not null unique,
  is_active boolean not null default true, created_at timestamptz not null default now(), updated_at timestamptz not null default now()
);
create table public.colours (
  id uuid primary key default gen_random_uuid(), name text not null unique, slug text not null unique, hex_code text check (hex_code ~ '^#[0-9A-Fa-f]{6}$'),
  is_active boolean not null default true, created_at timestamptz not null default now(), updated_at timestamptz not null default now()
);
create table public.sizes (
  id uuid primary key default gen_random_uuid(), code text not null unique, name text not null, sort_order integer not null default 0,
  measurements jsonb not null default '{}'::jsonb, is_active boolean not null default true, created_at timestamptz not null default now(), updated_at timestamptz not null default now()
);
create table public.collections (
  id uuid primary key default gen_random_uuid(), name text not null, slug text not null unique, description text, image_path text,
  status public.product_status not null default 'draft', starts_at timestamptz, ends_at timestamptz,
  created_at timestamptz not null default now(), updated_at timestamptz not null default now(),
  check (ends_at is null or starts_at is null or ends_at > starts_at)
);

create table public.products (
  id uuid primary key default gen_random_uuid(),
  external_id text unique,
  category_id uuid not null references public.categories(id) on delete restrict,
  fabric_id uuid references public.fabrics(id) on delete set null,
  occasion_id uuid references public.occasions(id) on delete set null,
  primary_colour_id uuid references public.colours(id) on delete set null,
  name text not null,
  slug text not null unique,
  description text not null default '',
  care_instructions text,
  status public.product_status not null default 'draft',
  is_featured boolean not null default false,
  is_new boolean not null default false,
  is_bestseller boolean not null default false,
  seo_title text,
  seo_description text,
  metadata jsonb not null default '{}'::jsonb,
  published_at timestamptz,
  archived_at timestamptz,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  check ((status = 'archived') = (archived_at is not null))
);
create index products_category_id_idx on public.products(category_id);
create index products_status_published_at_idx on public.products(status, published_at desc);
create index products_fabric_id_idx on public.products(fabric_id);
create index products_occasion_id_idx on public.products(occasion_id);
create index products_search_idx on public.products using gin (to_tsvector('english', name || ' ' || description));

create table public.product_variants (
  id uuid primary key default gen_random_uuid(),
  product_id uuid not null references public.products(id) on delete restrict,
  colour_id uuid references public.colours(id) on delete restrict,
  size_id uuid references public.sizes(id) on delete restrict,
  sku text not null unique,
  barcode text unique,
  title text,
  selling_price_paise integer not null check (selling_price_paise >= 0),
  original_price_paise integer check (original_price_paise is null or original_price_paise >= selling_price_paise),
  weight_grams integer check (weight_grams is null or weight_grams >= 0),
  attributes jsonb not null default '{}'::jsonb,
  is_active boolean not null default true,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  unique nulls not distinct (product_id, colour_id, size_id)
);
create index product_variants_product_id_idx on public.product_variants(product_id);

create table public.product_images (
  id uuid primary key default gen_random_uuid(), product_id uuid not null references public.products(id) on delete cascade,
  variant_id uuid references public.product_variants(id) on delete cascade, storage_path text not null, alt_text text not null default '',
  sort_order integer not null default 0, is_primary boolean not null default false, created_at timestamptz not null default now(),
  unique(product_id, storage_path)
);
create index product_images_product_sort_idx on public.product_images(product_id, sort_order);
create unique index product_images_one_primary_idx on public.product_images(product_id) where is_primary and variant_id is null;

create table public.product_attributes (
  id uuid primary key default gen_random_uuid(), category_id uuid references public.categories(id) on delete cascade,
  code text not null, name text not null, data_type text not null check (data_type in ('text','number','boolean','choice','json')),
  unit text, allowed_values jsonb, is_required boolean not null default false, is_filterable boolean not null default false,
  sort_order integer not null default 0, created_at timestamptz not null default now(), updated_at timestamptz not null default now(),
  unique nulls not distinct(category_id, code)
);

create table public.product_attribute_values (
  id uuid primary key default gen_random_uuid(), product_id uuid references public.products(id) on delete cascade,
  variant_id uuid references public.product_variants(id) on delete cascade, attribute_id uuid not null references public.product_attributes(id) on delete cascade,
  value jsonb not null, created_at timestamptz not null default now(), updated_at timestamptz not null default now(),
  check ((product_id is not null)::integer + (variant_id is not null)::integer = 1),
  unique nulls not distinct(product_id, variant_id, attribute_id)
);

create table public.collection_products (
  collection_id uuid not null references public.collections(id) on delete cascade,
  product_id uuid not null references public.products(id) on delete cascade,
  sort_order integer not null default 0, created_at timestamptz not null default now(), primary key(collection_id, product_id)
);
create index collection_products_product_id_idx on public.collection_products(product_id);

create table public.inventory (
  variant_id uuid primary key references public.product_variants(id) on delete restrict,
  quantity_on_hand integer not null default 0 check (quantity_on_hand >= 0),
  quantity_reserved integer not null default 0 check (quantity_reserved >= 0),
  reorder_level integer not null default 0 check (reorder_level >= 0),
  updated_at timestamptz not null default now(),
  check (quantity_reserved <= quantity_on_hand)
);

create table public.inventory_transactions (
  id uuid primary key default gen_random_uuid(), variant_id uuid not null references public.product_variants(id) on delete restrict,
  transaction_type text not null check (transaction_type in ('initial','adjustment','reservation','release','sale','return')),
  quantity_delta integer not null check (quantity_delta <> 0), reference_type text, reference_id uuid, idempotency_key text unique,
  note text, created_by uuid references auth.users(id) on delete set null, created_at timestamptz not null default now()
);
create index inventory_transactions_variant_created_idx on public.inventory_transactions(variant_id, created_at desc);

create or replace function public.archive_product(target_product_id uuid)
returns void language plpgsql security definer set search_path = '' as $$
begin
  if not public.has_permission('catalog.manage') and not public.is_administrator() then
    raise exception 'insufficient_privilege' using errcode = '42501';
  end if;
  update public.products set status = 'archived', archived_at = now(), updated_at = now()
  where id = target_product_id and status <> 'archived';
end;
$$;

create trigger categories_set_updated_at before update on public.categories for each row execute function public.set_updated_at();
create trigger fabrics_set_updated_at before update on public.fabrics for each row execute function public.set_updated_at();
create trigger occasions_set_updated_at before update on public.occasions for each row execute function public.set_updated_at();
create trigger colours_set_updated_at before update on public.colours for each row execute function public.set_updated_at();
create trigger sizes_set_updated_at before update on public.sizes for each row execute function public.set_updated_at();
create trigger collections_set_updated_at before update on public.collections for each row execute function public.set_updated_at();
create trigger products_set_updated_at before update on public.products for each row execute function public.set_updated_at();
create trigger product_variants_set_updated_at before update on public.product_variants for each row execute function public.set_updated_at();
create trigger product_attributes_set_updated_at before update on public.product_attributes for each row execute function public.set_updated_at();
create trigger product_attribute_values_set_updated_at before update on public.product_attribute_values for each row execute function public.set_updated_at();
create trigger inventory_set_updated_at before update on public.inventory for each row execute function public.set_updated_at();

revoke all on function public.archive_product(uuid) from public;
grant execute on function public.archive_product(uuid) to authenticated;
