-- Row-level security. Frontend role claims are never trusted; permissions are resolved from server-owned tables.
do $$
declare table_name text;
begin
  foreach table_name in array array[
    'profiles','roles','permissions','user_roles','role_permissions','addresses',
    'categories','fabrics','occasions','colours','sizes','collections','products','product_variants','product_images',
    'product_attributes','product_attribute_values','collection_products','inventory','inventory_transactions',
    'carts','cart_items','wishlists','wishlist_items','recently_viewed','matching_products','product_bundles','bundle_items',
    'orders','order_items','order_status_history','payments','payment_events','shipments','invoices','return_requests','refunds',
    'coupons','coupon_usage','promotions','newsletter_subscribers','product_reviews','banners','homepage_sections',
    'navigation_menus','website_settings','content_pages','faqs','contact_messages','notifications','support_tickets','audit_logs'
  ] loop
    execute format('alter table public.%I enable row level security', table_name);
  end loop;
end $$;

-- Identity and RBAC.
create policy profiles_select_own on public.profiles for select to authenticated using (id = (select auth.uid()));
create policy profiles_update_own on public.profiles for update to authenticated using (id = (select auth.uid())) with check (id = (select auth.uid()));
create policy user_roles_select_own on public.user_roles for select to authenticated using (user_id = (select auth.uid()));
create policy addresses_own_all on public.addresses for all to authenticated using (user_id = (select auth.uid())) with check (user_id = (select auth.uid()));

do $$
declare table_name text;
begin
  foreach table_name in array array['profiles','roles','permissions','user_roles','role_permissions'] loop
    execute format('create policy admin_identity_manage on public.%I for all to authenticated using ((select public.is_administrator())) with check ((select public.is_administrator()))', table_name);
  end loop;
end $$;

-- Public catalogue reads are limited to active/published content.
create policy categories_public_read on public.categories for select to anon, authenticated using (is_active);
create policy fabrics_public_read on public.fabrics for select to anon, authenticated using (is_active);
create policy occasions_public_read on public.occasions for select to anon, authenticated using (is_active);
create policy colours_public_read on public.colours for select to anon, authenticated using (is_active);
create policy sizes_public_read on public.sizes for select to anon, authenticated using (is_active);
create policy collections_public_read on public.collections for select to anon, authenticated using (status = 'published' and (starts_at is null or starts_at <= now()) and (ends_at is null or ends_at > now()));
create policy products_public_read on public.products for select to anon, authenticated using (status = 'published' and published_at is not null and published_at <= now());
create policy variants_public_read on public.product_variants for select to anon, authenticated using (
  is_active and exists(select 1 from public.products p where p.id = product_id and p.status = 'published' and p.published_at <= now())
);
create policy product_images_public_read on public.product_images for select to anon, authenticated using (
  exists(select 1 from public.products p where p.id = product_id and p.status = 'published' and p.published_at <= now())
);
create policy product_attributes_public_read on public.product_attributes for select to anon, authenticated using (true);
create policy attribute_values_public_read on public.product_attribute_values for select to anon, authenticated using (
  (product_id is not null and exists(select 1 from public.products p where p.id = product_id and p.status = 'published')) or
  (variant_id is not null and exists(select 1 from public.product_variants v join public.products p on p.id = v.product_id where v.id = variant_id and v.is_active and p.status = 'published'))
);
create policy collection_products_public_read on public.collection_products for select to anon, authenticated using (
  exists(select 1 from public.collections c where c.id = collection_id and c.status = 'published') and
  exists(select 1 from public.products p where p.id = product_id and p.status = 'published')
);
create policy matching_products_public_read on public.matching_products for select to anon, authenticated using (
  exists(select 1 from public.products p where p.id = product_id and p.status = 'published') and
  exists(select 1 from public.products p where p.id = matching_product_id and p.status = 'published')
);
create policy bundles_public_read on public.product_bundles for select to anon, authenticated using (status = 'published' and (starts_at is null or starts_at <= now()) and (ends_at is null or ends_at > now()));
create policy bundle_items_public_read on public.bundle_items for select to anon, authenticated using (
  exists(select 1 from public.product_bundles b where b.id = bundle_id and b.status = 'published')
);

do $$
declare table_name text;
begin
  foreach table_name in array array[
    'categories','fabrics','occasions','colours','sizes','collections','products','product_variants','product_images',
    'product_attributes','product_attribute_values','collection_products','inventory','inventory_transactions','matching_products','product_bundles','bundle_items'
  ] loop
    execute format('create policy catalog_staff_manage on public.%I for all to authenticated using ((select public.has_permission(''catalog.manage'')) or (select public.is_administrator())) with check ((select public.has_permission(''catalog.manage'')) or (select public.is_administrator()))', table_name);
  end loop;
end $$;

-- Customer-owned shopping state.
create policy carts_own_all on public.carts for all to authenticated using (user_id = (select auth.uid())) with check (user_id = (select auth.uid()));
create policy cart_items_own_all on public.cart_items for all to authenticated
using (exists(select 1 from public.carts c where c.id = cart_id and c.user_id = (select auth.uid())))
with check (exists(select 1 from public.carts c where c.id = cart_id and c.user_id = (select auth.uid())));
create policy wishlists_own_all on public.wishlists for all to authenticated using (user_id = (select auth.uid())) with check (user_id = (select auth.uid()));
create policy wishlist_items_own_all on public.wishlist_items for all to authenticated
using (exists(select 1 from public.wishlists w where w.id = wishlist_id and w.user_id = (select auth.uid())))
with check (exists(select 1 from public.wishlists w where w.id = wishlist_id and w.user_id = (select auth.uid())));
create policy recently_viewed_own_all on public.recently_viewed for all to authenticated using (user_id = (select auth.uid())) with check (user_id = (select auth.uid()));

-- Orders are customer-readable but server-created and staff-managed.
create policy orders_select_own on public.orders for select to authenticated using (user_id = (select auth.uid()));
create policy order_items_select_own on public.order_items for select to authenticated using (exists(select 1 from public.orders o where o.id = order_id and o.user_id = (select auth.uid())));
create policy order_history_select_own on public.order_status_history for select to authenticated using (exists(select 1 from public.orders o where o.id = order_id and o.user_id = (select auth.uid())));
create policy payments_select_own on public.payments for select to authenticated using (exists(select 1 from public.orders o where o.id = order_id and o.user_id = (select auth.uid())));
create policy shipments_select_own on public.shipments for select to authenticated using (exists(select 1 from public.orders o where o.id = order_id and o.user_id = (select auth.uid())));
create policy invoices_select_own on public.invoices for select to authenticated using (exists(select 1 from public.orders o where o.id = order_id and o.user_id = (select auth.uid())));
create policy return_requests_select_own on public.return_requests for select to authenticated using (user_id = (select auth.uid()));
create policy return_requests_insert_own on public.return_requests for insert to authenticated with check (
  user_id = (select auth.uid()) and exists(select 1 from public.orders o where o.id = order_id and o.user_id = (select auth.uid()) and o.status in ('delivered','returned'))
);
create policy refunds_select_own on public.refunds for select to authenticated using (exists(select 1 from public.orders o where o.id = order_id and o.user_id = (select auth.uid())));
create policy coupon_usage_select_own on public.coupon_usage for select to authenticated using (user_id = (select auth.uid()));

do $$
declare table_name text;
begin
  foreach table_name in array array['orders','order_items','order_status_history','payments','payment_events','shipments','invoices','return_requests','refunds','coupon_usage'] loop
    execute format('create policy order_staff_manage on public.%I for all to authenticated using ((select public.has_permission(''orders.manage'')) or (select public.is_administrator())) with check ((select public.has_permission(''orders.manage'')) or (select public.is_administrator()))', table_name);
  end loop;
end $$;

-- Marketing and reviews.
create policy promotions_public_read on public.promotions for select to anon, authenticated using (is_active and now() between starts_at and ends_at);
create policy newsletter_public_insert on public.newsletter_subscribers for insert to anon, authenticated with check (email = lower(email) and status = 'pending');
create policy reviews_public_read on public.product_reviews for select to anon, authenticated using (status = 'published');
create policy reviews_insert_own on public.product_reviews for insert to authenticated with check (user_id = (select auth.uid()) and status = 'pending');
create policy reviews_update_own_pending on public.product_reviews for update to authenticated using (user_id = (select auth.uid()) and status = 'pending') with check (user_id = (select auth.uid()) and status = 'pending');
do $$ declare table_name text; begin
  foreach table_name in array array['coupons','coupon_usage','promotions','newsletter_subscribers','product_reviews'] loop
    execute format('create policy marketing_staff_manage on public.%I for all to authenticated using ((select public.has_permission(''marketing.manage'')) or (select public.is_administrator())) with check ((select public.has_permission(''marketing.manage'')) or (select public.is_administrator()))', table_name);
  end loop;
end $$;

-- Published website content.
create policy banners_public_read on public.banners for select to anon, authenticated using (is_published and (starts_at is null or starts_at <= now()) and (ends_at is null or ends_at > now()));
create policy homepage_sections_public_read on public.homepage_sections for select to anon, authenticated using (is_published);
create policy navigation_public_read on public.navigation_menus for select to anon, authenticated using (is_published);
create policy settings_public_read on public.website_settings for select to anon, authenticated using (is_public);
create policy content_pages_public_read on public.content_pages for select to anon, authenticated using (is_published and published_at <= now());
create policy faqs_public_read on public.faqs for select to anon, authenticated using (is_published);
create policy contact_messages_public_insert on public.contact_messages for insert to anon, authenticated with check (user_id is null or user_id = (select auth.uid()));
create policy contact_messages_select_own on public.contact_messages for select to authenticated using (user_id = (select auth.uid()));
do $$ declare table_name text; begin
  foreach table_name in array array['banners','homepage_sections','navigation_menus','content_pages','faqs'] loop
    execute format('create policy content_staff_manage on public.%I for all to authenticated using ((select public.has_permission(''content.manage'')) or (select public.is_administrator())) with check ((select public.has_permission(''content.manage'')) or (select public.is_administrator()))', table_name);
  end loop;
  foreach table_name in array array['website_settings'] loop
    execute format('create policy settings_admin_manage on public.%I for all to authenticated using ((select public.has_permission(''settings.manage'')) or (select public.is_administrator())) with check ((select public.has_permission(''settings.manage'')) or (select public.is_administrator()))', table_name);
  end loop;
end $$;

-- Notifications and support.
create policy notifications_select_own on public.notifications for select to authenticated using (user_id = (select auth.uid()));
create policy notifications_update_own on public.notifications for update to authenticated using (user_id = (select auth.uid())) with check (user_id = (select auth.uid()));
create policy support_tickets_select_own on public.support_tickets for select to authenticated using (user_id = (select auth.uid()));
create policy support_tickets_insert_own on public.support_tickets for insert to authenticated with check (user_id = (select auth.uid()));
do $$ declare table_name text; begin
  foreach table_name in array array['contact_messages','notifications','support_tickets'] loop
    execute format('create policy support_staff_manage on public.%I for all to authenticated using ((select public.has_permission(''support.manage'')) or (select public.is_administrator())) with check ((select public.has_permission(''support.manage'')) or (select public.is_administrator()))', table_name);
  end loop;
end $$;
create policy audit_admin_read on public.audit_logs for select to authenticated using ((select public.has_permission('audit.read')) or (select public.is_administrator()));

-- Direct grants are still subject to RLS. Sensitive mutations are intentionally omitted.
grant usage on schema public to anon, authenticated;
grant select on public.categories, public.fabrics, public.occasions, public.colours, public.sizes, public.collections, public.products,
  public.product_variants, public.product_images, public.product_attributes, public.product_attribute_values, public.collection_products,
  public.matching_products, public.product_bundles, public.bundle_items, public.promotions, public.product_reviews, public.banners,
  public.homepage_sections, public.navigation_menus, public.website_settings, public.content_pages, public.faqs to anon, authenticated;
grant insert on public.newsletter_subscribers, public.contact_messages to anon, authenticated;
grant select, update on public.profiles to authenticated;
grant select on public.roles, public.permissions, public.user_roles, public.role_permissions to authenticated;
grant select, insert, update, delete on public.addresses, public.carts, public.cart_items, public.wishlists, public.wishlist_items, public.recently_viewed to authenticated;
grant select on public.orders, public.order_items, public.order_status_history, public.payments, public.shipments, public.invoices, public.refunds, public.coupon_usage to authenticated;
grant select, insert on public.return_requests, public.support_tickets to authenticated;
grant select, insert, update on public.product_reviews to authenticated;
grant select, update on public.notifications to authenticated;
grant usage, select on all sequences in schema public to authenticated;
grant select, insert, update, delete on all tables in schema public to authenticated;
