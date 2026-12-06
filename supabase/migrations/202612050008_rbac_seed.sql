-- Stable system roles and permission mappings required by RLS.
insert into public.roles(code,name,description) values
  ('customer','Customer','Standard customer account'),
  ('support','Support','Customer support staff'),
  ('catalog_manager','Catalogue Manager','Catalogue and inventory staff'),
  ('order_manager','Order Manager','Orders, payments, shipments and returns staff'),
  ('marketing_manager','Marketing Manager','Promotions, reviews and editorial content staff'),
  ('administrator','Administrator','Authorised FACT18 administrator')
on conflict(code) do update set name=excluded.name, description=excluded.description;

insert into public.permissions(code,description) values
  ('catalog.manage','Manage products, attributes, variants and inventory'),
  ('orders.manage','Manage orders, payments, fulfilment and returns'),
  ('marketing.manage','Manage coupons, promotions, subscribers and reviews'),
  ('content.manage','Manage banners, navigation and editorial content'),
  ('support.manage','Manage contact messages, notifications and support tickets'),
  ('settings.manage','Manage private website and business settings'),
  ('audit.read','Read immutable audit records')
on conflict(code) do update set description=excluded.description;

insert into public.role_permissions(role_id,permission_id)
select r.id,p.id from public.roles r cross join public.permissions p
where r.code = 'administrator'
on conflict do nothing;

insert into public.role_permissions(role_id,permission_id)
select r.id,p.id from public.roles r join public.permissions p on
  (r.code='support' and p.code in ('support.manage')) or
  (r.code='catalog_manager' and p.code in ('catalog.manage')) or
  (r.code='order_manager' and p.code in ('orders.manage','support.manage')) or
  (r.code='marketing_manager' and p.code in ('marketing.manage','content.manage'))
on conflict do nothing;
