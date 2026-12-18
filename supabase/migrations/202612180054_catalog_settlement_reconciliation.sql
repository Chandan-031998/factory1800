begin;

alter table public.vendor_settlements
  add column catalog_managed boolean not null default false,
  add column catalog_revision integer not null default 0,
  add column confirmed_payment_paise bigint,
  add column confirmed_payment_date date,
  add column confirmed_payment_method text,
  add constraint vendor_settlement_external_payment check (
    (confirmed_payment_paise is null and confirmed_payment_date is null and confirmed_payment_method is null)
    or (confirmed_payment_paise is not null and confirmed_payment_date is not null and confirmed_payment_method is not null
      and status='completed' and currency='INR' and payment_reference is not null and bank_confirmed_at is not null
      and confirmed_payment_paise>0 and confirmed_payment_paise=payable_amount*100)
  );
alter table public.vendor_transactions add column catalog_earning_snapshot jsonb;

create function public.catalog_settlement_bump_revision() returns trigger language plpgsql set search_path='' as $$
begin
  new.catalog_revision:=old.catalog_revision+1;
  return new;
end
$$;
create trigger catalog_settlement_revision before update on public.vendor_settlements
for each row execute function public.catalog_settlement_bump_revision();

-- Retain the pre-existing status contract for legacy callers and settlements.
alter function public.admin_catalog_vendor_settlement_state(uuid,text,text) rename to catalog_legacy_settlement_state;
revoke all on function public.catalog_legacy_settlement_state(uuid,text,text) from public,anon,authenticated;
create function public.admin_catalog_vendor_settlement_state(target uuid,next_status text,reference text default null)
returns void language plpgsql security definer set search_path='' as $$
declare s public.vendor_settlements;
begin
  perform public.require_vendor_admin();
  select * into strict s from public.vendor_settlements where id=target for update;
  perform public.require_vendor_admin(s.vendor_id);
  if s.catalog_managed or public.catalog_settlement_open_question(s.id) then raise exception 'Use the Payments & Settlements workflow for this statement' using errcode='42501'; end if;
  perform public.catalog_legacy_settlement_state(target,next_status,reference);
end
$$;
revoke all on function public.admin_catalog_vendor_settlement_state(uuid,text,text) from public,anon,authenticated;
grant execute on function public.admin_catalog_vendor_settlement_state(uuid,text,text) to authenticated;

create function public.catalog_settlement_authorize(side text,supplier uuid) returns void
language plpgsql stable security definer set search_path='' as $$
begin
  if side='admin' then perform public.require_vendor_admin(supplier);
  elsif side is distinct from 'vendor' or not coalesce(public.vendor_operational_member(supplier),false) then
    raise exception 'Settlement unavailable' using errcode='42501';
  end if;
end
$$;

create function public.catalog_settlement_deliveries(supplier uuid,from_day date,through_day date,unposted boolean)
returns table(order_id uuid, parent_id uuid, order_reference text, customer_order_reference text, delivered_at timestamptz, gross_paise bigint, items jsonb)
language sql stable set search_path='' as $$
  select w.id,p.id,w.order_number,p.order_number,w.delivered_at,x.gross::bigint,x.items
  from public.vendor_orders w join public.orders p on p.id=w.catalog_order_id
  cross join lateral (
    select sum(i.supply_price_paise::bigint*i.quantity) gross,
      jsonb_agg(jsonb_build_object('item_id',i.id,'name',i.product_name,'variant',i.variant_description,
        'quantity',i.quantity,'unit_paise',i.supply_price_paise) order by i.id) items
    from public.vendor_order_items i where i.vendor_order_id=w.id and i.status='delivered'
    having count(*)>0 and bool_and(i.quantity>0 and coalesce(i.supply_price_paise,0)>0)
  ) x
  where (supplier is null or w.vendor_id=supplier) and w.status='delivered' and p.status='delivered'
    and w.currency='INR' and p.currency='INR' and p.payment_status='paid' and w.delivered_at is not null
    and timezone('Asia/Kolkata',w.delivered_at)::date<=(select coalesce(through_day,public.supplier_invoice_today()-1))
    and (from_day is null or timezone('Asia/Kolkata',w.delivered_at)::date>=from_day)
    and w.delivered_at+make_interval(days=>greatest(0,public.commerce_setting_int('return_window_days',0)))<=now()
    and not exists(select from public.return_requests r where r.order_id=p.id and r.status not in ('rejected','cancelled'))
    and not exists(select from public.vendor_return_cases r join public.vendor_order_items ri on ri.id=r.vendor_order_item_id
      where ri.vendor_order_id=w.id and r.status<>'rejected')
    and (not unposted or not exists(select from public.vendor_transactions t where t.vendor_id=w.vendor_id
      and t.transaction_type='earning' and t.source_reference='catalog:'||w.id))
$$;

create function public.catalog_settlement_invoice_links(orders uuid[],supplier uuid)
returns jsonb language sql stable set search_path='' as $$
  select coalesce(jsonb_agg(to_jsonb(x) order by x.reference,x.id),'[]')
  from (
    select h.id,h.reference,v.number as version,v.supplier_number,v.total_paise,
      sum(l.agreed_unit_paise::bigint*l.quantity)::bigint as covered_agreed_paise,
      sum(case when l.reported_unit_paise=l.agreed_unit_paise then l.agreed_unit_paise::bigint*l.quantity else 0 end)::bigint as matching_line_paise,
      count(*) as covered_lines,
      (select count(*) from public.supplier_invoice_lines other where other.invoice_id=h.id and other.version=v.number) as invoice_lines
    from public.supplier_invoices h join public.supplier_invoice_versions v on v.invoice_id=h.id and v.number=h.approved_version
    join public.supplier_invoice_lines l on l.invoice_id=h.id and l.version=v.number
    where h.vendor_id=supplier and h.state='approved' and l.order_id=any(orders)
    group by h.id,v.invoice_id,v.number,v.supplier_number,v.total_paise
  ) x
$$;

create function public.catalog_settlement_preview(supplier uuid,from_day date,through_day date,selected uuid[] default null,page_number integer default 1)
returns jsonb language plpgsql stable security definer set search_path='' as $$
begin
  perform public.require_vendor_admin(supplier);
  if supplier is null or from_day is null or through_day is null or through_day<from_day
    or through_day>=public.supplier_invoice_today()
    or through_day-from_day>=least(90,greatest(1,public.commerce_setting_int('vendor_settlement_cycle_days',7)))
    or not coalesce(page_number between 1 and 100000,false)
    or cardinality(selected)>100 then raise exception 'Select a completed settlement period within the configured cycle and up to 100 fulfilments'; end if;
  return (with eligible as materialized (
    select * from public.catalog_settlement_deliveries(supplier,from_day,through_day,true) e where selected is null or e.order_id=any(selected)
  ), page as (
    select * from eligible order by delivered_at,order_id limit (case when selected is null then 25 else 100 end)
    offset (case when selected is null then (page_number-1)*25 else 0 end)
  )
  select jsonb_build_object('count',(select count(*) from eligible),'gross_paise',(select coalesce(sum(e.gross_paise),0)::text from eligible e),
    'rows',coalesce((select jsonb_agg(to_jsonb(p)||jsonb_build_object('invoices',public.catalog_settlement_invoice_links(array[p.order_id],supplier))
      order by p.delivered_at,p.order_id) from page p),'[]'),
    'preview_token',(select md5(coalesce(jsonb_agg(to_jsonb(e) order by e.order_id),'[]')::text) from eligible e)));
end
$$;

insert into storage.buckets(id,name,public,file_size_limit,allowed_mime_types)
values('catalog-settlement-proofs','catalog-settlement-proofs',false,10485760,array['application/pdf']);

create or replace function public.guard_vendor_storage_settings()
returns trigger language plpgsql set search_path = ''
as $$
begin
  if tg_op in ('INSERT','UPDATE') and new.key in ('vendor_document_bucket','vendor_product_media_bucket')
    and new.value #>> '{}' in ('supplier-invoice-originals','catalog-settlement-proofs') then
    raise exception 'This private bucket is reserved for financial documents';
  end if;
  if current_user in ('authenticated','anon') then
    if tg_op<>'INSERT' and old.key in ('vendor_document_bucket','vendor_product_media_bucket') then
      raise exception 'Change Vendor Management storage through Vendor Settings' using errcode='42501';
    end if;
    if tg_op<>'DELETE' and new.key in ('vendor_document_bucket','vendor_product_media_bucket') then
      raise exception 'Change Vendor Management storage through Vendor Settings' using errcode='42501';
    end if;
  end if;
  if tg_op='DELETE' then return old; end if;
  return new;
end
$$;

create or replace function public.admin_vendor_storage_settings()
returns jsonb language plpgsql stable security definer set search_path = ''
as $$
begin
  perform public.require_vendor_admin();
  return jsonb_build_object(
    'documents',public.vendor_review_bucket(),
    'media',public.vendor_media_bucket(),
    'private_buckets',coalesce((
      select jsonb_agg(id order by id) from storage.buckets
      where not public and id not in ('customer-avatars','invoices','return-attachments','supplier-invoice-originals','catalog-settlement-proofs')
    ),'[]')
  );
end
$$;

create function public.catalog_settlement_proof_allowed(object_name text,uploading boolean)
returns boolean language sql stable security definer set search_path='' as $$
  select coalesce(public.vendor_admin_authorized(),false) and exists(
    select from public.vendor_settlements s where s.id::text=split_part(object_name,'/',1)
      and exists(select from public.vendor_transactions t where t.catalog_settlement_id=s.id and t.vendor_id=s.vendor_id
        and t.transaction_type='earning' and t.source_reference='catalog:'||t.vendor_order_id)
      and not coalesce(public.is_vendor_member(s.vendor_id),false)
      and not exists(select from public.vendors v where v.id=s.vendor_id and v.created_by_user_id=auth.uid())
      and case when uploading then s.status='processing'
        and split_part(object_name,'/',2)=auth.uid()::text
        and object_name ~ '^[0-9a-f-]{36}/[0-9a-f-]{36}/[0-9a-f-]{36}\.pdf$'
      else exists(select from public.audit_logs l where l.table_name='vendor_settlements' and l.record_id=s.id::text
        and l.action='catalog.settlement_paid_v6' and l.new_data->>'proof_path'=object_name) end
  )
$$;
revoke all on function public.catalog_settlement_proof_allowed(text,boolean) from public,anon,authenticated;
grant execute on function public.catalog_settlement_proof_allowed(text,boolean) to authenticated;
create policy catalog_settlement_proof_upload on storage.objects for insert to authenticated
  with check(bucket_id='catalog-settlement-proofs' and public.catalog_settlement_proof_allowed(name,true));
create policy catalog_settlement_proof_read on storage.objects for select to authenticated
  using(bucket_id='catalog-settlement-proofs' and public.catalog_settlement_proof_allowed(name,false));
create policy catalog_settlement_proof_upload_scope on storage.objects as restrictive for insert to authenticated
  with check(bucket_id<>'catalog-settlement-proofs' or public.catalog_settlement_proof_allowed(name,true));
create policy catalog_settlement_proof_read_scope on storage.objects as restrictive for select to authenticated
  using(bucket_id<>'catalog-settlement-proofs' or public.catalog_settlement_proof_allowed(name,false));
create policy catalog_settlement_proof_immutable on storage.objects as restrictive for update to anon,authenticated
  using(bucket_id<>'catalog-settlement-proofs') with check(bucket_id<>'catalog-settlement-proofs');
create policy catalog_settlement_proof_no_delete on storage.objects as restrictive for delete to anon,authenticated
  using(bucket_id<>'catalog-settlement-proofs');
create policy catalog_settlement_proof_no_anon_read on storage.objects as restrictive for select to anon
  using(bucket_id<>'catalog-settlement-proofs');
create policy catalog_settlement_proof_no_anon_insert on storage.objects as restrictive for insert to anon
  with check(bucket_id<>'catalog-settlement-proofs');

create function public.catalog_settlement_open_question(target uuid) returns boolean
language sql stable set search_path='' as $$
  select coalesce((select l.action='catalog.settlement_question' from public.audit_logs l
    where l.table_name='vendor_settlements' and l.record_id=target::text
      and l.action in ('catalog.settlement_question','catalog.settlement_resolved') order by l.id desc limit 1),false)
$$;

create function public.catalog_settlement_command(target uuid,supplier uuid,side text,operation text,expected_revision integer,request_id uuid,body jsonb default '{}')
returns jsonb language plpgsql security definer set search_path='' as $$
declare s public.vendor_settlements; response jsonb; input jsonb; selected uuid[]; preview jsonb; from_day date; through_day date;
  note text; paid_on date; method text; payment_ref text; proof_path text; amount bigint; adjustment integer;
  event text; invoices jsonb; linked jsonb; invoice_id uuid; current_orders uuid[]; next_state text;
begin
  perform public.catalog_settlement_authorize(side,supplier);
  if supplier is null or jsonb_typeof(body) is distinct from 'object' then raise exception 'Provide a settlement command'; end if;
  if side='vendor' and operation is distinct from 'question' then raise exception 'Vendor decision unavailable' using errcode='42501'; end if;
  input:=jsonb_build_array('catalog_settlement_v6',target,supplier,side,operation,expected_revision,body);
  response:=public.vendor_verification_replay(request_id,input);
  if response is not null then return response; end if;
  note:=nullif(btrim(body->>'reason'),'');
  if length(note)>2000 then raise exception 'Use at most 2,000 characters'; end if;

  if target is null then
    if side<>'admin' or operation is distinct from 'create' or expected_revision is distinct from 0
      or jsonb_typeof(body->'orders') is distinct from 'array' or jsonb_array_length(body->'orders') not between 1 and 100
      then raise exception 'Select one to 100 eligible fulfilments'; end if;
    from_day:=(body->>'from_day')::date;
    through_day:=(body->>'through_day')::date;
    selected:=array(select distinct x::uuid from jsonb_array_elements_text(body->'orders') x);
    if cardinality(selected)<>jsonb_array_length(body->'orders') or array_position(selected,null) is not null then
      raise exception 'Select each fulfilment once';
    end if;
    perform 1 from public.vendors v where v.id=supplier for update;
    if not found then raise exception 'Vendor is unavailable'; end if;
    perform p.id from public.orders p join public.vendor_orders w on w.catalog_order_id=p.id
      where w.vendor_id=supplier and w.id=any(selected) order by p.id for update of p;
    perform w.id from public.vendor_orders w where w.vendor_id=supplier and w.id=any(selected) order by w.id for update;
    preview:=public.catalog_settlement_preview(supplier,from_day,through_day,selected,1);
    if (preview->>'count')::int<>cardinality(selected) or preview->>'preview_token' is distinct from body->>'preview_token' then
      raise exception 'Eligible fulfilments changed. Refresh the settlement preview.' using errcode='40001';
    end if;
    amount:=(preview->>'gross_paise')::bigint;
    adjustment:=coalesce((body->>'adjustment_paise')::integer,0);
    if adjustment>0 or amount+adjustment<0 then raise exception 'Deductions cannot exceed the settlement'; end if;
    insert into public.vendor_settlements(vendor_id,cycle_start,cycle_end,gross_amount,payable_amount,catalog_managed)
      values(supplier,from_day,through_day,amount/100.0,amount/100.0,true) returning * into s;
    insert into public.vendor_transactions(vendor_id,vendor_order_id,transaction_type,amount,source_reference,occurred_at,catalog_settlement_id,catalog_earning_snapshot)
      select supplier,e.order_id,'earning',e.gross_paise/100.0,'catalog:'||e.order_id,e.delivered_at,s.id,to_jsonb(e)-'parent_id'
      from public.catalog_settlement_deliveries(supplier,from_day,through_day,true) e where e.order_id=any(selected);
    if adjustment<>0 then
      perform public.admin_add_catalog_settlement_adjustment(s.id,body->>'adjustment_type',adjustment,note,request_id);
    end if;
    event:='catalog.settlement_created_v6';
  else
    select * into s from public.vendor_settlements h where h.id=target and h.vendor_id=supplier and h.currency='INR' for update;
    if not found then raise exception 'Settlement unavailable' using errcode='42501'; end if;
    select array_agg(t.vendor_order_id) into current_orders from public.vendor_transactions t
      where t.catalog_settlement_id=s.id and t.vendor_id=supplier and t.transaction_type='earning' and t.vendor_order_id is not null
        and t.source_reference='catalog:'||t.vendor_order_id;
    if current_orders is null then raise exception 'Catalogue settlement unavailable' using errcode='42501'; end if;
    if s.catalog_revision is distinct from expected_revision then
      raise exception 'Settlement changed. Refresh before continuing.' using errcode='40001';
    end if;

    if operation='payment' then
      amount:=(body->>'amount_paise')::bigint;
      paid_on:=(body->>'payment_date')::date;
      method:=body->>'payment_method';
      payment_ref:=nullif(btrim(body->>'payment_reference'),'');
      proof_path:=nullif(body->>'proof_path','');
      if s.status<>'processing' or public.catalog_settlement_open_question(s.id)
        or amount is null or amount<=0 or amount<>s.payable_amount*100
        or paid_on is null or not isfinite(paid_on) or paid_on<s.cycle_end or paid_on>public.supplier_invoice_today()
        or not coalesce(method in ('bank_transfer','upi'),false)
        or not coalesce(length(payment_ref) between 4 and 180,false)
        or (body->'confirmed') is distinct from 'true'::jsonb then
        raise exception 'Confirm an external payment for the full payable amount, date, method and reference';
      end if;
      if proof_path is not null and (not public.catalog_settlement_proof_allowed(proof_path,true)
        or split_part(proof_path,'/',1)<>s.id::text or not exists (
        select from storage.objects o join storage.buckets b on b.id=o.bucket_id and not b.public
        where o.bucket_id='catalog-settlement-proofs' and o.name=proof_path and o.owner_id=auth.uid()::text
          and o.metadata->>'mimetype'='application/pdf'
          and case when o.metadata->>'size' ~ '^[0-9]{1,8}$' then (o.metadata->>'size')::integer between 1 and 10485760 else false end
      )) then raise exception 'Attach a valid private payment proof'; end if;
      perform p.id from public.orders p join public.vendor_orders w on w.catalog_order_id=p.id
        where w.id=any(current_orders) order by p.id for update of p;
      perform w.id from public.vendor_orders w where w.id=any(current_orders) order by w.id for update;
      if exists(select from public.vendor_transactions t
        left join public.catalog_settlement_deliveries(supplier,s.cycle_start,s.cycle_end,false) e on e.order_id=t.vendor_order_id
        where t.catalog_settlement_id=s.id and t.transaction_type='earning'
          and (t.vendor_id<>supplier or t.currency<>'INR' or e.order_id is null or t.amount*100<>e.gross_paise)) then
        raise exception 'Fulfilment eligibility or returns changed. Review the settlement before confirming payment.';
      end if;
      if (select coalesce(sum(t.amount),0) from public.vendor_transactions t where t.catalog_settlement_id=s.id
        and t.vendor_id=supplier and t.currency='INR')<>s.payable_amount then
        raise exception 'Recorded ledger and payable amounts differ';
      end if;
      update public.vendor_settlements set status='completed',payment_reference=payment_ref,bank_confirmed_at=now(),processed_at=now(),
        confirmed_payment_paise=amount,confirmed_payment_date=paid_on,confirmed_payment_method=method where id=s.id;
      event:='catalog.settlement_paid_v6';
    elsif operation='question' then
      if note is null or public.catalog_settlement_open_question(s.id) then raise exception 'Enter a question when there is no open dispute'; end if;
      update public.vendor_settlements set status=case when status='completed' then status else 'disputed' end where id=s.id;
      event:='catalog.settlement_question';
    elsif operation='resolve' then
      if note is null or not (s.status='disputed' or public.catalog_settlement_open_question(s.id)) then
        raise exception 'Enter a resolution for an open settlement dispute';
      end if;
      update public.vendor_settlements set status=case when status='completed' then status else 'pending' end where id=s.id;
      event:='catalog.settlement_resolved';
    elsif operation='reconcile' then
      invoice_id:=(body->>'invoice_id')::uuid;
      invoices:=public.catalog_settlement_invoice_links(current_orders,supplier);
      select x into linked from jsonb_array_elements(invoices) x where (x->>'id')::uuid=invoice_id;
      if linked is null or note is null then raise exception 'Choose an approved associated invoice and enter a reconciliation finding'; end if;
      if exists(select from public.audit_logs l where l.table_name='vendor_settlements' and l.record_id=s.id::text
        and l.action='catalog.settlement_reconciled' and l.new_data->'invoice'->>'id'=invoice_id::text
        and l.new_data->'invoice'->>'version'=linked->>'version') then raise exception 'This invoice version is already reconciled'; end if;
      update public.vendor_settlements set catalog_revision=catalog_revision where id=s.id;
      event:='catalog.settlement_reconciled';
    elsif operation='adjust' then
      perform public.admin_add_catalog_settlement_adjustment(s.id,body->>'adjustment_type',(body->>'adjustment_paise')::integer,note,request_id);
    else
      next_state:=case when operation='processing' and s.status='pending' then 'processing'
        when operation='failed' and s.status='processing' then 'failed'
        when operation='retry' and s.status='failed' then 'pending' end;
      if next_state is null or (operation='failed' and note is null) then raise exception 'Settlement action unavailable'; end if;
      update public.vendor_settlements set status=next_state where id=s.id;
      event:='catalog.settlement_workflow';
    end if;
  end if;

  select * into strict s from public.vendor_settlements where id=s.id;
  if event is not null then
    insert into public.audit_logs(actor_id,action,table_name,record_id,new_data)
      values(auth.uid(),event,'vendor_settlements',s.id::text,jsonb_strip_nulls(jsonb_build_object(
        'side',side,'status',s.status,'reason',note,'invoice',linked,'proof_path',proof_path,'reference',payment_ref,
        'amount_paise',amount,'payment_date',paid_on,'payment_method',method)));
  end if;
  if side='vendor' then
    insert into public.notifications(user_id,type,title,body,data)
    select distinct ur.user_id,'catalog.settlement_question','Vendor settlement question',s.id::text,
      jsonb_build_object('url','/admin/vendors/settlements/'||s.id)
    from public.user_roles ur join public.roles r on r.id=ur.role_id where r.code='admin'
      and not exists(select from public.vendor_users m where m.vendor_id=supplier and m.user_id=ur.user_id);
  elsif operation in ('create','payment','question','resolve','reconcile') then
    insert into public.vendor_notifications(vendor_id,title,body,destination) values(supplier,
      case operation when 'create' then 'Settlement created' when 'payment' then 'External settlement payment confirmed'
        when 'question' then 'Settlement dispute opened' when 'resolve' then 'Settlement dispute resolved' else 'Supplier invoice reconciled' end,
      'Open your settlement for details.','/settlements/'||s.id);
  end if;
  response:=jsonb_build_object('id',s.id,'revision',s.catalog_revision,'status',s.status);
  insert into public.vendor_verification_commands values(auth.uid(),request_id,input,response);
  return response;
end
$$;

create function public.catalog_settlement_statement(target uuid,side text)
returns jsonb language plpgsql stable security definer set search_path='' as $$
declare s public.vendor_settlements; result jsonb; orders uuid[]; question boolean; actions text[];
begin
  select * into s from public.vendor_settlements where id=target and currency='INR';
  if not found then raise exception 'Settlement unavailable' using errcode='42501'; end if;
  perform public.catalog_settlement_authorize(side,s.vendor_id);
  select array_agg(t.vendor_order_id) into orders from public.vendor_transactions t where t.catalog_settlement_id=target
    and t.vendor_id=s.vendor_id and t.transaction_type='earning' and t.source_reference='catalog:'||t.vendor_order_id;
  if orders is null then raise exception 'Catalogue settlement unavailable' using errcode='42501'; end if;
  question:=public.catalog_settlement_open_question(s.id) or s.status='disputed';
  actions:=case when side='vendor' then (case when not public.catalog_settlement_open_question(s.id) then array['question'] else '{}'::text[] end)
    else array['reconcile'] || case when question then array['resolve'] else array['question'] end ||
      case s.status when 'pending' then array['processing','adjust']
        when 'processing' then case when s.payable_amount>0 and not question then array['payment','failed'] else array['failed'] end
        when 'disputed' then array['adjust'] when 'failed' then array['retry'] else '{}'::text[] end end;

  select jsonb_build_object('id',s.id,'vendor_id',s.vendor_id,'reference',s.id,'status',s.status,'revision',s.catalog_revision,
    'cycle_start',s.cycle_start,'cycle_end',s.cycle_end,'currency','INR','gross_paise',(s.gross_amount*100)::bigint::text,
    'deductions_paise',(s.deductions_amount*100)::bigint::text,'payable_paise',(s.payable_amount*100)::bigint::text,
    'confirmed_paise',s.confirmed_payment_paise::text,
    'remaining_paise',case when s.status<>'completed' then (s.payable_amount*100)::bigint::text
      when s.confirmed_payment_paise is not null then '0' end,
    'payment_reference',s.payment_reference,'bank_confirmed_at',s.bank_confirmed_at,'payment_date',s.confirmed_payment_date,
    'payment_method',s.confirmed_payment_method,'question_open',question,'allowed_actions',actions,
    'company',coalesce((select jsonb_build_object('business_name',cfg.value->>'legal_name',
      'business_address',cfg.value->>'registered_office','support_email',cfg.value->>'support_email')
      from public.website_settings cfg where cfg.key='business_identity'),'{}'),
    'vendor_name',coalesce(nullif(v.business_name,''),v.store_name),'vendor_contact',v.business_email,
    'invoices',public.catalog_settlement_invoice_links(orders,s.vendor_id),
    'lines',coalesce((select jsonb_agg(jsonb_build_object('id',t.id,'type',t.transaction_type,
      'amount_paise',(t.amount*100)::bigint::text,'order_id',t.vendor_order_id,
      'order_reference',w.order_number,'customer_order_reference',p.order_number,
      'items',coalesce(t.catalog_earning_snapshot->'items','[]'),'snapshot',t.catalog_earning_snapshot is not null,
      'date',t.occurred_at,'reason',(select a.new_data->>'reason' from public.audit_logs a where a.record_id=s.id::text
        and a.table_name='vendor_settlements' and a.action='catalog.settlement_adjusted'
        and t.source_reference='catalog:adjustment:'||(a.new_data->>'request_id') and t.transaction_type=a.new_data->>'type'
        order by a.id desc limit 1)) order by t.occurred_at,t.id)
      from public.vendor_transactions t left join public.vendor_orders w on w.id=t.vendor_order_id and w.vendor_id=s.vendor_id
      left join public.orders p on p.id=w.catalog_order_id where t.catalog_settlement_id=s.id and t.vendor_id=s.vendor_id),'[]'),
    'history',coalesce((select jsonb_agg(jsonb_build_object('id',l.id,'action',l.action,'date',l.created_at,
      'status',l.new_data->>'status','invoice',l.new_data->'invoice',
      'reason',case when side='admin' or l.action in ('catalog.settlement_question','catalog.settlement_resolved','catalog.settlement_adjusted')
        then l.new_data->>'reason' end,
      'actor',case when side='admin' then l.actor_id end,
      'proof_available',side='admin' and l.new_data ? 'proof_path') order by l.id desc)
      from public.audit_logs l where l.table_name='vendor_settlements' and l.record_id=s.id::text
        and l.action like 'catalog.settlement_%'),'[]'))
  into result from public.vendors v where v.id=s.vendor_id;
  return result;
end
$$;

create function public.catalog_settlement_proof(target uuid)
returns jsonb language plpgsql stable security definer set search_path='' as $$
declare path text;
begin
  perform public.require_vendor_admin();
  select l.new_data->>'proof_path' into path from public.audit_logs l where l.table_name='vendor_settlements' and l.record_id=target::text
    and l.action='catalog.settlement_paid_v6' order by l.id desc limit 1;
  if path is null or not public.catalog_settlement_proof_allowed(path,false) or not exists(
    select from storage.objects o join storage.buckets b on b.id=o.bucket_id and not b.public
    where o.bucket_id='catalog-settlement-proofs' and o.name=path
  ) then raise exception 'Payment proof unavailable' using errcode='42501'; end if;
  return jsonb_build_object('bucket','catalog-settlement-proofs','path',path);
end
$$;

create function public.catalog_settlement_list(side text,supplier uuid default null,from_day date default null,through_day date default null,
  state text default null,order_search text default '',settlement_search text default '',page_number integer default 1)
returns jsonb language plpgsql stable security definer set search_path='' as $$
begin
  perform public.catalog_settlement_authorize(side,supplier);
  if not coalesce(page_number between 1 and 100000,false) or from_day>through_day
    or length(coalesce(order_search,''))>120 or length(coalesce(settlement_search,''))>180
    or (state is not null and state not in ('pending','processing','completed','failed','disputed')) then raise exception 'Invalid settlement filters'; end if;
  return (with permitted as materialized (
    select v.id,coalesce(nullif(v.business_name,''),v.store_name) vendor_name from public.vendors v where (supplier is null or v.id=supplier)
      and (side='vendor' or (not coalesce(public.is_vendor_member(v.id),false) and v.created_by_user_id is distinct from auth.uid()))
  ), base as materialized (
    select s.*,v.vendor_name from public.vendor_settlements s join permitted v on v.id=s.vendor_id
    where s.currency='INR' and (from_day is null or s.cycle_end>=from_day) and (through_day is null or s.cycle_start<=through_day)
      and strpos(lower(concat_ws(' ',s.id,s.payment_reference)),lower(btrim(coalesce(settlement_search,''))))>0
      and exists(select from public.vendor_transactions t join public.vendor_orders w on w.id=t.vendor_order_id
        join public.orders o on o.id=w.catalog_order_id
        where t.catalog_settlement_id=s.id and t.vendor_id=s.vendor_id and t.transaction_type='earning' and t.source_reference='catalog:'||w.id
          and strpos(lower(concat_ws(' ',w.order_number,o.order_number)),lower(btrim(coalesce(order_search,''))))>0)
  ), filtered as materialized (
    select * from base b where state is null or b.status=state
  ), page as (
    select * from filtered order by cycle_end desc,id limit 25 offset (page_number-1)*25
  )
  select jsonb_build_object(
    'count',(select count(*) from filtered),
    'summary',(select jsonb_build_object(
      'eligible_paise',(select coalesce(sum(e.gross_paise),0)::text
        from public.catalog_settlement_deliveries(supplier,from_day,through_day,true) e
        join public.vendor_orders w on w.id=e.order_id join permitted p on p.id=w.vendor_id
        where nullif(btrim(settlement_search),'') is null
          and strpos(lower(concat_ws(' ',e.order_reference,e.customer_order_reference)),lower(btrim(coalesce(order_search,''))))>0),
      'awaiting_paise',coalesce(sum((payable_amount*100)::bigint) filter(where status in ('pending','failed')),0)::text,
      'processing_paise',coalesce(sum((payable_amount*100)::bigint) filter(where status='processing'),0)::text,
      'confirmed_paise',coalesce(sum(confirmed_payment_paise),0)::text,
      'outstanding_paise',coalesce(sum((payable_amount*100)::bigint) filter(where status in ('pending','processing','failed','disputed')),0)::text,
      'disputed_paise',coalesce(sum((payable_amount*100)::bigint) filter(where status='disputed'),0)::text,
      'deductions_paise',coalesce(sum((deductions_amount*100)::bigint),0)::text,
      'historical_confirmations',count(*) filter(where status='completed' and confirmed_payment_paise is null)
    ) from base),
    'rows',coalesce((select jsonb_agg(jsonb_build_object('id',p.id,'vendor_id',p.vendor_id,'vendor_name',p.vendor_name,
      'status',p.status,'cycle_start',p.cycle_start,'cycle_end',p.cycle_end,'payable_paise',(p.payable_amount*100)::bigint::text,
      'confirmed_paise',p.confirmed_payment_paise::text,'payment_reference',p.payment_reference)
      order by p.cycle_end desc,p.id) from page p),'[]')));
end
$$;

revoke all on function public.catalog_settlement_bump_revision(),public.catalog_settlement_authorize(text,uuid),
  public.catalog_settlement_deliveries(uuid,date,date,boolean),public.catalog_settlement_invoice_links(uuid[],uuid),
  public.catalog_settlement_open_question(uuid),public.catalog_settlement_preview(uuid,date,date,uuid[],integer),
  public.catalog_settlement_command(uuid,uuid,text,text,integer,uuid,jsonb),public.catalog_settlement_statement(uuid,text),
  public.catalog_settlement_proof(uuid),public.catalog_settlement_list(text,uuid,date,date,text,text,text,integer) from public,anon,authenticated;
grant execute on function public.catalog_settlement_preview(uuid,date,date,uuid[],integer),
  public.catalog_settlement_command(uuid,uuid,text,text,integer,uuid,jsonb),public.catalog_settlement_statement(uuid,text),
  public.catalog_settlement_proof(uuid),public.catalog_settlement_list(text,uuid,date,date,text,text,text,integer) to authenticated;

commit;
