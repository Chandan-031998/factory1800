begin;

create sequence public.supplier_invoice_reference_seq;
create table public.supplier_invoices (
  id uuid primary key default gen_random_uuid(),
  reference text not null unique default ('SINV-'||nextval('public.supplier_invoice_reference_seq')),
  vendor_id uuid not null references public.vendors(id),
  origin text not null check (origin in ('admin','vendor')),
  creator uuid references auth.users(id) on delete set null,
  state text not null default 'draft' check (state in ('draft','submitted','under_review','corrections_requested','resubmitted','approved','rejected')),
  revision integer not null default 0,
  version integer not null default 0,
  approved_version integer,
  supplier_number text,
  created_at timestamptz not null default clock_timestamp(),
  updated_at timestamptz not null default clock_timestamp()
);
create unique index supplier_invoice_number_per_vendor on public.supplier_invoices(vendor_id,lower(supplier_number))
  where state not in ('draft','rejected');
create index supplier_invoice_queue on public.supplier_invoices(updated_at desc,id);
create index supplier_invoice_vendor_queue on public.supplier_invoices(vendor_id,updated_at desc,id);

create table public.supplier_invoice_documents (
  id uuid primary key default gen_random_uuid(),
  invoice_id uuid not null references public.supplier_invoices(id),
  object_path text not null unique,
  filename text not null,
  size_bytes integer not null check (size_bytes between 1 and 15728640),
  uploaded_by uuid references auth.users(id) on delete set null,
  registered_at timestamptz not null default clock_timestamp(),
  unique(invoice_id,id)
);

create table public.supplier_invoice_versions (
  invoice_id uuid not null references public.supplier_invoices(id),
  number integer not null check (number>0),
  author_side text not null check (author_side in ('admin','vendor')),
  author_id uuid references auth.users(id) on delete set null,
  submitted_at timestamptz,
  supplier_number text,
  invoice_date date,
  received_date date,
  currency text not null default 'INR' check (currency='INR'),
  supplier_business text,
  supplier_tax_id text,
  document_id uuid,
  subtotal_paise bigint,
  tax_paise bigint not null default 0,
  tax_mode text not null default 'none' check (tax_mode in ('none','inclusive','exclusive')),
  adjustment_paise bigint not null default 0,
  adjustment_reason text,
  total_paise bigint,
  shared_notes text,
  internal_note text,
  primary key(invoice_id,number),
  foreign key(invoice_id,document_id) references public.supplier_invoice_documents(invoice_id,id)
);
alter table public.supplier_invoices add foreign key(id,approved_version) references public.supplier_invoice_versions(invoice_id,number);

create table public.supplier_invoice_lines (
  invoice_id uuid not null,
  version integer not null,
  item_id uuid not null references public.vendor_order_items(id),
  order_id uuid not null references public.vendor_orders(id),
  order_number text not null,
  product_name text not null,
  variant_description text,
  quantity integer not null check (quantity>0),
  agreed_unit_paise integer not null check (agreed_unit_paise>0),
  reported_unit_paise bigint not null check (reported_unit_paise between 0 and 9000000000000),
  primary key(invoice_id,version,item_id),
  foreign key(invoice_id,version) references public.supplier_invoice_versions(invoice_id,number)
);
create table public.supplier_invoice_allocations (
  item_id uuid primary key,
  invoice_id uuid not null,
  version integer not null,
  foreign key(invoice_id,version,item_id) references public.supplier_invoice_lines(invoice_id,version,item_id)
);
create index supplier_invoice_allocations_invoice on public.supplier_invoice_allocations(invoice_id);
create index supplier_invoice_lines_order on public.supplier_invoice_lines(order_id);
create table public.supplier_invoice_events (
  id bigint generated always as identity primary key,
  invoice_id uuid not null references public.supplier_invoices(id),
  version integer not null,
  action text not null,
  state text not null,
  actor_side text not null,
  actor_id uuid references auth.users(id) on delete set null,
  reason text,
  occurred_at timestamptz not null default clock_timestamp()
);
create index supplier_invoice_events_invoice on public.supplier_invoice_events(invoice_id,id);

do $$
declare relation text;
begin
  foreach relation in array array['supplier_invoices','supplier_invoice_documents','supplier_invoice_versions',
    'supplier_invoice_lines','supplier_invoice_allocations','supplier_invoice_events'] loop
    execute format('alter table public.%I enable row level security',relation);
    execute format('revoke all on public.%I from public,anon,authenticated',relation);
  end loop;
end
$$;
revoke all on sequence public.supplier_invoice_reference_seq from public,anon,authenticated;

create function public.supplier_invoice_today()
returns date language sql stable set search_path=''
as $$ select (statement_timestamp() at time zone 'Asia/Kolkata')::date $$;

create function public.supplier_invoice_authorize(side text, supplier uuid)
returns void language plpgsql stable security definer set search_path=''
as $$
begin
  if side='admin' then perform public.require_vendor_admin(supplier);
  elsif side is distinct from 'vendor' or not coalesce(public.vendor_operational_member(supplier),false) then
    raise exception 'Supplier invoice unavailable' using errcode='42501';
  end if;
end
$$;

create function public.supplier_invoice_can_access(i public.supplier_invoices, side text)
returns boolean language sql stable set search_path=''
as $$
  select case when side='admin' then coalesce(public.vendor_admin_authorized(),false)
    and not coalesce(public.is_vendor_member(i.vendor_id),false)
    and not exists(select from public.vendors v where v.id=i.vendor_id and v.created_by_user_id=auth.uid())
    when side='vendor' then coalesce(public.vendor_operational_member(i.vendor_id),false) else false end
    and (i.version>0 or i.origin=side)
$$;

create function public.supplier_invoice_file_upload(object_name text)
returns boolean language sql stable security definer set search_path=''
as $$
  select exists(select from public.supplier_invoices i
    where i.id::text=split_part(object_name,'/',1)
      and object_name ~ '^[0-9a-f-]{36}/[0-9a-f-]{36}/[0-9a-f-]{36}\.pdf$'
      and split_part(object_name,'/',2)=auth.uid()::text
      and i.state in ('draft','corrections_requested')
      and exists(select from public.vendors v where v.id=i.vendor_id and v.status='approved')
      and (public.supplier_invoice_can_access(i,'admin') or public.supplier_invoice_can_access(i,'vendor')))
$$;

create function public.supplier_invoice_file_read(object_name text)
returns boolean language sql stable security definer set search_path=''
as $$
  select exists(select from public.supplier_invoice_documents d
    join public.supplier_invoices i on i.id=d.invoice_id
    join public.supplier_invoice_versions v on v.invoice_id=i.id and v.document_id=d.id
    where d.object_path=object_name and (
      (public.supplier_invoice_can_access(i,'admin') and (v.submitted_at is not null or v.author_side='admin'))
      or (public.supplier_invoice_can_access(i,'vendor') and (v.submitted_at is not null or v.author_side='vendor'))
    ))
$$;

insert into storage.buckets(id,name,public,file_size_limit,allowed_mime_types)
values('supplier-invoice-originals','supplier-invoice-originals',false,15728640,array['application/pdf']);

create or replace function public.guard_vendor_storage_settings()
returns trigger language plpgsql set search_path = ''
as $$
begin
  if tg_op in ('INSERT','UPDATE') and new.key in ('vendor_document_bucket','vendor_product_media_bucket')
    and new.value #>> '{}' = 'supplier-invoice-originals' then
    raise exception 'The supplier invoice bucket is reserved for invoice originals';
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
      where not public and id not in ('customer-avatars','invoices','return-attachments','supplier-invoice-originals')
    ),'[]')
  );
end
$$;

revoke all on function public.supplier_invoice_file_upload(text),public.supplier_invoice_file_read(text) from public,anon,authenticated;
grant execute on function public.supplier_invoice_file_upload(text),public.supplier_invoice_file_read(text) to authenticated;
create policy supplier_invoice_original_insert on storage.objects for insert to authenticated
  with check (bucket_id='supplier-invoice-originals' and public.supplier_invoice_file_upload(name));
create policy supplier_invoice_original_read on storage.objects for select to authenticated
  using (bucket_id='supplier-invoice-originals' and public.supplier_invoice_file_read(name));
create policy supplier_invoice_original_insert_scope on storage.objects as restrictive for insert to authenticated
  with check (bucket_id<>'supplier-invoice-originals' or public.supplier_invoice_file_upload(name));
create policy supplier_invoice_original_read_scope on storage.objects as restrictive for select to authenticated
  using (bucket_id<>'supplier-invoice-originals' or public.supplier_invoice_file_read(name));
create policy supplier_invoice_original_no_update on storage.objects as restrictive for update to anon,authenticated
  using (bucket_id<>'supplier-invoice-originals') with check (bucket_id<>'supplier-invoice-originals');
create policy supplier_invoice_original_no_delete on storage.objects as restrictive for delete to anon,authenticated
  using (bucket_id<>'supplier-invoice-originals');
create policy supplier_invoice_original_no_anonymous_read on storage.objects as restrictive for select to anon
  using (bucket_id<>'supplier-invoice-originals');
create policy supplier_invoice_original_no_anonymous_insert on storage.objects as restrictive for insert to anon
  with check (bucket_id<>'supplier-invoice-originals');

create function public.supplier_invoice_eligible(supplier uuid, target uuid)
returns table(item_id uuid, order_id uuid, order_number text, product_name text, variant_description text,
  quantity integer, agreed_unit_paise integer, delivered_at timestamptz)
language sql stable set search_path=''
as $$
  select x.id,w.id,w.order_number,x.product_name,x.variant_description,x.quantity,x.supply_price_paise,w.delivered_at
  from public.vendor_order_items x join public.vendor_orders w on w.id=x.vendor_order_id
  join public.orders p on p.id=w.catalog_order_id
  join public.order_items source on source.id=x.catalog_order_item_id and source.order_id=p.id
  left join public.supplier_invoice_allocations a on a.item_id=x.id
  where w.vendor_id=supplier and w.status='delivered' and w.delivered_at is not null and w.currency='INR'
    and p.status='delivered' and p.payment_status='paid' and p.currency='INR'
    and x.status='delivered' and x.quantity>0 and x.supply_price_paise>0
    and w.vendor_invoice_number is null and w.vendor_invoice_path is null
    and (a.item_id is null or a.invoice_id=target)
    and not exists(select from public.return_requests r where r.order_id=p.id and r.status not in ('rejected','cancelled'))
    and not exists(select from public.vendor_return_cases r join public.vendor_order_items returned on returned.id=r.vendor_order_item_id
      where returned.vendor_order_id=w.id and r.status<>'rejected')
$$;

create function public.supplier_invoice_candidates(side text,supplier uuid,target uuid default null,search text default '',page_number integer default 1)
returns jsonb language plpgsql stable security definer set search_path=''
as $$
begin
  perform public.supplier_invoice_authorize(side,supplier);
  if supplier is null or not exists(select from public.vendors where id=supplier and status='approved') then
    raise exception 'Approved supplier required' using errcode='42501';
  end if;
  if target is not null and not exists(select from public.supplier_invoices i
    where i.id=target and i.vendor_id=supplier and public.supplier_invoice_can_access(i,side)) then
    raise exception 'Supplier invoice unavailable' using errcode='42501';
  end if;
  if not coalesce(page_number between 1 and 100000,false) or length(coalesce(search,''))>120 then raise exception 'Invalid filters'; end if;
  return (with rows as materialized (
    select * from public.supplier_invoice_eligible(supplier,target) e
    where strpos(lower(concat_ws(' ',e.order_number,e.product_name,e.variant_description)),lower(btrim(coalesce(search,''))))>0
  ), page as (select * from rows order by delivered_at desc,item_id limit 25 offset (page_number-1)*25)
  select jsonb_build_object('count',(select count(*) from rows),'rows',coalesce((
    select jsonb_agg(to_jsonb(p) order by p.delivered_at desc,p.item_id) from page p),'[]')));
end
$$;

create function public.supplier_invoice_register_original(target uuid,side text,object_path text,filename text)
returns jsonb language plpgsql security definer set search_path=''
as $$
declare i public.supplier_invoices; d public.supplier_invoice_documents; stored jsonb; size_bytes integer;
begin
  select * into i from public.supplier_invoices where id=target for update;
  if not found or not public.supplier_invoice_can_access(i,side) then raise exception 'Supplier invoice unavailable' using errcode='42501'; end if;
  if split_part(object_path,'/',1) is distinct from i.id::text or split_part(object_path,'/',2) is distinct from auth.uid()::text
    or not coalesce(object_path ~ '^[0-9a-f-]{36}/[0-9a-f-]{36}/[0-9a-f-]{36}\.pdf$',false)
    or not coalesce(length(btrim(filename)) between 1 and 180 and filename !~ '[[:cntrl:]/\\]' and filename ~* '\.pdf$',false) then
    raise exception 'Choose a valid original PDF filename and upload path';
  end if;
  select * into d from public.supplier_invoice_documents where supplier_invoice_documents.object_path=supplier_invoice_register_original.object_path;
  if d.id is not null then
    if d.uploaded_by is distinct from auth.uid() or d.filename is distinct from btrim(filename) then raise exception 'Original path already registered'; end if;
    return jsonb_build_object('id',d.id,'filename',d.filename,'size_bytes',d.size_bytes);
  end if;
  if not public.supplier_invoice_file_upload(object_path) then raise exception 'Original upload is closed' using errcode='42501'; end if;
  select o.metadata into stored from storage.objects o join storage.buckets b on b.id=o.bucket_id and not b.public
    where o.bucket_id='supplier-invoice-originals' and o.name=object_path and o.owner_id=auth.uid()::text;
  if stored->>'size' ~ '^[0-9]{1,8}$' then size_bytes:=(stored->>'size')::integer; end if;
  if stored->>'mimetype' is distinct from 'application/pdf' or not coalesce(size_bytes between 1 and 15728640,false) then
    raise exception 'Upload the original owner-scoped PDF within 15 MiB before registering it';
  end if;
  insert into public.supplier_invoice_documents(invoice_id,object_path,filename,size_bytes,uploaded_by)
    values(i.id,object_path,btrim(filename),size_bytes,auth.uid()) returning * into d;
  return jsonb_build_object('id',d.id,'filename',d.filename,'size_bytes',d.size_bytes);
end
$$;

create function public.supplier_invoice_original_available(document uuid)
returns boolean language sql stable set search_path=''
as $$
  select exists(select from public.supplier_invoice_documents d
    join storage.buckets b on b.id='supplier-invoice-originals' and not b.public
    join storage.objects o on o.bucket_id=b.id and o.name=d.object_path
    where d.id=document and o.metadata->>'mimetype'='application/pdf' and o.metadata->>'size'=d.size_bytes::text)
$$;

create function public.supplier_invoice_original(target uuid,side text,version_number integer)
returns jsonb language plpgsql stable security definer set search_path=''
as $$
declare i public.supplier_invoices; d public.supplier_invoice_documents;
begin
  select * into i from public.supplier_invoices where id=target;
  if not found or not public.supplier_invoice_can_access(i,side) then raise exception 'Original unavailable' using errcode='42501'; end if;
  select doc.* into d from public.supplier_invoice_versions v join public.supplier_invoice_documents doc on doc.id=v.document_id
    where v.invoice_id=i.id and v.number=version_number and (v.submitted_at is not null or v.author_side=side);
  if not public.supplier_invoice_original_available(d.id) then raise exception 'Original unavailable' using errcode='42501'; end if;
  return jsonb_build_object('bucket','supplier-invoice-originals','path',d.object_path,
    'filename',d.filename,'mime_type','application/pdf','size_bytes',d.size_bytes);
end
$$;

-- Serialize catalogue states in the order used by fulfilment operations, then re-read eligible snapshots.
create function public.supplier_invoice_lock_lines(items uuid[])
returns void language plpgsql set search_path=''
as $$
begin
  perform p.id from public.orders p where p.id in (
    select w.catalog_order_id from public.vendor_order_items x join public.vendor_orders w on w.id=x.vendor_order_id where x.id=any(items)
  ) order by p.id for update;
  perform w.id from public.vendor_orders w where w.id in (
    select x.vendor_order_id from public.vendor_order_items x where x.id=any(items)
  ) order by w.id for update;
  perform x.id from public.vendor_order_items x where x.id=any(items) order by x.id for update;
end
$$;

-- Both write paths continue to use their own identity and guard against claiming the same work.
create function public.supplier_invoice_guard_legacy_slot()
returns trigger language plpgsql security definer set search_path=''
as $$
begin
  if new.vendor_invoice_number is not null and (new.vendor_invoice_number,new.vendor_invoice_path) is distinct from (old.vendor_invoice_number,old.vendor_invoice_path) then
    perform pg_advisory_xact_lock(hashtextextended('supplier-number:'||new.vendor_id||':'||lower(btrim(new.vendor_invoice_number)),0));
    if exists(select from public.supplier_invoice_allocations a join public.supplier_invoice_lines l
      on (l.invoice_id,l.version,l.item_id)=(a.invoice_id,a.version,a.item_id) where l.order_id=new.id)
      or exists(select from public.supplier_invoices i where i.vendor_id=new.vendor_id and i.state not in ('draft','rejected')
        and lower(i.supplier_number)=lower(btrim(new.vendor_invoice_number))) then
      raise exception 'Use the existing structured supplier invoice for this number or fulfilment' using errcode='23505';
    end if;
  end if;
  return new;
end
$$;
create trigger supplier_invoice_guard_legacy_slot
before update of vendor_invoice_number,vendor_invoice_path on public.vendor_orders
for each row execute function public.supplier_invoice_guard_legacy_slot();

create function public.supplier_invoice_actions(i public.supplier_invoices,side text)
returns text[] language sql immutable set search_path=''
as $$
  select case when i.state in ('draft','corrections_requested') then array['save','submit']
    when side='admin' and i.state in ('submitted','resubmitted') then array['start']
    when side='admin' and i.state='under_review' then array['corrections','approve','reject']
    when side='admin' and i.state='approved' then array['flag']
    else '{}'::text[] end
$$;

create function public.supplier_invoice_save(i public.supplier_invoices,side text,body jsonb,sending boolean)
returns void language plpgsql set search_path=''
as $$
declare n integer:=i.version+1; existing_side text; submitted_date date; receipt_date date; number_value text;
  business text; tax_id text; adjustment_reason text; shared_notes text; private_note text;
  original uuid; items uuid[]; subtotal bigint; taxes bigint; adjustment bigint; total bigint; calculated numeric; tax_mode text;
begin
  if jsonb_typeof(body->'lines') is distinct from 'array' or jsonb_array_length(body->'lines')>100 then
    raise exception 'Provide up to 100 invoice lines';
  end if;
  if side='vendor' and (body ? 'internal_note' or body ? 'received_date') then
    raise exception 'Receipt date and Admin notes are managed by Admin' using errcode='42501';
  end if;
  select v.author_side,v.received_date into existing_side,receipt_date
    from public.supplier_invoice_versions v where v.invoice_id=i.id and v.number=n and v.submitted_at is null;
  if found and existing_side<>side then raise exception 'The other party is preparing the correction' using errcode='40001'; end if;

  submitted_date:=nullif(body->>'invoice_date','')::date;
  if side='admin' then receipt_date:=nullif(body->>'received_date','')::date; end if;
  if sending and receipt_date is null then
    select coalesce(v.received_date,public.supplier_invoice_today()) into receipt_date
      from (select 1) base left join public.supplier_invoice_versions v on v.invoice_id=i.id and v.number=i.version;
  end if;
  number_value:=nullif(btrim(body->>'supplier_number'),'');
  business:=nullif(btrim(body->>'supplier_business'),'');
  tax_id:=nullif(btrim(body->>'supplier_tax_id'),'');
  adjustment_reason:=nullif(btrim(body->>'adjustment_reason'),'');
  shared_notes:=nullif(btrim(body->>'shared_notes'),'');
  private_note:=nullif(btrim(body->>'internal_note'),'');
  original:=nullif(body->>'document_id','')::uuid;
  subtotal:=nullif(body->>'subtotal_paise','')::bigint;
  taxes:=coalesce(nullif(body->>'tax_paise','')::bigint,0);
  adjustment:=coalesce(nullif(body->>'adjustment_paise','')::bigint,0);
  total:=nullif(body->>'total_paise','')::bigint;
  tax_mode:=coalesce(body->>'tax_mode','none');
  if coalesce(body->>'currency','INR')<>'INR' or submitted_date>public.supplier_invoice_today()
    or receipt_date>public.supplier_invoice_today() or receipt_date<submitted_date
    or (submitted_date is not null and not isfinite(submitted_date))
    or (receipt_date is not null and not isfinite(receipt_date))
    or length(number_value)>100 or length(business)>200 or length(tax_id)>80
    or length(adjustment_reason)>2000 or length(shared_notes)>4000 or length(private_note)>4000
    or tax_mode not in ('none','inclusive','exclusive') or subtotal not between 0 and 9000000000000
    or taxes not between 0 and 9000000000000 or adjustment not between -9000000000000 and 9000000000000
    or total not between 1 and 9000000000000 then raise exception 'Check invoice header, dates, tax mode and paise amounts'; end if;
  if original is not null and not exists(select from public.supplier_invoice_documents d where d.invoice_id=i.id and d.id=original
    and (d.uploaded_by=auth.uid() or exists(select from public.supplier_invoice_versions v where v.invoice_id=i.id
      and v.document_id=d.id and (v.submitted_at is not null or v.author_side=side)))) then
    raise exception 'Choose an authorized original registered to this invoice' using errcode='42501';
  end if;

  select array_agg(l.item_id) into items from jsonb_to_recordset(body->'lines') l(item_id uuid,reported_unit_paise bigint,quantity integer);
  if coalesce(cardinality(items),0)<>(select count(distinct item) from unnest(items) item) then raise exception 'Each item can appear only once'; end if;
  if sending then perform public.supplier_invoice_lock_lines(items); end if;
  if exists(select from jsonb_to_recordset(body->'lines') l(item_id uuid,reported_unit_paise bigint,quantity integer)
    left join public.supplier_invoice_eligible(i.vendor_id,i.id) e on e.item_id=l.item_id
    where e.item_id is null or l.quantity is distinct from e.quantity
      or not coalesce(l.reported_unit_paise between 0 and 9000000000000,false)) then
    raise exception 'Select eligible supplier items and their full delivered quantities' using errcode='23514';
  end if;
  select coalesce(sum(l.reported_unit_paise::numeric*l.quantity),0) into calculated
    from jsonb_to_recordset(body->'lines') l(item_id uuid,reported_unit_paise bigint,quantity integer);
  if calculated>9000000000000 then raise exception 'Recorded line total exceeds the supported invoice amount'; end if;
  if sending and (number_value is null or business is null or submitted_date is null or receipt_date is null
    or not public.supplier_invoice_original_available(original) or coalesce(cardinality(items),0)=0
    or subtotal is distinct from calculated::bigint or (tax_mode='none' and taxes<>0)
    or (tax_mode='inclusive' and taxes>subtotal) or (adjustment<>0 and adjustment_reason is null)
    or total is null or total<>subtotal+adjustment+case when tax_mode='exclusive' then taxes else 0 end) then
    raise exception 'Provide invoice identity, original PDF and complete lines with consistent subtotal, tax, adjustments and total' using errcode='23514';
  end if;

  if sending then
    perform pg_advisory_xact_lock(hashtextextended('supplier-number:'||i.vendor_id||':'||lower(number_value),0));
    if exists(select from public.vendor_orders w where w.vendor_id=i.vendor_id and lower(btrim(w.vendor_invoice_number))=lower(number_value)) then
      raise exception 'This supplier invoice number exists in the legacy archive' using errcode='23505';
    end if;
  end if;
  insert into public.supplier_invoice_versions(invoice_id,number,author_side,author_id,supplier_number,invoice_date,received_date,
    supplier_business,supplier_tax_id,document_id,subtotal_paise,tax_paise,tax_mode,adjustment_paise,adjustment_reason,total_paise,shared_notes,internal_note)
  values(i.id,n,side,auth.uid(),number_value,submitted_date,receipt_date,business,tax_id,original,subtotal,taxes,tax_mode,
    adjustment,adjustment_reason,total,shared_notes,private_note)
  on conflict(invoice_id,number) do update set author_id=excluded.author_id,supplier_number=excluded.supplier_number,
    invoice_date=excluded.invoice_date,received_date=excluded.received_date,supplier_business=excluded.supplier_business,
    supplier_tax_id=excluded.supplier_tax_id,document_id=excluded.document_id,subtotal_paise=excluded.subtotal_paise,
    tax_paise=excluded.tax_paise,tax_mode=excluded.tax_mode,adjustment_paise=excluded.adjustment_paise,
    adjustment_reason=excluded.adjustment_reason,total_paise=excluded.total_paise,shared_notes=excluded.shared_notes,internal_note=excluded.internal_note;

  delete from public.supplier_invoice_lines l where l.invoice_id=i.id and l.version=n;
  insert into public.supplier_invoice_lines
    select i.id,n,e.item_id,e.order_id,e.order_number,e.product_name,e.variant_description,e.quantity,e.agreed_unit_paise,l.reported_unit_paise
    from jsonb_to_recordset(body->'lines') l(item_id uuid,reported_unit_paise bigint,quantity integer)
    join public.supplier_invoice_eligible(i.vendor_id,i.id) e on e.item_id=l.item_id;
  if sending then
    delete from public.supplier_invoice_allocations a where a.invoice_id=i.id;
    insert into public.supplier_invoice_allocations(item_id,invoice_id,version)
      select l.item_id,l.invoice_id,l.version from public.supplier_invoice_lines l where l.invoice_id=i.id and l.version=n
      order by l.item_id;
    update public.supplier_invoice_versions set submitted_at=clock_timestamp() where invoice_id=i.id and number=n;
    update public.supplier_invoices set version=n,supplier_number=number_value,
      state=case when i.version=0 then 'submitted' else 'resubmitted' end where id=i.id;
  end if;
end
$$;

create function public.supplier_invoice_notice(i public.supplier_invoices,side text,action text,reason text)
returns void language plpgsql set search_path=''
as $$
declare title text;
begin
  title:=case action when 'submit' then case when i.state='resubmitted' then 'Supplier invoice resubmitted'
    when side='admin' then 'Received supplier invoice recorded' else 'Supplier invoice submitted' end
    when 'start' then 'Supplier invoice review started'
    when 'corrections' then 'Supplier invoice corrections requested'
    when 'approve' then 'Supplier invoice approved'
    when 'flag' then 'Approved supplier invoice issue flagged' else 'Supplier invoice rejected' end;
  if side='vendor' then
    insert into public.notifications(user_id,type,title,body,data)
      select distinct u.user_id,'supplier_invoice.'||i.state,title,i.reference,
        jsonb_build_object('url','/admin/vendors/vendor-invoices/'||i.id,'invoice_id',i.id)
      from public.user_roles u join public.roles r on r.id=u.role_id where r.code='admin'
        and not exists(select from public.vendor_users m where m.vendor_id=i.vendor_id and m.user_id=u.user_id)
        and not exists(select from public.vendors v where v.id=i.vendor_id and v.created_by_user_id=u.user_id);
  else
    insert into public.vendor_notifications(vendor_id,title,body,destination)
      values(i.vendor_id,title,i.reference||case when action in ('corrections','reject','flag') then ' · '||reason else '' end,'/invoices/'||i.id);
  end if;
end
$$;

create function public.supplier_invoice_command(target uuid,supplier uuid,side text,action text,expected_revision integer,
  request_id uuid,body jsonb default '{}')
returns jsonb language plpgsql security definer set search_path=''
as $$
declare i public.supplier_invoices; v public.supplier_invoice_versions; input jsonb; response jsonb; reason text; items uuid[];
begin
  perform public.supplier_invoice_authorize(side,supplier);
  if supplier is null or jsonb_typeof(body) is distinct from 'object' then raise exception 'Provide an invoice command'; end if;
  input:=jsonb_build_array('supplier_invoice',target,supplier,side,action,expected_revision,body);
  response:=public.vendor_verification_replay(request_id,input);
  if response is not null then return response; end if;
  perform from public.vendors where id=supplier and status='approved' for update;
  if not found then raise exception 'Approved supplier required' using errcode='42501'; end if;

  if target is null then
    if action is distinct from 'create' or expected_revision is distinct from 0 then raise exception 'Create a new draft first'; end if;
    insert into public.supplier_invoices(vendor_id,origin,creator) values(supplier,side,auth.uid()) returning * into i;
  else
    select * into i from public.supplier_invoices h where h.id=target and h.vendor_id=supplier for update;
    if not found or not public.supplier_invoice_can_access(i,side) then raise exception 'Supplier invoice unavailable' using errcode='42501'; end if;
    if i.revision is distinct from expected_revision then raise exception 'The invoice changed. Refresh before continuing.' using errcode='40001'; end if;
    if not coalesce(action=any(public.supplier_invoice_actions(i,side)),false) then raise exception 'This invoice action is unavailable' using errcode='42501'; end if;
    if action in ('save','submit') then
      perform public.supplier_invoice_save(i,side,body,action='submit');
    else
      reason:=nullif(btrim(body->>'reason'),'');
      if length(reason)>2000 or (action in ('corrections','reject','flag') and reason is null) then
        raise exception 'Enter a reason of up to 2,000 characters';
      end if;
      if action='approve' then
        select * into strict v from public.supplier_invoice_versions where invoice_id=i.id and number=i.version and submitted_at is not null;
        select array_agg(l.item_id) into items from public.supplier_invoice_lines l where l.invoice_id=i.id and l.version=i.version;
        perform public.supplier_invoice_lock_lines(items);
        if not public.supplier_invoice_original_available(v.document_id) or coalesce(cardinality(items),0)=0 or exists (
          select from public.supplier_invoice_lines l
          left join public.supplier_invoice_eligible(i.vendor_id,i.id) eligible on eligible.item_id=l.item_id
          left join public.supplier_invoice_allocations a on (a.invoice_id,a.version,a.item_id)=(l.invoice_id,l.version,l.item_id)
          where l.invoice_id=i.id and l.version=i.version and (eligible.order_id is distinct from l.order_id
            or eligible.quantity is distinct from l.quantity or eligible.agreed_unit_paise is distinct from l.agreed_unit_paise or a.item_id is null)
        ) then raise exception 'Original or fulfilment eligibility changed. Request a correction.' using errcode='23514'; end if;
        if reason is null and exists (
          select from public.supplier_invoice_lines l where l.invoice_id=i.id and l.version=i.version
          having bool_or(l.agreed_unit_paise<>l.reported_unit_paise) or sum(l.agreed_unit_paise::bigint*l.quantity)<>v.total_paise
        ) then raise exception 'Explain the reviewed discrepancy before approving this invoice'; end if;
      end if;
      update public.supplier_invoices set state=case action when 'start' then 'under_review' when 'corrections' then 'corrections_requested'
        when 'approve' then 'approved' when 'flag' then state else 'rejected' end,
        approved_version=case when action='approve' then version else approved_version end where id=i.id;
      if action='reject' then delete from public.supplier_invoice_allocations a where a.invoice_id=i.id; end if;
    end if;
    update public.supplier_invoices h set revision=h.revision+1,updated_at=clock_timestamp() where h.id=i.id returning * into i;
    if action<>'save' then
      insert into public.supplier_invoice_events(invoice_id,version,action,state,actor_side,actor_id,reason)
        values(i.id,i.version,action,i.state,side,auth.uid(),reason);
      perform public.supplier_invoice_notice(i,side,action,reason);
    end if;
  end if;
  response:=jsonb_build_object('id',i.id,'reference',i.reference,'state',i.state,'version',i.version,'revision',i.revision);
  insert into public.vendor_verification_commands values(auth.uid(),request_id,input,response);
  return response;
end
$$;

create function public.supplier_invoice_version_lines(target uuid, version_number integer, supplier uuid)
returns jsonb language sql stable set search_path=''
as $$
  select coalesce(jsonb_agg((to_jsonb(l)-'invoice_id'-'version')||jsonb_build_object(
    'agreed_paise',l.agreed_unit_paise::bigint*l.quantity,'reported_paise',l.reported_unit_paise*l.quantity,
    'currently_eligible',e.item_id is not null,
    'earning_id',earning.id,'settlement_id',settlement.id,'settlement_status',settlement.status,
    'eligible_earning_paise',case when earning.id is not null then l.agreed_unit_paise::bigint*l.quantity else 0 end,
    'matched_paise',case when earning.id is not null and l.reported_unit_paise=l.agreed_unit_paise
      then l.agreed_unit_paise::bigint*l.quantity else 0 end
  ) order by l.order_number,l.item_id),'[]')
  from public.supplier_invoice_lines l
  left join public.supplier_invoice_eligible(supplier,target) e on e.item_id=l.item_id and e.order_id=l.order_id
    and e.quantity=l.quantity and e.agreed_unit_paise=l.agreed_unit_paise
  left join public.vendor_transactions earning on e.item_id is not null and earning.vendor_id=supplier
    and earning.vendor_order_id=l.order_id and earning.transaction_type='earning' and earning.currency='INR'
    and earning.source_reference='catalog:'||l.order_id
    and earning.amount*100=(
      select sum(x.supply_price_paise::bigint*x.quantity) from public.vendor_order_items x
      where x.vendor_order_id=l.order_id and x.status='delivered'
    )
  left join public.vendor_settlements settlement on settlement.id=earning.catalog_settlement_id and settlement.vendor_id=supplier
  where l.invoice_id=target and l.version=version_number
$$;

create function public.supplier_invoice_detail(target uuid,side text)
returns jsonb language plpgsql stable security definer set search_path=''
as $$
declare i public.supplier_invoices; actions text[];
begin
  select * into i from public.supplier_invoices where id=target;
  if not found or not public.supplier_invoice_can_access(i,side) then raise exception 'Supplier invoice unavailable' using errcode='42501'; end if;
  actions:=public.supplier_invoice_actions(i,side);
  if not exists(select from public.vendors where id=i.vendor_id and status='approved')
    or exists(select from public.supplier_invoice_versions v where v.invoice_id=i.id and v.submitted_at is null and v.author_side<>side) then
    actions:='{}';
  end if;
  return (to_jsonb(i)-'creator')||jsonb_build_object(
    'vendor_name',(select coalesce(nullif(v.business_name,''),v.store_name) from public.vendors v where v.id=i.vendor_id),
    'allowed_actions',actions,
    'versions',coalesce((select jsonb_agg((to_jsonb(v)-'author_id'-case when side='vendor' then 'internal_note' else '' end)||
      jsonb_build_object('document', case when d.id is not null then jsonb_build_object(
        'id',d.id,'filename',d.filename,'size_bytes',d.size_bytes,'mime_type','application/pdf',
        'available',public.supplier_invoice_original_available(d.id)) end,
        'lines',public.supplier_invoice_version_lines(i.id,v.number,i.vendor_id)) order by v.number desc)
      from public.supplier_invoice_versions v left join public.supplier_invoice_documents d on d.id=v.document_id
      where v.invoice_id=i.id and (v.submitted_at is not null or v.author_side=side)),'[]'),
    'events',coalesce((select jsonb_agg(to_jsonb(e)-case when side='vendor' then 'actor_id' else '' end-
      case when side='vendor' and e.action='approve' then 'reason' else '' end order by e.id desc)
      from public.supplier_invoice_events e where e.invoice_id=i.id),'[]')
  );
end
$$;

create function public.supplier_invoice_list(side text,supplier uuid default null,status_filter text default null,
  search text default '',from_date date default null,to_date date default null,page_number integer default 1)
returns jsonb language plpgsql stable security definer set search_path=''
as $$
begin
  perform public.supplier_invoice_authorize(side,supplier);
  if not coalesce(page_number between 1 and 100000,false) or length(coalesce(search,''))>120 or from_date>to_date
    or (status_filter is not null and status_filter not in ('draft','awaiting','submitted','under_review','corrections_requested','resubmitted','approved','rejected'))
  then raise exception 'Invalid invoice filters'; end if;
  return (with filtered as materialized (
    select i.id,i.reference,i.vendor_id,i.origin,i.state,i.updated_at,
      coalesce(nullif(s.business_name,''),s.store_name) as vendor_name,
      v.supplier_number,v.invoice_date,v.received_date,v.total_paise
    from public.supplier_invoices i join public.vendors s on s.id=i.vendor_id
    left join public.supplier_invoice_versions v on v.invoice_id=i.id and v.number=case when i.version=0 then 1 else i.version end
    where (supplier is null or i.vendor_id=supplier) and public.supplier_invoice_can_access(i,side)
      and (from_date is null or v.invoice_date>=from_date) and (to_date is null or v.invoice_date<=to_date)
      and (strpos(lower(concat_ws(' ',i.reference,s.business_name,s.store_name,v.supplier_number)),lower(btrim(coalesce(search,''))))>0
        or exists(select from public.supplier_invoice_lines l where l.invoice_id=i.id and l.version=v.number
          and strpos(lower(l.order_number),lower(btrim(coalesce(search,''))))>0))
  ), matched as materialized (
    select * from filtered f where status_filter is null or f.state=status_filter
      or (status_filter='awaiting' and f.state in ('submitted','resubmitted','under_review'))
  ), page as (select * from matched order by updated_at desc,id limit 25 offset (page_number-1)*25)
  select jsonb_build_object('count',(select count(*) from matched),
    'summary',(select jsonb_build_object(
      'recorded_paise',coalesce(sum(total_paise) filter(where state<>'draft'),0)::text,
      'approved_paise',coalesce(sum(total_paise) filter(where state='approved'),0)::text,
      'awaiting',count(*) filter(where state in ('submitted','resubmitted','under_review')),
      'corrections_requested',count(*) filter(where state='corrections_requested'),
      'rejected',count(*) filter(where state='rejected')) from filtered),
    'rows',coalesce((select jsonb_agg(to_jsonb(p) order by p.updated_at desc,p.id) from page p),'[]')));
end
$$;

revoke all on function public.supplier_invoice_today(),public.supplier_invoice_authorize(text,uuid),
  public.supplier_invoice_can_access(public.supplier_invoices,text),public.supplier_invoice_eligible(uuid,uuid),
  public.supplier_invoice_original_available(uuid),public.supplier_invoice_lock_lines(uuid[]),public.supplier_invoice_guard_legacy_slot(),
  public.supplier_invoice_actions(public.supplier_invoices,text),public.supplier_invoice_save(public.supplier_invoices,text,jsonb,boolean),
  public.supplier_invoice_notice(public.supplier_invoices,text,text,text),public.supplier_invoice_version_lines(uuid,integer,uuid),
  public.supplier_invoice_candidates(text,uuid,uuid,text,integer),public.supplier_invoice_register_original(uuid,text,text,text),
  public.supplier_invoice_original(uuid,text,integer),public.supplier_invoice_command(uuid,uuid,text,text,integer,uuid,jsonb),
  public.supplier_invoice_detail(uuid,text),public.supplier_invoice_list(text,uuid,text,text,date,date,integer) from public,anon,authenticated;
grant execute on function public.supplier_invoice_candidates(text,uuid,uuid,text,integer),
  public.supplier_invoice_register_original(uuid,text,text,text),public.supplier_invoice_original(uuid,text,integer),
  public.supplier_invoice_command(uuid,uuid,text,text,integer,uuid,jsonb),public.supplier_invoice_detail(uuid,text),
  public.supplier_invoice_list(text,uuid,text,text,date,date,integer) to authenticated;

commit;
