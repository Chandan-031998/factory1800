-- Simplify application identity to the two supported roles: admin and customer.
-- Existing full-access administrators are migrated; limited staff roles are not elevated.

insert into public.roles(code, name, description)
values
  ('admin', 'Admin', 'Full FACTORY1800 administration access'),
  ('customer', 'Customer', 'Customer storefront and own-account access')
on conflict (code) do update
set name = excluded.name, description = excluded.description, updated_at = now();

-- Preserve legitimate full-access administrators without creating auth users.
insert into public.user_roles(user_id, role_id, assigned_by)
select distinct ur.user_id, admin_role.id, ur.assigned_by
from public.user_roles ur
join public.roles legacy on legacy.id = ur.role_id
cross join public.roles admin_role
where legacy.code::text in ('super_admin', 'administrator')
  and admin_role.code::text = 'admin'
on conflict (user_id, role_id) do nothing;

-- Every auth user remains a customer unless they already have that assignment.
insert into public.user_roles(user_id, role_id)
select u.id, customer_role.id
from auth.users u
cross join public.roles customer_role
where customer_role.code::text = 'customer'
on conflict (user_id, role_id) do nothing;

-- Limited legacy staff accounts are deliberately not promoted to Admin.
delete from public.user_roles ur
using public.roles r
where ur.role_id = r.id
  and r.code::text not in ('admin', 'customer');

-- Remove policies that allowed application-side RBAC mutation. Role assignments
-- are now provisioned only through trusted service-role/manual operations.
do $$
declare table_name text;
begin
  foreach table_name in array array['roles','permissions','user_roles','role_permissions'] loop
    execute format('drop policy if exists admin_identity_manage on public.%I', table_name);
    execute format('drop policy if exists identity_staff_read on public.%I', table_name);
    execute format('drop policy if exists identity_super_admin_manage on public.%I', table_name);
    execute format('drop policy if exists identity_admin_read on public.%I', table_name);
    execute format(
      'create policy identity_admin_read on public.%I for select to authenticated using ((select public.is_administrator()))',
      table_name
    );
  end loop;
end $$;

-- Remove role-management permission and all obsolete role records.
delete from public.permissions where code = 'roles.manage';
delete from public.roles where code::text not in ('admin', 'customer');

-- Reduce the enum itself after the dependent roles column has been detached.
alter table public.roles alter column code type text using code::text;
drop type public.app_role;
create type public.app_role as enum ('customer', 'admin');
alter table public.roles alter column code type public.app_role using code::public.app_role;

-- Admin has every operational permission. Customer receives none.
insert into public.role_permissions(role_id, permission_id)
select r.id, p.id
from public.roles r cross join public.permissions p
where r.code = 'admin'
on conflict do nothing;

create or replace function public.is_administrator()
returns boolean language sql stable security definer set search_path = '' as $$
  select exists(
    select 1
    from public.user_roles ur
    join public.roles r on r.id = ur.role_id
    where ur.user_id = (select auth.uid()) and r.code = 'admin'
  );
$$;
revoke all on function public.is_administrator() from public;
grant execute on function public.is_administrator() to authenticated;

create or replace function public.get_my_roles()
returns text[] language sql stable security definer set search_path = '' as $$
  select coalesce(array_agg(r.code::text order by r.code::text), '{}')
  from public.user_roles ur
  join public.roles r on r.id = ur.role_id
  where ur.user_id = (select auth.uid());
$$;
revoke all on function public.get_my_roles() from public;
grant execute on function public.get_my_roles() to authenticated;

drop function if exists public.is_super_admin();

-- Dashboard payload uses live records only. Zeroes are returned when the store
-- has no orders instead of demonstration statistics.
create or replace function public.admin_dashboard(
  p_from timestamptz default now() - interval '30 days',
  p_to timestamptz default now()
)
returns jsonb language plpgsql stable security definer set search_path = '' as $$
declare result jsonb;
begin
  if not public.is_administrator() then
    raise exception 'insufficient_privilege' using errcode = '42501';
  end if;

  select jsonb_build_object(
    'revenue', coalesce((select sum(total_paise) from public.orders where created_at between p_from and p_to and payment_status in ('authorised','paid') and status <> 'cancelled'), 0),
    'todaySales', coalesce((select sum(total_paise) from public.orders where created_at >= date_trunc('day', now()) and created_at < date_trunc('day', now()) + interval '1 day' and payment_status in ('authorised','paid') and status <> 'cancelled'), 0),
    'netSales', coalesce((select sum(total_paise) from public.orders where created_at between p_from and p_to and payment_status in ('authorised','paid') and status <> 'cancelled'), 0) - coalesce((select sum(amount_paise) from public.refunds where created_at between p_from and p_to and status in ('paid','refunded')), 0),
    'orders', coalesce((select jsonb_object_agg(status,total) from (select status::text status,count(*) total from public.orders where created_at between p_from and p_to group by status) s), '{}'::jsonb),
    'totalOrders', (select count(*) from public.orders where created_at between p_from and p_to),
    'customers', (select count(*) from public.profiles),
    'totalProducts', (select count(*) from public.products),
    'publishedProducts', (select count(*) from public.products where status = 'published'),
    'draftProducts', (select count(*) from public.products where status = 'draft'),
    'lowStock', (select count(*) from public.inventory where quantity_on_hand - quantity_reserved between 1 and reorder_level),
    'outOfStock', (select count(*) from public.inventory where quantity_on_hand - quantity_reserved <= 0),
    'pendingReturns', (select count(*) from public.return_requests where status = 'requested'),
    'returns', (select count(*) from public.return_requests where created_at between p_from and p_to),
    'refunds', coalesce((select sum(amount_paise) from public.refunds where created_at between p_from and p_to and status in ('paid','refunded')), 0),
    'dailySales', coalesce((select jsonb_agg(jsonb_build_object('date',sale_day,'value',sale_value) order by sale_day) from (select date(created_at) sale_day,sum(total_paise) sale_value from public.orders where created_at between p_from and p_to and payment_status in ('authorised','paid') and status <> 'cancelled' group by date(created_at)) d), '[]'::jsonb),
    'monthlyRevenue', coalesce((select jsonb_agg(jsonb_build_object('month',sale_month,'value',sale_value) order by sale_month) from (select date_trunc('month',created_at) sale_month,sum(total_paise) sale_value from public.orders where created_at >= p_to - interval '12 months' and created_at <= p_to and payment_status in ('authorised','paid') and status <> 'cancelled' group by date_trunc('month',created_at)) m), '[]'::jsonb),
    'categorySales', coalesce((select jsonb_agg(jsonb_build_object('name',name,'value',value) order by value desc) from (select c.name,sum(oi.line_total_paise) value from public.order_items oi join public.orders o on o.id=oi.order_id join public.products p on p.id=oi.product_id join public.categories c on c.id=p.category_id where o.created_at between p_from and p_to and o.payment_status in ('authorised','paid') and o.status <> 'cancelled' group by c.name limit 8) c), '[]'::jsonb),
    'bestsellers', coalesce((select jsonb_agg(to_jsonb(x)) from (select oi.product_name name,sum(oi.quantity) quantity,sum(oi.line_total_paise) revenue from public.order_items oi join public.orders o on o.id=oi.order_id where o.created_at between p_from and p_to and o.payment_status in ('authorised','paid') and o.status <> 'cancelled' group by oi.product_name order by quantity desc limit 8) x), '[]'::jsonb),
    'recentOrders', coalesce((select jsonb_agg(to_jsonb(x)) from (select id,order_number,status,total_paise,created_at from public.orders order by created_at desc limit 8) x), '[]'::jsonb),
    'recentCustomers', coalesce((select jsonb_agg(to_jsonb(x)) from (select id,coalesce(full_name,'Customer') full_name,created_at from public.profiles order by created_at desc limit 6) x), '[]'::jsonb),
    'inventoryAlerts', coalesce((select jsonb_agg(to_jsonb(x)) from (select v.id,v.sku,p.name,greatest(i.quantity_on_hand-i.quantity_reserved,0) available,i.reorder_level from public.inventory i join public.product_variants v on v.id=i.variant_id join public.products p on p.id=v.product_id where i.quantity_on_hand-i.quantity_reserved <= i.reorder_level order by available,v.sku limit 10) x), '[]'::jsonb)
  ) into result;
  return result;
end;
$$;
revoke all on function public.admin_dashboard(timestamptz,timestamptz) from public;
grant execute on function public.admin_dashboard(timestamptz,timestamptz) to authenticated;
