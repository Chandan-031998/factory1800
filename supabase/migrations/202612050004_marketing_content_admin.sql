-- Marketing, editorial content and administration modules.
create table public.coupons (
  id uuid primary key default gen_random_uuid(), code text not null unique check (code = upper(code)),
  description text, discount_type text not null check (discount_type in ('fixed','percentage')),
  discount_value integer not null check (discount_value > 0), minimum_order_paise integer not null default 0 check (minimum_order_paise >= 0),
  maximum_discount_paise integer check (maximum_discount_paise is null or maximum_discount_paise > 0),
  starts_at timestamptz not null, ends_at timestamptz not null, total_usage_limit integer check (total_usage_limit is null or total_usage_limit > 0),
  per_user_limit integer not null default 1 check (per_user_limit > 0), is_active boolean not null default true,
  created_at timestamptz not null default now(), updated_at timestamptz not null default now(), check (ends_at > starts_at),
  check ((discount_type = 'percentage' and discount_value <= 100) or discount_type = 'fixed')
);
create table public.coupon_usage (
  id uuid primary key default gen_random_uuid(), coupon_id uuid not null references public.coupons(id) on delete restrict,
  user_id uuid not null references auth.users(id) on delete restrict, order_id uuid not null unique references public.orders(id) on delete restrict,
  discount_paise integer not null check (discount_paise >= 0), created_at timestamptz not null default now()
);
create index coupon_usage_coupon_user_idx on public.coupon_usage(coupon_id, user_id);

create table public.promotions (
  id uuid primary key default gen_random_uuid(), name text not null, slug text not null unique, description text,
  rules jsonb not null default '{}'::jsonb, starts_at timestamptz not null, ends_at timestamptz not null,
  is_active boolean not null default true, created_at timestamptz not null default now(), updated_at timestamptz not null default now(), check(ends_at > starts_at)
);

create table public.newsletter_subscribers (
  id uuid primary key default gen_random_uuid(), email text not null unique check (email = lower(email)),
  status text not null default 'pending' check (status in ('pending','subscribed','unsubscribed')),
  consent_source text not null, confirmation_token_hash text, confirmed_at timestamptz, unsubscribed_at timestamptz,
  created_at timestamptz not null default now(), updated_at timestamptz not null default now()
);

create table public.product_reviews (
  id uuid primary key default gen_random_uuid(), product_id uuid not null references public.products(id) on delete cascade,
  user_id uuid not null references auth.users(id) on delete cascade, order_item_id uuid references public.order_items(id) on delete set null,
  rating smallint not null check (rating between 1 and 5), title text, body text,
  status text not null default 'pending' check (status in ('pending','published','rejected')),
  published_at timestamptz, created_at timestamptz not null default now(), updated_at timestamptz not null default now(),
  unique(product_id, user_id)
);

create table public.banners (
  id uuid primary key default gen_random_uuid(), name text not null, image_path text not null, mobile_image_path text,
  heading text, body text, link_label text, link_url text, placement text not null, sort_order integer not null default 0,
  is_published boolean not null default false, starts_at timestamptz, ends_at timestamptz,
  created_at timestamptz not null default now(), updated_at timestamptz not null default now(), check(ends_at is null or starts_at is null or ends_at > starts_at)
);
create table public.homepage_sections (
  id uuid primary key default gen_random_uuid(), section_key text not null unique, section_type text not null, heading text,
  content jsonb not null default '{}'::jsonb, sort_order integer not null default 0, is_published boolean not null default false,
  created_at timestamptz not null default now(), updated_at timestamptz not null default now()
);
create table public.navigation_menus (
  id uuid primary key default gen_random_uuid(), menu_key text not null, label text not null, url text not null,
  parent_id uuid references public.navigation_menus(id) on delete cascade, sort_order integer not null default 0,
  is_published boolean not null default true, metadata jsonb not null default '{}'::jsonb,
  created_at timestamptz not null default now(), updated_at timestamptz not null default now()
);
create index navigation_menus_key_sort_idx on public.navigation_menus(menu_key, sort_order);
create table public.website_settings (
  key text primary key, value jsonb not null, is_public boolean not null default false,
  description text, updated_by uuid references auth.users(id) on delete set null, created_at timestamptz not null default now(), updated_at timestamptz not null default now()
);
create table public.content_pages (
  id uuid primary key default gen_random_uuid(), slug text not null unique, title text not null, excerpt text,
  body jsonb not null default '{}'::jsonb, seo_title text, seo_description text, is_published boolean not null default false,
  published_at timestamptz, created_at timestamptz not null default now(), updated_at timestamptz not null default now()
);
create table public.faqs (
  id uuid primary key default gen_random_uuid(), question text not null, answer text not null, category text,
  sort_order integer not null default 0, is_published boolean not null default false,
  created_at timestamptz not null default now(), updated_at timestamptz not null default now()
);
create table public.contact_messages (
  id uuid primary key default gen_random_uuid(), user_id uuid references auth.users(id) on delete set null,
  name text not null, email text not null, phone text, subject text, message text not null,
  status text not null default 'new' check (status in ('new','in_progress','resolved','spam')),
  created_at timestamptz not null default now(), updated_at timestamptz not null default now()
);

create table public.notifications (
  id uuid primary key default gen_random_uuid(), user_id uuid not null references auth.users(id) on delete cascade,
  type text not null, title text not null, body text not null, data jsonb not null default '{}'::jsonb,
  read_at timestamptz, created_at timestamptz not null default now()
);
create index notifications_user_created_idx on public.notifications(user_id, created_at desc);
create table public.support_tickets (
  id uuid primary key default gen_random_uuid(), user_id uuid not null references auth.users(id) on delete restrict,
  order_id uuid references public.orders(id) on delete set null, ticket_number text not null unique,
  subject text not null, message text not null, status text not null default 'open' check (status in ('open','in_progress','waiting_customer','resolved','closed')),
  priority text not null default 'normal' check (priority in ('low','normal','high','urgent')),
  assigned_to uuid references auth.users(id) on delete set null, created_at timestamptz not null default now(), updated_at timestamptz not null default now()
);
create index support_tickets_user_created_idx on public.support_tickets(user_id, created_at desc);
create table public.audit_logs (
  id bigint generated always as identity primary key, actor_id uuid references auth.users(id) on delete set null,
  action text not null, table_name text not null, record_id text, old_data jsonb, new_data jsonb,
  request_id text, ip_hash text, created_at timestamptz not null default now()
);
create index audit_logs_table_record_idx on public.audit_logs(table_name, record_id, created_at desc);
create index audit_logs_actor_idx on public.audit_logs(actor_id, created_at desc);

create trigger coupons_set_updated_at before update on public.coupons for each row execute function public.set_updated_at();
create trigger promotions_set_updated_at before update on public.promotions for each row execute function public.set_updated_at();
create trigger newsletter_subscribers_set_updated_at before update on public.newsletter_subscribers for each row execute function public.set_updated_at();
create trigger product_reviews_set_updated_at before update on public.product_reviews for each row execute function public.set_updated_at();
create trigger banners_set_updated_at before update on public.banners for each row execute function public.set_updated_at();
create trigger homepage_sections_set_updated_at before update on public.homepage_sections for each row execute function public.set_updated_at();
create trigger navigation_menus_set_updated_at before update on public.navigation_menus for each row execute function public.set_updated_at();
create trigger website_settings_set_updated_at before update on public.website_settings for each row execute function public.set_updated_at();
create trigger content_pages_set_updated_at before update on public.content_pages for each row execute function public.set_updated_at();
create trigger faqs_set_updated_at before update on public.faqs for each row execute function public.set_updated_at();
create trigger contact_messages_set_updated_at before update on public.contact_messages for each row execute function public.set_updated_at();
create trigger support_tickets_set_updated_at before update on public.support_tickets for each row execute function public.set_updated_at();
