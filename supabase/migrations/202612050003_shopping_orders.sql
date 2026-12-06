-- Shopping, matching, bundles, orders, payment records and fulfilment.
create table public.carts (
  id uuid primary key default gen_random_uuid(), user_id uuid not null references auth.users(id) on delete cascade,
  status text not null default 'active' check (status in ('active','converted','abandoned')),
  currency char(3) not null default 'INR', created_at timestamptz not null default now(), updated_at timestamptz not null default now()
);
create unique index carts_one_active_per_user_idx on public.carts(user_id) where status = 'active';

create table public.cart_items (
  id uuid primary key default gen_random_uuid(), cart_id uuid not null references public.carts(id) on delete cascade,
  variant_id uuid not null references public.product_variants(id) on delete restrict, quantity integer not null check (quantity between 1 and 99),
  created_at timestamptz not null default now(), updated_at timestamptz not null default now(), unique(cart_id, variant_id)
);
create index cart_items_cart_id_idx on public.cart_items(cart_id);

create table public.wishlists (
  id uuid primary key default gen_random_uuid(), user_id uuid not null references auth.users(id) on delete cascade,
  name text not null default 'Saved pieces', created_at timestamptz not null default now(), updated_at timestamptz not null default now(),
  unique(user_id, name)
);
create table public.wishlist_items (
  wishlist_id uuid not null references public.wishlists(id) on delete cascade,
  product_id uuid not null references public.products(id) on delete cascade,
  created_at timestamptz not null default now(), primary key(wishlist_id, product_id)
);
create index wishlist_items_product_id_idx on public.wishlist_items(product_id);

create table public.recently_viewed (
  user_id uuid not null references auth.users(id) on delete cascade,
  product_id uuid not null references public.products(id) on delete cascade,
  viewed_at timestamptz not null default now(), primary key(user_id, product_id)
);
create index recently_viewed_user_time_idx on public.recently_viewed(user_id, viewed_at desc);

create table public.matching_products (
  product_id uuid not null references public.products(id) on delete cascade,
  matching_product_id uuid not null references public.products(id) on delete cascade,
  sort_order integer not null default 0, created_at timestamptz not null default now(),
  primary key(product_id, matching_product_id), check (product_id <> matching_product_id)
);

create table public.product_bundles (
  id uuid primary key default gen_random_uuid(), name text not null, slug text not null unique, description text,
  status public.product_status not null default 'draft', fixed_price_paise integer check (fixed_price_paise is null or fixed_price_paise >= 0),
  starts_at timestamptz, ends_at timestamptz, created_at timestamptz not null default now(), updated_at timestamptz not null default now(),
  check (ends_at is null or starts_at is null or ends_at > starts_at)
);
create table public.bundle_items (
  bundle_id uuid not null references public.product_bundles(id) on delete cascade,
  product_id uuid not null references public.products(id) on delete restrict,
  variant_id uuid references public.product_variants(id) on delete restrict,
  quantity integer not null default 1 check (quantity > 0), is_required boolean not null default true,
  sort_order integer not null default 0, primary key(bundle_id, product_id)
);

create sequence public.fact18_order_number_seq start 100001;
create table public.orders (
  id uuid primary key default gen_random_uuid(), user_id uuid not null references auth.users(id) on delete restrict,
  order_number text not null unique default ('F18-' || to_char(now(), 'YYYYMMDD') || '-' || nextval('public.fact18_order_number_seq')),
  idempotency_key text not null, status public.order_status not null default 'pending',
  payment_status public.payment_status not null default 'pending', fulfilment_status public.fulfilment_status not null default 'unfulfilled',
  currency char(3) not null default 'INR', subtotal_paise integer not null check (subtotal_paise >= 0),
  discount_paise integer not null default 0 check (discount_paise >= 0), shipping_paise integer not null default 0 check (shipping_paise >= 0),
  tax_paise integer not null default 0 check (tax_paise >= 0), total_paise integer not null check (total_paise >= 0),
  email text, phone text, shipping_address jsonb not null, billing_address jsonb, coupon_code text,
  notes text, placed_at timestamptz not null default now(), created_at timestamptz not null default now(), updated_at timestamptz not null default now(),
  unique(user_id, idempotency_key), check (total_paise = subtotal_paise - discount_paise + shipping_paise + tax_paise)
);
create index orders_user_created_idx on public.orders(user_id, created_at desc);
create index orders_status_created_idx on public.orders(status, created_at desc);

create table public.order_items (
  id uuid primary key default gen_random_uuid(), order_id uuid not null references public.orders(id) on delete restrict,
  product_id uuid references public.products(id) on delete set null, variant_id uuid references public.product_variants(id) on delete set null,
  sku text not null, product_name text not null, variant_name text, product_snapshot jsonb not null,
  quantity integer not null check (quantity > 0), unit_price_paise integer not null check (unit_price_paise >= 0),
  discount_paise integer not null default 0 check (discount_paise >= 0), line_total_paise integer not null check (line_total_paise >= 0),
  created_at timestamptz not null default now(), check (line_total_paise = quantity * unit_price_paise - discount_paise)
);
create index order_items_order_id_idx on public.order_items(order_id);

create table public.order_status_history (
  id uuid primary key default gen_random_uuid(), order_id uuid not null references public.orders(id) on delete cascade,
  from_status public.order_status, to_status public.order_status not null, note text,
  changed_by uuid references auth.users(id) on delete set null, created_at timestamptz not null default now()
);
create index order_status_history_order_id_idx on public.order_status_history(order_id, created_at);

create table public.payments (
  id uuid primary key default gen_random_uuid(), order_id uuid not null references public.orders(id) on delete restrict,
  provider text not null, provider_payment_id text, idempotency_key text not null unique,
  amount_paise integer not null check (amount_paise >= 0), currency char(3) not null default 'INR',
  status public.payment_status not null default 'pending', provider_payload jsonb not null default '{}'::jsonb,
  created_at timestamptz not null default now(), updated_at timestamptz not null default now(), unique(provider, provider_payment_id)
);
create index payments_order_id_idx on public.payments(order_id);

create table public.payment_events (
  id uuid primary key default gen_random_uuid(), payment_id uuid references public.payments(id) on delete cascade,
  provider text not null, provider_event_id text not null, event_type text not null, payload jsonb not null,
  processed_at timestamptz, processing_error text, created_at timestamptz not null default now(), unique(provider, provider_event_id)
);

create table public.shipments (
  id uuid primary key default gen_random_uuid(), order_id uuid not null references public.orders(id) on delete restrict,
  provider text, tracking_number text unique, status public.fulfilment_status not null default 'unfulfilled',
  shipped_at timestamptz, delivered_at timestamptz, metadata jsonb not null default '{}'::jsonb,
  created_at timestamptz not null default now(), updated_at timestamptz not null default now()
);

create table public.invoices (
  id uuid primary key default gen_random_uuid(), order_id uuid not null unique references public.orders(id) on delete restrict,
  invoice_number text not null unique, storage_path text not null unique, issued_at timestamptz not null default now(),
  created_at timestamptz not null default now()
);

create table public.return_requests (
  id uuid primary key default gen_random_uuid(), order_id uuid not null references public.orders(id) on delete restrict,
  user_id uuid not null references auth.users(id) on delete restrict, status text not null default 'requested' check (status in ('requested','approved','rejected','received','completed','cancelled')),
  reason text not null, details text, attachment_paths text[] not null default '{}',
  created_at timestamptz not null default now(), updated_at timestamptz not null default now()
);
create index return_requests_user_id_idx on public.return_requests(user_id, created_at desc);

create table public.refunds (
  id uuid primary key default gen_random_uuid(), order_id uuid not null references public.orders(id) on delete restrict,
  payment_id uuid not null references public.payments(id) on delete restrict, return_request_id uuid references public.return_requests(id) on delete set null,
  provider_refund_id text unique, idempotency_key text not null unique, amount_paise integer not null check (amount_paise > 0),
  status public.payment_status not null default 'pending', reason text, created_at timestamptz not null default now(), updated_at timestamptz not null default now()
);

create or replace function public.record_order_status_change()
returns trigger language plpgsql security definer set search_path = '' as $$
begin
  if new.status is distinct from old.status then
    insert into public.order_status_history(order_id, from_status, to_status, changed_by)
    values(new.id, old.status, new.status, auth.uid());
  end if;
  return new;
end;
$$;

create trigger carts_set_updated_at before update on public.carts for each row execute function public.set_updated_at();
create trigger cart_items_set_updated_at before update on public.cart_items for each row execute function public.set_updated_at();
create trigger wishlists_set_updated_at before update on public.wishlists for each row execute function public.set_updated_at();
create trigger product_bundles_set_updated_at before update on public.product_bundles for each row execute function public.set_updated_at();
create trigger orders_set_updated_at before update on public.orders for each row execute function public.set_updated_at();
create trigger orders_record_status after update of status on public.orders for each row execute function public.record_order_status_change();
create trigger payments_set_updated_at before update on public.payments for each row execute function public.set_updated_at();
create trigger shipments_set_updated_at before update on public.shipments for each row execute function public.set_updated_at();
create trigger return_requests_set_updated_at before update on public.return_requests for each row execute function public.set_updated_at();
create trigger refunds_set_updated_at before update on public.refunds for each row execute function public.set_updated_at();
