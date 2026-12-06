-- Seed the approved storefront navigation and hero content only when no
-- published content has been created by an administrator. Fixed IDs make this
-- migration safe to run repeatedly without overwriting admin-managed records.

insert into public.navigation_menus
  (id, menu_key, label, url, parent_id, sort_order, is_published, metadata)
select *
from (values
  ('18000000-0000-4000-8000-000000000101'::uuid, 'primary', 'New Arrivals', '/new-arrivals', null::uuid, 10, true, '{}'::jsonb),
  ('18000000-0000-4000-8000-000000000102'::uuid, 'primary', 'Sarees', '/sarees', null::uuid, 20, true, '{}'::jsonb),
  ('18000000-0000-4000-8000-000000000103'::uuid, 'primary', 'Blouses', '/blouses', null::uuid, 30, true, '{}'::jsonb),
  ('18000000-0000-4000-8000-000000000104'::uuid, 'primary', 'Jewellery', '/jewellery', null::uuid, 40, true, '{}'::jsonb),
  ('18000000-0000-4000-8000-000000000105'::uuid, 'primary', 'Accessories', '/accessories', null::uuid, 50, true, '{}'::jsonb),
  ('18000000-0000-4000-8000-000000000106'::uuid, 'primary', 'Shop by Occasion', '/occasion', null::uuid, 60, true, '{}'::jsonb),
  ('18000000-0000-4000-8000-000000000107'::uuid, 'primary', 'Complete the Look', '/complete-the-look', null::uuid, 70, true, '{}'::jsonb),
  ('18000000-0000-4000-8000-000000000108'::uuid, 'primary', 'Sale', '/products?maxPrice=2999', null::uuid, 80, true, '{}'::jsonb)
) as approved(id, menu_key, label, url, parent_id, sort_order, is_published, metadata)
where not exists (
  select 1 from public.navigation_menus where menu_key = 'primary' and is_published
)
on conflict (id) do nothing;

insert into public.banners
  (id, name, image_path, mobile_image_path, heading, body, link_label, link_url, placement, sort_order, is_published, starts_at, ends_at)
select *
from (values
  ('18000000-0000-4000-8000-000000000201'::uuid, 'Woman wearing a royal burgundy Banarasi saree', '/images/hero.jpg', null::text, 'Tradition, Reimagined.', 'Discover timeless sarees designed to celebrate every moment.', 'Explore sarees', '/sarees', 'The signature collection', 10, true, null::timestamptz, null::timestamptz),
  ('18000000-0000-4000-8000-000000000202'::uuid, 'Woman wearing an emerald Kanjivaram silk saree', '/images/hero-2.jpg', null::text, 'Emerald, in full light.', 'Kanjivaram silk, composed in rich colour and enduring gold.', 'Shop heritage silks', '/products?collection=Heritage%20Silks', 'The heritage silk edit', 20, true, null::timestamptz, null::timestamptz),
  ('18000000-0000-4000-8000-000000000203'::uuid, 'Woman wearing an ivory organza saree with burgundy border', '/images/hero-3.jpg', null::text, 'Quietly, unforgettable.', 'Air-light organza and a line of burgundy for the modern occasion.', 'Explore organza', '/fabric?fabric=Organza', 'The modern classics', 30, true, null::timestamptz, null::timestamptz),
  ('18000000-0000-4000-8000-000000000204'::uuid, 'Woman wearing a rose embroidered festive saree', '/images/hero-4.jpg', null::text, 'Made for the moment.', 'Rose, light and movement—an edit designed for celebration.', 'Shop festive', '/occasion?occasion=Festive', 'The celebration edit', 40, true, null::timestamptz, null::timestamptz)
) as approved(id, name, image_path, mobile_image_path, heading, body, link_label, link_url, placement, sort_order, is_published, starts_at, ends_at)
where not exists (
  select 1 from public.banners where is_published
)
on conflict (id) do nothing;
