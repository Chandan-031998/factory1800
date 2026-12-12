begin;

alter table public.customisation_requests drop constraint customisation_requests_status_check;
alter table public.customisation_requests add constraint customisation_requests_status_check check (status in (
  'draft','submitted','under_review','additional_information_required','rejected','quotation_prepared','quotation_sent',
  'quotation_accepted','quotation_rejected','design_preparation','awaiting_design_approval','design_revision_requested',
  'design_approved','awaiting_payment','confirmed','in_production','completed','cancelled','closed'
));

alter table public.customisation_categories
  add column image_path text check (image_path is null or image_path ~ '^custom-studio/[0-9a-f-]+[.](jpg|png|webp)$'),
  add column minimum_quantity integer not null default 1 check (minimum_quantity between 1 and 100000),
  add column indicative_price_paise bigint check (indicative_price_paise between 0 and 10000000000),
  add column production_days integer check (production_days between 1 and 730);
alter table public.product_customisation_settings
  add column minimum_quantity integer not null default 1 check (minimum_quantity between 1 and 100000),
  add column additional_price_paise bigint check (additional_price_paise between 0 and 10000000000),
  add column production_days integer check (production_days between 1 and 730),
  add column instructions text check (length(instructions)<=2000),
  add column supported_fields text[];
alter table public.customisation_settings
  add column quotation_valid_days integer not null default 14 check (quotation_valid_days between 1 and 365),
  add column default_advance_bps integer not null default 5000 check (default_advance_bps between 0 and 10000),
  add column default_quotation_terms text not null default '' check (length(default_quotation_terms)<=6000);

create table public.customisation_quotations (
  id uuid primary key default gen_random_uuid(),
  request_id uuid not null references public.customisation_requests(id) on delete restrict,
  version integer not null check (version>0),
  number text not null unique,
  source_id uuid references public.customisation_quotations(id) on delete restrict,
  status text not null default 'draft' check (status in ('draft','sent','accepted','rejected','revision_requested','superseded','withdrawn')),
  quotation_date date not null,
  valid_until date not null check (valid_until>=quotation_date),
  production_days integer not null check (production_days between 1 and 730),
  estimated_delivery date,
  terms text not null check (length(terms)<=6000),
  advance_bps integer not null check (advance_bps between 0 and 10000),
  tax_bps integer not null check (tax_bps between 0 and 10000),
  discount_paise bigint not null check (discount_paise>=0),
  subtotal_paise bigint not null check (subtotal_paise>=0),
  internal_total_paise bigint not null check (internal_total_paise>=0),
  tax_paise bigint not null check (tax_paise>=0),
  total_paise bigint not null check (total_paise>=0),
  advance_paise bigint not null check (advance_paise between 0 and total_paise),
  remaining_paise bigint not null check (remaining_paise=total_paise-advance_paise),
  customer_name text not null,
  product_name text not null,
  request_reference text not null,
  sent_at timestamptz,
  customer_decision_at timestamptz,
  customer_comment text,
  created_by uuid not null references auth.users(id),
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  unique(request_id,version),
  check (discount_paise<=subtotal_paise),
  check (total_paise=subtotal_paise-discount_paise+tax_paise)
);
create unique index studio_one_active_quote on public.customisation_quotations(request_id) where status in ('sent','accepted');
create unique index studio_one_draft_quote on public.customisation_quotations(request_id) where status='draft';

create table public.customisation_quotation_items (
  id uuid primary key default gen_random_uuid(),
  quotation_id uuid not null references public.customisation_quotations(id) on delete cascade,
  component text not null check (component in ('base','fabric','material','stitching','embroidery','customisation','design','packaging','shipping','other')),
  description text not null check (length(btrim(description)) between 1 and 240),
  quantity integer not null check (quantity between 1 and 100000),
  unit_price_paise bigint not null check (unit_price_paise between 0 and 10000000000),
  unit_internal_paise bigint not null check (unit_internal_paise between 0 and 10000000000),
  line_total_paise bigint generated always as (quantity * unit_price_paise) stored,
  sort_order integer not null,
  unique(quotation_id,sort_order)
);

create table public.customisation_designs (
  id uuid primary key default gen_random_uuid(),
  request_id uuid not null references public.customisation_requests(id) on delete restrict,
  version integer not null check (version>0),
  status text not null default 'draft' check (status in ('draft','sent','approved','changes_requested','superseded','discarded')),
  description text not null check (length(btrim(description)) between 1 and 4000),
  created_by uuid not null references auth.users(id),
  created_at timestamptz not null default now(),
  sent_at timestamptz,
  unique(request_id,version),
  unique(id,request_id)
);
create unique index studio_one_draft_design on public.customisation_designs(request_id) where status='draft';
create unique index studio_one_sent_design on public.customisation_designs(request_id) where status='sent';

create table public.customisation_design_approvals (
  id uuid primary key default gen_random_uuid(),
  design_id uuid not null unique references public.customisation_designs(id),
  customer_id uuid not null references auth.users(id),
  decision text not null check (decision in ('approved','changes_requested')),
  feedback text check (length(feedback)<=4000),
  decided_at timestamptz not null default now()
);
create table public.customisation_messages (
  id uuid primary key default gen_random_uuid(),
  request_id uuid not null references public.customisation_requests(id) on delete restrict,
  sender_id uuid not null references auth.users(id),
  sender_kind text not null check (sender_kind in ('admin','customer')),
  body text not null default '' check (length(body)<=6000),
  created_at timestamptz not null default now(),
  published_at timestamptz,
  unique(id,request_id)
);
create index studio_messages_request_idx on public.customisation_messages(request_id,published_at);
create table public.customisation_message_reads (
  message_id uuid not null references public.customisation_messages(id) on delete cascade,
  reader_id uuid not null references auth.users(id),
  read_at timestamptz not null default now(),
  primary key(message_id,reader_id)
);
create table public.customisation_internal_notes (
  id uuid primary key default gen_random_uuid(),
  request_id uuid not null references public.customisation_requests(id) on delete restrict,
  author_id uuid not null references auth.users(id),
  body text not null check (length(btrim(body)) between 1 and 6000),
  created_at timestamptz not null default now()
);
create index studio_notes_request_idx on public.customisation_internal_notes(request_id,created_at);
create table public.customisation_workflow_files (
  id uuid primary key default gen_random_uuid(),
  request_id uuid not null references public.customisation_requests(id) on delete restrict,
  message_id uuid,
  design_id uuid,
  object_path text not null unique,
  filename text not null check (length(filename) between 1 and 255 and filename !~ '[/\\[:cntrl:]]'),
  mime_type text not null check (mime_type in ('image/jpeg','image/png','image/webp','application/pdf')),
  byte_size integer not null check (byte_size between 1 and 10485760),
  created_at timestamptz not null default now(),
  foreign key(message_id,request_id) references public.customisation_messages(id,request_id) on delete cascade,
  foreign key(design_id,request_id) references public.customisation_designs(id,request_id) on delete restrict,
  check ((message_id is null)<>(design_id is null)),
  check (
    (mime_type='image/jpeg' and filename ~* '[.]jpe?g$') or (mime_type='image/png' and filename ~* '[.]png$')
    or (mime_type='image/webp' and filename ~* '[.]webp$') or (mime_type='application/pdf' and filename ~* '[.]pdf$')
  )
);
create index studio_workflow_message_files_idx on public.customisation_workflow_files(message_id);
create index studio_workflow_design_files_idx on public.customisation_workflow_files(design_id);
create table public.customisation_production_orders (
  id uuid primary key default gen_random_uuid(),
  request_id uuid not null unique references public.customisation_requests(id),
  quotation_id uuid not null references public.customisation_quotations(id),
  design_id uuid not null references public.customisation_designs(id),
  status text not null check (status in ('confirmed','in_production','completed','cancelled')),
  payment_reference text,
  verified_payment_paise bigint not null check (verified_payment_paise>=0),
  verified_by uuid not null references auth.users(id),
  confirmed_at timestamptz not null default now(),
  started_at timestamptz,
  completed_at timestamptz,
  cancelled_at timestamptz
);
create table public.customisation_workflow_events (
  id uuid primary key default gen_random_uuid(),
  request_id uuid not null references public.customisation_requests(id) on delete restrict,
  actor_id uuid not null references auth.users(id),
  operation text not null,
  details jsonb not null default '{}',
  created_at timestamptz not null default now()
);
create index studio_events_request_idx on public.customisation_workflow_events(request_id,created_at);
create table public.customisation_form_drafts (
  category_id uuid primary key references public.customisation_categories(id) on delete cascade,
  fields jsonb not null check (jsonb_typeof(fields)='array' and octet_length(fields::text)<=131072),
  updated_by uuid not null references auth.users(id),
  updated_at timestamptz not null default now()
);

do $$
declare t text;
begin
  foreach t in array array['customisation_quotations','customisation_quotation_items','customisation_designs',
    'customisation_design_approvals','customisation_messages','customisation_message_reads','customisation_internal_notes',
    'customisation_workflow_files','customisation_production_orders','customisation_workflow_events','customisation_form_drafts']
  loop
    execute format('alter table public.%I enable row level security',t);
    execute format('revoke all on public.%I from public,anon,authenticated',t);
    execute format('grant select on public.%I to authenticated',t);
    execute format('create policy studio_management_read on public.%I for select to authenticated using ((select public.customisation_admin()))',t);
  end loop;
end
$$;

insert into storage.buckets(id,name,public,file_size_limit,allowed_mime_types)
values('customisation-workflow','customisation-workflow',false,10485760,array['image/jpeg','image/png','image/webp','application/pdf']);

create function public.studio_workflow_file_access(path text, writing boolean)
returns boolean language plpgsql security definer set search_path = ''
as $$
declare f public.customisation_workflow_files; r public.customisation_requests; m public.customisation_messages;
  d public.customisation_designs; admin boolean := public.customisation_admin();
begin
  if auth.uid() is null then return false; end if;
  select * into f from public.customisation_workflow_files where object_path=path;
  if not found then return false; end if;
  if writing then
    select * into r from public.customisation_requests where id=f.request_id for share;
    if r.status in ('draft','cancelled','completed','closed','rejected') then return false; end if;
    if not exists (select from public.customisation_workflow_files x where x.id=f.id) then return false; end if;
  else
    select * into r from public.customisation_requests where id=f.request_id;
  end if;
  if not admin and r.customer_id is distinct from auth.uid() then return false; end if;
  if f.message_id is not null then
    select * into m from public.customisation_messages where id=f.message_id;
    if writing then return m.published_at is null and m.sender_id=auth.uid(); end if;
    return m.published_at is not null or m.sender_id=auth.uid();
  end if;
  select * into d from public.customisation_designs where id=f.design_id;
  if writing then return admin and d.status='draft'; end if;
  return (admin and d.status<>'discarded') or d.sent_at is not null;
end
$$;
revoke all on function public.studio_workflow_file_access(text,boolean) from public;
grant execute on function public.studio_workflow_file_access(text,boolean) to anon,authenticated;
create policy studio_workflow_file_read on storage.objects for select to authenticated
  using(bucket_id='customisation-workflow' and public.studio_workflow_file_access(name,false));
create policy studio_workflow_file_insert on storage.objects for insert to authenticated
  with check(bucket_id='customisation-workflow' and public.studio_workflow_file_access(name,true));
create policy studio_workflow_file_delete on storage.objects for delete to authenticated
  using(bucket_id='customisation-workflow' and public.studio_workflow_file_access(name,true));
create policy studio_workflow_file_read_scope on storage.objects as restrictive for select to anon,authenticated
  using(bucket_id<>'customisation-workflow' or public.studio_workflow_file_access(name,false));
create policy studio_workflow_file_insert_scope on storage.objects as restrictive for insert to anon,authenticated
  with check(bucket_id<>'customisation-workflow' or public.studio_workflow_file_access(name,true));
create policy studio_workflow_file_delete_scope on storage.objects as restrictive for delete to anon,authenticated
  using(bucket_id<>'customisation-workflow' or public.studio_workflow_file_access(name,true));
create policy studio_workflow_file_immutable on storage.objects as restrictive for update to anon,authenticated
  using(bucket_id<>'customisation-workflow') with check(bucket_id<>'customisation-workflow');

-- Existing catalogue staff policies cover this public bucket. Studio's prefix
-- also requires the same MFA-backed administrator permission as its forms.
create policy studio_category_image_insert_scope on storage.objects as restrictive for insert to anon,authenticated
  with check (bucket_id<>'category-images' or split_part(name,'/',1)<>'custom-studio' or (select public.customisation_admin()));
create policy studio_category_image_update_scope on storage.objects as restrictive for update to anon,authenticated
  using (bucket_id<>'category-images' or split_part(name,'/',1)<>'custom-studio' or (select public.customisation_admin()))
  with check (bucket_id<>'category-images' or split_part(name,'/',1)<>'custom-studio' or (select public.customisation_admin()));
create policy studio_category_image_delete_scope on storage.objects as restrictive for delete to anon,authenticated
  using (bucket_id<>'category-images' or split_part(name,'/',1)<>'custom-studio' or (select public.customisation_admin()));

create function public.studio_configuration_audit()
returns trigger language plpgsql security definer set search_path = ''
as $$
declare before_row jsonb; after_row jsonb;
begin
  if tg_op<>'INSERT' then before_row := to_jsonb(old)-'updated_at'-'updated_by'; end if;
  if tg_op<>'DELETE' then after_row := to_jsonb(new)-'updated_at'-'updated_by'; end if;
  if before_row is distinct from after_row then
    insert into public.audit_logs(actor_id,action,table_name,record_id,old_data,new_data)
    values(auth.uid(),'studio.configuration_'||lower(tg_op),tg_table_name,
      coalesce(after_row->>'id',before_row->>'id',after_row->>'category_id',before_row->>'category_id'),before_row,after_row);
  end if;
  return null;
end
$$;
revoke all on function public.studio_configuration_audit() from public,anon,authenticated;
do $$
declare t text;
begin
  foreach t in array array['customisation_categories','customisation_fields','customisation_field_options',
    'product_customisation_settings','customisation_settings','customisation_form_drafts']
  loop
    execute format('create trigger studio_configuration_audit after insert or update or delete on public.%I
      for each row execute function public.studio_configuration_audit()',t);
  end loop;
end
$$;

create function public.studio_quote_json(q public.customisation_quotations)
returns jsonb language sql stable security definer set search_path = ''
as $$
  select jsonb_build_object(
    'id',q.id,'request_id',q.request_id,'version',q.version,'number',q.number,'status',q.status,
    'quotation_date',q.quotation_date,'valid_until',q.valid_until,'production_days',q.production_days,
    'estimated_delivery',q.estimated_delivery,'terms',q.terms,'advance_bps',q.advance_bps,'tax_bps',q.tax_bps,
    'discount_paise',q.discount_paise,'subtotal_paise',q.subtotal_paise,'tax_paise',q.tax_paise,'total_paise',q.total_paise,
    'advance_paise',q.advance_paise,'remaining_paise',q.remaining_paise,'customer_name',q.customer_name,
    'product_name',q.product_name,'request_reference',q.request_reference,'sent_at',q.sent_at,
    'customer_decision_at',q.customer_decision_at,'customer_comment',q.customer_comment,
    'items',coalesce((select jsonb_agg(jsonb_build_object(
      'id',i.id,'component',i.component,'description',i.description,'quantity',i.quantity,
      'unit_price_paise',i.unit_price_paise,'line_total_paise',i.line_total_paise
    ) order by i.sort_order) from public.customisation_quotation_items i where i.quotation_id=q.id),'[]')
  )
$$;

create function public.studio_quote_document(target uuid)
returns jsonb language plpgsql stable security definer set search_path = ''
as $$
declare q public.customisation_quotations;
begin
  select x.* into q from public.customisation_quotations x
    join public.customisation_requests r on r.id=x.request_id
    where x.id=target and (public.customisation_admin() or (r.customer_id=auth.uid() and x.sent_at is not null));
  if not found then raise exception 'Quotation unavailable' using errcode='42501'; end if;
  return public.studio_quote_json(q);
end
$$;

create function public.studio_assert_uploaded(design uuid, message uuid)
returns void language plpgsql stable security definer set search_path = ''
as $$
begin
  if exists (
    select from public.customisation_workflow_files f left join storage.objects o
    on o.bucket_id='customisation-workflow' and o.name=f.object_path
    where (f.design_id=design or f.message_id=message)
      and (o.id is null or o.metadata->>'mimetype' is distinct from f.mime_type or o.metadata->>'size' is distinct from f.byte_size::text)
  ) then raise exception 'Complete or remove the pending uploads before sending' using errcode='22023'; end if;
end
$$;

create function public.studio_save_quote(r public.customisation_requests, payload jsonb)
returns uuid language plpgsql security definer set search_path = ''
as $$
declare
  q public.customisation_quotations; base public.customisation_quotations; quote_id uuid;
  next_version integer; lines jsonb := payload->'items';
  subtotal bigint; internal_total bigint; discount bigint; tax int; advance int; tax_total bigint; total bigint; deposit bigint;
  quote_date date := timezone('Asia/Kolkata',now())::date; expires date; delivery date; duration int; terms_text text;
begin
  if r.status not in ('under_review','quotation_prepared','quotation_sent','quotation_rejected') then
    raise exception 'Review the request before preparing a quotation' using errcode='22023';
  end if;
  if nullif(payload->>'quote_id','') is not null then
    select * into q from public.customisation_quotations where id=(payload->>'quote_id')::uuid and request_id=r.id and status='draft';
    if not found then raise exception 'Only draft quotations can be edited' using errcode='22023'; end if;
    if payload->>'updated_at' is distinct from to_jsonb(q.updated_at)#>>'{}' then
      raise exception 'This draft changed. Reopen it before saving.' using errcode='22023';
    end if;
    quote_date := q.quotation_date;
  elsif exists(select from public.customisation_quotations where request_id=r.id and status='draft') then
    raise exception 'Open the existing draft quotation first' using errcode='22023';
  end if;
  if nullif(payload->>'source_id','') is not null then
    select * into base from public.customisation_quotations where id=(payload->>'source_id')::uuid and request_id=r.id and sent_at is not null;
    if not found or q.id is not null then raise exception 'Select a previous quotation to duplicate' using errcode='22023'; end if;
    if lines is null then
      select jsonb_agg(jsonb_build_object('component',i.component,'description',i.description,'quantity',i.quantity,
        'unit_price_paise',i.unit_price_paise,'unit_internal_paise',i.unit_internal_paise) order by i.sort_order)
        into lines from public.customisation_quotation_items i where i.quotation_id=base.id;
    end if;
  end if;
  if jsonb_typeof(lines) is distinct from 'array' or jsonb_array_length(lines) not between 1 and 100 then
    raise exception 'Add between 1 and 100 quotation line items' using errcode='22023';
  end if;
  if exists (select from jsonb_array_elements(lines) item where
    coalesce(item->>'component','') not in ('base','fabric','material','stitching','embroidery','customisation','design','packaging','shipping','other')
    or coalesce(length(btrim(item->>'description')),0) not between 1 and 240
    or coalesce(item->>'quantity','') !~ '^[0-9]{1,6}$'
    or coalesce(item->>'unit_price_paise','') !~ '^[0-9]{1,11}$'
    or coalesce(item->>'unit_internal_paise','') !~ '^[0-9]{1,11}$') then
    raise exception 'Check the descriptions, quantities and prices for all line items' using errcode='22023';
  end if;
  if exists (select from jsonb_array_elements(lines) item where (item->>'quantity')::integer not between 1 and 100000
    or (item->>'unit_price_paise')::bigint>10000000000 or (item->>'unit_internal_paise')::bigint>10000000000) then
    raise exception 'Quotation line values exceed the allowed limits' using errcode='22023';
  end if;
  select sum((item->>'quantity')::bigint*(item->>'unit_price_paise')::bigint),
    sum((item->>'quantity')::bigint*(item->>'unit_internal_paise')::bigint)
    into subtotal,internal_total from jsonb_array_elements(lines) item;
  if subtotal>1000000000000 or internal_total>1000000000000 then
    raise exception 'Quotation totals exceed the allowed limit' using errcode='22023';
  end if;
  discount := coalesce((payload->>'discount_paise')::bigint,base.discount_paise,0);
  tax := coalesce((payload->>'tax_bps')::integer,base.tax_bps,0);
  advance := coalesce((payload->>'advance_bps')::integer,base.advance_bps,
    (select default_advance_bps from public.customisation_settings where key='studio'),0);
  duration := coalesce((payload->>'production_days')::integer,base.production_days,14);
  expires := coalesce(nullif(payload->>'valid_until','')::date,
    quote_date+coalesce((select quotation_valid_days from public.customisation_settings where key='studio'),14));
  delivery := nullif(payload->>'estimated_delivery','')::date;
  terms_text := coalesce(payload->>'terms',base.terms,
    (select default_quotation_terms from public.customisation_settings where key='studio'),'');
  if discount not between 0 and subtotal or tax not between 0 and 10000 or advance not between 0 and 10000
    or duration not between 1 and 730 or expires not between quote_date and quote_date+365
    or delivery<quote_date or length(terms_text)>6000 then
    raise exception 'Check the quotation validity, discount, tax, advance, delivery date and terms' using errcode='22023';
  end if;
  tax_total := round((subtotal-discount)::numeric*tax/10000);
  total := subtotal-discount+tax_total;
  deposit := round(total::numeric*advance/10000);
  if q.id is null then
    select coalesce(max(version),0)+1 into next_version from public.customisation_quotations where request_id=r.id;
    insert into public.customisation_quotations(request_id,version,number,source_id,quotation_date,valid_until,production_days,
      estimated_delivery,terms,advance_bps,tax_bps,discount_paise,subtotal_paise,internal_total_paise,tax_paise,total_paise,
      advance_paise,remaining_paise,customer_name,product_name,request_reference,created_by)
    values(r.id,next_version,replace(r.reference,'F18-CUS-','F18-Q-')||'-V'||next_version,base.id,quote_date,expires,duration,
      delivery,terms_text,advance,tax,discount,subtotal,internal_total,tax_total,total,deposit,total-deposit,
      coalesce(r.contact_name,'Customer'),coalesce(r.product_name,'Custom design'),r.reference,auth.uid())
    returning id into quote_id;
    update public.customisation_quotations set status='superseded',updated_at=now() where request_id=r.id and status='sent';
  else
    quote_id := q.id;
    update public.customisation_quotations set valid_until=expires,production_days=duration,estimated_delivery=delivery,
      terms=terms_text,advance_bps=advance,tax_bps=tax,discount_paise=discount,subtotal_paise=subtotal,
      internal_total_paise=internal_total,tax_paise=tax_total,total_paise=total,advance_paise=deposit,
      remaining_paise=total-deposit,updated_at=clock_timestamp()
    where id=quote_id and status='draft';
    delete from public.customisation_quotation_items where quotation_id=quote_id;
  end if;
  insert into public.customisation_quotation_items(quotation_id,component,description,quantity,unit_price_paise,unit_internal_paise,sort_order)
  select quote_id,item->>'component',btrim(item->>'description'),(item->>'quantity')::integer,
    (item->>'unit_price_paise')::bigint,(item->>'unit_internal_paise')::bigint,ordinality
  from jsonb_array_elements(lines) with ordinality as l(item,ordinality);
  return quote_id;
end
$$;

create function public.customisation_workflow_action(target uuid, operation text, payload jsonb default '{}')
returns jsonb language plpgsql security definer set search_path = ''
as $$
declare
  r public.customisation_requests; q public.customisation_quotations; d public.customisation_designs;
  m public.customisation_messages; f public.customisation_workflow_files; o public.customisation_production_orders;
  actor uuid := auth.uid(); admin boolean := public.customisation_admin(); owner boolean;
  previous text; next_status text; record_id uuid; selected uuid; version_next integer;
  note text := nullif(btrim(payload->>'note'),''); reference text; amount bigint;
  title text := nullif(btrim(payload->>'description'),''); changes jsonb := '{}';
  notice_title text; notice_body text;
  today date := timezone('Asia/Kolkata',now())::date;
  result jsonb := '{}';
begin
  if actor is null or jsonb_typeof(payload) is distinct from 'object' or octet_length(payload::text)>131072 then
    raise exception 'Sign in or check the supplied data' using errcode='42501';
  end if;
  select * into r from public.customisation_requests where id=target and (admin or customer_id=actor) for update;
  if not found then raise exception 'Request unavailable' using errcode='42501'; end if;
  owner := r.customer_id=actor;
  previous := r.status;
  if operation not in ('message_draft','message_send','mark_read','file_reserve','file_remove',
    'accept_quote','reject_quote','revise_quote','approve_design','request_design_changes','cancel') and not admin then
    raise exception 'Administrator verification is required' using errcode='42501';
  end if;
  if operation in ('accept_quote','reject_quote','revise_quote','approve_design','request_design_changes') and not owner then
    raise exception 'Only the customer can confirm this decision' using errcode='42501';
  end if;
  if length(note)>6000 then raise exception 'Keep notes to 6000 characters' using errcode='22023'; end if;
  if r.status='draft' and operation<>'cancel' then raise exception 'This request has not been submitted' using errcode='22023'; end if;
  if r.status in ('cancelled','rejected','completed','closed') and operation not in ('note','mark_read') then
    raise exception 'This request is closed to changes' using errcode='22023';
  end if;
  selected := nullif(payload->>'id','')::uuid;

  case operation
    when 'review' then
      if r.status not in ('submitted','additional_information_required','quotation_rejected') then
        raise exception 'This request cannot enter review' using errcode='22023';
      end if;
      next_status := 'under_review';
    when 'information' then
      if r.status not in ('submitted','under_review','additional_information_required') or note is null then
        raise exception 'Add a customer message while reviewing the request' using errcode='22023';
      end if;
      insert into public.customisation_messages(request_id,sender_id,sender_kind,body,published_at)
        values(target,actor,'admin',note,now()) returning id into record_id;
      next_status := 'additional_information_required';
    when 'specifications' then
      if r.status not in ('submitted','under_review','additional_information_required','quotation_rejected') or note is null or length(note)>2000 then
        raise exception 'Record a specification amendment during review' using errcode='22023';
      end if;
      amount := coalesce((payload->>'quantity')::integer,r.quantity);
      if amount<1 or amount>coalesce((select max_quantity from public.customisation_settings where key='studio'),10000)
        or nullif(payload->>'delivery_date','')::date<today
        or nullif(payload->>'delivery_date','')::date>r.occasion_date then
        raise exception 'Check the amended quantity and delivery date' using errcode='22023';
      end if;
      changes := jsonb_build_object('previous_quantity',r.quantity,'previous_delivery_date',r.delivery_date,
        'quantity',amount,'delivery_date',coalesce(nullif(payload->>'delivery_date','')::date,r.delivery_date),'amendment',note);
      update public.customisation_requests set quantity=amount,
        delivery_date=coalesce(nullif(payload->>'delivery_date','')::date,delivery_date),
        design_specifications=design_specifications||jsonb_build_object('amendment',note) where id=target;
    when 'reject_request' then
      if r.status not in ('submitted','under_review','additional_information_required','quotation_prepared','quotation_sent','quotation_rejected')
        or note is null then raise exception 'A reason is required to reject this request during review' using errcode='22023'; end if;
      update public.customisation_quotations set status='withdrawn',updated_at=now() where request_id=target and status in ('draft','sent');
      insert into public.customisation_messages(request_id,sender_id,sender_kind,body,published_at)
        values(target,actor,'admin',note,now()) returning id into record_id;
      next_status := 'rejected';
    when 'save_quote' then
      record_id := public.studio_save_quote(r,payload);
      next_status := 'quotation_prepared';
    when 'discard_quote' then
      update public.customisation_quotations set status='withdrawn',updated_at=now()
        where id=selected and request_id=target and status='draft' returning id into record_id;
      if not found or r.status<>'quotation_prepared' then raise exception 'Only a draft quotation can be withdrawn' using errcode='22023'; end if;
      next_status := 'under_review';
    when 'send_quote' then
      if r.status<>'quotation_prepared' then raise exception 'Prepare a draft quotation before sending' using errcode='22023'; end if;
      update public.customisation_quotations set status='sent',sent_at=now(),updated_at=now()
        where id=selected and request_id=target and status='draft' and valid_until>=today
        and (estimated_delivery is null or estimated_delivery>=today)
        and payload->>'updated_at'=to_jsonb(updated_at)#>>'{}'
        returning id into record_id;
      if not found then raise exception 'Reopen the current draft and confirm its valid dates before sending' using errcode='22023'; end if;
      next_status := 'quotation_sent';
    when 'accept_quote', 'reject_quote', 'revise_quote' then
      select * into q from public.customisation_quotations where id=selected and request_id=target and status='sent';
      if not found or r.status<>'quotation_sent' or q.valid_until<today or (operation='revise_quote' and note is null) then
        raise exception 'The active quotation must be valid. Include feedback for revision requests.' using errcode='22023';
      end if;
      update public.customisation_quotations set status=case operation when 'accept_quote' then 'accepted'
        when 'reject_quote' then 'rejected' else 'revision_requested' end,customer_decision_at=now(),customer_comment=note,updated_at=now()
        where id=q.id;
      record_id := q.id;
      next_status := case operation when 'accept_quote' then 'quotation_accepted' else 'quotation_rejected' end;
    when 'start_design' then
      if r.status<>'quotation_accepted' then raise exception 'The customer must first accept the quotation' using errcode='22023'; end if;
      next_status := 'design_preparation';
    when 'save_design' then
      if r.status not in ('quotation_accepted','design_preparation','awaiting_design_approval','design_revision_requested','design_approved','awaiting_payment')
        or title is null or length(title)>4000 then raise exception 'Enter a design description after quotation acceptance' using errcode='22023'; end if;
      if selected is null then
        select coalesce(max(version),0)+1 into version_next from public.customisation_designs where request_id=target;
        insert into public.customisation_designs(request_id,version,description,created_by) values(target,version_next,title,actor) returning id into record_id;
      else
        update public.customisation_designs set description=title where id=selected and request_id=target and status='draft' returning id into record_id;
        if not found then raise exception 'Only a draft design can be edited' using errcode='22023'; end if;
      end if;
      if r.status='quotation_accepted' then next_status := 'design_preparation'; end if;
    when 'discard_design' then
      if exists(select from public.customisation_workflow_files where design_id=selected and request_id=target) then
        raise exception 'Remove draft files before discarding the design' using errcode='22023';
      end if;
      update public.customisation_designs set status='discarded' where id=selected and request_id=target and status='draft' returning id into record_id;
      if not found then raise exception 'Only a draft design can be discarded' using errcode='22023'; end if;
    when 'send_design' then
      select * into d from public.customisation_designs where id=selected and request_id=target and status='draft';
      if not found or r.status not in ('design_preparation','awaiting_design_approval','design_revision_requested','design_approved','awaiting_payment')
        or not exists(select from public.customisation_workflow_files where design_id=selected and mime_type like 'image/%')
        then raise exception 'Upload at least one image to the draft design before sending' using errcode='22023'; end if;
      perform public.studio_assert_uploaded(d.id,null);
      update public.customisation_designs set status='superseded' where request_id=target and status='sent';
      update public.customisation_designs set status='sent',sent_at=now() where id=d.id;
      record_id := d.id;
      next_status := 'awaiting_design_approval';
    when 'approve_design', 'request_design_changes' then
      select * into d from public.customisation_designs where id=selected and request_id=target and status='sent';
      if not found or r.status<>'awaiting_design_approval' or (operation='request_design_changes' and note is null) or length(note)>4000 then
        raise exception 'Choose the current design version and describe any requested changes' using errcode='22023';
      end if;
      update public.customisation_designs set status=case when operation='approve_design' then 'approved' else 'changes_requested' end where id=d.id;
      insert into public.customisation_design_approvals(design_id,customer_id,decision,feedback)
        values(d.id,actor,case when operation='approve_design' then 'approved' else 'changes_requested' end,note);
      record_id := d.id;
      next_status := case when operation='approve_design' then 'design_approved' else 'design_revision_requested' end;
    when 'await_payment' then
      if r.status<>'design_approved' then raise exception 'Customer design approval is required' using errcode='22023'; end if;
      next_status := 'awaiting_payment';
    when 'confirm_payment' then
      if r.status not in ('design_approved','awaiting_payment') then raise exception 'The approved design must be ready for payment' using errcode='22023'; end if;
      select * into q from public.customisation_quotations where request_id=target and status='accepted';
      select * into d from public.customisation_designs where request_id=target and sent_at is not null order by version desc limit 1;
      amount := (payload->>'amount_paise')::bigint;
      reference := nullif(btrim(payload->>'payment_reference'),'');
      if q.id is null or d.status is distinct from 'approved' or not exists (
        select from public.customisation_design_approvals where design_id=d.id and decision='approved'
      ) or exists(select from public.customisation_designs where request_id=target and status='draft')
        or amount is null or amount not between q.advance_paise and q.total_paise
        or (amount>0 and (reference is null or length(reference)>160)) then
        raise exception 'Verify the required payment against the accepted quote and latest customer-approved design' using errcode='22023';
      end if;
      insert into public.customisation_production_orders(request_id,quotation_id,design_id,status,payment_reference,verified_payment_paise,verified_by)
        values(target,q.id,d.id,'confirmed',reference,amount,actor) returning id into record_id;
      changes := jsonb_build_object('amount_paise',amount,'payment_reference',reference,'design_id',d.id,'quotation_id',q.id);
      next_status := 'confirmed';
    when 'start_production' then
      select * into o from public.customisation_production_orders where request_id=target and status='confirmed';
      if not found or r.status<>'confirmed' or not exists (
        select from public.customisation_quotations x join public.customisation_designs y on y.id=o.design_id
        join public.customisation_design_approvals z on z.design_id=y.id and z.decision='approved'
        where x.id=o.quotation_id and x.status='accepted' and y.status='approved' and o.verified_payment_paise>=x.advance_paise
          and not exists(select from public.customisation_designs newer where newer.request_id=target and newer.version>y.version
            and newer.status<>'discarded')
      ) then raise exception 'Production requires verified payment and approval of the latest design' using errcode='22023'; end if;
      update public.customisation_production_orders set status='in_production',started_at=now() where id=o.id;
      record_id := o.id;
      next_status := 'in_production';
    when 'complete_production' then
      update public.customisation_production_orders set status='completed',completed_at=now()
        where request_id=target and status='in_production' returning id into record_id;
      if not found or r.status<>'in_production' then raise exception 'Only an order in production can be completed' using errcode='22023'; end if;
      next_status := 'completed';
    when 'cancel' then
      if (not admin and (not owner or r.status not in ('draft','submitted')))
        or (admin and r.status='in_production') or (admin and r.status='confirmed' and note is null) then
        raise exception 'This request cannot be cancelled at this stage or needs a reason' using errcode='22023';
      end if;
      update public.customisation_quotations set status='withdrawn',updated_at=now() where request_id=target and status in ('draft','sent');
      update public.customisation_production_orders set status='cancelled',cancelled_at=now() where request_id=target and status='confirmed';
      if r.status='draft' then update public.customisation_requests set draft='{}' where id=target; end if;
      changes := jsonb_build_object('reason',note);
      next_status := 'cancelled';
    when 'note' then
      insert into public.customisation_internal_notes(request_id,author_id,body) values(target,actor,note) returning id into record_id;
    when 'message_draft' then
      select id into record_id from public.customisation_messages where request_id=target and sender_id=actor and published_at is null
        order by created_at desc limit 1;
      if not found then
        insert into public.customisation_messages(request_id,sender_id,sender_kind)
          values(target,actor,case when admin then 'admin' else 'customer' end) returning id into record_id;
      end if;
      return jsonb_build_object('id',record_id,'files',coalesce((
        select jsonb_agg(to_jsonb(x)||jsonb_build_object('uploaded',exists(
          select from storage.objects so where so.bucket_id='customisation-workflow' and so.name=x.object_path)))
        from public.customisation_workflow_files x where x.message_id=record_id
      ),'[]'));
    when 'message_send' then
      select * into m from public.customisation_messages where id=selected and request_id=target and sender_id=actor and published_at is null;
      if not found or (note is null and not exists(select from public.customisation_workflow_files where message_id=selected)) then
        raise exception 'Enter a message or attach a file' using errcode='22023';
      end if;
      perform public.studio_assert_uploaded(null,m.id);
      update public.customisation_messages set body=coalesce(note,''),published_at=now() where id=m.id;
      record_id := m.id;
      if not admin and r.status='additional_information_required' then next_status := 'under_review'; end if;
    when 'mark_read' then
      insert into public.customisation_message_reads(message_id,reader_id)
        select id,actor from public.customisation_messages where request_id=target and published_at is not null and sender_id<>actor
        on conflict do nothing;
      return '{}';
    when 'file_reserve' then
      if payload->>'parent'='design' and admin then
        select * into d from public.customisation_designs where id=selected and request_id=target and status='draft';
        if not found then raise exception 'Choose a draft design' using errcode='22023'; end if;
      elsif payload->>'parent'='message' then
        select * into m from public.customisation_messages where id=selected and request_id=target and sender_id=actor and published_at is null;
        if not found then raise exception 'Choose your draft message' using errcode='22023'; end if;
      else raise exception 'Attachment parent is unavailable' using errcode='42501';
      end if;
      if (select count(*) from public.customisation_workflow_files where design_id=d.id or message_id=m.id)>=10 then
        raise exception 'Remove an attachment before adding another file' using errcode='22023';
      end if;
      record_id := gen_random_uuid();
      insert into public.customisation_workflow_files(id,request_id,message_id,design_id,object_path,filename,mime_type,byte_size)
        values(record_id,target,m.id,d.id,target||'/'||record_id,payload->>'filename',payload->>'mime',(payload->>'bytes')::integer)
        returning * into f;
      return to_jsonb(f);
    when 'file_remove' then
      select * into f from public.customisation_workflow_files where id=selected and request_id=target;
      if not found or not public.studio_workflow_file_access(f.object_path,true) or exists(
        select from storage.objects where bucket_id='customisation-workflow' and name=f.object_path
      ) then raise exception 'Only a removed draft upload can be cleared' using errcode='42501'; end if;
      delete from public.customisation_workflow_files where id=f.id;
      return '{}';
    else raise exception 'Unknown workflow action' using errcode='22023';
  end case;
  if next_status is not null and next_status<>previous then update public.customisation_requests set status=next_status where id=target; end if;
  if admin then
    notice_title := case operation
      when 'information' then 'Custom Studio needs more information'
      when 'send_quote' then 'Your Custom Studio quotation is ready'
      when 'send_design' then 'A Custom Studio design is ready for approval'
      when 'message_send' then 'New Custom Studio message'
      when 'reject_request' then 'Your Custom Studio request was reviewed'
      when 'confirm_payment' then 'Your Custom Studio order is confirmed'
      when 'start_production' then 'Your Custom Studio order is in production'
      when 'complete_production' then 'Your Custom Studio order is complete'
    end;
    if notice_title is not null then
      notice_body := 'Open your request '||r.reference||' in My Custom Orders.';
      insert into public.notifications(user_id,type,title,body,data)
      values(r.customer_id,'studio.'||operation,notice_title,notice_body,jsonb_build_object('customisation_request_id',target));
    end if;
  end if;
  insert into public.customisation_workflow_events(request_id,actor_id,operation,details)
    values(target,actor,operation,changes||jsonb_build_object('record_id',record_id,'previous_status',previous,'status',coalesce(next_status,previous)));
  return result||jsonb_build_object('id',record_id,'status',coalesce(next_status,previous));
end
$$;

create or replace function public.customisation_update_status(target uuid, next_status text)
returns void language plpgsql security definer set search_path = ''
as $$
begin
  if next_status='cancelled' then perform public.customisation_workflow_action(target,'cancel');
  elsif next_status='under_review' then perform public.customisation_workflow_action(target,'review');
  else raise exception 'Use the Custom Studio workflow for this transition' using errcode='22023';
  end if;
end
$$;

create function public.customisation_workflow_detail(target uuid)
returns jsonb language plpgsql stable security definer set search_path = ''
as $$
declare r public.customisation_requests; admin boolean := public.customisation_admin(); actor uuid := auth.uid();
begin
  select * into r from public.customisation_requests where id=target and (admin or customer_id=actor);
  if not found or actor is null then raise exception 'Request unavailable' using errcode='42501'; end if;
  return jsonb_build_object(
    'quotes',coalesce((
      select jsonb_agg(public.studio_quote_json(q) || case when admin then jsonb_build_object(
        'updated_at',q.updated_at,'internal_total_paise',q.internal_total_paise,'source_id',q.source_id,'items',(
          select jsonb_agg(to_jsonb(i) order by i.sort_order) from public.customisation_quotation_items i where i.quotation_id=q.id
        )) else '{}' end order by q.version desc)
      from public.customisation_quotations q where q.request_id=target and (admin or q.sent_at is not null)
    ),'[]'),
    'designs',coalesce((
      select jsonb_agg(jsonb_build_object('id',d.id,'version',d.version,'description',d.description,'status',d.status,'sent_at',d.sent_at,
        'approval',(select jsonb_build_object('decision',a.decision,'feedback',a.feedback,'decided_at',a.decided_at)
          from public.customisation_design_approvals a where a.design_id=d.id),
        'files',coalesce((select jsonb_agg(to_jsonb(f)||jsonb_build_object('uploaded',exists(
          select from storage.objects so where so.bucket_id='customisation-workflow' and so.name=f.object_path)) order by f.created_at,f.id)
          from public.customisation_workflow_files f where f.design_id=d.id),'[]')
      ) order by d.version desc) from public.customisation_designs d where d.request_id=target and (admin or d.sent_at is not null)
    ),'[]'),
    'messages',coalesce((
      select jsonb_agg(jsonb_build_object('id',m.id,'body',m.body,'sender_kind',m.sender_kind,'published_at',m.published_at,
        'mine',m.sender_id=actor,'unread',m.sender_id<>actor and not exists(
          select from public.customisation_message_reads x where x.message_id=m.id and x.reader_id=actor),
        'read_by_recipient',exists(select from public.customisation_message_reads x join public.customisation_requests rr on rr.id=m.request_id
          where x.message_id=m.id and ((m.sender_kind='admin' and x.reader_id=rr.customer_id) or
            (m.sender_kind='customer' and x.reader_id<>rr.customer_id))),
        'files',coalesce((select jsonb_agg(to_jsonb(f) order by f.created_at,f.id)
          from public.customisation_workflow_files f where f.message_id=m.id),'[]')
      ) order by m.published_at,m.id) from public.customisation_messages m where m.request_id=target and m.published_at is not null
    ),'[]'),
    'notes',case when admin then coalesce((select jsonb_agg(to_jsonb(n) order by n.created_at desc)
      from public.customisation_internal_notes n where n.request_id=target),'[]') else '[]' end,
    'events',case when admin then coalesce((select jsonb_agg(to_jsonb(e) order by e.created_at desc)
      from public.customisation_workflow_events e where e.request_id=target),'[]') else '[]' end,
    'production',(select case when admin then to_jsonb(p) else jsonb_build_object(
      'id',p.id,'status',p.status,'confirmed_at',p.confirmed_at,'started_at',p.started_at,'completed_at',p.completed_at) end
      from public.customisation_production_orders p where p.request_id=target)
  );
end
$$;

create function public.customisation_admin_requests(filters jsonb default '{}')
returns jsonb language plpgsql stable security definer set search_path = ''
as $$
declare
  query text := lower(btrim(coalesce(filters->>'q','')));
  category uuid := nullif(filters->>'category','')::uuid;
  state text := nullif(filters->>'status','');
  start_on date := nullif(filters->>'from','')::date;
  end_on date := nullif(filters->>'to','')::date;
  sort_by text := filters->>'sort';
  queue text := coalesce(filters->>'queue','requests');
  offset_by int := least(greatest(coalesce((filters->>'offset')::int,0),0),100000);
  limit_rows int := least(greatest(coalesce((filters->>'limit')::int,25),1),200);
  result jsonb;
begin
  if not public.customisation_admin() then raise exception 'Administrator verification is required' using errcode='42501'; end if;
  if queue not in ('requests','quotations','designs','production') then raise exception 'Invalid request queue' using errcode='22023'; end if;
  with matching as (
    select r.id,r.reference,r.contact_name,r.contact_email,r.product_name,r.category_label,r.quantity,r.min_budget_paise,r.max_budget_paise,
      r.delivery_date,r.submitted_at,r.status,
      (select q.number from public.customisation_quotations q where q.request_id=r.id order by version desc limit 1) as quotation_number,
      (select q.status from public.customisation_quotations q where q.request_id=r.id order by version desc limit 1) as quotation_status,
      (select q.total_paise from public.customisation_quotations q where q.request_id=r.id order by version desc limit 1) as quotation_total,
      (select d.version from public.customisation_designs d where d.request_id=r.id and d.status<>'discarded' order by version desc limit 1) as design_version,
      (select d.status from public.customisation_designs d where d.request_id=r.id and d.status<>'discarded' order by version desc limit 1) as design_status
    from public.customisation_requests r where r.submitted_at is not null
      and (category is null or r.category_id=category)
      and (state is null or r.status=state)
      and (start_on is null or r.submitted_at>=start_on::timestamp at time zone 'Asia/Kolkata')
      and (end_on is null or r.submitted_at<(end_on+1)::timestamp at time zone 'Asia/Kolkata')
      and (query='' or position(query in lower(concat_ws(' ',r.reference,r.contact_name,r.contact_email,r.product_name,r.category_label)))>0
        or exists(select from public.customisation_quotations quote where quote.request_id=r.id and position(query in lower(quote.number))>0))
      and (queue='requests'
        or (queue='quotations' and exists(select from public.customisation_quotations x where x.request_id=r.id))
        or (queue='designs' and (r.status in ('quotation_accepted','design_preparation') or exists(
          select from public.customisation_designs x where x.request_id=r.id)))
        or (queue='production' and (r.status in ('design_approved','awaiting_payment') or exists(
          select from public.customisation_production_orders x where x.request_id=r.id))))
  ), page as (
    select row_number() over(order by
      case when sort_by='oldest' then submitted_at end asc,
      case when sort_by='delivery' then delivery_date end asc nulls last,submitted_at desc,id) as sequence,m.*
    from matching m order by sequence offset offset_by limit limit_rows
  )
  select jsonb_build_object('total',(select count(*) from matching),
    'rows',coalesce((select jsonb_agg(to_jsonb(p)-'sequence' order by sequence) from page p),'[]')) into result;
  return result;
end
$$;

create function public.customisation_admin_overview()
returns jsonb language plpgsql stable security definer set search_path = ''
as $$
declare result jsonb;
begin
  if not public.customisation_admin() then raise exception 'Administrator verification is required' using errcode='42501'; end if;
  with requests as (select * from public.customisation_requests where submitted_at is not null),
  periods as (
    select month from generate_series(
      date_trunc('month',timezone('Asia/Kolkata',now()))-interval '11 months',
      date_trunc('month',timezone('Asia/Kolkata',now())),interval '1 month') month
  ), metrics as (
    select count(*) as total_requests,
      count(*) filter(where status='submitted') as new_requests,
      count(*) filter(where status in ('under_review','additional_information_required')) as under_review,
      count(*) filter(where status='awaiting_design_approval') as pending_design_approvals from requests
  ), production as (
    select count(*) filter(where status='confirmed') as confirmed_orders,
      count(*) filter(where status='in_production') as in_production,
      count(*) filter(where status='completed') as completed_orders,
      count(*) filter(where status='cancelled') as cancelled_orders from public.customisation_production_orders
  ), quotes as (
    select count(*) filter(where status='draft' or (status='sent' and valid_until>=timezone('Asia/Kolkata',now())::date)) as pending_quotations,
      count(*) filter(where status='accepted') as accepted_quotations,
      coalesce(sum(total_paise) filter(where status='accepted'),0) as accepted_value,
      coalesce(round(100.0*count(*) filter(where status='accepted') /
        nullif(count(*) filter(where status in ('accepted','rejected','revision_requested')),0),1),0) as acceptance_rate
    from public.customisation_quotations
  )
  select jsonb_build_object('metrics',to_jsonb(metrics)||to_jsonb(quotes)||to_jsonb(production),
    'trends',coalesce((select jsonb_agg(jsonb_build_object('label',to_char(p.month,'Mon YYYY'),'value',
      (select count(*) from requests r where date_trunc('month',timezone('Asia/Kolkata',r.submitted_at))=p.month)) order by p.month)
      from periods p),'[]'),
    'demand',coalesce((select jsonb_agg(to_jsonb(d) order by d.value desc,d.label) from (
      select coalesce(category_label,'Uncategorised') as label,count(*) as value from requests group by 1
    ) d),'[]'),
    'recent',coalesce((select jsonb_agg(to_jsonb(x) order by submitted_at desc) from (
      select id,reference,product_name,contact_name,status,submitted_at from requests order by submitted_at desc limit 8
    ) x),'[]'),
    'actions',coalesce((select jsonb_agg(to_jsonb(x) order by submitted_at) from (
      select r.id,r.reference,r.product_name,r.status,r.submitted_at from requests r
      where r.status in ('submitted','quotation_prepared','quotation_accepted','design_revision_requested','design_approved','awaiting_payment','confirmed')
        or exists(select from public.customisation_messages m where m.request_id=r.id and m.sender_kind='customer'
          and m.published_at is not null and not exists(select from public.customisation_message_reads mr
            where mr.message_id=m.id and mr.reader_id=auth.uid()))
        or exists(select from public.customisation_quotations q where q.request_id=r.id and q.status='sent'
          and q.valid_until<timezone('Asia/Kolkata',now())::date)
      order by r.submitted_at limit 12
    ) x),'[]')
  ) into result from metrics cross join quotes cross join production;
  return result;
end
$$;

create function public.customisation_admin_form(target uuid)
returns jsonb language plpgsql stable security definer set search_path = ''
as $$
begin
  if not public.customisation_admin() then raise exception 'Administrator verification is required' using errcode='42501'; end if;
  return jsonb_build_object('published',coalesce((
    select jsonb_agg(public.customisation_field_definition(f)||jsonb_build_object('section',f.section,'active',f.is_active)
      order by f.section,f.sort_order,f.id) from public.customisation_fields f where f.category_id=target and f.is_active
  ),'[]'),'draft',(select fields from public.customisation_form_drafts where category_id=target));
end
$$;

create function public.customisation_admin_save_form(target uuid, fields jsonb, publish boolean)
returns void language plpgsql security definer set search_path = ''
as $$
declare item jsonb; choice jsonb; ord int; choice_ord int; area text; kind text; dep jsonb; f public.customisation_fields;
begin
  if not public.customisation_admin() then raise exception 'Administrator verification is required' using errcode='42501'; end if;
  perform from public.customisation_categories where id=target for update;
  if not found or jsonb_typeof(fields) is distinct from 'array' or jsonb_array_length(fields)>100
    or octet_length(fields::text)>131072 then raise exception 'Choose a category and provide up to 100 fields' using errcode='22023'; end if;
  if not publish then
    insert into public.customisation_form_drafts(category_id,fields,updated_by) values(target,fields,auth.uid())
      on conflict(category_id) do update set fields=excluded.fields,updated_by=excluded.updated_by,updated_at=now();
    return;
  end if;
  if exists(select from jsonb_array_elements(fields) x group by coalesce(x->>'section','design'),x->>'id' having count(*)>1) then
    raise exception 'Use unique field keys in each section' using errcode='22023';
  end if;
  update public.customisation_fields set is_active=false where category_id=target and is_active;
  for item,ord in select value,ordinality from jsonb_array_elements(fields) with ordinality
  loop
    area := coalesce(item->>'section','design');
    kind := item->>'type';
    dep := nullif(item->'visibility','null');
    if dep is not null and not exists (select from jsonb_array_elements(fields) x
      where x->>'id'=dep->>'field' and coalesce(x->>'section','design')=area
        and x->>'type'<>'file' and coalesce((x->>'active')::boolean,true)
        and (x->'visibility' is null or x->'visibility'='null')) then
      raise exception 'Visibility must refer to an active unconditional field in the same section' using errcode='22023';
    end if;
    if kind in ('select','multiselect','radio') and (jsonb_typeof(item->'options') is distinct from 'array'
      or jsonb_array_length(item->'options') not between 1 and 100) then
      raise exception 'Choice fields need between 1 and 100 options' using errcode='22023';
    end if;
    insert into public.customisation_fields(category_id,field_key,section,label,field_type,description,placeholder,
      is_required,default_value,validation,minimum,maximum,visibility,sort_order,is_active)
    values(target,item->>'id',area,btrim(item->>'label'),kind,item->>'hint',item->>'placeholder',
      coalesce((item->>'required')::boolean,false),nullif(item->'defaultValue','null'),coalesce(item->'validation','{}'),
      (item->>'min')::numeric,(item->>'max')::numeric,dep,ord,coalesce((item->>'active')::boolean,true))
    on conflict(category_id,section,field_key) do update set label=excluded.label,field_type=excluded.field_type,
      description=excluded.description,placeholder=excluded.placeholder,is_required=excluded.is_required,default_value=excluded.default_value,
      validation=excluded.validation,minimum=excluded.minimum,maximum=excluded.maximum,visibility=excluded.visibility,
      sort_order=excluded.sort_order,is_active=excluded.is_active returning * into f;
    update public.customisation_field_options set is_active=false where customisation_field_options.field_id=f.id and is_active;
    if kind in ('select','multiselect','radio') then
      if exists(select from jsonb_array_elements(item->'options') x group by x->>'value' having count(*)>1) then
        raise exception 'Use unique option values within each field' using errcode='22023';
      end if;
      for choice,choice_ord in select value,ordinality from jsonb_array_elements(item->'options') with ordinality
      loop
        insert into public.customisation_field_options(field_id,value,label,sort_order,is_active)
        values(f.id,btrim(choice->>'value'),btrim(choice->>'label'),choice_ord,true)
        on conflict on constraint customisation_field_options_field_id_value_key do update
          set label=excluded.label,sort_order=excluded.sort_order,is_active=true;
      end loop;
    end if;
    if f.default_value is not null and not public.customisation_value_valid(f,f.default_value) then
      raise exception 'Check the default value for %',f.label using errcode='22023';
    end if;
  end loop;
  delete from public.customisation_form_drafts where category_id=target;
end
$$;

create function public.studio_product_field_allowed(allowed text[], field_key text, field_section text)
returns boolean language sql immutable set search_path = ''
as $$ select allowed is null or field_section<>'design' or field_key=any(allowed) $$;

revoke all on function public.studio_quote_json(public.customisation_quotations),public.studio_save_quote(public.customisation_requests,jsonb),
  public.studio_assert_uploaded(uuid,uuid),public.studio_quote_document(uuid),public.customisation_workflow_action(uuid,text,jsonb),
  public.customisation_workflow_detail(uuid),public.customisation_admin_requests(jsonb),public.customisation_admin_overview(),
  public.customisation_admin_form(uuid),public.customisation_admin_save_form(uuid,jsonb,boolean),public.studio_product_field_allowed(text[],text,text)
  from public,anon,authenticated;
grant execute on function public.studio_quote_document(uuid),public.customisation_workflow_action(uuid,text,jsonb),
  public.customisation_workflow_detail(uuid),public.customisation_admin_requests(jsonb),public.customisation_admin_overview(),
  public.customisation_admin_form(uuid),public.customisation_admin_save_form(uuid,jsonb,boolean) to authenticated;

create or replace function public.customisation_configuration(product uuid default null)
returns jsonb language sql stable security definer set search_path = ''
as $$
  select jsonb_build_object(
    'enabled',coalesce(s.is_active,false),'maxQuantity',s.max_quantity,'maxAttachments',s.max_attachments,
    'productCategory', (select slug from public.customisation_categories where id=public.customisation_category_for_product(product)),
    'productSettings',(select jsonb_build_object('minimumQuantity',p.minimum_quantity,'additionalPricePaise',p.additional_price_paise,
      'productionDays',p.production_days,'instructions',p.instructions) from public.product_customisation_settings p
      where p.product_id=product and p.is_active),
    'categories',coalesce((
      select jsonb_agg(jsonb_build_object(
        'id', c.slug, 'label', c.label, 'imagePath', c.image_path, 'minimumQuantity', c.minimum_quantity,
        'indicativePricePaise',c.indicative_price_paise,'productionDays',c.production_days,
        'subcategories', to_jsonb(c.subcategories || coalesce((
          select array_agg(child.name order by child.sort_order,child.id)
          from public.categories child where child.parent_id=pc.id and child.is_active
        ),'{}')),
        'catalogue', case when pc.id is not null and pc.is_active then jsonb_build_object('slug',pc.slug,'label',pc.name) end,
        'fields', coalesce(f.design,'[]'),
        'measurements', f.measurements
      ) order by c.sort_order,c.id)
      from public.customisation_categories c
      left join public.categories pc on pc.id=c.catalogue_category_id
      left join lateral (
        select jsonb_agg(public.customisation_field_definition(x) order by x.sort_order,x.id) filter (where x.section='design') as design,
          jsonb_agg(public.customisation_field_definition(x) order by x.sort_order,x.id) filter (where x.section='measurements') as measurements
        from public.customisation_fields x where x.category_id=c.id and x.is_active
          and public.studio_product_field_allowed(
            (select p.supported_fields from public.product_customisation_settings p where p.product_id=product and c.id=public.customisation_category_for_product(product) and p.is_active),
            x.field_key,x.section)
          and (x.visibility is null or public.studio_product_field_allowed(
            (select p.supported_fields from public.product_customisation_settings p where p.product_id=product and c.id=public.customisation_category_for_product(product) and p.is_active),
            x.visibility->>'field',x.section))
      ) f on true
      where c.is_active and s.is_active
    ),'[]')
  ) from public.customisation_settings s where s.key='studio'
$$;

create or replace function public.customisation_submit(target uuid, revision uuid)
returns public.customisation_requests language plpgsql security definer set search_path = ''
as $$
declare
  r public.customisation_requests; c public.customisation_categories; s public.customisation_settings;
  p public.products; product_settings public.product_customisation_settings; f public.customisation_fields; d jsonb; answer jsonb; values_by_section jsonb;
  product_key uuid; variant_key uuid; subcategory_key uuid; delivery_on date; occasion_on date;
  amount_min bigint; amount_max bigint; pieces integer; phone text; mode text; ref text; seq text;
  category_fields jsonb := '{}'; terms boolean; f_required boolean;
  today date := (now() at time zone 'Asia/Kolkata')::date;
begin
  select * into r from public.customisation_requests where id=target and customer_id=auth.uid() for update;
  if not found then raise exception 'Request not found' using errcode='42501'; end if;
  if r.submitted_at is not null then return r; end if;
  if r.status<>'draft' then raise exception 'Only a draft can be submitted'; end if;
  if r.draft_revision is distinct from revision then
    raise exception 'This draft was changed in another tab. Reopen it before submitting.' using errcode='22023';
  end if;
  select * into s from public.customisation_settings where key='studio' and is_active for share;
  if not found then raise exception 'Custom Studio submissions are currently unavailable'; end if;
  d := r.draft;
  select * into c from public.customisation_categories where slug=d->>'categoryId' and is_active for share;
  if not found then raise exception 'Choose an available customisation category' using errcode='22023'; end if;

  if d->>'type'='existing' then
    select * into p from public.products where slug=d->>'productSlug' and status='published' for share;
    if not found or public.customisation_category_for_product(p.id) is distinct from c.id then
      raise exception 'Select an eligible catalogue product' using errcode='22023';
    end if;
    product_key := p.id;
    select * into product_settings from public.product_customisation_settings where product_id=product_key and is_active for share;
    if coalesce(d->>'variantId','')<>'' then
      select id into variant_key from public.product_variants where id=(d->>'variantId')::uuid and product_id=p.id and is_active;
      if not found then raise exception 'Select a valid product variant' using errcode='22023'; end if;
    end if;
  elsif d->>'type' is distinct from 'original' then
    raise exception 'Choose how you want to customise your product' using errcode='22023';
  end if;
  select id into subcategory_key from public.categories
  where is_active and name=d->>'subcategory' and parent_id is not null
    and (parent_id=c.catalogue_category_id or id=p.category_id)
  order by (id=p.category_id) desc nulls last,sort_order,id
  limit 1;
  if nullif(d->>'subcategory','') is not null and subcategory_key is null and d->>'subcategory'<>'Other'
    and not d->>'subcategory'=any(c.subcategories) then
    raise exception 'Select an available subcategory' using errcode='22023';
  end if;
  if coalesce(length(btrim(coalesce(p.name,d->>'productName'))),0) not between 1 and 160 then
    raise exception 'Enter a product name of up to 160 characters' using errcode='22023';
  end if;
  if coalesce(d->>'quantity','') !~ '^[0-9]{1,6}$' then raise exception 'Enter a whole quantity' using errcode='22023'; end if;
  pieces := (d->>'quantity')::integer;
  if pieces not between greatest(c.minimum_quantity,coalesce(product_settings.minimum_quantity,1)) and s.max_quantity then raise exception 'Quantity exceeds the allowed range' using errcode='22023'; end if;
  if coalesce(d->>'minBudget','') !~ '^([0-9]{1,9}([.][0-9]{0,2})?|[.][0-9]{1,2})?$'
    or coalesce(d->>'maxBudget','') !~ '^([0-9]{1,9}([.][0-9]{0,2})?|[.][0-9]{1,2})?$' then
    raise exception 'Enter a valid budget in rupees' using errcode='22023';
  end if;
  amount_min := nullif(d->>'minBudget','')::numeric*100;
  amount_max := nullif(d->>'maxBudget','')::numeric*100;
  if amount_max<amount_min then raise exception 'The maximum budget must be at least the minimum' using errcode='22023'; end if;
  if coalesce(d->>'deliveryDate','') !~ '^([0-9]{4}-[0-9]{2}-[0-9]{2})?$'
    or coalesce(d->>'occasionDate','') !~ '^([0-9]{4}-[0-9]{2}-[0-9]{2})?$' then
    raise exception 'Enter valid delivery and occasion dates' using errcode='22023';
  end if;
  delivery_on := nullif(d->>'deliveryDate','')::date;
  occasion_on := nullif(d->>'occasionDate','')::date;
  if delivery_on<today or occasion_on<today or delivery_on>occasion_on then
    raise exception 'Choose current or future dates, with delivery on or before the occasion' using errcode='22023';
  end if;
  phone := regexp_replace(coalesce(d->>'phone',''),'[[:space:]()-]','','g');
  if coalesce(d->>'pin','') !~ '^[1-9][0-9]{5}$' or coalesce(length(btrim(d->>'name')),0) not between 1 and 120
    or coalesce(d->>'email','') !~ '^[^[:space:]@]+@[^[:space:]@]+\.[^[:space:]@]+$' or length(d->>'email')>254
    or phone !~ '^([+]91)?[6-9][0-9]{9}$' then
    raise exception 'Check your contact details and delivery PIN code' using errcode='22023';
  end if;
  terms := d->'accepted'='true';
  if terms is distinct from true then raise exception 'Accept the terms before submitting' using errcode='22023'; end if;
  if greatest(length(d->>'instructions'),length(d->>'referenceDescription'),length(d#>>'{measurements,additional}'))>2000
    or length(d->>'occasion')>120 then raise exception 'Shorten your additional notes' using errcode='22023'; end if;

  if (select count(*) from public.customisation_attachments where request_id=target)>s.max_attachments or exists (
    select from public.customisation_attachments a
    left join storage.objects o on o.bucket_id='customisation-references' and o.name=a.object_path
    where a.request_id=target and (a.cleanup_pending or o.id is null
      or o.metadata->>'mimetype' is distinct from a.mime_type
      or o.metadata->>'size' is distinct from a.byte_size::text)
  ) then raise exception 'Finish uploading your files or remove incomplete uploads' using errcode='22023'; end if;

  mode := coalesce(d->>'measurementMode','');
  if mode not in ('','Standard size','Custom size') or (mode<>'' and not exists (
    select from public.customisation_fields x where x.category_id=c.id and x.section='measurements' and x.is_active
  )) then raise exception 'Select a supported sizing method' using errcode='22023'; end if;

  for f in select * from public.customisation_fields where category_id=c.id and is_active order by section,sort_order,id for share
  loop
    if f.section='measurements' and mode<>'Custom size' then continue; end if;
    if not public.studio_product_field_allowed(product_settings.supported_fields,f.field_key,f.section)
      or (f.visibility is not null and not public.studio_product_field_allowed(product_settings.supported_fields,f.visibility->>'field',f.section))
      then continue; end if;
    values_by_section := case f.section when 'design' then d->'design' else d->'measurements' end;
    if f.visibility is not null then
      select coalesce(values_by_section->x.field_key,x.default_value) into answer
      from public.customisation_fields x
      where x.category_id=c.id and x.section=f.section and x.field_key=f.visibility->>'field'
        and x.is_active and x.visibility is null and x.field_type<>'file';
      if answer is distinct from f.visibility->'value' then continue; end if;
    end if;
    f_required := f.is_required;
    if f.field_type='file' then
      select jsonb_agg(jsonb_build_object('id',a.id,'filename',a.filename) order by a.sort_order,a.id) into answer
      from public.customisation_attachments a where a.request_id=target and a.field_key=f.field_key;
    else
      answer := coalesce(values_by_section->f.field_key,f.default_value);
    end if;
    if answer is null or answer in ('null','""','[]') or (jsonb_typeof(answer)='string' and btrim(answer #>> '{}')='') then
      if f_required then raise exception 'Complete %',f.label using errcode='22023'; end if;
      continue;
    end if;
    if f.field_type<>'file' and not public.customisation_value_valid(f,answer) then
      raise exception 'Check the value entered for %',f.label using errcode='22023';
    end if;
    insert into public.customisation_responses(request_id,field_id,section,field_key,definition,value)
    values(target,f.id,f.section,f.field_key,public.customisation_field_definition(f),answer);
    if f.section='design' then category_fields := category_fields || jsonb_build_object(f.field_key,answer); end if;
  end loop;

  if exists (select from public.customisation_attachments a where a.request_id=target and a.field_key is not null
    and not exists (select from public.customisation_responses x where x.request_id=target and x.section='design'
      and x.field_key=a.field_key and x.definition->>'type'='file')) then
    raise exception 'Remove files for fields that are no longer visible' using errcode='22023';
  end if;
  if mode='Standard size' then
    if coalesce(length(btrim(d->>'standardSize')),0) not between 1 and 40 then
      raise exception 'Choose a standard size' using errcode='22023';
    end if;
    insert into public.customer_measurements(request_id,sizing_method,standard_size) values(target,'standard',d->>'standardSize');
  elsif mode='Custom size' then
    select coalesce(jsonb_object_agg(field_key,value),'{}') into values_by_section
    from public.customisation_responses where request_id=target and section='measurements';
    if nullif(btrim(d#>>'{measurements,additional}'),'') is not null then
      values_by_section := values_by_section || jsonb_build_object('additional',d#>>'{measurements,additional}');
    end if;
    if values_by_section='{}' or coalesce(d->>'unit','') not in ('cm','in') then
      raise exception 'Provide at least one measurement and a unit' using errcode='22023';
    end if;
    insert into public.customer_measurements(request_id,sizing_method,unit,measurements)
    values(target,'custom',d->>'unit',values_by_section);
  end if;

  seq := nextval('public.customisation_reference_seq')::text;
  ref := 'F18-CUS-' || lpad(seq,greatest(6,length(seq)),'0');
  update public.customisation_requests set
    reference=ref, status='submitted', submitted_at=now(), terms_accepted_at=now(), category_id=c.id, category_label=c.label,
    catalogue_subcategory_id=subcategory_key, subcategory=nullif(d->>'subcategory',''), product_id=product_key, variant_id=variant_key,
    product_name=btrim(coalesce(p.name,d->>'productName')), customisation_type=d->>'type',
    design_specifications=jsonb_build_object('fields',category_fields,'occasion',d->>'occasion','references',d->>'referenceDescription'),
    quantity=pieces,min_budget_paise=amount_min,max_budget_paise=amount_max,delivery_date=delivery_on,occasion_date=occasion_on,
    delivery_pin=d->>'pin',contact_name=btrim(d->>'name'),contact_email=d->>'email',contact_phone=phone,
    instructions=nullif(d->>'instructions',''),draft='{}'
  where id=target returning * into r;
  return r;
end
$$;

commit;
