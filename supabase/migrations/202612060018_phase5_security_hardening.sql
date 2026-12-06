-- Phase 5 security hardening: prevent role escalation and rate-limit sensitive writes.

create or replace function public.is_super_admin()
returns boolean
language sql
stable
security definer
set search_path = ''
as $$
  select exists (
    select 1
    from public.user_roles ur
    join public.roles r on r.id = ur.role_id
    where ur.user_id = (select auth.uid())
      and r.code::text = 'super_admin'
  );
$$;
revoke all on function public.is_super_admin() from public;
grant execute on function public.is_super_admin() to authenticated;

-- The original identity policy allowed every operational Admin to write role
-- assignments. Limit RBAC mutations to Super Admin while preserving staff reads.
do $$
declare table_name text;
begin
  foreach table_name in array array['roles','permissions','user_roles','role_permissions'] loop
    execute format('drop policy if exists admin_identity_manage on public.%I', table_name);
    execute format(
      'create policy identity_staff_read on public.%I for select to authenticated using ((select public.has_permission(''roles.manage'')) or (select public.is_super_admin()))',
      table_name
    );
    execute format(
      'create policy identity_super_admin_manage on public.%I for all to authenticated using ((select public.is_super_admin())) with check ((select public.is_super_admin()))',
      table_name
    );
  end loop;
end $$;

create table public.sensitive_operation_attempts (
  id bigint generated always as identity primary key,
  actor_id uuid not null references auth.users(id) on delete cascade,
  operation text not null check (operation ~ '^[a-z][a-z0-9_.-]{2,63}$'),
  created_at timestamptz not null default now()
);
create index sensitive_operation_attempts_lookup_idx
  on public.sensitive_operation_attempts(actor_id, operation, created_at desc);
alter table public.sensitive_operation_attempts enable row level security;
revoke all on public.sensitive_operation_attempts from anon, authenticated;

create or replace function public.enforce_rate_limit(
  p_operation text,
  p_limit integer,
  p_window interval
)
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
  uid uuid := (select auth.uid());
  attempt_count integer;
begin
  if uid is null then
    raise exception 'authentication_required' using errcode = '42501';
  end if;
  if p_operation !~ '^[a-z][a-z0-9_.-]{2,63}$'
     or p_limit not between 1 and 100
     or p_window < interval '1 minute'
     or p_window > interval '7 days' then
    raise exception 'invalid_rate_limit_configuration';
  end if;

  perform pg_catalog.pg_advisory_xact_lock(
    pg_catalog.hashtextextended(uid::text || ':' || p_operation, 0)
  );
  delete from public.sensitive_operation_attempts
    where actor_id = uid and operation = p_operation
      and created_at < now() - p_window;
  select count(*) into attempt_count
    from public.sensitive_operation_attempts
    where actor_id = uid and operation = p_operation
      and created_at >= now() - p_window;
  if attempt_count >= p_limit then
    raise exception 'rate_limit_exceeded' using errcode = 'P0001';
  end if;
  insert into public.sensitive_operation_attempts(actor_id, operation)
  values(uid, p_operation);
end;
$$;
revoke all on function public.enforce_rate_limit(text, integer, interval) from public;
grant execute on function public.enforce_rate_limit(text, integer, interval) to authenticated;

create or replace function public.rate_limit_order_creation()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
begin
  perform public.enforce_rate_limit('order.create', 10, interval '1 hour');
  return new;
end;
$$;
drop trigger if exists orders_rate_limit_creation on public.orders;
create trigger orders_rate_limit_creation
before insert on public.orders
for each row execute function public.rate_limit_order_creation();

create or replace function public.rate_limit_return_request()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
begin
  perform public.enforce_rate_limit('return.create', 5, interval '1 day');
  return new;
end;
$$;
drop trigger if exists return_requests_rate_limit_creation on public.return_requests;
create trigger return_requests_rate_limit_creation
before insert on public.return_requests
for each row execute function public.rate_limit_return_request();

-- Audit direct RBAC changes as well as Edge Function-driven changes. RBAC
-- join tables have composite keys, so the generic id-based audit trigger is
-- not suitable here.
create or replace function public.audit_rbac_change()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
declare
  old_payload jsonb := case when tg_op = 'INSERT' then null else to_jsonb(old) end;
  new_payload jsonb := case when tg_op = 'DELETE' then null else to_jsonb(new) end;
  target_id text;
begin
  target_id := coalesce(
    new_payload ->> 'id', new_payload ->> 'user_id', new_payload ->> 'role_id',
    old_payload ->> 'id', old_payload ->> 'user_id', old_payload ->> 'role_id'
  );
  insert into public.audit_logs(actor_id, action, table_name, record_id, old_data, new_data)
  values((select auth.uid()), lower(tg_op), tg_table_name, target_id, old_payload, new_payload);
  return coalesce(new, old);
end;
$$;

do $$
declare table_name text;
begin
  foreach table_name in array array['roles','permissions','user_roles','role_permissions'] loop
    execute format('drop trigger if exists admin_audit_change on public.%I', table_name);
    execute format(
      'create trigger admin_audit_change after insert or update or delete on public.%I for each row execute function public.audit_rbac_change()',
      table_name
    );
  end loop;
end $$;
