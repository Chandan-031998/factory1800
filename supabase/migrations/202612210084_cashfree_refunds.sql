begin;

alter table public.cashfree_settings add column refund_enabled boolean not null default false;

create table public.cashfree_refund_requests (
  id uuid primary key default gen_random_uuid(),
  order_id uuid not null references public.cashfree_intents(order_id),
  payment_id uuid not null references public.payments(id),
  return_id uuid references public.return_requests(id),
  operation uuid unique not null,
  amount_paise integer not null check(amount_paise>0),
  actor_id uuid not null,
  state text not null default 'requested' check(state in ('requested','processing','succeeded','rejected')),
  provider_reference text unique,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);
create index cashfree_refund_payments on public.cashfree_refund_requests(payment_id,state);
alter table public.cashfree_refund_requests enable row level security;
revoke all on public.cashfree_refund_requests from public,anon,authenticated;
grant select on public.cashfree_refund_requests to service_role;

create function public.cashfree_reserve_refund(target uuid, case_id uuid, operation_id uuid, amount integer)
returns uuid language plpgsql security definer set search_path='' as $$
declare
  o public.orders;
  r public.cashfree_refund_requests;
  p public.payments;
  cap bigint;
  reserved bigint;
  returned public.return_requests;
begin
  if auth.uid() is null or not public.is_administrator() or coalesce(auth.jwt()->>'aal','')<>'aal2'
  then raise exception 'Finance authorization is required' using errcode='42501'; end if;
  if not exists(select 1 from public.cashfree_settings where singleton and refund_enabled) then raise exception 'Cashfree refunds are disabled'; end if;
  if operation_id is null or amount is null or amount<=0 then raise exception 'Invalid refund request'; end if;
  select * into strict o from public.orders where id=target and payment_method='cashfree' for update;
  select * into r from public.cashfree_refund_requests where operation=operation_id;
  if found then
    if (r.order_id,r.return_id,r.amount_paise) is distinct from (target,case_id,amount) then
      raise exception 'Refund operation does not match original request';
    end if;
    return r.id;
  end if;
  select pay.* into strict p from public.payments pay join public.cashfree_intents i on i.accepted_payment_id=pay.id
    where i.order_id=o.id and i.state='paid' and pay.status='paid' and pay.currency=o.currency;
  if p.created_at<now()-interval '6 months' then raise exception 'Cashfree refund window closed'; end if;
  if exists(select 1 from public.cashfree_exceptions where order_id=o.id and kind='additional_capture') then
    raise exception 'Reconcile multiple captures before using order-level refunds';
  end if;
  if case_id is null then
    if o.status not in ('confirmed','processing','packed') or o.inventory_committed_at is not null or o.inventory_released_at is not null
      or exists(select 1 from public.shipments where order_id=o.id and shipped_at is not null)
      or amount<>p.amount_paise then raise exception 'Cancellation requires an unshipped order and full refund'; end if;
    cap:=p.amount_paise;
  else
    select * into strict returned from public.return_requests where id=case_id and order_id=o.id for update;
    if returned.status<>'completed' or returned.request_type<>'return' then raise exception 'Complete return inspection before refund'; end if;
    select coalesce(sum(refund_cap_paise),0) into cap from public.core_return_lines where return_id=case_id
      and disposition in ('saleable','quarantine','damaged');
  end if;
  select coalesce(sum(amount_paise),0) into reserved from public.cashfree_refund_requests
    where order_id=o.id and return_id is not distinct from case_id and state<>'rejected';
  if reserved+amount>cap then raise exception 'Refund exceeds eligible case amount'; end if;
  select coalesce(sum(amount_paise),0) into reserved from public.cashfree_refund_requests where payment_id=p.id and state<>'rejected';
  if reserved+amount>p.amount_paise then raise exception 'Refund exceeds verified capture'; end if;
  insert into public.cashfree_refund_requests(order_id,payment_id,return_id,operation,amount_paise,actor_id)
    values(target,p.id,case_id,operation_id,amount,auth.uid()) returning * into r;
  return r.id;
end
$$;

create function public.cashfree_guard_refund_ledger() returns trigger
language plpgsql security definer set search_path='' as $$
begin
  if exists(select 1 from public.orders where id=new.order_id and payment_method='cashfree') and not exists(
    select 1 from public.cashfree_refund_requests r where r.order_id=new.order_id and r.payment_id=new.payment_id
      and r.provider_reference=new.provider_refund_id and r.amount_paise=new.amount_paise
      and r.return_id is not distinct from new.return_request_id and r.state='succeeded'
      and new.idempotency_key='cashfree:refund:'||r.id
  ) then raise exception 'Use a verified Cashfree refund operation'; end if;
  return new;
end
$$;
create trigger cashfree_guard_refund_ledger before insert on public.refunds for each row execute function public.cashfree_guard_refund_ledger();

create function public.cashfree_verify_refund(target uuid, remote jsonb) returns text
language plpgsql security definer set search_path='' as $$
declare r public.cashfree_refund_requests; o public.orders; i public.cashfree_intents;
  complete_total bigint; case_total bigint; case_cap bigint; next_status public.payment_status;
begin
  select * into strict r from public.cashfree_refund_requests where id=target;
  select * into strict o from public.orders where id=r.order_id for update;
  select * into strict r from public.cashfree_refund_requests where id=target for update;
  select * into strict i from public.cashfree_intents where order_id=o.id;
  if r.state='succeeded' then return r.state; end if;
  if remote->>'merchant_id' is distinct from i.merchant_id or remote->>'refund_id' is distinct from ('R'||replace(r.id::text,'-',''))
    or (remote->>'amount_paise')::integer is distinct from r.amount_paise or remote->>'currency' is distinct from btrim(o.currency)
    or nullif(remote->>'provider_reference','') is null
    or (r.provider_reference is not null and r.provider_reference is distinct from remote->>'provider_reference')
    or remote->>'payment_id' is distinct from (select provider_payment_id from public.payments where id=r.payment_id)
  then
    insert into public.cashfree_exceptions(merchant_id,reference,kind,order_id)
      values(i.merchant_id,r.id::text,'refund_mismatch',o.id) on conflict do nothing;
    return r.state;
  end if;
  if remote->>'status' in ('PENDING','PENDING_APPROVAL','ONHOLD') and r.state<>'rejected' then
    update public.cashfree_refund_requests set state='processing',updated_at=now(),provider_reference=remote->>'provider_reference' where id=r.id;
    return 'processing';
  elsif remote->>'status' in ('CANCELLED','REJECTED') then
    update public.cashfree_refund_requests set state='rejected',updated_at=now(),provider_reference=remote->>'provider_reference' where id=r.id;
    return 'rejected';
  elsif remote->>'status' is distinct from 'SUCCESS' then return r.state;
  end if;
  if r.state='rejected' then
    insert into public.cashfree_exceptions(merchant_id,reference,kind,order_id)
      values(i.merchant_id,r.id::text,'unexpected_refund_completion',o.id) on conflict do nothing;
    return 'rejected';
  end if;
  update public.cashfree_refund_requests set state='succeeded',updated_at=now(),provider_reference=remote->>'provider_reference' where id=r.id;
  insert into public.refunds(order_id,payment_id,return_request_id,provider_refund_id,idempotency_key,amount_paise,status,reason)
    values(o.id,r.payment_id,r.return_id,remote->>'provider_reference','cashfree:refund:'||r.id,r.amount_paise,'refunded','Verified Cashfree refund');
  select coalesce(sum(amount_paise),0) into complete_total from public.refunds where payment_id=r.payment_id and status='refunded';
  next_status:=case when complete_total>=o.total_paise then 'refunded'::public.payment_status else 'partially_refunded'::public.payment_status end;
  if r.return_id is null then
    perform public.core_move_order_inventory(o.id,false);
    update public.cashfree_intents set state='cancelled_refunded' where order_id=o.id;
    update public.orders set status='cancelled',payment_status=next_status,inventory_released_at=now() where id=o.id;
  else
    select coalesce(sum(amount_paise),0) into case_total from public.refunds where return_request_id=r.return_id and status='refunded';
    select coalesce(sum(refund_cap_paise),0) into case_cap from public.core_return_lines where return_id=r.return_id
      and disposition in ('saleable','quarantine','damaged');
    update public.return_requests set refund_status=case when case_total>=case_cap then 'refunded'::public.payment_status
      else 'partially_refunded'::public.payment_status end where id=r.return_id;
    update public.orders set payment_status=next_status where id=o.id;
  end if;
  insert into public.notifications(user_id,type,title,body,data)
    values(o.user_id,'refund.confirmed','Refund confirmed','Cashfree confirmed your refund.',jsonb_build_object('order_id',o.id,'amount_paise',r.amount_paise));
  return 'succeeded';
end
$$;

create function public.cashfree_block_cancellation_handover() returns trigger
language plpgsql security definer set search_path='' as $$
begin
  if new.shipped_at is not null and (tg_op='INSERT' or old.shipped_at is null) and exists(
    select 1 from public.cashfree_refund_requests r where r.order_id=new.order_id and r.return_id is null
      and r.state in ('requested','processing','succeeded')
  ) then raise exception 'Cashfree cancellation refund prevents handover'; end if;
  return new;
end
$$;
create trigger cashfree_block_cancellation_handover before insert or update of shipped_at on public.shipments
  for each row execute function public.cashfree_block_cancellation_handover();

create or replace function public.my_cashfree_payment(target uuid) returns jsonb
language sql stable security definer set search_path='' as $$
  select jsonb_build_object('id',o.id,'order_number',o.order_number,'status',o.status,'payment_status',o.payment_status,
    'state',i.state,'expires_at',o.expires_at,'amount_paise',o.total_paise,'paid_paise',p.amount_paise,'payment_reference',p.provider_payment_id,
    'attempt_status',(select a.status from public.cashfree_attempts a where a.order_id=o.id order by a.observed_at desc,a.provider_payment_id limit 1),
    'refunds',coalesce((select jsonb_agg(jsonb_build_object('state',r.state,'amount_paise',r.amount_paise,'created_at',r.created_at)
      order by r.created_at) from public.cashfree_refund_requests r where r.order_id=o.id),'[]'::jsonb))
  from public.orders o join public.cashfree_intents i on i.order_id=o.id
  left join public.payments p on p.id=i.accepted_payment_id where o.id=target and o.user_id=auth.uid()
$$;

create function public.cashfree_finance_authorized() returns boolean
language sql stable security definer set search_path='' as $$
  select auth.uid() is not null and public.is_administrator() and coalesce(auth.jwt()->>'aal','')='aal2'
$$;
revoke all on function public.cashfree_finance_authorized() from public,anon,authenticated;
grant execute on function public.cashfree_finance_authorized() to authenticated;

create function public.admin_cashfree_payments(filter text default 'all', page integer default 1)
returns jsonb language plpgsql stable security definer set search_path='' as $$
begin
  if not public.is_administrator() or coalesce(auth.jwt()->>'aal','')<>'aal2' then
    raise exception 'Finance authorization is required' using errcode='42501';
  end if;
  if page not between 1 and 10000 then raise exception 'Invalid page'; end if;
  return (with entries as (
    select o.id,o.order_number,o.email customer,o.total_paise,o.payment_method,i.state,o.payment_status,
      i.merchant_id,i.provider_id,p.provider_payment_id,p.created_at paid_at,
      coalesce((select sum(amount_paise) from public.payments where order_id=o.id and status='paid'),0) received,
      coalesce((select sum(amount_paise) from public.refunds where order_id=o.id and status='refunded'),0) refunded,
      coalesce((select sum(amount_paise) from public.cashfree_refund_requests where order_id=o.id and state in ('requested','processing')),0) refund_pending,
      coalesce((select jsonb_agg(to_jsonb(r) order by created_at) from public.cashfree_refund_requests r where order_id=o.id),'[]') refund_requests,
      coalesce((select jsonb_agg(to_jsonb(a) order by observed_at) from public.cashfree_attempts a where order_id=o.id),'[]') attempts,
      coalesce((select jsonb_agg(e.kind order by recorded_at) from public.cashfree_exceptions e where order_id=o.id),'[]') exceptions
    from public.cashfree_intents i join public.orders o on o.id=i.order_id left join public.payments p on p.id=i.accepted_payment_id
  ), filtered as (
    select * from entries where filter='all' or state=filter or payment_status::text=filter
      or (filter='failed' and state='pending' and attempts @> '[{"status":"FAILED"}]'::jsonb)
      or (filter='refund_pending' and refund_pending>0) or (filter='exception' and exceptions<>'[]'::jsonb)
  ), results as (
    select * from filtered order by order_number desc,id limit 25 offset (page-1)*25
  )
  select jsonb_build_object('count',(select count(*) from filtered),'rows',
    coalesce((select jsonb_agg(to_jsonb(results) order by order_number desc,id) from results),'[]'),
    'unknown_order_exceptions',coalesce((select jsonb_agg(to_jsonb(e)) from (
      select merchant_id,kind,recorded_at from public.cashfree_exceptions where order_id is null order by recorded_at desc limit 25
    ) e),'[]'),
    'cashfree_collections',(select coalesce(sum(received),0) from entries),
    'pending_refunds',(select coalesce(sum(refund_pending),0) from entries),
    'completed_refunds',(select coalesce(sum(refunded),0) from entries),
    'payment_exceptions',(select count(*) from public.cashfree_exceptions)));
end
$$;

revoke all on function public.cashfree_reserve_refund(uuid,uuid,uuid,integer),public.cashfree_verify_refund(uuid,jsonb),
  public.cashfree_guard_refund_ledger(),public.cashfree_block_cancellation_handover(),public.admin_cashfree_payments(text,integer)
  from public,anon,authenticated;
grant execute on function public.cashfree_reserve_refund(uuid,uuid,uuid,integer),public.admin_cashfree_payments(text,integer) to authenticated;
grant execute on function public.cashfree_verify_refund(uuid,jsonb) to service_role;
commit;
