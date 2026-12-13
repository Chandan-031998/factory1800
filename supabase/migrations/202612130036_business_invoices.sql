create table public.business_invoice_counters (
  financial_year integer primary key,
  last_number integer not null check (last_number between 1 and 9999)
);
create table public.business_invoice_issuances (
  source text not null check (source in ('storefront','custom_studio')),
  source_id uuid not null,
  number text not null unique,
  issued_at timestamptz not null,
  company jsonb not null,
  primary key(source,source_id)
);
alter table public.business_invoice_counters enable row level security;
alter table public.business_invoice_issuances enable row level security;
revoke all on public.business_invoice_counters, public.business_invoice_issuances from anon,authenticated;

create function public.business_document_company() returns jsonb
language sql stable set search_path = ''
as $$
  select jsonb_build_object('business_name',value->>'legal_name','business_address',value->>'registered_office',
    'gst_number',value->>'gstin','brand_name',value->>'brand_name','parent_brand',value->>'parent_brand',
    'constitution',case when value->>'constitution'='One Person Company (OPC) Private Limited' then 'One Person Company'
      else value->>'constitution' end,'cin',value->>'cin','support_email',value->>'support_email',
    'support_phone',value->>'support_mobile')
  from public.website_settings where key='business_identity';
$$;

create function public.reserve_business_invoice(invoice_source text, target uuid, issuer jsonb, require_gst boolean)
returns jsonb language plpgsql security definer set search_path = ''
as $$
declare
  receipt public.business_invoice_issuances;
  issued timestamptz := clock_timestamp();
  indian_date date := (issued at time zone 'Asia/Kolkata')::date;
  fy integer;
  serial_number integer;
  series text;
begin
  perform pg_advisory_xact_lock(hashtextextended('business-invoice:'||invoice_source||':'||target::text,0));
  select * into receipt from public.business_invoice_issuances where source=invoice_source and source_id=target;
  if found then return to_jsonb(receipt); end if;
  if nullif(issuer->>'business_name','') is null or nullif(issuer->>'business_address','') is null or
    (require_gst and nullif(issuer->>'gst_number','') is null) then
    raise exception 'Configure the legal business address and applicable tax registration before issuing an invoice.' using errcode='22023';
  end if;
  select value #>> '{}' into strict series from public.website_settings where key='business_invoice_series';
  fy := extract(year from indian_date)::integer - case when extract(month from indian_date)<4 then 1 else 0 end;
  insert into public.business_invoice_counters as c(financial_year,last_number)
  values(fy,1) on conflict on constraint business_invoice_counters_pkey
  do update set last_number=c.last_number+1 returning last_number into serial_number;
  insert into public.business_invoice_issuances(source,source_id,number,issued_at,company)
  values(invoice_source,target,format('%s/%s-%s/%s',series,right(fy::text,2),right((fy+1)::text,2),
    lpad(serial_number::text,greatest(3,length(serial_number::text)),'0')),issued,issuer)
  returning * into receipt;
  return to_jsonb(receipt);
end;
$$;

create function public.reserve_storefront_invoice(target uuid) returns jsonb
language plpgsql security definer set search_path = ''
as $$
declare
  sale public.orders;
begin
  select * into strict sale from public.orders where id=target;
  if sale.status not in ('confirmed','processing','packed','shipped','out_for_delivery','delivered','return_requested','returned') then
    raise exception 'Invoice is unavailable for this order state' using errcode='22023';
  end if;
  if exists(select 1 from public.vendor_orders where source_order_reference in (sale.order_number,sale.id::text)) then
    raise exception 'Use the actual seller invoice for this marketplace order.' using errcode='22023';
  end if;
  return public.reserve_business_invoice('storefront',target,public.business_document_company(),true);
end;
$$;
revoke all on function public.business_document_company(),public.reserve_business_invoice(text,uuid,jsonb,boolean),
  public.reserve_storefront_invoice(uuid) from public,anon,authenticated;
grant execute on function public.reserve_storefront_invoice(uuid) to service_role;

alter table public.customisation_production_orders add column business_invoice_series_enabled boolean not null default false;
alter table public.customisation_production_orders alter column business_invoice_series_enabled set default true;

create or replace function public.studio_sync_payment_confirmation() returns trigger language plpgsql security definer set search_path = '' as $$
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
  new.studio_issuer_snapshot:=public.business_document_company();
  if coalesce(length(btrim(new.studio_issuer_snapshot->>'business_address')),0)=0
    or (q.tax_paise>0 and coalesce(length(btrim(new.studio_issuer_snapshot->>'gst_number')),0)=0) then
    new.studio_issuer_snapshot:=null;
  end if;
  if new.verified_payment_paise<>t.collected-t.refunded or new.verified_payment_paise not between q.advance_paise and q.total_paise then
    raise exception 'The verified ledger must cover the required advance' using errcode='22023';
  end if;
  return new;
end $$;

create or replace function public.studio_financial_document(kind text, target uuid)
returns jsonb language plpgsql volatile security definer set search_path='' as $$
declare r public.customisation_requests; p public.customisation_production_orders; q public.customisation_quotations;
  l public.customisation_payment_ledger; s public.customisation_vendor_settlements; company jsonb; admin boolean:=public.customisation_admin();
  billing text; bill jsonb; issued timestamptz; issuance jsonb;
begin
  if kind='settlement' then
    select * into s from public.customisation_vendor_settlements where id=target and (admin or public.studio_vendor_member(vendor_id));
    if not found then raise exception 'Document unavailable' using errcode='42501'; end if;
    select * into p from public.customisation_production_orders where id=s.production_id;
    company:=public.business_document_company();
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
    issued:=p.confirmed_at;
  elsif kind in ('receipt','refund') then
    select * into l from public.customisation_payment_ledger where id=target and (studio_financial_document.kind='refund')=(customisation_payment_ledger.kind='refund');
    select * into r from public.customisation_requests where id=l.request_id and (customer_id=auth.uid() or admin);
    if not found then raise exception 'Document unavailable' using errcode='42501'; end if;
    select * into p from public.customisation_production_orders where request_id=r.id;
    select * into q from public.customisation_quotations where id=l.quotation_id;
    issued:=l.recorded_at;
  else raise exception 'Unknown document type' using errcode='22023'; end if;
  if p.id is not null and not p.business_invoice_series_enabled then
    select jsonb_object_agg(key,value) into company from public.website_settings
      where key in ('business_name','business_address','gst_number','invoice_prefix');
    company:=coalesce(p.studio_issuer_snapshot,company);
  else
    company:=coalesce(p.studio_issuer_snapshot,public.business_document_company());
  end if;
  if kind='invoice' and p.business_invoice_series_enabled then
    issuance:=public.reserve_business_invoice('custom_studio',p.id,company,q.tax_paise>0);
    company:=issuance->'company';
    issued:=(issuance->>'issued_at')::timestamptz;
  end if;
  if nullif(company->>'business_name','') is null or nullif(company->>'business_address','') is null then
    raise exception 'Configure the legal business name and address before issuing documents' using errcode='22023';
  end if;
  if kind='invoice' and q.tax_paise>0 and nullif(company->>'gst_number','') is null then
    raise exception 'Configure the company tax registration before issuing a taxed invoice' using errcode='22023';
  end if;
  bill:=coalesce(p.studio_billing_snapshot,r.studio_billing_address);
  select concat_ws(', ',sh.dispatch_address->>'address',sh.dispatch_address->>'city',sh.dispatch_address->>'state',sh.dispatch_address->>'pin')
    into billing from public.customisation_shipments sh where sh.production_id=p.id;
  return jsonb_build_object('company',company,'title',case when kind='invoice' then 'Custom order invoice'
    when kind='refund' then 'Refund record' else initcap(l.kind)||' payment receipt' end,
    'number',case when kind='invoice' then coalesce(issuance->>'number',coalesce(company->>'invoice_prefix','F18-INV')||'-'||p.order_reference) else upper(left(l.id::text,18)) end,
    'reference',coalesce(p.order_reference,r.reference),'party',coalesce(bill->>'name',r.contact_name),'address',coalesce(nullif(concat_ws(', ',bill->>'line1',bill->>'city',bill->>'state',bill->>'pin'),''),
    nullif(billing,''),r.delivery_pin),'email',r.contact_email,
    'issued_at',issued,'quotation',public.studio_quote_json(q),
    'entries',case when l.id is not null then jsonb_build_array(jsonb_build_object('label',l.kind,'amount',l.amount_paise,
      'reference',l.external_reference,'date',l.recorded_at)) else coalesce((select jsonb_agg(jsonb_build_object('label',x.kind,
        'amount',case when x.kind='refund' then -x.amount_paise else x.amount_paise end,'reference',x.external_reference,'date',x.recorded_at)
        order by x.recorded_at) from public.customisation_payment_ledger x where x.request_id=r.id),'[]') end);
end $$;

insert into public.website_settings(key,value,is_public,description)
values('order_confirmation_email_enabled','false',false,'Send storefront order confirmations using the transactional email relay')
on conflict(key) do nothing;

create or replace function public.studio_enqueue_email() returns trigger
language plpgsql security definer set search_path='' as $$
begin
  if (new.type like 'studio.%' and exists(select from public.customisation_settings where key='studio' and email_notifications))
    or (new.type='order.confirmed' and exists(select from public.website_settings
      where key='order_confirmation_email_enabled' and value='true'::jsonb)) then
    insert into public.customisation_email_outbox(notification_id,recipient)
      select new.id,u.email from auth.users u where u.id=new.user_id and u.email_confirmed_at is not null and u.email is not null;
  end if;
  return null;
end;
$$;

create or replace function public.studio_email_claim() returns jsonb
language plpgsql security definer set search_path='' as $$
declare result jsonb;
begin
  with batch as (
    select x.notification_id from public.customisation_email_outbox x join public.notifications n on n.id=x.notification_id
    where x.sent_at is null and x.attempts<8 and x.next_attempt<=now() and
      ((n.type like 'studio.%' and exists(select from public.customisation_settings where key='studio' and email_notifications))
        or (n.type='order.confirmed' and exists(select from public.website_settings
          where key='order_confirmation_email_enabled' and value='true'::jsonb)))
    order by x.next_attempt for update of x skip locked limit 20
  ), leased as (
    update public.customisation_email_outbox x set attempts=attempts+1,lease=gen_random_uuid(),next_attempt=now()+interval '10 minutes'
    from batch where batch.notification_id=x.notification_id returning x.*
  )
  select coalesce(jsonb_agg(jsonb_build_object('id',n.id,'lease',l.lease,'email',l.recipient,'title',n.title,
    'body',case when n.type='order.confirmed' and o.id is not null then n.body||' Order reference: '||o.order_number else n.body end,
    'data',n.data||jsonb_build_object('notification_type',n.type,
      'marketplace_order',exists(select from public.vendor_orders v where v.source_order_reference in (o.order_number,o.id::text))))),'[]')
  into result from leased l join public.notifications n on n.id=l.notification_id
    left join public.orders o on n.type='order.confirmed' and o.id::text=n.data->>'order_id';
  return result;
end;
$$;

-- A vendor registration is a separate verified public-facing identifier, never inferred from a document.
create table public.vendor_invoice_identity (
  vendor_id uuid primary key references public.vendors(id) on delete restrict,
  gstin text check (gstin ~ '^[0-9]{2}[A-Z]{5}[0-9]{4}[A-Z][1-9A-Z]Z[0-9A-Z]$'),
  updated_by uuid references auth.users(id) on delete set null,
  updated_at timestamptz not null default now()
);
alter table public.vendor_invoice_identity enable row level security;
revoke all on public.vendor_invoice_identity from anon,authenticated;

create function public.vendor_invoice_gstin(target uuid, registered_gstin text default null)
returns text language plpgsql security definer set search_path = ''
as $$
declare
  old_gstin text;
  new_gstin text := nullif(upper(btrim(registered_gstin)),'');
begin
  if not public.can_manage_business() then raise exception 'Business settings access denied' using errcode='42501'; end if;
  if registered_gstin is null then
    select gstin into old_gstin from public.vendor_invoice_identity where vendor_id=target;
    return old_gstin;
  end if;
  perform pg_advisory_xact_lock(hashtextextended('vendor-invoice-identity:'||target::text,0));
  select gstin into old_gstin from public.vendor_invoice_identity where vendor_id=target;
  if old_gstin is distinct from new_gstin then
    insert into public.vendor_invoice_identity(vendor_id,gstin,updated_by)
    values(target,new_gstin,auth.uid())
    on conflict(vendor_id) do update set gstin=excluded.gstin,updated_by=excluded.updated_by,updated_at=now();
    insert into public.audit_logs(actor_id,action,table_name,record_id,old_data,new_data)
    values(auth.uid(),'update vendor GSTIN','vendor_invoice_identity',target::text,
      jsonb_build_object('gstin',old_gstin),jsonb_build_object('gstin',new_gstin));
  end if;
  return new_gstin;
end;
$$;
revoke all on function public.vendor_invoice_gstin(uuid,text) from public,anon,authenticated;
grant execute on function public.vendor_invoice_gstin(uuid,text) to authenticated;

create function public.storefront_order_sellers(target uuid) returns jsonb
language plpgsql stable security definer set search_path = ''
as $$
declare
  sale public.orders;
  sellers jsonb;
begin
  select * into sale from public.orders where id=target and user_id=auth.uid();
  if not found then raise exception 'Order unavailable' using errcode='42501'; end if;
  select coalesce(jsonb_agg(jsonb_strip_nulls(jsonb_build_object('name',s.business_name,'storeName',s.store_name,'gstin',s.gstin)) order by s.business_name),'[]')
    into sellers from (
      select distinct v.id,v.business_name,v.store_name,tax.gstin from public.vendor_orders o
      join public.vendors v on v.id=o.vendor_id
      left join public.vendor_invoice_identity tax on tax.vendor_id=v.id where o.source_order_reference in (sale.order_number,sale.id::text)
    ) s;
  return sellers;
end;
$$;
revoke all on function public.storefront_order_sellers(uuid) from public,anon,authenticated;
grant execute on function public.storefront_order_sellers(uuid) to authenticated;

create function public.storefront_payment_document(kind text, target uuid) returns jsonb
language plpgsql stable security definer set search_path = ''
as $$
declare
  sale public.orders;
  seller record;
  company jsonb;
  entries jsonb;
  issued timestamptz;
  address jsonb;
begin
  if kind not in ('storefront-receipt','storefront-refund') then raise exception 'Unknown document type'; end if;
  select * into sale from public.orders where id=target and (user_id=auth.uid() or public.can_manage_business());
  if not found then raise exception 'Order unavailable' using errcode='42501'; end if;
  select v.business_name into seller from public.vendor_orders o join public.vendors v on v.id=o.vendor_id
    where o.source_order_reference in (sale.order_number,sale.id::text) limit 1;
  if found then raise exception 'The actual seller provides this marketplace document.' using errcode='22023'; end if;
  select x.company into company from public.business_invoice_issuances x where source='storefront' and source_id=sale.id;
  company:=coalesce(company,public.business_document_company());
  if nullif(company->>'business_address','') is null then
    raise exception 'Configure the registered business address before issuing documents.' using errcode='22023';
  end if;
  if kind='storefront-receipt' then
    select max(p.updated_at),jsonb_agg(jsonb_build_object('label','Payment','amount',p.amount_paise,
      'reference',coalesce(p.provider_payment_id,p.id::text),'date',p.updated_at) order by p.updated_at,p.id)
    into issued,entries from public.payments p where p.order_id=sale.id and p.status in ('paid','partially_refunded','refunded');
  else
    select max(r.updated_at),jsonb_agg(jsonb_build_object('label','Refund','amount',r.amount_paise,
      'reference',coalesce(r.provider_refund_id,r.id::text),'date',r.updated_at) order by r.updated_at,r.id)
    into issued,entries from public.refunds r where r.order_id=sale.id and r.status in ('paid','refunded');
  end if;
  if entries is null then raise exception 'No completed transaction is recorded for this document.' using errcode='22023'; end if;
  address:=coalesce(sale.billing_address,sale.shipping_address);
  return jsonb_build_object('company',company,'title',case when kind='storefront-receipt' then 'Payment receipt' else 'Refund record' end,
    'reference',sale.order_number,'party',coalesce(address->>'recipient_name','Customer'),'email',sale.email,
    'address',concat_ws(', ',address->>'line1',address->>'line2',address->>'city',address->>'state',address->>'postal_code'),
    'issued_at',issued,'entries',entries);
end;
$$;
revoke all on function public.storefront_payment_document(text,uuid) from public,anon,authenticated;
grant execute on function public.storefront_payment_document(text,uuid) to authenticated;
