begin;

create sequence public.studio_order_reference_seq;
create function public.studio_next_order_reference() returns text
language sql volatile set search_path = '' as $$
  select 'F18-CO-'||lpad(n,greatest(length(n),6),'0') from (select nextval('public.studio_order_reference_seq')::text as n) seq
$$;
alter table public.customisation_requests add column studio_billing_address jsonb;
alter table public.customisation_production_orders add column order_reference text,
  add column studio_billing_snapshot jsonb, add column studio_issuer_snapshot jsonb;
update public.customisation_production_orders set order_reference=public.studio_next_order_reference();
alter table public.customisation_production_orders alter column order_reference set not null,
  alter column order_reference set default public.studio_next_order_reference(),
  add unique(order_reference), add unique(id,request_id);
alter table public.customisation_categories add column advance_bps integer check (advance_bps between 0 and 10000),
  add column design_review_mode text not null default 'mockup' check (design_review_mode in ('mockup','specification'));
alter table public.customisation_settings
  add column email_notifications boolean not null default false,
  add column minimum_order_quantity integer not null default 1 check (minimum_order_quantity between 1 and 100000),
  add column attachment_max_bytes integer not null default 10485760 check (attachment_max_bytes between 1 and 10485760),
  add column attachment_types text[] not null default array['image/jpeg','image/png','image/webp','application/pdf']
    check (cardinality(attachment_types)>0 and attachment_types <@ array['image/jpeg','image/png','image/webp','application/pdf']::text[]),
  add column cancellation_policy text not null default '' check (length(cancellation_policy)<=6000),
  add column refund_policy text not null default '' check (length(refund_policy)<=6000),
  add column cancellation_limit text not null default 'before_dispatch' check (cancellation_limit in ('before_confirmation','before_production','before_dispatch')),
  add column vendor_balance_gate text not null default 'completed' check (vendor_balance_gate in ('completed','completed_and_customer_paid'));

create table public.customisation_payment_links (
  id uuid primary key default gen_random_uuid(),
  request_id uuid not null references public.customisation_requests(id),
  quotation_id uuid not null references public.customisation_quotations(id),
  customer_id uuid not null references auth.users(id),
  purpose text not null check (purpose in ('advance','full','balance')),
  amount_paise bigint not null check (amount_paise>0),
  status text not null default 'creating' check (status in ('creating','open','paid','expired','cancelled','failed')),
  provider_id text unique,
  checkout_url text,
  created_at timestamptz not null default now(),
  expires_at timestamptz not null default now()+interval '12 hours'
);
create unique index studio_one_active_payment_link on public.customisation_payment_links(request_id) where status in ('creating','open');
create table public.customisation_payment_ledger (
  id uuid primary key default gen_random_uuid(),
  request_id uuid not null references public.customisation_requests(id),
  quotation_id uuid not null references public.customisation_quotations(id),
  link_id uuid references public.customisation_payment_links(id),
  original_payment_id uuid references public.customisation_payment_ledger(id),
  kind text not null check (kind in ('advance','full','balance','refund')),
  provider text not null check (provider in ('manual','razorpay','legacy')),
  external_reference text not null check (length(btrim(external_reference)) between 1 and 160),
  amount_paise bigint not null check (amount_paise>0),
  actor_id uuid references auth.users(id),
  note text check (length(note)<=2000),
  recorded_at timestamptz not null default now(),
  check ((kind='refund')=(original_payment_id is not null))
);
create unique index studio_payment_external_reference on public.customisation_payment_ledger(provider,lower(btrim(external_reference))) where provider<>'legacy';
create unique index studio_payment_one_capture on public.customisation_payment_ledger(link_id) where kind<>'refund';
create index studio_payment_request on public.customisation_payment_ledger(request_id,recorded_at);
create index studio_payment_refunds on public.customisation_payment_ledger(original_payment_id);
create table public.customisation_pending_gateway_refunds (
  gateway_reference text primary key,
  original_reference text not null,
  amount_paise bigint not null check (amount_paise>0),
  recorded_at timestamptz not null default now()
);
create index studio_pending_refund_origin on public.customisation_pending_gateway_refunds(original_reference);
create table public.customisation_payment_events (
  event_id text primary key check (length(event_id) between 1 and 160),
  event_type text not null,
  received_at timestamptz not null default now()
);
create table public.customisation_order_costs (
  id uuid primary key default gen_random_uuid(),
  production_id uuid not null references public.customisation_production_orders(id),
  category text not null check (category in ('manufacturing','materials','packaging','shipping','other')),
  amount_paise bigint not null check (amount_paise between -10000000000 and 10000000000 and amount_paise<>0),
  reference text not null check (length(btrim(reference)) between 1 and 160),
  note text not null check (length(btrim(note)) between 1 and 2000),
  actor_id uuid not null references auth.users(id),
  recorded_at timestamptz not null default now(),
  unique(production_id,reference)
);
create index studio_costs_production on public.customisation_order_costs(production_id);
create table public.customisation_order_service_requests (
  id uuid primary key default gen_random_uuid(),
  request_id uuid not null references public.customisation_requests(id),
  customer_id uuid not null references auth.users(id),
  kind text not null check (kind in ('support','cancellation')),
  body text not null check (length(btrim(body)) between 1 and 4000),
  status text not null default 'pending' check (status in ('pending','resolved','declined')),
  response text check (length(response)<=4000),
  created_at timestamptz not null default now(),
  reviewed_at timestamptz,
  reviewed_by uuid references auth.users(id)
);
create index studio_service_request_lookup on public.customisation_order_service_requests(request_id,created_at);
create unique index studio_pending_cancellation on public.customisation_order_service_requests(request_id) where kind='cancellation' and status='pending';
create table public.customisation_settlement_proofs (
  payment_id uuid primary key references public.customisation_vendor_settlement_payments(id),
  object_path text unique not null,
  reserved_by uuid not null references auth.users(id)
);
create table public.customisation_vendor_payment_adjustments (
  id uuid primary key default gen_random_uuid(),
  settlement_id uuid not null references public.customisation_vendor_settlements(id),
  payment_id uuid not null references public.customisation_vendor_settlement_payments(id),
  amount_paise bigint not null check (amount_paise>0),
  reference text not null check (length(btrim(reference)) between 1 and 160),
  reason text not null check (length(btrim(reason)) between 1 and 2000),
  actor_id uuid not null references auth.users(id),
  recorded_at timestamptz not null default now(),
  unique(settlement_id,reference)
);
create index studio_vendor_adjustment_payment on public.customisation_vendor_payment_adjustments(payment_id);

create table public.customisation_notification_templates (
  event text primary key,
  title text not null check (length(title) between 1 and 140),
  body text not null check (length(body) between 1 and 1000),
  enabled boolean not null default true
);
create table public.customisation_email_outbox (
  notification_id uuid primary key references public.notifications(id) on delete cascade,
  recipient text not null,
  attempts integer not null default 0,
  next_attempt timestamptz not null default now(),
  lease uuid,
  sent_at timestamptz
);
create index studio_email_pending on public.customisation_email_outbox(next_attempt) where sent_at is null;
create table public.customisation_notification_deliveries (
  user_id uuid not null references auth.users(id),
  event text not null references public.customisation_notification_templates(event),
  source text not null,
  created_at timestamptz not null default now(),
  primary key(user_id,event,source)
);
insert into public.customisation_notification_templates(event,title,body) values
 ('submitted','New Custom Studio request','Request {reference} is ready for review.'),
 ('information','Custom Studio needs more information','Check the requested information for {reference}.'),
 ('quotation_sent','Your quotation is ready','Review the quotation for {reference}.'),
 ('quotation_accepted','Custom Studio quotation accepted','The customer accepted the quotation for {reference}.'),
 ('quotation_rejected','Custom Studio quotation decision','The customer declined or requested a revision for {reference}.'),
 ('design_sent','Your design is ready for approval','Review the design for {reference}.'),
 ('design_approved','Custom Studio design approved','The customer approved the design for {reference}.'),
 ('advance','Custom Studio payment received','The required payment for {reference} has been recorded.'),
 ('balance_due','Custom Studio balance due','Please check the remaining payment for {reference}.'),
 ('assignment','New manufacturing assignment','Open your Seller Custom Orders workspace to review {reference}.'),
 ('start','Custom Studio production started','Your order {reference} is in production.'),
 ('delay','Custom Studio delivery date updated','Check the updated delivery estimate for {reference}.'),
 ('quality','Custom Studio quality check complete','Your order {reference} passed its quality check.'),
 ('dispatch','Your custom order shipped','Tracking details are available for {reference}.'),
 ('deliver','Your custom order was delivered','Delivery was recorded for {reference}.'),
 ('settled','Vendor settlement completed','Your settlement for {reference} has been recorded.'),
 ('support','Custom Studio support update','Open {reference} to read the support response.'),
 ('support_received','New Custom Studio support request','Review the customer request for {reference}.');

do $$
declare t text;
begin
  foreach t in array array['customisation_payment_links','customisation_payment_ledger','customisation_payment_events','customisation_pending_gateway_refunds','customisation_email_outbox',
    'customisation_order_costs','customisation_order_service_requests','customisation_settlement_proofs',
    'customisation_vendor_payment_adjustments','customisation_notification_templates','customisation_notification_deliveries']
  loop
    execute format('alter table public.%I enable row level security',t);
    execute format('revoke all on public.%I from public,anon,authenticated,service_role',t);
  end loop;
end $$;

insert into public.customisation_payment_ledger(request_id,quotation_id,kind,provider,external_reference,amount_paise,actor_id,recorded_at)
select p.request_id,p.quotation_id,
  case when p.verified_payment_paise=q.total_paise then 'full' else 'advance' end,
  'legacy',coalesce(nullif(btrim(p.payment_reference),''),p.id::text),p.verified_payment_paise,p.verified_by,p.confirmed_at
from public.customisation_production_orders p join public.customisation_quotations q on q.id=p.quotation_id where p.verified_payment_paise>0;

create function public.studio_payment_totals(target uuid, quote uuid)
returns table(collected bigint,refunded bigint,advance_received bigint) language sql stable security definer set search_path = '' as $$
  select coalesce(sum(amount_paise) filter(where kind<>'refund'),0)::bigint,
    coalesce(sum(amount_paise) filter(where kind='refund'),0)::bigint,
    coalesce(sum(amount_paise) filter(where kind in ('advance','full')),0)::bigint
  from public.customisation_payment_ledger where request_id=target and quotation_id=quote
$$;

create function public.studio_sync_payment_confirmation() returns trigger language plpgsql security definer set search_path = '' as $$
declare t record; q public.customisation_quotations;
begin
  select * into q from public.customisation_quotations where id=new.quotation_id and request_id=new.request_id and status='accepted';
  if not found then raise exception 'An accepted quotation is required' using errcode='22023'; end if;
  select * into t from public.studio_payment_totals(new.request_id,new.quotation_id);
  if t.collected=0 and new.verified_payment_paise>0 then
    if not public.customisation_admin() or exists(select from public.customisation_payment_links where request_id=new.request_id and status in ('creating','open')) then
      raise exception 'A verified, non-duplicated payment is required' using errcode='42501';
    end if;
    insert into public.customisation_payment_ledger(request_id,quotation_id,kind,provider,external_reference,amount_paise,actor_id)
    values(new.request_id,new.quotation_id,case when new.verified_payment_paise=q.total_paise then 'full' else 'advance' end,
      'manual',new.payment_reference,new.verified_payment_paise,auth.uid());
    select * into t from public.studio_payment_totals(new.request_id,new.quotation_id);
  end if;
  select studio_billing_address into new.studio_billing_snapshot from public.customisation_requests where id=new.request_id;
  select jsonb_object_agg(key,value) into new.studio_issuer_snapshot from public.website_settings
    where key in ('business_name','business_address','gst_number','invoice_prefix');
  if coalesce(length(btrim(new.studio_issuer_snapshot->>'business_address')),0)=0
    or (q.tax_paise>0 and coalesce(length(btrim(new.studio_issuer_snapshot->>'gst_number')),0)=0) then
    new.studio_issuer_snapshot:=null;
  end if;
  if new.verified_payment_paise<>t.collected-t.refunded or new.verified_payment_paise not between q.advance_paise and q.total_paise then
    raise exception 'The verified ledger must cover the required advance' using errcode='22023';
  end if;
  return new;
end $$;
create trigger studio_payment_confirmation before insert on public.customisation_production_orders
for each row execute function public.studio_sync_payment_confirmation();

create function public.studio_confirm_paid_order(target uuid, source_actor uuid)
returns void language plpgsql security definer set search_path = '' as $$
declare r public.customisation_requests; q public.customisation_quotations; d public.customisation_designs; t record; last_reference text;
begin
  select * into r from public.customisation_requests where id=target for update;
  if r.status not in ('design_approved','awaiting_payment') then return; end if;
  select * into q from public.customisation_quotations where request_id=target and status='accepted';
  select * into d from public.customisation_designs where request_id=target and status<>'discarded' order by version desc limit 1;
  if q.id is null or d.status is distinct from 'approved' or not exists(
    select from public.customisation_design_approvals where design_id=d.id and customer_id=r.customer_id and decision='approved'
  ) then raise exception 'The current accepted quotation and approved design are required' using errcode='22023'; end if;
  select * into t from public.studio_payment_totals(target,q.id);
  if t.collected-t.refunded<q.advance_paise then return; end if;
  select external_reference into last_reference from public.customisation_payment_ledger
    where request_id=target and quotation_id=q.id and kind<>'refund' order by recorded_at desc,id limit 1;
  insert into public.customisation_production_orders(request_id,quotation_id,design_id,status,payment_reference,verified_payment_paise,verified_by)
    values(target,q.id,d.id,'confirmed',last_reference,t.collected-t.refunded,coalesce(source_actor,r.customer_id));
  update public.customisation_requests set status='confirmed' where id=target;
end $$;

create function public.studio_finance_guard() returns trigger language plpgsql security definer set search_path='' as $$
declare q public.customisation_quotations; t record;
begin
  if tg_table_name='customisation_requests' and new.status='submitted' and old.status='draft' then
    if new.quantity < (select minimum_order_quantity from public.customisation_settings where key='studio') then
      raise exception 'Quantity is below the Custom Studio minimum' using errcode='22023';
    end if;
  elsif tg_table_name='customisation_production_orders' then
    if (old.status='confirmed' and new.status='in_production') or (new.stage='shipped' and old.stage is distinct from new.stage) then
      select * into q from public.customisation_quotations where id=new.quotation_id;
      select * into t from public.studio_payment_totals(new.request_id,q.id);
      if (new.stage='shipped' and old.stage is distinct from new.stage and t.collected-t.refunded<q.total_paise)
        or (old.status='confirmed' and new.status='in_production' and t.collected-t.refunded<q.advance_paise) then
        raise exception 'Collect the required balance before dispatch or advance before production' using errcode='22023';
      end if;
    end if;
  elsif old.status is distinct from new.status and (new.status in ('cancelled','rejected','closed') or
    (old.status in ('design_approved','awaiting_payment') and new.status not in ('confirmed','awaiting_payment','design_approved'))) then
    if exists (select from public.customisation_payment_links where request_id=new.id and status in ('creating','open')) then
      raise exception 'Resolve the open online payment before changing this order' using errcode='22023';
    end if;
  end if;
  return new;
end $$;
create trigger studio_finance_production_guard before update of status,stage on public.customisation_production_orders
for each row execute function public.studio_finance_guard();
create trigger studio_finance_request_guard before update of status on public.customisation_requests
for each row execute function public.studio_finance_guard();

create function public.studio_design_payment_guard() returns trigger language plpgsql security definer set search_path='' as $$
begin
  if new.status in ('draft','sent') and exists (select from public.customisation_payment_links where request_id=new.request_id and status in ('creating','open')) then
    raise exception 'Resolve the open payment before replacing the approved design' using errcode='22023';
  end if;
  return new;
end $$;
create trigger studio_design_payment_guard before insert or update of status on public.customisation_designs
for each row execute function public.studio_design_payment_guard();

alter function public.studio_save_quote(public.customisation_requests,jsonb) rename to studio_save_quote_phase3;
create function public.studio_save_quote(r public.customisation_requests,payload jsonb)
returns uuid language plpgsql security definer set search_path='' as $$
declare advance integer;
begin
  if nullif(payload->>'quote_id','') is null and nullif(payload->>'source_id','') is null and payload->>'advance_bps' is null then
    select advance_bps into advance from public.customisation_categories where id=r.category_id;
    if advance is not null then payload:=payload||jsonb_build_object('advance_bps',advance); end if;
  end if;
  return public.studio_save_quote_phase3(r,payload);
end $$;
revoke all on function public.studio_save_quote(public.customisation_requests,jsonb),
  public.studio_save_quote_phase3(public.customisation_requests,jsonb),public.studio_design_payment_guard()
  from public,anon,authenticated,service_role;

create or replace function public.studio_quote_document(target uuid)
returns jsonb language plpgsql stable security definer set search_path='' as $$
declare q public.customisation_quotations; r public.customisation_requests; company jsonb;
begin
  select x.* into q from public.customisation_quotations x join public.customisation_requests y on y.id=x.request_id
    where x.id=target and (public.customisation_admin() or (y.customer_id=auth.uid() and x.sent_at is not null));
  if not found then raise exception 'Quotation unavailable' using errcode='42501'; end if;
  select * into r from public.customisation_requests where id=q.request_id;
  select jsonb_object_agg(key,value) into company from public.website_settings where key in ('business_name','business_address','gst_number');
  return public.studio_quote_json(q)||jsonb_build_object('company',company,'customer_email',r.contact_email,'delivery_pin',r.delivery_pin);
end $$;

create function public.studio_record_payment(target uuid, operation text, amount bigint, reference text, original uuid default null, remark text default null)
returns uuid language plpgsql security definer set search_path='' as $$
declare r public.customisation_requests; q public.customisation_quotations; t record; previous public.customisation_payment_ledger; recorded uuid; p uuid; debt bigint;
begin
  if not public.customisation_admin() then raise exception 'Administrator verification is required' using errcode='42501'; end if;
  select * into r from public.customisation_requests where id=target for update;
  select * into q from public.customisation_quotations where request_id=target and status='accepted';
  reference:=nullif(btrim(reference),'');
  if r.id is null or q.id is null or operation not in ('payment','refund','confirm_zero') then
    raise exception 'A supported action and accepted quotation are required' using errcode='22023';
  end if;
  if exists (select from public.customisation_payment_links where request_id=target and status in ('creating','open')) then
    raise exception 'Resolve the existing online payment first' using errcode='22023';
  end if;
  select * into t from public.studio_payment_totals(target,q.id);
  if operation='confirm_zero' then
    if q.advance_paise<>0 then raise exception 'This quotation requires an advance' using errcode='22023'; end if;
    perform public.studio_confirm_paid_order(target,auth.uid());
    select id into p from public.customisation_production_orders where request_id=target;
    if p is null then raise exception 'Approve the design before confirming the order' using errcode='22023'; end if;
    return p;
  end if;
  if amount is null or amount<=0 or coalesce(length(reference),0) not between 1 and 160 then
    raise exception 'Enter the verified amount and its transaction reference' using errcode='22023';
  end if;
  if operation='refund' then
    select * into previous from public.customisation_payment_ledger where id=original and request_id=target and provider<>'razorpay' and kind<>'refund';
    if previous.id is null or amount>previous.amount_paise-coalesce((select sum(l.amount_paise) from public.customisation_payment_ledger l where l.original_payment_id=original),0)
      or coalesce(length(btrim(remark)),0) not between 1 and 2000 then raise exception 'Choose the original payment, refundable amount and reason' using errcode='22023'; end if;
    insert into public.customisation_payment_ledger(request_id,quotation_id,kind,provider,external_reference,original_payment_id,amount_paise,actor_id,note)
      values(target,previous.quotation_id,'refund','manual',reference,original,amount,auth.uid(),btrim(remark)) returning id into recorded;
  else
    if r.status not in ('design_approved','awaiting_payment','confirmed','in_production','completed') or amount>q.total_paise-t.collected+t.refunded
      then raise exception 'This order cannot accept that payment' using errcode='22023'; end if;
    debt:=greatest(q.advance_paise-t.collected+t.refunded,0);
    insert into public.customisation_payment_ledger(request_id,quotation_id,kind,provider,external_reference,amount_paise,actor_id,note)
      values(target,q.id,case when t.collected=0 and amount=q.total_paise then 'full' when debt>0 then 'advance' else 'balance' end,
        'manual',reference,amount,auth.uid(),remark) returning id into recorded;
    perform public.studio_confirm_paid_order(target,auth.uid());
  end if;
  return recorded;
end $$;

create function public.studio_gateway_prepare(target uuid, customer uuid, intent text)
returns jsonb language plpgsql security definer set search_path='' as $$
declare r public.customisation_requests; q public.customisation_quotations; t record; a public.customisation_payment_links; debt bigint;
begin
  select * into r from public.customisation_requests where id=target and customer_id=customer for update;
  if not found or r.status not in ('design_approved','awaiting_payment','confirmed','in_production','completed') then
    raise exception 'Online payment is unavailable for this order' using errcode='42501';
  end if;
  select * into a from public.customisation_payment_links where request_id=target and status in ('creating','open');
  if found then
    return to_jsonb(a)||jsonb_build_object('create',false);
  end if;
  select * into q from public.customisation_quotations where request_id=target and status='accepted';
  if q.id is null then raise exception 'Accept a quotation before paying' using errcode='22023'; end if;
  if r.status in ('design_approved','awaiting_payment') and not exists(
    select from public.customisation_designs d join public.customisation_design_approvals x on x.design_id=d.id
    where d.request_id=target and d.status='approved' and x.customer_id=customer and x.decision='approved'
      and not exists(select from public.customisation_designs newer where newer.request_id=target and newer.version>d.version and newer.status<>'discarded')
  ) then raise exception 'Approve the latest design before paying' using errcode='22023'; end if;
  select * into t from public.studio_payment_totals(target,q.id);
  debt:=q.total_paise-t.collected+t.refunded;
  if intent='advance' then debt:=q.advance_paise-t.collected+t.refunded;
  elsif intent<>'full' or intent is null then raise exception 'Select full payment or the required advance' using errcode='22023';
  end if;
  if debt<=0 then raise exception 'No amount is due for this payment' using errcode='22023'; end if;
  insert into public.customisation_payment_links(request_id,quotation_id,customer_id,purpose,amount_paise)
    values(target,q.id,customer,case when intent='advance' then 'advance' when t.collected=0 then 'full' else 'balance' end,debt) returning * into a;
  return to_jsonb(a)||jsonb_build_object('create',true);
end $$;

create function public.studio_gateway_bind(target uuid, provider_order text, checkout text)
returns void language plpgsql security definer set search_path='' as $$
begin
  if provider_order !~ '^plink_[a-zA-Z0-9]+$' or provider_order is null or checkout is null or checkout !~ '^https://(rzp\.io|razorpay\.com)/[^[:space:]]+$'
    then raise exception 'Invalid payment link details' using errcode='22023'; end if;
  update public.customisation_payment_links set provider_id=provider_order,checkout_url=checkout,
    status=case when status='creating' then 'open' else status end
    where id=target and (provider_id is null or provider_id=provider_order);
  if not found then raise exception 'Payment link reservation unavailable' using errcode='22023'; end if;
end $$;

create function public.studio_gateway_abandon(target uuid)
returns void language plpgsql security definer set search_path='' as $$
begin
  update public.customisation_payment_links set status='failed'
    where id=target and status='creating' and provider_id is null and expires_at<now();
end $$;

create function public.studio_gateway_event(event_id text, event_type text, attempt uuid, provider_order text, transaction_ref text,
  amount bigint, currency text, original_ref text default null)
returns void language plpgsql security definer set search_path='' as $$
declare a public.customisation_payment_links; original public.customisation_payment_ledger; t record; total bigint; captured uuid;
begin
  if event_type not in ('captured','expired','cancelled','refund') or event_type is null then raise exception 'Unsupported event' using errcode='22023'; end if;
  if event_type='refund' then
    if transaction_ref is null or transaction_ref !~ '^rfnd_[a-zA-Z0-9]+$' or original_ref is null or original_ref !~ '^pay_[a-zA-Z0-9]+$'
      or amount is null or amount<=0 or currency is distinct from 'INR' then
      raise exception 'Invalid gateway refund' using errcode='22023';
    end if;
    perform pg_advisory_xact_lock(hashtextextended(original_ref,332));
    select * into original from public.customisation_payment_ledger where provider='razorpay' and external_reference=original_ref and kind<>'refund';
    if not found then
      insert into public.customisation_pending_gateway_refunds(gateway_reference,original_reference,amount_paise)
        values(transaction_ref,original_ref,amount) on conflict do nothing;
      return;
    end if;
    perform from public.customisation_requests where id=original.request_id for update;
  else
    if event_type='captured' and transaction_ref is not null then
      perform pg_advisory_xact_lock(hashtextextended(transaction_ref,332));
    end if;
    select * into a from public.customisation_payment_links where id=attempt;
    if not found then return; end if;
    perform from public.customisation_requests where id=a.request_id for update;
    select * into a from public.customisation_payment_links where id=attempt for update;
    if provider_order is null or provider_order !~ '^plink_[a-zA-Z0-9]+$' or
      (a.provider_id is not null and a.provider_id is distinct from provider_order) then
      raise exception 'Payment link does not match this order' using errcode='22023';
    end if;
  end if;
  insert into public.customisation_payment_events(event_id,event_type) values(event_id,event_type) on conflict do nothing;
  if not found then return; end if;
  if event_type in ('expired','cancelled') then
    update public.customisation_payment_links set status=event_type,provider_id=provider_order where id=a.id and status in ('creating','open');
    return;
  end if;
  if amount is null or amount<=0 or currency is distinct from 'INR' or transaction_ref is null then
    raise exception 'Invalid captured transaction details' using errcode='22023';
  end if;
  select id into captured from public.customisation_payment_ledger where provider='razorpay' and external_reference=transaction_ref
    and amount_paise=amount and ((event_type='refund' and original_payment_id=original.id) or (event_type='captured' and link_id=a.id));
  if found then return; end if;
  if event_type='refund' then
    if transaction_ref !~ '^rfnd_[a-zA-Z0-9]+$' or
      amount>original.amount_paise-coalesce((select sum(l.amount_paise) from public.customisation_payment_ledger l where l.original_payment_id=original.id),0)
    then raise exception 'Invalid refund amount or reference' using errcode='22023'; end if;
    insert into public.customisation_payment_ledger(request_id,quotation_id,kind,provider,external_reference,original_payment_id,amount_paise)
      values(original.request_id,original.quotation_id,'refund','razorpay',transaction_ref,original.id,amount);
    return;
  end if;
  select total_paise into total from public.customisation_quotations where id=a.quotation_id and status='accepted';
  select * into t from public.studio_payment_totals(a.request_id,a.quotation_id);
  if a.status not in ('creating','open') or amount<>a.amount_paise or total is null or t.collected-t.refunded+amount>total
    or transaction_ref !~ '^pay_[a-zA-Z0-9]+$' then raise exception 'Captured amount or order state does not match' using errcode='22023'; end if;
  insert into public.customisation_payment_ledger(request_id,quotation_id,link_id,kind,provider,external_reference,amount_paise)
    values(a.request_id,a.quotation_id,a.id,a.purpose,'razorpay',transaction_ref,amount) returning id into captured;
  if (select coalesce(sum(x.amount_paise),0) from public.customisation_pending_gateway_refunds x where x.original_reference=transaction_ref)>amount then
    raise exception 'Queued refunds exceed the captured payment' using errcode='22023';
  end if;
  insert into public.customisation_payment_ledger(request_id,quotation_id,kind,provider,external_reference,original_payment_id,amount_paise,recorded_at)
    select a.request_id,a.quotation_id,'refund','razorpay',x.gateway_reference,captured,x.amount_paise,x.recorded_at
    from public.customisation_pending_gateway_refunds x where x.original_reference=transaction_ref;
  delete from public.customisation_pending_gateway_refunds where original_reference=transaction_ref;
  update public.customisation_payment_links set status='paid',provider_id=provider_order where id=a.id;
  perform public.studio_confirm_paid_order(a.request_id,null);
end $$;

create function public.studio_public_commerce_settings()
returns jsonb language sql stable security definer set search_path='' as $$
  select jsonb_build_object('minimum_order_quantity',minimum_order_quantity,'max_bytes',attachment_max_bytes,'allowed_types',attachment_types,'cancellation_policy',cancellation_policy,
    'refund_policy',refund_policy) from public.customisation_settings where key='studio'
$$;

create function public.studio_attachment_limit() returns trigger language plpgsql security definer set search_path='' as $$
begin
  if not exists(select from public.customisation_settings where key='studio' and
    new.byte_size<=attachment_max_bytes and new.mime_type=any(attachment_types)) then
    raise exception 'This file exceeds the configured size or uses a disabled format' using errcode='22023';
  end if;
  return new;
end $$;
create trigger studio_attachment_limit before insert on public.customisation_attachments
for each row execute function public.studio_attachment_limit();

create function public.studio_can_request_cancellation(request_status text, stage text, policy text)
returns boolean language sql immutable set search_path='' as $$
  select request_status not in ('draft','cancelled','rejected','completed','closed') and case policy
    when 'before_confirmation' then request_status not in ('confirmed','in_production')
    when 'before_production' then request_status<>'in_production'
    else coalesce(stage,'') not in ('shipped','delivered','completed') end
$$;
create function public.studio_order_service(target uuid, operation text, body text, service_id uuid default null)
returns uuid language plpgsql security definer set search_path='' as $$
declare r public.customisation_requests; p public.customisation_production_orders; s public.customisation_order_service_requests;
  can_cancel boolean; result uuid;
begin
  select * into r from public.customisation_requests where id=target and (customer_id=auth.uid() or public.customisation_admin()) for update;
  if not found or r.submitted_at is null or coalesce(length(btrim(body)),0) not between 1 and 4000 then
    raise exception 'Provide details for a submitted request' using errcode='22023';
  end if;
  select * into p from public.customisation_production_orders where request_id=target for update;
  select public.studio_can_request_cancellation(r.status,p.stage,cancellation_limit) into can_cancel from public.customisation_settings where key='studio';
  if operation in ('support','cancellation') then
    if r.customer_id is distinct from auth.uid() or (operation='cancellation' and not can_cancel) then
      raise exception 'This request is unavailable for your account or order stage' using errcode='42501';
    end if;
    insert into public.customisation_order_service_requests(request_id,customer_id,kind,body)
      values(target,r.customer_id,operation,btrim(body)) returning id into result;
  elsif operation in ('resolve','decline') and public.customisation_admin() then
    select * into s from public.customisation_order_service_requests where id=service_id and request_id=target and status='pending' for update;
    if not found then raise exception 'Support request unavailable' using errcode='22023'; end if;
    if s.kind='cancellation' and operation='resolve' then
      if not can_cancel then raise exception 'The order is past its cancellation cutoff' using errcode='22023'; end if;
      if p.status='in_production' then
        update public.customisation_production_orders set status='cancelled',cancelled_at=now() where id=p.id;
        update public.customisation_requests set status='cancelled' where id=target;
      else
        perform public.customisation_workflow_action(target,'cancel',jsonb_build_object('note',body));
      end if;
    end if;
    update public.customisation_order_service_requests set status=case when operation='resolve' then 'resolved' else 'declined' end,
      reviewed_at=now(),reviewed_by=auth.uid(),response=btrim(studio_order_service.body) where id=s.id returning id into result;
  else raise exception 'This support action is unavailable' using errcode='42501'; end if;
  return result;
end $$;

create function public.studio_order_billing(target uuid, address jsonb)
returns void language plpgsql security definer set search_path='' as $$
declare r public.customisation_requests; billing jsonb;
begin
  select * into r from public.customisation_requests where id=target and customer_id=auth.uid() for update;
  if not found or r.submitted_at is null or r.status not in ('design_approved','awaiting_payment')
    or exists(select from public.customisation_payment_links where request_id=target and status in ('creating','open'))
    or exists(select from public.customisation_production_orders where request_id=target) then
    raise exception 'Billing details can be updated before checkout and confirmation' using errcode='42501';
  end if;
  billing:=jsonb_build_object('name',nullif(btrim(address->>'name'),''),'line1',nullif(btrim(address->>'line1'),''),
    'city',nullif(btrim(address->>'city'),''),'state',nullif(btrim(address->>'state'),''),'pin',nullif(btrim(address->>'pin'),''));
  if coalesce(length(billing->>'name'),0) not between 1 and 120 or coalesce(length(billing->>'line1'),0) not between 1 and 300
    or coalesce(length(billing->>'city'),0) not between 1 and 100 or coalesce(length(billing->>'state'),0) not between 1 and 100
    or coalesce(billing->>'pin','') !~ '^[1-9][0-9]{5}$' then raise exception 'Enter a complete billing address' using errcode='22023'; end if;
  update public.customisation_requests set studio_billing_address=billing where id=target;
end $$;
revoke all on function public.studio_order_billing(uuid,jsonb) from public,anon,authenticated,service_role;
grant execute on function public.studio_order_billing(uuid,jsonb) to authenticated;

create function public.studio_order_reference_lookup(reference text)
returns uuid language sql stable security definer set search_path='' as $$
  select r.id from public.customisation_requests r left join public.customisation_production_orders p on p.request_id=r.id
    where r.customer_id=auth.uid() and (r.reference=$1 or p.order_reference=$1)
$$;

create function public.studio_commerce_detail(target uuid)
returns jsonb language plpgsql stable security definer set search_path='' as $$
declare r public.customisation_requests; p public.customisation_production_orders; q public.customisation_quotations; t record; s public.customisation_settings;
  admin boolean:=public.customisation_admin(); path text;
begin
  select * into r from public.customisation_requests where id=target and (customer_id=auth.uid() or admin);
  if not found then raise exception 'Order unavailable' using errcode='42501'; end if;
  select * into p from public.customisation_production_orders where request_id=target;
  select * into q from public.customisation_quotations where request_id=target and status='accepted';
  select * into t from public.studio_payment_totals(target,q.id);
  select * into s from public.customisation_settings where key='studio';
  select coalesce(to_jsonb(m)->>'url',to_jsonb(m)->>'storage_path') into path
    from public.product_images m where m.product_id=r.product_id order by m.sort_order,m.id limit 1;
  return jsonb_build_object('request_reference',r.reference,'order_reference',p.order_reference,'quote_id',q.id,'product_image',path,'billing_address',coalesce(p.studio_billing_snapshot,r.studio_billing_address),
    'total_paise',q.total_paise,'tax_paise',q.tax_paise,'advance_paise',q.advance_paise,'advance_received_paise',least(q.advance_paise,greatest(t.collected-t.refunded,0)),
    'collected_paise',t.collected,'refunded_paise',t.refunded,'balance_paise',greatest(q.total_paise-t.collected+t.refunded,0),
    'stage',p.stage,'status',r.status,'confirmed_at',p.confirmed_at,'ready_to_pay',q.id is not null and r.status in ('design_approved','awaiting_payment','confirmed','in_production','completed'),
    'open_checkout',(select jsonb_build_object('intent',case when purpose='advance' then 'advance' else 'full' end,'amount_paise',amount_paise)
      from public.customisation_payment_links where request_id=target and status in ('creating','open')),
    'can_cancel',public.studio_can_request_cancellation(r.status,p.stage,s.cancellation_limit),'cancellation_policy',s.cancellation_policy,'refund_policy',s.refund_policy,
    'costs',case when admin then coalesce((select jsonb_agg(to_jsonb(c) order by c.recorded_at) from public.customisation_order_costs c where c.production_id=p.id),'[]') end,
    'payments',coalesce((select jsonb_agg(jsonb_build_object('id',l.id,'kind',l.kind,'provider',l.provider,'amount_paise',l.amount_paise,
      'reference',l.external_reference,'recorded_at',l.recorded_at) order by l.recorded_at,l.id) from public.customisation_payment_ledger l where l.request_id=target),'[]'),
    'service',coalesce((select jsonb_agg(jsonb_build_object('id',x.id,'kind',x.kind,'status',x.status,'body',x.body,'response',x.response,
      'created_at',x.created_at,'reviewed_at',x.reviewed_at) order by x.created_at desc) from public.customisation_order_service_requests x where x.request_id=target),'[]'),
    'timeline',coalesce((select jsonb_agg(x order by x.at,x.step) from (
      select distinct on (step) step,at from (
        select case status when 'submitted' then 'Request received' when 'under_review' then 'Under review'
          when 'quotation_sent' then 'Quotation received' when 'design_approved' then 'Design approved' when 'confirmed' then 'Order confirmed'
          when 'in_production' then 'In production' when 'cancelled' then 'Cancelled' end step,created_at as at
        from public.customisation_status_history where request_id=target
        union all
        select case stage when 'quality_inspection' then 'Quality check' when 'ready_for_dispatch' then 'Ready for dispatch'
          when 'shipped' then 'Shipped' when 'delivered' then 'Delivered' end,created_at
        from public.customisation_production_updates where production_id=p.id and kind in ('stage','shipment')
      ) h where step is not null order by step,at desc
    ) x),'[]'));
end $$;

create function public.studio_customer_metrics()
returns jsonb language sql stable security definer set search_path='' as $$
  select jsonb_build_object('requests',count(*),'quotations',count(*) filter(where r.status='quotation_sent'),
    'designs',count(*) filter(where r.status='awaiting_design_approval'),'payment',count(*) filter(where r.status in ('design_approved','awaiting_payment') or
      (r.status in ('confirmed','in_production','completed') and q.total_paise>t.collected-t.refunded)),
    'active',count(*) filter(where r.status in ('confirmed','in_production')),'completed',count(*) filter(where r.status='completed'))
  from public.customisation_requests r
    left join public.customisation_quotations q on q.request_id=r.id and q.status='accepted'
    cross join lateral public.studio_payment_totals(r.id,q.id) t
  where r.customer_id=auth.uid() and r.submitted_at is not null
$$;

create function public.studio_record_cost(target uuid, component text, amount bigint, reference text, explanation text)
returns uuid language plpgsql security definer set search_path='' as $$
declare recorded uuid;
begin
  if not public.customisation_admin() then raise exception 'Administrator verification is required' using errcode='42501'; end if;
  insert into public.customisation_order_costs(production_id,category,amount_paise,reference,note,actor_id)
    select p.id,component,amount,btrim(reference),btrim(explanation),auth.uid()
    from public.customisation_production_orders p where p.request_id=target returning id into recorded;
  if recorded is null then raise exception 'Confirm the order before recording actual costs' using errcode='22023'; end if;
  return recorded;
end $$;

create function public.studio_ledger_immutable() returns trigger language plpgsql set search_path='' as $$
begin
  raise exception 'Financial entries are immutable. Record a separate adjustment.' using errcode='55000';
end $$;
create trigger studio_payment_immutable before update or delete on public.customisation_payment_ledger
for each row execute function public.studio_ledger_immutable();
create trigger studio_cost_immutable before update or delete on public.customisation_order_costs
for each row execute function public.studio_ledger_immutable();
create trigger studio_payout_immutable before update or delete on public.customisation_vendor_settlement_payments
for each row execute function public.studio_ledger_immutable();
create trigger studio_vendor_adjustment_immutable before update or delete on public.customisation_vendor_payment_adjustments
for each row execute function public.studio_ledger_immutable();

create function public.studio_settlement_rule() returns trigger language plpgsql security definer set search_path='' as $$
declare p public.customisation_production_orders; t record; total bigint;
begin
  if new.kind='balance' and exists(select from public.customisation_settings where key='studio' and vendor_balance_gate='completed_and_customer_paid') then
    select p0.* into p from public.customisation_production_orders p0 join public.customisation_vendor_settlements s on s.production_id=p0.id where s.id=new.settlement_id;
    select total_paise into total from public.customisation_quotations where id=p.quotation_id;
    select * into t from public.studio_payment_totals(p.request_id,p.quotation_id);
    if t.collected-t.refunded<total then raise exception 'The customer balance must be paid before vendor settlement' using errcode='22023'; end if;
  end if;
  return new;
end $$;
create trigger studio_settlement_rule before insert on public.customisation_vendor_settlement_payments
for each row execute function public.studio_settlement_rule();

create function public.studio_settlement_adjust(payment uuid, amount bigint, reference text, reason text)
returns uuid language plpgsql security definer set search_path='' as $$
declare l public.customisation_vendor_settlement_payments; recorded uuid;
begin
  if not public.customisation_admin() then raise exception 'Administrator verification is required' using errcode='42501'; end if;
  select * into l from public.customisation_vendor_settlement_payments where id=payment;
  if not found then raise exception 'Payment unavailable' using errcode='22023'; end if;
  perform from public.customisation_vendor_settlements where id=l.settlement_id for update;
  if amount is null or amount<=0 or amount>l.amount_paise-coalesce((
    select sum(amount_paise) from public.customisation_vendor_payment_adjustments where payment_id=payment),0)
    then raise exception 'Adjustment exceeds the unreversed payment' using errcode='22023'; end if;
  insert into public.customisation_vendor_payment_adjustments(settlement_id,payment_id,amount_paise,reference,reason,actor_id)
    values(l.settlement_id,l.id,amount,btrim(reference),btrim(reason),auth.uid()) returning id into recorded;
  update public.customisation_vendor_settlements set paid_paise=paid_paise-amount,
    advance_paise=advance_paise-case when l.kind='advance' then amount else 0 end where id=l.settlement_id;
  return recorded;
end $$;

insert into storage.buckets(id,name,public,file_size_limit,allowed_mime_types)
values('customisation-settlement-proofs','customisation-settlement-proofs',false,10485760,array['application/pdf','image/jpeg','image/png','image/webp']);
create function public.studio_proof_access(path text)
returns boolean language sql stable security definer set search_path='' as $$
  select public.customisation_admin() and exists(select from public.customisation_settlement_proofs where object_path=path)
$$;
create policy studio_proof_admin_read on storage.objects for select to authenticated
  using(bucket_id='customisation-settlement-proofs' and public.studio_proof_access(name));
create policy studio_proof_admin_write on storage.objects for insert to authenticated
  with check(bucket_id='customisation-settlement-proofs' and public.studio_proof_access(name));
create policy studio_proof_read_scope on storage.objects as restrictive for select to anon,authenticated
  using(bucket_id<>'customisation-settlement-proofs' or public.studio_proof_access(name));
create policy studio_proof_write_scope on storage.objects as restrictive for insert to anon,authenticated
  with check(bucket_id<>'customisation-settlement-proofs' or public.studio_proof_access(name));
create policy studio_proof_immutable_update on storage.objects as restrictive for update to anon,authenticated
  using(bucket_id<>'customisation-settlement-proofs') with check(bucket_id<>'customisation-settlement-proofs');
create policy studio_proof_immutable_delete on storage.objects as restrictive for delete to anon,authenticated
  using(bucket_id<>'customisation-settlement-proofs');

create function public.studio_settlement_proof(payment uuid)
returns text language plpgsql security definer set search_path='' as $$
declare path text;
begin
  if not public.customisation_admin() then raise exception 'Administrator verification is required' using errcode='42501'; end if;
  insert into public.customisation_settlement_proofs(payment_id,object_path,reserved_by)
    values(payment,payment::text||'/proof',auth.uid()) on conflict do nothing;
  select object_path into path from public.customisation_settlement_proofs where payment_id=payment;
  return path;
end $$;
create function public.studio_settlement_extras(target uuid)
returns jsonb language plpgsql stable security definer set search_path='' as $$
declare s public.customisation_vendor_settlements; admin boolean:=public.customisation_admin();
begin
  select * into s from public.customisation_vendor_settlements where id=target and (admin or public.studio_vendor_member(vendor_id));
  if not found then raise exception 'Settlement unavailable' using errcode='42501'; end if;
  return jsonb_build_object('adjustments',coalesce((select jsonb_agg(jsonb_build_object('id',a.id,'amount_paise',a.amount_paise,
    'reference',a.reference,'reason',a.reason,'recorded_at',a.recorded_at) order by a.recorded_at,a.id)
    from public.customisation_vendor_payment_adjustments a where a.settlement_id=target),'[]'),
    'proofs',case when admin then coalesce((select jsonb_object_agg(f.payment_id,f.object_path) from public.customisation_settlement_proofs f
      join public.customisation_vendor_settlement_payments l on l.id=f.payment_id
      join storage.objects o on o.name=f.object_path and o.bucket_id='customisation-settlement-proofs' where l.settlement_id=target),'{}') end);
end $$;

create function public.studio_vendor_outstanding(page_number integer default 0)
returns jsonb language plpgsql stable security definer set search_path='' as $$
begin
  if not public.customisation_admin() then raise exception 'Administrator verification is required' using errcode='42501'; end if;
  if page_number is null or page_number<0 or page_number>10000 then raise exception 'Invalid settlement page' using errcode='22023'; end if;
  return (select coalesce(jsonb_agg(to_jsonb(x) order by x.outstanding desc,x.order_reference),'[]') from (
    select p.request_id,p.order_reference,v.store_name vendor,s.payable_paise payable,s.paid_paise paid,s.outstanding_paise outstanding,p.status
    from public.customisation_vendor_settlements s join public.customisation_production_orders p on p.id=s.production_id
      join public.vendors v on v.id=s.vendor_id where s.outstanding_paise>0
    order by s.outstanding_paise desc,p.order_reference limit 26 offset page_number*25
  ) x);
end $$;
revoke all on function public.studio_vendor_outstanding(integer) from public,anon,authenticated,service_role;
grant execute on function public.studio_vendor_outstanding(integer) to authenticated;

create function public.studio_financial_report(first_day date,last_day date,report_group text)
returns jsonb language plpgsql stable security definer set search_path='' as $$
declare result jsonb;
begin
  if not public.customisation_admin() then raise exception 'Administrator verification is required' using errcode='42501'; end if;
  if first_day is null or last_day is null or last_day<first_day or last_day-first_day>1827
    or report_group is null or report_group not in ('day','month','year','category','product','vendor') then
    raise exception 'Choose a date range of up to five years and a reporting view' using errcode='22023';
  end if;
  with orders as (
    select p.id,r.id request_id,q.id quotation_id,q.total_paise,q.tax_paise,q.discount_paise,p.status,
      coalesce(sh.delivered_on,timezone('Asia/Kolkata',p.completed_at)::date) delivery_day,
      timezone('Asia/Kolkata',p.confirmed_at)::date confirmation_day,
      r.category_label,r.product_name,coalesce(v.store_name,'Factory1800') vendor,
      coalesce(s.payable_paise,0) payable,coalesce(s.outstanding_paise,0) vendor_outstanding,
      t.collected,t.refunded
    from public.customisation_requests r join public.customisation_quotations q on q.request_id=r.id and q.status='accepted'
      left join public.customisation_production_orders p on p.request_id=r.id and p.quotation_id=q.id
      left join public.customisation_vendor_settlements s on s.production_id=p.id
      left join public.vendors v on v.id=s.vendor_id
      left join public.customisation_shipments sh on sh.production_id=p.id
      cross join lateral public.studio_payment_totals(r.id,q.id) t
  ), entries as (
    select o.*,o.confirmation_day as event_day,case when o.status<>'cancelled' then o.total_paise else 0 end order_value,
      case when o.status<>'cancelled' then o.discount_paise else 0 end discount,
      case when o.status<>'cancelled' then greatest(o.total_paise-o.collected+o.refunded,0) else 0 end outstanding,
      o.payable as vendor_payable,o.vendor_outstanding as unpaid_vendor,0::bigint received,0::bigint refund,0::bigint vendor_paid,
      0::numeric revenue,0::bigint vendor_cost,0::bigint manufacturing,0::bigint materials,0::bigint packaging,0::bigint shipping,0::bigint other
      from orders o
    union all select o.*,o.delivery_day,0,0,0,0,0,0,0,0,o.total_paise-o.tax_paise,o.payable,0,0,0,0,0
      from orders o where o.delivery_day is not null and o.status<>'cancelled'
    union all select o.*,timezone('Asia/Kolkata',l.recorded_at)::date,0,0,0,0,0,
      case when l.kind<>'refund' then l.amount_paise else 0 end,case when l.kind='refund' then l.amount_paise else 0 end,0,
      case when l.kind='refund' and o.delivery_day is not null and o.status<>'cancelled' then
        -round(l.amount_paise*(o.total_paise-o.tax_paise)::numeric/nullif(o.total_paise,0)) else 0 end,0,0,0,0,0,0
      from orders o join public.customisation_payment_ledger l on l.request_id=o.request_id and l.quotation_id=o.quotation_id
    union all select o.*,timezone('Asia/Kolkata',c.recorded_at)::date,0,0,0,0,0,0,0,0,0,0,
      case when c.category='manufacturing' then c.amount_paise else 0 end,case when c.category='materials' then c.amount_paise else 0 end,
      case when c.category='packaging' then c.amount_paise else 0 end,case when c.category='shipping' then c.amount_paise else 0 end,
      case when c.category='other' then c.amount_paise else 0 end
      from orders o join public.customisation_order_costs c on c.production_id=o.id
    union all select o.*,timezone('Asia/Kolkata',l.recorded_at)::date,0,0,0,0,0,0,0,l.amount_paise,0,0,0,0,0,0,0
      from orders o join public.customisation_vendor_settlements s on s.production_id=o.id
      join public.customisation_vendor_settlement_payments l on l.settlement_id=s.id
    union all select o.*,timezone('Asia/Kolkata',a.recorded_at)::date,0,0,0,0,0,0,0,-a.amount_paise,0,0,0,0,0,0,0
      from orders o join public.customisation_vendor_settlements s on s.production_id=o.id
      join public.customisation_vendor_payment_adjustments a on a.settlement_id=s.id
  ), grouped as (
    select case report_group when 'day' then event_day::text when 'month' then to_char(event_day,'YYYY-MM') when 'year' then to_char(event_day,'YYYY')
      when 'category' then coalesce(category_label,'Uncategorised') when 'product' then coalesce(product_name,'Custom design') else vendor end as label,
      sum(order_value) order_value,sum(received) collected,sum(outstanding) outstanding,sum(discount) discounts,sum(refund) refunds,
      sum(vendor_payable) vendor_payable,sum(unpaid_vendor) unpaid_vendor,sum(vendor_paid) vendor_paid,sum(revenue) revenue,sum(vendor_cost) vendor_cost,
      sum(manufacturing) manufacturing,sum(materials) materials,sum(packaging) packaging,sum(shipping) shipping,sum(other) other
    from entries where event_day between first_day and last_day group by 1
  )
  select coalesce(jsonb_agg(to_jsonb(g)||jsonb_build_object('gross_profit',revenue-vendor_cost-manufacturing-materials-packaging-shipping-other,
    'margin_pct',round(100*(revenue-vendor_cost-manufacturing-materials-packaging-shipping-other)/nullif(revenue,0),2)) order by label),'[]')
    into result from grouped g;
  return result;
end $$;

create function public.studio_notice(recipient uuid, event_name text, event_source text, target uuid, vendor uuid default null)
returns void language plpgsql security definer set search_path='' as $$
declare template public.customisation_notification_templates; reference text;
begin
  if recipient is null then return; end if;
  select * into template from public.customisation_notification_templates where event=event_name and enabled;
  if not found then return; end if;
  select coalesce(p.order_reference,r.reference) into reference from public.customisation_requests r
    left join public.customisation_production_orders p on p.request_id=r.id where r.id=target;
  insert into public.customisation_notification_deliveries(user_id,event,source) values(recipient,event_name,event_source) on conflict do nothing;
  if found then
    insert into public.notifications(user_id,type,title,body,data) values(recipient,'studio.'||event_name,template.title,
      replace(template.body,'{reference}',coalesce(reference,'Custom Studio')),
      jsonb_build_object('customisation_request_id',target,'vendor_id',vendor,
        'audience',case when vendor is not null then 'vendor' when event_name in ('submitted','quotation_accepted','quotation_rejected','design_approved','support_received') then 'admin' else 'customer' end));
  end if;
end $$;

create function public.studio_existing_notice_template() returns trigger language plpgsql security definer set search_path='' as $$
declare t public.customisation_notification_templates; name text; reference text;
begin
  name:=case new.type when 'studio.information' then 'information' when 'studio.send_quote' then 'quotation_sent'
    when 'studio.send_design' then 'design_sent' when 'studio.start_production' then 'start' end;
  if name is null then return new; end if;
  select * into t from public.customisation_notification_templates where event=name and enabled;
  if not found then return null; end if;
  select coalesce(p.order_reference,r.reference) into reference from public.customisation_requests r
    left join public.customisation_production_orders p on p.request_id=r.id
    where r.id=(new.data->>'customisation_request_id')::uuid;
  new.title:=t.title;
  new.body:=replace(t.body,'{reference}',coalesce(reference,'Custom Studio'));
  return new;
end $$;
create trigger studio_existing_notice_template before insert on public.notifications
for each row when (new.type in ('studio.information','studio.send_quote','studio.send_design','studio.start_production'))
execute function public.studio_existing_notice_template();

create function public.studio_commerce_notify() returns trigger language plpgsql security definer set search_path='' as $$
declare p public.customisation_production_orders; r public.customisation_requests; x uuid; target uuid; vendor uuid; name text; source text;
begin
  if tg_table_name='customisation_requests' then
    if old.status is not distinct from new.status then return null; end if;
    name:=case new.status when 'submitted' then 'submitted' when 'quotation_accepted' then 'quotation_accepted'
      when 'quotation_rejected' then 'quotation_rejected' when 'design_approved' then 'design_approved' end;
    if name is null then return null; end if;
    select id::text into source from public.customisation_status_history where request_id=new.id and status=new.status order by created_at desc,id desc limit 1;
    for x in select ur.user_id from public.user_roles ur join public.roles e on e.id=ur.role_id where e.code='administrator' loop
      perform public.studio_notice(x,name,coalesce(source,new.id::text),new.id);
    end loop;
    return null;
  elsif tg_table_name='customisation_vendor_assignments' then
    for x in select u.user_id from public.vendor_users u where u.vendor_id=new.vendor_id loop
      perform public.studio_notice(x,'assignment',new.id::text,new.request_id,new.vendor_id);
    end loop;
    return null;
  elsif tg_table_name='customisation_production_orders' then
    select * into r from public.customisation_requests where id=new.request_id;
    if new.verified_payment_paise>0 then perform public.studio_notice(r.customer_id,'advance',new.id::text,r.id); end if;
    if exists(select from public.customisation_quotations where id=new.quotation_id and new.verified_payment_paise<total_paise) then
      perform public.studio_notice(r.customer_id,'balance_due',new.id::text,r.id);
    end if;
    return null;
  elsif tg_table_name='customisation_shipments' then
    select request_id into target from public.customisation_production_orders where id=new.production_id;
    if new.dispatched_on is not null and (tg_op='INSERT' or old.dispatched_on is null) then name:='dispatch'; end if;
    if new.delivered_on is not null and (tg_op='INSERT' or old.delivered_on is null) then name:='deliver'; end if;
  elsif tg_table_name='customisation_quality_inspections' then
    select request_id into target from public.customisation_production_orders where id=new.production_id;
    if new.status='passed' and old.status<>'passed' then name:='quality'; end if;
  elsif tg_table_name='customisation_production_updates' then
    select request_id into target from public.customisation_production_orders where id=new.production_id;
    if new.kind='extension' and new.review_status='approved' and old.review_status<>'approved' then name:='delay'; end if;
  elsif tg_table_name='customisation_vendor_settlements' then
    if new.outstanding_paise=0 and old.outstanding_paise>0 then
      select request_id into target from public.customisation_production_orders where id=new.production_id;
      for x in select u.user_id from public.vendor_users u where u.vendor_id=new.vendor_id loop
        perform public.studio_notice(x,'settled',new.id::text||':'||new.paid_paise,target,new.vendor_id);
      end loop;
    end if;
    return null;
  elsif tg_table_name='customisation_order_service_requests' then
    target:=new.request_id;
    if tg_op='INSERT' then
      for x in select ur.user_id from public.user_roles ur join public.roles e on e.id=ur.role_id where e.code='administrator' loop
        perform public.studio_notice(x,'support_received',new.id::text,target);
      end loop;
      return null;
    elsif new.status is distinct from old.status then name:='support'; end if;
  end if;
  if name is not null then
    select * into r from public.customisation_requests where id=target;
    perform public.studio_notice(r.customer_id,name,coalesce(to_jsonb(new)->>'id',target::text),target);
  end if;
  return null;
end $$;
create trigger studio_notify_request after update of status on public.customisation_requests for each row execute function public.studio_commerce_notify();
create trigger studio_notify_assignment after insert on public.customisation_vendor_assignments for each row execute function public.studio_commerce_notify();
create trigger studio_notify_payment after insert on public.customisation_production_orders for each row execute function public.studio_commerce_notify();
create trigger studio_notify_shipment after insert or update on public.customisation_shipments for each row execute function public.studio_commerce_notify();
create trigger studio_notify_quality after update of status on public.customisation_quality_inspections for each row execute function public.studio_commerce_notify();
create trigger studio_notify_delay after update of review_status on public.customisation_production_updates for each row execute function public.studio_commerce_notify();
create trigger studio_notify_settlement after update on public.customisation_vendor_settlements for each row execute function public.studio_commerce_notify();
create trigger studio_notify_support after insert or update of status on public.customisation_order_service_requests for each row execute function public.studio_commerce_notify();

create function public.studio_commerce_settings(payload jsonb default null)
returns jsonb language plpgsql security definer set search_path='' as $$
declare s public.customisation_settings; template jsonb; c uuid;
begin
  if not public.customisation_admin() then raise exception 'Administrator verification is required' using errcode='42501'; end if;
  if payload is not null then
    if jsonb_typeof(payload)<>'object' or octet_length(payload::text)>65536 then raise exception 'Invalid settings' using errcode='22023'; end if;
    if payload ? 'category_id' then
      c:=(payload->>'category_id')::uuid;
      update public.customisation_categories set advance_bps=(payload->>'advance_bps')::int,
        design_review_mode=coalesce(payload->>'design_review_mode',design_review_mode) where id=c;
      if not found then raise exception 'Category unavailable' using errcode='22023'; end if;
    elsif payload ? 'template' then
      template:=payload->'template';
      update public.customisation_notification_templates set title=btrim(template->>'title'),body=btrim(template->>'body'),
        enabled=(template->>'enabled')::boolean where event=template->>'event';
      if not found then raise exception 'Notification template unavailable' using errcode='22023'; end if;
      insert into public.audit_logs(actor_id,action,table_name,record_id,new_data)
        values(auth.uid(),'studio.notification_template','customisation_notification_templates',template->>'event',template);
    else
      update public.customisation_settings set email_notifications=(payload->>'email_notifications')::boolean,minimum_order_quantity=(payload->>'minimum_order_quantity')::int,attachment_max_bytes=(payload->>'max_bytes')::int,
        attachment_types=array(select jsonb_array_elements_text(payload->'allowed_types')),
        cancellation_policy=coalesce(payload->>'cancellation_policy',''),refund_policy=coalesce(payload->>'refund_policy',''),
        cancellation_limit=payload->>'cancellation_limit',vendor_balance_gate=payload->>'vendor_balance_gate' where key='studio';
    end if;
  end if;
  select * into s from public.customisation_settings where key='studio';
  return public.studio_public_commerce_settings()||jsonb_build_object('cancellation_limit',s.cancellation_limit,'vendor_balance_gate',s.vendor_balance_gate,'email_notifications',s.email_notifications,
    'templates',(select jsonb_agg(to_jsonb(t) order by t.event) from public.customisation_notification_templates t),
    'categories',(select jsonb_agg(jsonb_build_object('id',id,'label',label,'advance_bps',advance_bps,'design_review_mode',design_review_mode) order by sort_order,id)
      from public.customisation_categories where is_active));
end $$;

create function public.studio_send_specification(target uuid, design uuid)
returns void language plpgsql security definer set search_path='' as $$
declare r public.customisation_requests;
begin
  if not public.customisation_admin() then raise exception 'Administrator verification is required' using errcode='42501'; end if;
  select * into r from public.customisation_requests where id=target for update;
  if not found or r.status not in ('design_preparation','awaiting_design_approval','design_revision_requested','design_approved','awaiting_payment')
    or not exists(select from public.customisation_quotations where request_id=target and status='accepted')
    or not exists(select from public.customisation_categories where id=r.category_id and design_review_mode='specification')
    or not exists(select from public.customisation_designs where id=design and request_id=target and status='draft') then
    raise exception 'This request requires the configured design preview or has no draft specification' using errcode='22023';
  end if;
  perform public.studio_assert_uploaded(design,null);
  update public.customisation_designs set status='superseded' where request_id=target and status='sent';
  update public.customisation_designs set status='sent',sent_at=now() where id=design;
  update public.customisation_requests set status='awaiting_design_approval' where id=target;
  insert into public.customisation_workflow_events(request_id,actor_id,operation,details)
    values(target,auth.uid(),'send_specification',jsonb_build_object('record_id',design,'previous_status',r.status,'status','awaiting_design_approval'));
  perform public.studio_notice(r.customer_id,'design_sent',design::text,target);
end $$;
revoke all on function public.studio_send_specification(uuid,uuid) from public,anon,authenticated,service_role;
grant execute on function public.studio_send_specification(uuid,uuid) to authenticated;

create function public.studio_enqueue_email() returns trigger language plpgsql security definer set search_path='' as $$
begin
  if new.type like 'studio.%' and exists(select from public.customisation_settings where key='studio' and email_notifications) then
    insert into public.customisation_email_outbox(notification_id,recipient)
      select new.id,u.email from auth.users u where u.id=new.user_id and u.email_confirmed_at is not null and u.email is not null;
  end if;
  return null;
end $$;
create trigger studio_enqueue_email after insert on public.notifications for each row execute function public.studio_enqueue_email();

create function public.studio_email_claim()
returns jsonb language plpgsql security definer set search_path='' as $$
declare result jsonb;
begin
  if not exists(select from public.customisation_settings where key='studio' and email_notifications) then return '[]'; end if;
  with batch as (
    select notification_id from public.customisation_email_outbox where sent_at is null and attempts<8 and next_attempt<=now()
    order by next_attempt for update skip locked limit 20
  ), leased as (
    update public.customisation_email_outbox x set attempts=attempts+1,lease=gen_random_uuid(),next_attempt=now()+interval '10 minutes'
    from batch where batch.notification_id=x.notification_id returning x.*
  )
  select coalesce(jsonb_agg(jsonb_build_object('id',n.id,'lease',l.lease,'email',l.recipient,'title',n.title,'body',n.body,'data',n.data)),'[]')
  into result from leased l join public.notifications n on n.id=l.notification_id;
  return result;
end $$;
create function public.studio_email_finish(target uuid, token uuid, delivered boolean)
returns void language sql security definer set search_path='' as $$
  update public.customisation_email_outbox set sent_at=case when delivered then now() end,lease=null,
    next_attempt=now()+make_interval(mins=>least(1440,5*(2^attempts)::integer))
    where notification_id=target and lease=token and sent_at is null
$$;
revoke all on function public.studio_enqueue_email(),public.studio_email_claim(),public.studio_email_finish(uuid,uuid,boolean)
  from public,anon,authenticated,service_role;
grant execute on function public.studio_email_claim(),public.studio_email_finish(uuid,uuid,boolean) to service_role;

create function public.studio_financial_document(kind text, target uuid)
returns jsonb language plpgsql stable security definer set search_path='' as $$
declare r public.customisation_requests; p public.customisation_production_orders; q public.customisation_quotations;
  l public.customisation_payment_ledger; s public.customisation_vendor_settlements; company jsonb; admin boolean:=public.customisation_admin();
  billing text; bill jsonb; issued timestamptz;
begin
  select jsonb_object_agg(key,value) into company from public.website_settings where key in ('business_name','business_address','gst_number','invoice_prefix');
  if coalesce(length(btrim(company->>'business_name')),0)=0 or coalesce(length(btrim(company->>'business_address')),0)=0 then
    raise exception 'Configure the legal business name and address before issuing documents' using errcode='22023';
  end if;
  if kind='settlement' then
    select * into s from public.customisation_vendor_settlements where id=target and (admin or public.studio_vendor_member(vendor_id));
    if not found then raise exception 'Document unavailable' using errcode='42501'; end if;
    select * into p from public.customisation_production_orders where id=s.production_id;
    return jsonb_build_object('company',company,'title','Vendor settlement statement','reference',p.order_reference,'issued_at',now(),
      'party',(select store_name from public.vendors where id=s.vendor_id),'settlement',jsonb_build_object('agreed',s.agreed_paise,'additional',s.additional_paise,
        'paid',s.paid_paise,'payable',s.payable_paise,'outstanding',s.outstanding_paise),
      'entries',coalesce((select jsonb_agg(jsonb_build_object('label',x.kind,'amount',x.amount,'reference',x.reference,'date',x.at) order by x.at)
        from (select l0.kind,l0.amount_paise amount,l0.reference,l0.recorded_at at from public.customisation_vendor_settlement_payments l0 where l0.settlement_id=s.id
          union all select 'adjustment',-amount_paise,reference,recorded_at from public.customisation_vendor_payment_adjustments where settlement_id=s.id) x),'[]'));
  end if;
  if kind='invoice' then
    select * into p from public.customisation_production_orders where id=target or request_id=target;
    select * into r from public.customisation_requests where id=p.request_id and (customer_id=auth.uid() or admin);
    if not found or p.status='cancelled' then raise exception 'Invoice unavailable' using errcode='42501'; end if;
    select * into q from public.customisation_quotations where id=p.quotation_id;
    if q.tax_paise>0 and coalesce(length(btrim(company->>'gst_number')),0)=0 then
      raise exception 'Configure the company tax registration before issuing a taxed invoice' using errcode='22023';
    end if;
    issued:=p.confirmed_at;
  elsif kind in ('receipt','refund') then
    select * into l from public.customisation_payment_ledger where id=target and (studio_financial_document.kind='refund')=(customisation_payment_ledger.kind='refund');
    select * into r from public.customisation_requests where id=l.request_id and (customer_id=auth.uid() or admin);
    if not found then raise exception 'Document unavailable' using errcode='42501'; end if;
    select * into p from public.customisation_production_orders where request_id=r.id;
    select * into q from public.customisation_quotations where id=l.quotation_id;
    issued:=l.recorded_at;
  else raise exception 'Unknown document type' using errcode='22023'; end if;
  company:=coalesce(p.studio_issuer_snapshot,company);
  bill:=coalesce(p.studio_billing_snapshot,r.studio_billing_address);
  select concat_ws(', ',sh.dispatch_address->>'address',sh.dispatch_address->>'city',sh.dispatch_address->>'state',sh.dispatch_address->>'pin')
    into billing from public.customisation_shipments sh where sh.production_id=p.id;
  return jsonb_build_object('company',company,'title',case when kind='invoice' then 'Custom order invoice'
    when kind='refund' then 'Refund record' else initcap(l.kind)||' payment receipt' end,
    'number',case when kind='invoice' then coalesce(company->>'invoice_prefix','F18-INV')||'-'||p.order_reference else upper(left(l.id::text,18)) end,
    'reference',coalesce(p.order_reference,r.reference),'party',coalesce(bill->>'name',r.contact_name),'address',coalesce(nullif(concat_ws(', ',bill->>'line1',bill->>'city',bill->>'state',bill->>'pin'),''),
    nullif(billing,''),r.delivery_pin),'email',r.contact_email,
    'issued_at',issued,'quotation',public.studio_quote_json(q),
    'entries',case when l.id is not null then jsonb_build_array(jsonb_build_object('label',l.kind,'amount',l.amount_paise,
      'reference',l.external_reference,'date',l.recorded_at)) else coalesce((select jsonb_agg(jsonb_build_object('label',x.kind,
        'amount',case when x.kind='refund' then -x.amount_paise else x.amount_paise end,'reference',x.external_reference,'date',x.recorded_at)
        order by x.recorded_at) from public.customisation_payment_ledger x where x.request_id=r.id),'[]') end);
end $$;

revoke all on function public.studio_next_order_reference(),public.studio_payment_totals(uuid,uuid),public.studio_confirm_paid_order(uuid,uuid),
  public.studio_sync_payment_confirmation(),public.studio_finance_guard(),public.studio_attachment_limit(),public.studio_can_request_cancellation(text,text,text),
  public.studio_ledger_immutable(),public.studio_settlement_rule(),public.studio_commerce_notify(),public.studio_existing_notice_template(),
  public.studio_notice(uuid,text,text,uuid,uuid),public.studio_proof_access(text),
  public.studio_gateway_prepare(uuid,uuid,text),public.studio_gateway_bind(uuid,text,text),public.studio_gateway_abandon(uuid),
  public.studio_gateway_event(text,text,uuid,text,text,bigint,text,text),public.studio_record_payment(uuid,text,bigint,text,uuid,text),
  public.studio_order_service(uuid,text,text,uuid),public.studio_order_reference_lookup(text),public.studio_commerce_detail(uuid),
  public.studio_customer_metrics(),public.studio_record_cost(uuid,text,bigint,text,text),public.studio_financial_report(date,date,text),
  public.studio_settlement_adjust(uuid,bigint,text,text),public.studio_settlement_proof(uuid),public.studio_settlement_extras(uuid),
  public.studio_commerce_settings(jsonb),public.studio_public_commerce_settings(),public.studio_financial_document(text,uuid)
from public,anon,authenticated,service_role;
grant execute on function public.studio_gateway_prepare(uuid,uuid,text),public.studio_gateway_bind(uuid,text,text),public.studio_gateway_abandon(uuid),
  public.studio_gateway_event(text,text,uuid,text,text,bigint,text,text) to service_role;
grant execute on function public.studio_public_commerce_settings(),public.studio_proof_access(text) to anon,authenticated;
grant execute on function public.studio_record_payment(uuid,text,bigint,text,uuid,text),public.studio_order_service(uuid,text,text,uuid),
  public.studio_order_reference_lookup(text),public.studio_commerce_detail(uuid),public.studio_customer_metrics(),
  public.studio_record_cost(uuid,text,bigint,text,text),public.studio_financial_report(date,date,text),
  public.studio_settlement_adjust(uuid,bigint,text,text),public.studio_settlement_proof(uuid),public.studio_settlement_extras(uuid),
  public.studio_commerce_settings(jsonb),public.studio_financial_document(text,uuid) to authenticated;

commit;
