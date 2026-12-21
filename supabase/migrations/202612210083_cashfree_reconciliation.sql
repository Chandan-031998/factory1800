begin;

create function public.cashfree_verify_order(merchant text, remote jsonb, attempts jsonb)
returns text language plpgsql security definer set search_path='' as $$
declare
  i public.cashfree_intents;
  o public.orders;
  attempt jsonb;
  remote_id text:=remote->>'provider_id';
  status_name text:=remote->>'status';
  attempt_id text;
  amount integer;
  currency_code text;
  payment_id uuid;
  captured boolean:=false;
  uncertain boolean:=false;
  order_mismatch boolean:=false;
  issue text;
begin
  select * into i from public.cashfree_intents where merchant_id=merchant;
  if not found then
    insert into public.cashfree_exceptions(merchant_id,reference,kind) values(merchant,'order','unknown_order')
      on conflict do nothing;
    return 'unknown';
  end if;
  select * into strict o from public.orders where id=i.order_id for update;
  select * into strict i from public.cashfree_intents where order_id=o.id for update;
  if remote->>'merchant_id' is distinct from merchant or remote->>'environment' is distinct from i.environment
    or nullif(remote_id,'') is null or (i.provider_id is not null and i.provider_id<>remote_id)
  then
    insert into public.cashfree_exceptions(merchant_id,reference,kind,order_id)
      values(merchant,'order','provider_identity_mismatch',o.id) on conflict do nothing;
    return 'exception';
  end if;
  update public.cashfree_intents set provider_id=remote_id,
    provider_status=case when provider_status='PAID' or
      (provider_status in ('EXPIRED','TERMINATED') and status_name in ('ACTIVE','TERMINATION_REQUESTED'))
      then provider_status else status_name end,
    last_checked_at=now() where order_id=o.id;
  if (remote->>'amount_paise')::integer is distinct from o.total_paise or remote->>'currency' is distinct from btrim(o.currency) then
    insert into public.cashfree_exceptions(merchant_id,reference,kind,order_id,amount_paise,currency)
      values(merchant,'order','order_amount_or_currency_mismatch',o.id,(remote->>'amount_paise')::integer,remote->>'currency')
      on conflict do nothing;
    uncertain:=true;
    order_mismatch:=true;
  end if;

  for attempt in select j from jsonb_array_elements(attempts) j order by j->>'observed_at',j->>'id' loop
    attempt_id:=attempt->>'id';
    amount:=(attempt->>'amount_paise')::integer;
    currency_code:=attempt->>'currency';
    if nullif(attempt_id,'') is null or attempt->>'merchant_id' is distinct from merchant
      or amount is null or currency_code is null or attempt->>'status' is null then
      uncertain:=true;
      continue;
    end if;
    if exists(select 1 from public.cashfree_attempts a where a.provider_payment_id=attempt_id and a.order_id<>o.id) then
      insert into public.cashfree_exceptions(merchant_id,reference,kind,order_id)
        values(merchant,attempt_id,'payment_identity_mismatch',o.id) on conflict do nothing;
      uncertain:=true;
      continue;
    end if;
    insert into public.cashfree_attempts(provider_payment_id,order_id,status,amount_paise,currency)
      values(attempt_id,o.id,attempt->>'status',amount,currency_code)
      on conflict(provider_payment_id) do update set status=excluded.status,amount_paise=excluded.amount_paise,
        currency=excluded.currency,observed_at=now()
      where public.cashfree_attempts.order_id=o.id and public.cashfree_attempts.status<>'SUCCESS';
    if not found and not exists(select 1 from public.cashfree_attempts a where a.provider_payment_id=attempt_id and a.order_id=o.id)
    then uncertain:=true; continue; end if;
    if attempt->>'status'<>'SUCCESS' or (attempt->>'captured')::boolean is distinct from true then
      if attempt->>'status' not in ('FAILED','USER_DROPPED','CANCELLED','VOID') then uncertain:=true; end if;
      continue;
    end if;
    captured:=true;
    select p.id into payment_id from public.payments p where p.provider='cashfree' and p.provider_payment_id=attempt_id and p.order_id=o.id;
    if payment_id is not null then continue; end if;
    issue:=case when currency_code<>btrim(o.currency) then 'currency_mismatch'
      when amount<>o.total_paise then 'amount_mismatch'
      when order_mismatch then 'order_requires_reconciliation'
      when i.accepted_payment_id is not null then 'additional_capture'
      when i.state='expired' or o.status='cancelled' or o.inventory_released_at is not null then 'late_capture'
      when o.status<>'pending' then 'unexpected_order_state' end;
    -- Other currencies stay in the exception and attempts register so INR reporting remains comparable.
    if currency_code=btrim(o.currency) and amount>0 then
      insert into public.payments(order_id,provider,provider_payment_id,idempotency_key,amount_paise,currency,status,created_at)
      values(o.id,'cashfree',attempt_id,'cashfree:payment:'||attempt_id,amount,currency_code,'paid',
        coalesce(least(nullif(attempt->>'observed_at','')::timestamptz,now()),now()))
        on conflict(provider,provider_payment_id) do nothing returning id into payment_id;
      if payment_id is null then issue:='payment_identity_mismatch'; end if;
    end if;
    if issue is null and payment_id is not null then
      -- The order lock also serializes the expiry worker. Verify the inventory reservation still exists.
      if exists(select 1 from public.order_items oi left join public.inventory s on s.variant_id=oi.variant_id
        where oi.order_id=o.id and (coalesce(s.quantity_reserved,0)<oi.quantity or not exists(
          select 1 from public.inventory_transactions t where t.reference_type='order' and t.reference_id=o.id
            and t.variant_id=oi.variant_id and t.transaction_type='reservation' and t.quantity_delta=oi.quantity))) then
        issue:='reservation_missing';
      else
        update public.cashfree_intents set state='paid',accepted_payment_id=payment_id where order_id=o.id returning * into i;
        update public.orders set status='confirmed',payment_status='paid' where id=o.id returning * into o;
        insert into public.notifications(user_id,type,title,body,data)
          values(o.user_id,'order.confirmed','Payment verified','Your Factory1800 order is confirmed.',jsonb_build_object('order_id',o.id));
      end if;
    end if;
    if issue is not null then
      insert into public.cashfree_exceptions(merchant_id,reference,kind,order_id,amount_paise,currency)
        values(merchant,attempt_id,issue,o.id,amount,currency_code) on conflict do nothing;
      if i.accepted_payment_id is null and i.state<>'expired' then
        update public.cashfree_intents set state='exception' where order_id=o.id returning * into i;
      end if;
    end if;
  end loop;

  if not captured and not uncertain and i.state='pending' and o.status='pending'
    and i.provider_status is distinct from 'PAID' and status_name in ('EXPIRED','TERMINATED') and not exists(
      select 1 from public.cashfree_attempts a where a.order_id=o.id and a.status not in ('FAILED','USER_DROPPED','CANCELLED','VOID')
    ) then
    perform public.core_move_order_inventory(o.id,false);
    update public.cashfree_intents set state='expired' where order_id=o.id returning * into i;
    update public.orders set status='cancelled',payment_status='failed',inventory_released_at=now() where id=o.id;
    insert into public.notifications(user_id,type,title,body,data)
      values(o.user_id,'order.cancelled','Payment window closed','Your unpaid order was closed and reserved stock was released.',
        jsonb_build_object('order_id',o.id));
  end if;
  return i.state;
end
$$;

create function public.cashfree_receive_event(merchant text, event_id text, event_type text, finished boolean default false)
returns boolean language plpgsql security definer set search_path='' as $$
declare done timestamptz;
begin
  if event_id is null or length(event_id)>240 then raise exception 'Invalid provider event'; end if;
  insert into public.payment_events(provider,provider_event_id,event_type,payload)
    values('cashfree',event_id,event_type,jsonb_build_object('merchant_id',merchant))
    on conflict(provider,provider_event_id) do nothing;
  select processed_at into done from public.payment_events where provider='cashfree' and provider_event_id=event_id for update;
  if finished and done is null then update public.payment_events set processed_at=now()
    where provider='cashfree' and provider_event_id=event_id; end if;
  return done is not null;
end
$$;

create function public.my_cashfree_payment(target uuid) returns jsonb
language sql stable security definer set search_path='' as $$
  select jsonb_build_object('id',o.id,'order_number',o.order_number,'status',o.status,'payment_status',o.payment_status,
    'state',i.state,'expires_at',o.expires_at,'amount_paise',o.total_paise,'paid_paise',p.amount_paise,
    'payment_reference',p.provider_payment_id,'attempt_status',(select a.status from public.cashfree_attempts a
      where a.order_id=o.id order by a.observed_at desc,a.provider_payment_id limit 1))
  from public.orders o join public.cashfree_intents i on i.order_id=o.id
  left join public.payments p on p.id=i.accepted_payment_id
  where o.id=target and o.user_id=auth.uid()
$$;

revoke all on function public.cashfree_verify_order(text,jsonb,jsonb),public.cashfree_receive_event(text,text,text,boolean),
  public.my_cashfree_payment(uuid) from public,anon,authenticated;
grant execute on function public.cashfree_verify_order(text,jsonb,jsonb),public.cashfree_receive_event(text,text,text,boolean) to service_role;
grant execute on function public.my_cashfree_payment(uuid) to authenticated;
commit;
