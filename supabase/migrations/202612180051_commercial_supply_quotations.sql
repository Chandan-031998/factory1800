begin;

create sequence public.commercial_quote_reference_seq;
create table public.commercial_quotes (
  id uuid primary key default gen_random_uuid(),
  reference text not null unique default ('CSQ-'||nextval('public.commercial_quote_reference_seq')),
  vendor_id uuid not null references public.vendors(id),
  initiated_by uuid references auth.users(id) on delete set null,
  initiator text not null check (initiator in ('admin','vendor')),
  state text not null default 'draft' check (state in ('draft','awaiting_vendor_response','awaiting_admin_response','revision_requested','accepted','rejected','withdrawn')),
  revision integer not null default 0,
  latest_version uuid,
  accepted_version uuid,
  created_at timestamptz not null default clock_timestamp(),
  updated_at timestamptz not null default clock_timestamp()
);
create index commercial_quotes_vendor_updated on public.commercial_quotes(vendor_id,updated_at desc,id);

create table public.commercial_quote_versions (
  id uuid primary key default gen_random_uuid(),
  quote_id uuid not null references public.commercial_quotes(id),
  number integer,
  base_version uuid references public.commercial_quote_versions(id),
  author_party text not null check (author_party in ('admin','vendor')),
  author_id uuid references auth.users(id) on delete set null,
  subject text not null,
  quote_date date not null,
  valid_until date not null,
  terms text not null,
  shared_notes text not null,
  tax_terms text not null,
  vendor_business text not null,
  sent_at timestamptz,
  unique(quote_id,number),
  check ((sent_at is null)=(number is null))
);
create unique index commercial_quote_one_draft on public.commercial_quote_versions(quote_id) where sent_at is null;
alter table public.commercial_quotes add foreign key (latest_version) references public.commercial_quote_versions(id),
  add foreign key (accepted_version) references public.commercial_quote_versions(id);

create table public.commercial_quote_lines (
  id uuid primary key default gen_random_uuid(),
  version_id uuid not null references public.commercial_quote_versions(id),
  line_number integer not null,
  catalogue_id uuid references public.products(id),
  submission_id uuid,
  dataset_event_id bigint references public.vendor_dataset_events(id),
  variant_id uuid,
  baseline_assignment uuid references public.catalog_vendor_assignments(id),
  snapshot_name text not null,
  sku text not null,
  variant_name text,
  unit_price_paise integer not null check (unit_price_paise>0),
  reference_quantity integer not null check (reference_quantity between 1 and 10000),
  preparation_days integer not null check (preparation_days between 0 and 365),
  customization boolean not null,
  notes text not null,
  unique(version_id,line_number),
  check ((catalogue_id is not null)<>(submission_id is not null))
);

create table public.commercial_quote_internal_notes (
  version_id uuid primary key references public.commercial_quote_versions(id),
  note text not null
);
create table public.commercial_quote_events (
  id bigint generated always as identity primary key,
  quote_id uuid not null references public.commercial_quotes(id),
  version_id uuid references public.commercial_quote_versions(id),
  action text not null,
  actor_party text not null check (actor_party in ('admin','vendor')),
  actor_id uuid references auth.users(id) on delete set null,
  reason text,
  created_at timestamptz not null default clock_timestamp()
);
create index commercial_quote_events_quote on public.commercial_quote_events(quote_id,id);
create table public.commercial_quote_applications (
  line_id uuid primary key references public.commercial_quote_lines(id),
  assignment_id uuid not null references public.catalog_vendor_assignments(id),
  product_id uuid not null references public.products(id),
  previous_assignment uuid references public.catalog_vendor_assignments(id),
  applied_by uuid references auth.users(id) on delete set null,
  applied_at timestamptz not null default clock_timestamp()
);
create index commercial_applications_assignment on public.commercial_quote_applications(assignment_id);
create table public.commercial_quote_requests (
  actor uuid not null references auth.users(id) on delete cascade,
  request_id uuid not null,
  input jsonb not null,
  result jsonb not null,
  primary key(actor,request_id)
);

do $$
declare relation text;
begin
  foreach relation in array array['commercial_quotes','commercial_quote_versions','commercial_quote_lines',
    'commercial_quote_internal_notes','commercial_quote_events','commercial_quote_applications','commercial_quote_requests']
  loop
    execute format('alter table public.%I enable row level security',relation);
    execute format('revoke all on public.%I from public,anon,authenticated',relation);
  end loop;
end $$;
revoke all on sequence public.commercial_quote_reference_seq from public,anon,authenticated;

create function public.commercial_quote_authorize(side text, supplier uuid)
returns void language plpgsql stable security definer set search_path=''
as $$
begin
  if side='admin' then
    perform public.require_vendor_admin(supplier);
  elsif side is distinct from 'vendor' or not public.vendor_operational_member(supplier) then
    raise exception 'Quotation unavailable' using errcode='42501';
  end if;
end
$$;

create function public.commercial_quote_today()
returns date language sql stable set search_path=''
as $$ select (statement_timestamp() at time zone 'Asia/Kolkata')::date $$;

create function public.commercial_quote_status(saved text, valid_until date)
returns text language sql stable set search_path=''
as $$
  select case when saved in ('awaiting_vendor_response','awaiting_admin_response','revision_requested')
    and valid_until<public.commercial_quote_today() then 'expired' else saved end
$$;

-- Returns only stable eligible references and safe product/variant names; never retail prices or competing assignments.
create function public.commercial_quote_products(supplier uuid, side text, search text default '')
returns jsonb language plpgsql stable security definer set search_path=''
as $$
begin
  perform public.commercial_quote_authorize(side,supplier);
  if length(coalesce(search,''))>120 then raise exception 'Search is too long'; end if;
  if not exists(select from public.vendors where id=supplier and status='approved') then
    raise exception 'Quotation unavailable' using errcode='42501';
  end if;
  return coalesce((select jsonb_agg(to_jsonb(item) order by item.name,item.id) from (
    select * from (
      select p.id,'dataset'::text as kind,p.name,p.sku,
        case when p.vendor_price>0 and round(p.vendor_price*100)<=2147483647 then round(p.vendor_price*100)::integer end as suggested_paise,
        coalesce((select jsonb_agg(jsonb_build_object('id',v.id,'sku',v.sku,'name',v.sku) order by v.sku,v.id)
          from public.vendor_product_variants v where v.product_id=p.id and v.is_active),'[]') as variants
      from public.vendor_products p where p.vendor_id=supplier and p.approval_status='approved'
        and public.catalog_vendor_eligible(supplier,p.category_id)
        and exists(select from public.vendor_dataset_events e where e.product_id=p.id and e.vendor_id=supplier and e.event='approve')
      union all
      select p.id,'catalogue',p.name,coalesce((select v.sku from public.product_variants v
        where v.product_id=p.id and v.is_active order by v.sku,v.id limit 1),'') as sku,null::integer,
        coalesce((select jsonb_agg(jsonb_build_object('id',v.id,'sku',v.sku,'name',coalesce(v.title,v.sku)) order by v.sku,v.id)
          from public.product_variants v where v.product_id=p.id and v.is_active),'[]')
      from public.products p where p.status<>'archived' and public.catalog_vendor_eligible(supplier,p.category_id)
        and exists(select from public.product_variants v where v.product_id=p.id and v.is_active)
        and (side='admin' or exists(select from public.catalog_vendor_assignments a
          where a.product_id=p.id and a.vendor_id=supplier and a.ended_at is null))
    ) candidates where strpos(lower(concat_ws(' ',name,sku)),lower(btrim(coalesce(search,''))))>0
    order by name,id limit 30
  ) item),'[]');
end
$$;

create function public.commercial_offer_eligible(version uuid, supplier uuid)
returns boolean language sql stable set search_path=''
as $$
  select not exists (
    select from public.commercial_quote_lines l where l.version_id=version and
      case when l.catalogue_id is not null then not exists(
        select from public.products p where p.id=l.catalogue_id and p.status<>'archived'
          and public.catalog_vendor_eligible(supplier,p.category_id)
          and (select a.id from public.catalog_vendor_assignments a where a.product_id=p.id and a.ended_at is null)
            is not distinct from l.baseline_assignment
          and exists(select from public.product_variants v where v.product_id=p.id and v.is_active
            and (l.variant_id is null or v.id=l.variant_id))
      ) else not exists(
        select from public.vendor_products p where p.id=l.submission_id and p.vendor_id=supplier and p.approval_status='approved'
          and public.catalog_vendor_eligible(supplier,p.category_id)
          and (select e.id from public.vendor_dataset_events e where e.product_id=p.id and e.vendor_id=supplier
            and e.event='approve' order by e.id desc limit 1)=l.dataset_event_id
          and (l.variant_id is null or exists(select from public.vendor_product_variants v
            where v.id=l.variant_id and v.product_id=p.id and v.is_active))
      ) end
  )
$$;

create function public.commercial_product_has_variant_terms(version uuid, product uuid)
returns boolean language sql stable set search_path=''
as $$
  select exists (
    select from public.commercial_quote_lines l where l.version_id=version and l.variant_id is not null
      and (l.catalogue_id=product or exists(select from public.catalogue_product_sources s
        where s.product_id=product and s.ended_at is null and s.submission_id=l.submission_id
          and s.dataset_event_id=l.dataset_event_id))
  )
$$;

create function public.commercial_quote_detail(target uuid, side text, supplier uuid default null)
returns jsonb language plpgsql stable security definer set search_path=''
as $$
declare q public.commercial_quotes; author text; visible_state text;
begin
  perform public.commercial_quote_authorize(side,supplier);
  select * into q from public.commercial_quotes h where h.id=target and (side='admin' or h.vendor_id=supplier);
  if not found or (q.latest_version is null and q.initiator<>side) then
    raise exception 'Quotation unavailable' using errcode='42501';
  end if;
  perform public.commercial_quote_authorize(side,q.vendor_id);
  select v.author_party,public.commercial_quote_status(q.state,v.valid_until) into author,visible_state
    from public.commercial_quote_versions v where v.id=q.latest_version;
  return jsonb_build_object('id',q.id,'reference',q.reference,'vendor_id',q.vendor_id,
    'vendor_name',(select v.store_name from public.vendors v where v.id=q.vendor_id),
    'supplier_operational',exists(select from public.vendors v where v.id=q.vendor_id and v.status='approved'),
    'state',coalesce(visible_state,q.state),'revision',q.revision,'initiator',q.initiator,
    'latest_version',q.latest_version,'accepted_version',q.accepted_version,'latest_author',author,
    'offer_eligible',q.latest_version is not null and public.commercial_offer_eligible(q.latest_version,q.vendor_id),
    'response_party',case coalesce(visible_state,q.state) when 'awaiting_vendor_response' then 'vendor'
      when 'awaiting_admin_response' then 'admin' when 'revision_requested' then author end,
    'versions',coalesce((select jsonb_agg((to_jsonb(v)-'author_id')||
      case when side='admin' then jsonb_build_object('internal_note',(select n.note from public.commercial_quote_internal_notes n where n.version_id=v.id)) else '{}'::jsonb end||
      jsonb_build_object('lines',coalesce((select jsonb_agg((to_jsonb(l)-'baseline_assignment')||jsonb_build_object(
        'total_paise',l.unit_price_paise::bigint*l.reference_quantity) order by l.line_number)
        from public.commercial_quote_lines l where l.version_id=v.id),'[]'),'total_paise',coalesce((
        select sum(l.unit_price_paise::bigint*l.reference_quantity) from public.commercial_quote_lines l where l.version_id=v.id),0))
      order by v.number desc nulls first) from public.commercial_quote_versions v
        where v.quote_id=q.id and (v.sent_at is not null or (v.author_party=side
          and q.state not in ('accepted','rejected','withdrawn')))),'[]'),
    'events',coalesce((select jsonb_agg(to_jsonb(e)-'actor_id' order by e.id) from public.commercial_quote_events e where e.quote_id=q.id),'[]'),
    'applications',coalesce((select jsonb_agg(to_jsonb(a)-'applied_by'-'previous_assignment' order by a.applied_at)
      from public.commercial_quote_applications a join public.commercial_quote_lines l on l.id=a.line_id
      where l.version_id=q.accepted_version),'[]'));
end
$$;

create function public.commercial_quote_list(side text, supplier uuid default null, tab text default 'all',
  search text default '', from_date date default null, to_date date default null, page_number integer default 1)
returns jsonb language plpgsql stable security definer set search_path=''
as $$
begin
  perform public.commercial_quote_authorize(side,supplier);
  if not coalesce(page_number between 1 and 100000,false) or length(coalesce(search,''))>120
    or not coalesce(tab in ('all','received','sent','draft','awaiting_vendor_response','awaiting_admin_response',
      'revision_requested','accepted','rejected','closed'),false) or from_date>to_date then raise exception 'Invalid quotation filters'; end if;
  return (with visible as materialized (
    select h.id,h.reference,h.vendor_id,s.store_name as vendor_name,h.initiator,h.updated_at as activity,
      v.subject,v.author_party as latest_author,coalesce(v.quote_date,d.quote_date) quote_date,
      public.commercial_quote_status(h.state,v.valid_until) as state,d.id is not null as has_draft
    from public.commercial_quotes h join public.vendors s on s.id=h.vendor_id
    left join public.commercial_quote_versions v on v.id=h.latest_version
    left join public.commercial_quote_versions d on d.quote_id=h.id and d.sent_at is null and d.author_party=side
      and h.state not in ('accepted','rejected','withdrawn')
    where (supplier is null or h.vendor_id=supplier) and (h.latest_version is not null or h.initiator=side)
      and (side='vendor' or (not coalesce(public.is_vendor_member(h.vendor_id),false) and s.created_by_user_id is distinct from auth.uid()))
      and (from_date is null or coalesce(v.quote_date,d.quote_date,(h.created_at at time zone 'Asia/Kolkata')::date)>=from_date)
      and (to_date is null or coalesce(v.quote_date,d.quote_date,(h.created_at at time zone 'Asia/Kolkata')::date)<=to_date)
      and (strpos(lower(concat_ws(' ',h.reference,s.store_name,v.subject,d.subject)),lower(btrim(coalesce(search,''))))>0
        or exists(select from public.commercial_quote_lines l where l.version_id in (v.id,d.id)
          and strpos(lower(concat_ws(' ',l.snapshot_name,l.sku)),lower(btrim(coalesce(search,''))))>0))
  ), matching as materialized (
    select * from visible x where tab='all' or (tab='draft' and (x.has_draft or x.state='draft'))
      or (tab='sent' and x.latest_author=side) or (tab='received' and x.latest_author<>side)
      or (tab='closed' and x.state in ('expired','withdrawn'))
      or (tab not in ('all','draft','sent','received','closed') and x.state=tab)
  )
  select jsonb_build_object('count',(select count(*) from matching),'counts',(select jsonb_build_object(
    'all',count(*),'draft',count(*) filter(where has_draft or state='draft'),
    'sent',count(*) filter(where latest_author=side),'received',count(*) filter(where latest_author<>side),
    'awaiting_vendor_response',count(*) filter(where state='awaiting_vendor_response'),
    'awaiting_admin_response',count(*) filter(where state='awaiting_admin_response'),
    'revision_requested',count(*) filter(where state='revision_requested'),
    'accepted',count(*) filter(where state='accepted'),'rejected',count(*) filter(where state='rejected'),
    'closed',count(*) filter(where state in ('expired','withdrawn'))) from visible),
    'rows',coalesce((select jsonb_agg(to_jsonb(p)||jsonb_build_object('subject',coalesce(p.subject,(
      select v.subject from public.commercial_quote_versions v where v.quote_id=p.id and v.sent_at is null and v.author_party=side)))
      order by p.activity desc,p.id) from (select * from matching order by activity desc,id limit 25 offset (page_number-1)*25) p),'[]')));
end
$$;

create function public.commercial_write_draft(q public.commercial_quotes, side text, body jsonb, sending boolean)
returns uuid language plpgsql security definer set search_path=''
as $$
declare version uuid; line record; catalogue public.products; submission public.vendor_products;
  assignment public.catalog_vendor_assignments; event_id bigint; snapshot_name text; sku_value text; variant_name text;
  quoted date; expires date; subject_value text; position integer:=0;
begin
  if jsonb_typeof(body) is distinct from 'object' or jsonb_typeof(body->'lines') is distinct from 'array'
    or jsonb_array_length(body->'lines') not between 1 and 50 then raise exception 'Add 1 to 50 quotation lines'; end if;
  quoted:=(body->>'quote_date')::date;
  expires:=(body->>'valid_until')::date;
  subject_value:=nullif(btrim(body->>'subject'),'');
  if subject_value is null or length(subject_value)>160 or quoted is null or expires is null
    or quoted>public.commercial_quote_today() or expires<quoted or expires>public.commercial_quote_today()+365
    or (sending and expires<public.commercial_quote_today())
    or length(coalesce(body->>'terms',''))>4000 or length(coalesce(body->>'shared_notes',''))>4000
    or length(coalesce(body->>'tax_terms',''))>1000 or length(coalesce(body->>'internal_note',''))>4000
    or (side='vendor' and body ? 'internal_note') then raise exception 'Check quotation header dates, subject and terms'; end if;
  select id into version from public.commercial_quote_versions v where v.quote_id=q.id and v.sent_at is null and v.author_party=side;
  if version is null then
    insert into public.commercial_quote_versions(quote_id,base_version,author_party,author_id,subject,quote_date,valid_until,terms,shared_notes,tax_terms,vendor_business)
    values(q.id,q.latest_version,side,auth.uid(),subject_value,quoted,expires,coalesce(body->>'terms',''),
      coalesce(body->>'shared_notes',''),coalesce(body->>'tax_terms',''),
      (select coalesce(nullif(v.business_name,''),v.store_name) from public.vendors v where v.id=q.vendor_id))
    returning id into version;
  else
    update public.commercial_quote_versions v set author_id=auth.uid(),subject=subject_value,quote_date=quoted,valid_until=expires,
      terms=coalesce(body->>'terms',''),shared_notes=coalesce(body->>'shared_notes',''),tax_terms=coalesce(body->>'tax_terms',''),
      vendor_business=(select coalesce(nullif(s.business_name,''),s.store_name) from public.vendors s where s.id=q.vendor_id)
      where v.id=version and v.sent_at is null;
    delete from public.commercial_quote_lines where version_id=version;
  end if;
  if side='admin' then
    insert into public.commercial_quote_internal_notes(version_id,note) values(version,coalesce(body->>'internal_note',''))
    on conflict(version_id) do update set note=excluded.note;
  end if;
  for line in select * from jsonb_to_recordset(body->'lines') as item(kind text,product_id uuid,variant_id uuid,
    unit_price_paise integer,reference_quantity integer,preparation_days integer,customization boolean,notes text)
  loop
    position:=position+1;
    if not coalesce(line.unit_price_paise>0,false) or not coalesce(line.reference_quantity,1) between 1 and 10000
      or not coalesce(line.preparation_days between 0 and 365,false) or length(coalesce(line.notes,''))>2000 then
      raise exception 'Invalid unit price, reference quantity, preparation days or notes';
    end if;
    catalogue:=null; submission:=null; event_id:=null; assignment:=null; variant_name:=null;
    if line.kind='catalogue' then
      select * into catalogue from public.products p where p.id=line.product_id and p.status<>'archived';
      select * into assignment from public.catalog_vendor_assignments a where a.product_id=catalogue.id and a.ended_at is null;
      if catalogue.id is null or not public.catalog_vendor_eligible(q.vendor_id,catalogue.category_id)
        or (side='vendor' and assignment.vendor_id is distinct from q.vendor_id) then
        raise exception 'Catalogue product is unavailable for this supplier' using errcode='42501';
      end if;
      select v.sku,case when line.variant_id is not null then coalesce(v.title,v.sku) end into sku_value,variant_name
        from public.product_variants v where v.product_id=catalogue.id and v.is_active
        and (line.variant_id is null or v.id=line.variant_id) order by v.sku,v.id limit 1;
      if not found then raise exception 'Catalogue variant unavailable'; end if;
      if line.variant_id is null and exists(select from public.product_variants v
        where v.product_id=catalogue.id and v.is_active and v.sku<>sku_value) then sku_value:=''; end if;
      snapshot_name:=catalogue.name;
    elsif line.kind='dataset' then
      select * into submission from public.vendor_products p where p.id=line.product_id and p.vendor_id=q.vendor_id and p.approval_status='approved';
      if submission.id is null or not public.catalog_vendor_eligible(q.vendor_id,submission.category_id) then
        raise exception 'Dataset is unavailable for this supplier' using errcode='42501';
      end if;
      select e.id into event_id from public.vendor_dataset_events e where e.product_id=submission.id and e.vendor_id=q.vendor_id
        and e.event='approve' order by e.id desc limit 1;
      if event_id is null then raise exception 'Dataset needs a recorded approval version'; end if;
      snapshot_name:=submission.name; sku_value:=submission.sku;
      if line.variant_id is not null then
        select v.sku into sku_value from public.vendor_product_variants v where v.product_id=submission.id and v.id=line.variant_id and v.is_active;
        if not found then raise exception 'Dataset variant unavailable'; end if;
        variant_name:=sku_value;
      end if;
    else raise exception 'Choose an eligible catalogue product or dataset';
    end if;
    if exists(select from public.commercial_quote_lines l where l.version_id=version
      and l.catalogue_id is not distinct from catalogue.id and l.submission_id is not distinct from submission.id
      and l.variant_id is not distinct from line.variant_id) then raise exception 'Each product and variant must be unique within the version'; end if;
    insert into public.commercial_quote_lines(version_id,line_number,catalogue_id,submission_id,dataset_event_id,variant_id,baseline_assignment,
      snapshot_name,sku,variant_name,unit_price_paise,reference_quantity,preparation_days,customization,notes)
    values(version,position,catalogue.id,submission.id,event_id,line.variant_id,assignment.id,snapshot_name,coalesce(sku_value,''),variant_name,
      line.unit_price_paise,coalesce(line.reference_quantity,1),line.preparation_days,coalesce(line.customization,false),coalesce(line.notes,''));
  end loop;
  return version;
end
$$;

create function public.commercial_quote_notice(target uuid, version uuid, supplier uuid, recipient text, event text, reference text)
returns void language plpgsql security definer set search_path=''
as $$
declare title text;
begin
  title:=case event when 'send' then 'Commercial quotation received' when 'counteroffer' then 'Commercial counteroffer received'
    when 'request_revision' then 'Commercial quotation revision requested' when 'accept' then 'Commercial quotation accepted'
    when 'reject' then 'Commercial quotation rejected' when 'withdraw' then 'Commercial quotation withdrawn'
    else 'Agreed commercial terms applied' end;
  if recipient='vendor' then
    insert into public.vendor_notifications(vendor_id,title,body,destination)
    values(supplier,title,reference||case when version is null then '' else ' · Version '||
      (select number from public.commercial_quote_versions where id=version) end,
      '/commercial-quotations/'||target);
  else
    insert into public.notifications(user_id,type,title,body,data)
    select distinct ur.user_id,'commercial_quote.'||event,title,reference,
      jsonb_build_object('url','/admin/vendors/quotations/'||target,'quotation_id',target,'version_id',version)
    from public.user_roles ur join public.roles r on r.id=ur.role_id
    where r.code='admin' and not exists(select from public.vendor_users u where u.vendor_id=supplier and u.user_id=ur.user_id)
      and not exists(select from public.vendors v where v.id=supplier and v.created_by_user_id=ur.user_id);
  end if;
end
$$;

create function public.commercial_quote_review_context(target uuid, line_id uuid)
returns jsonb language plpgsql stable security definer set search_path=''
as $$
declare q public.commercial_quotes; l public.commercial_quote_lines;
begin
  perform public.require_vendor_admin();
  select * into strict q from public.commercial_quotes where id=target and state='accepted';
  perform public.require_vendor_admin(q.vendor_id);
  select * into strict l from public.commercial_quote_lines i where i.version_id=q.accepted_version and i.id=line_id;
  return jsonb_build_object('version_id',q.accepted_version,'vendor_id',q.vendor_id,'unit_price_paise',l.unit_price_paise,
    'preparation_days',l.preparation_days,'customization',l.customization,'variant_specific',l.variant_id is not null,
    'products',coalesce((select jsonb_agg(jsonb_build_object('id',p.id,'name',p.name,
      'has_variant_terms',public.commercial_product_has_variant_terms(q.accepted_version,p.id),'current_assignment',(
      select jsonb_build_object('id',a.id,'vendor_name',v.store_name,'price_paise',a.supply_price_paise,
        'preparation_days',a.preparation_days,'customization',a.customization_available,'confirmed_at',a.confirmed_at,'proposed_price_paise',a.proposed_price_paise)
      from public.catalog_vendor_assignments a join public.vendors v on v.id=a.vendor_id
      where a.product_id=p.id and a.ended_at is null))
      order by p.name,p.id) from public.products p where p.status<>'archived'
      and public.catalog_vendor_eligible(q.vendor_id,p.category_id)
      and (p.id=l.catalogue_id or exists(select from public.catalogue_product_sources s where s.product_id=p.id
        and s.ended_at is null and s.submission_id=l.submission_id and s.dataset_event_id=l.dataset_event_id and s.vendor_id=q.vendor_id))), '[]'));
end
$$;

create function public.commercial_apply_line(q public.commercial_quotes, body jsonb)
returns uuid language plpgsql security definer set search_path=''
as $$
declare l public.commercial_quote_lines; product uuid:=(body->>'product_id')::uuid;
  expected uuid:=(body->>'expected_assignment_id')::uuid; a public.catalog_vendor_assignments; resulting uuid; private_note text;
begin
  perform public.require_vendor_admin(q.vendor_id);
  if q.state<>'accepted' then raise exception 'Accept the exact commercial terms before applying'; end if;
  select * into strict l from public.commercial_quote_lines where id=(body->>'line_id')::uuid and version_id=q.accepted_version;
  if l.variant_id is not null then raise exception 'Variant prices cannot be applied to a product-wide assignment'; end if;
  if exists(select from public.commercial_quote_applications where line_id=l.id) then raise exception 'This line was already applied'; end if;
  perform from public.products p where p.id=product and p.status<>'archived' for update;
  if not found then raise exception 'Catalogue product unavailable'; end if;
  if (l.catalogue_id is not null and l.catalogue_id<>product) or (l.submission_id is not null and not exists(
    select from public.catalogue_product_sources s where s.product_id=product and s.ended_at is null and s.vendor_id=q.vendor_id
      and s.submission_id=l.submission_id and s.dataset_event_id=l.dataset_event_id
  )) then raise exception 'Link the exact approved dataset version to the curated catalogue first'; end if;
  if public.commercial_product_has_variant_terms(q.accepted_version,product) then
    raise exception 'This product has variant-specific terms and requires a variant-aware assignment';
  end if;
  if exists(select from public.commercial_quote_applications applied_line join public.commercial_quote_lines used on used.id=applied_line.line_id
    where used.version_id=q.accepted_version and applied_line.product_id=product) then raise exception 'Another line already applied to this product'; end if;
  select * into a from public.catalog_vendor_assignments where product_id=product and ended_at is null;
  if a.id is distinct from expected or (l.catalogue_id is not null and l.baseline_assignment is distinct from a.id) then
    raise exception 'The assignment changed since the quotation was sent or the page was loaded' using errcode='40001';
  end if;
  if a.proposed_price_paise is not null and a.proposed_price_paise<>l.unit_price_paise then
    raise exception 'Resolve the conflicting quick price proposal before applying terms';
  end if;
  select log.new_data->>'notes' into private_note from public.audit_logs log
    where log.table_name='catalog_vendor_assignments' and log.record_id=a.id::text and log.action='catalog.vendor_assignment'
    order by log.id desc limit 1;
  perform public.admin_save_catalog_assignments(q.vendor_id,jsonb_build_array(jsonb_build_object(
    'product_id',product,'expected_assignment_id',expected,'supply_price_paise',l.unit_price_paise,
    'preparation_days',l.preparation_days,'customization_available',l.customization,'notes',private_note,
    'replacement_reason','Accepted commercial quotation '||q.reference)));
  select id into strict resulting from public.catalog_vendor_assignments where product_id=product and ended_at is null;
  insert into public.commercial_quote_applications(line_id,assignment_id,product_id,previous_assignment,applied_by)
    values(l.id,resulting,product,a.id,auth.uid());
  return resulting;
end
$$;

create function public.commercial_quote_command(target uuid, supplier uuid, side text, action text,
  expected_revision integer, expected_version uuid, request_id uuid, body jsonb default '{}')
returns jsonb language plpgsql security definer set search_path=''
as $$
declare q public.commercial_quotes; v public.commercial_quote_versions; version uuid; next_state text; prior public.commercial_quote_requests;
  input jsonb; response jsonb; author text; responsibility text; event text; reason text; applied uuid; recipient text;
begin
  perform public.commercial_quote_authorize(side,supplier);
  if request_id is null or auth.uid() is null or jsonb_typeof(body) is distinct from 'object' then raise exception 'Invalid quotation request'; end if;
  input:=jsonb_build_object('target',target,'supplier',supplier,'side',side,'action',action,'revision',expected_revision,'version',expected_version,'body',body);
  perform pg_advisory_xact_lock(hashtextextended('commercial:'||auth.uid()||':'||request_id,0));
  select * into prior from public.commercial_quote_requests r where r.actor=auth.uid() and r.request_id=commercial_quote_command.request_id;
  if found then
    if prior.input is distinct from input then raise exception 'Request ID already used with different details'; end if;
    return prior.result;
  end if;
  if target is null then
    if action not in ('save_draft','send') or expected_revision is distinct from 0 or expected_version is not null
      or not exists(select from public.vendors where id=supplier and status='approved') then raise exception 'Choose an approved supplier'; end if;
    insert into public.commercial_quotes(vendor_id,initiated_by,initiator) values(supplier,auth.uid(),side) returning * into q;
  else
    select * into q from public.commercial_quotes h where h.id=target and h.vendor_id=supplier for update;
    if not found or (q.latest_version is null and q.initiator<>side) then raise exception 'Quotation unavailable' using errcode='42501'; end if;
    if q.revision is distinct from expected_revision or coalesce(q.accepted_version,q.latest_version) is distinct from expected_version then
      raise exception 'The quotation changed. Refresh before continuing.' using errcode='40001';
    end if;
  end if;
  if not exists(select from public.vendors where id=q.vendor_id and status='approved') then
    raise exception 'Quotation unavailable' using errcode='42501';
  end if;
  select * into v from public.commercial_quote_versions where id=q.latest_version;
  author:=v.author_party;
  next_state:=public.commercial_quote_status(q.state,v.valid_until);
  responsibility:=case next_state when 'draft' then q.initiator when 'awaiting_vendor_response' then 'vendor'
    when 'awaiting_admin_response' then 'admin' when 'revision_requested' then author end;
  reason:=nullif(btrim(body->>'reason'),'');
  version:=q.latest_version;
  if action in ('save_draft','send') then
    if responsibility is distinct from side then raise exception 'Only the responsible party may prepare or send an offer' using errcode='42501'; end if;
    version:=public.commercial_write_draft(q,side,body,action='send');
    if action='send' then
      update public.commercial_quote_versions set number=coalesce(v.number,0)+1,sent_at=clock_timestamp()
        where id=version and sent_at is null;
      next_state:=case when side='admin' then 'awaiting_vendor_response' else 'awaiting_admin_response' end;
      event:=case when v.id is null or q.state='revision_requested' then 'send' else 'counteroffer' end;
      update public.commercial_quotes set latest_version=version,state=next_state where id=q.id;
    end if;
  elsif action in ('accept','reject','request_revision') then
    if next_state not in ('awaiting_admin_response','awaiting_vendor_response') or responsibility is distinct from side or author=side then
      raise exception 'Only the recipient can decide the latest valid offer' using errcode='42501';
    end if;
    if action='accept' and not public.commercial_offer_eligible(version,q.vendor_id) then
      raise exception 'The offered product, approved source or assignment changed. Request a revised offer.' using errcode='40001';
    end if;
    if action<>'accept' and not coalesce(length(reason) between 3 and 2000,false) then raise exception 'Enter a reason (3 to 2,000 characters)'; end if;
    next_state:=case action when 'accept' then 'accepted' when 'reject' then 'rejected' else 'revision_requested' end;
    update public.commercial_quotes set state=next_state,accepted_version=case when action='accept' then version end where id=q.id;
    event:=action;
    -- A counter-draft based on the superseded state must not block the next author.
    delete from public.commercial_quote_internal_notes where version_id in
      (select id from public.commercial_quote_versions where quote_id=q.id and sent_at is null);
    delete from public.commercial_quote_lines where version_id in
      (select id from public.commercial_quote_versions where quote_id=q.id and sent_at is null);
    delete from public.commercial_quote_versions where quote_id=q.id and sent_at is null;
  elsif action='withdraw' then
    if next_state not in ('draft','awaiting_vendor_response','awaiting_admin_response','revision_requested')
      or coalesce(author,q.initiator)<>side then raise exception 'Only the author can withdraw an outstanding offer' using errcode='42501'; end if;
    if not coalesce(length(reason) between 3 and 2000,false) then raise exception 'Enter a withdrawal reason (3 to 2,000 characters)'; end if;
    update public.commercial_quotes set state='withdrawn' where id=q.id;
    if version is not null then event:=action; end if;
  elsif action='apply' and side='admin' then
    applied:=public.commercial_apply_line(q,body);
    event:=action;
  else raise exception 'Invalid quotation operation' using errcode='42501';
  end if;
  update public.commercial_quotes set revision=revision+1,
    updated_at=case when action='save_draft' and latest_version is not null then updated_at else clock_timestamp() end
    where id=q.id returning jsonb_build_object('id',id,'reference',reference,'revision',revision,
      'state',state,'version_id',version,'assignment_id',applied) into response;
  if event is not null then
    insert into public.commercial_quote_events(quote_id,version_id,action,actor_party,actor_id,reason)
      values(q.id,version,event,side,auth.uid(),case when event in ('reject','withdraw','request_revision') then reason end);
    recipient:=case when side='admin' then 'vendor' else 'admin' end;
    perform public.commercial_quote_notice(q.id,version,q.vendor_id,recipient,event,q.reference);
  end if;
  insert into public.commercial_quote_requests(actor,request_id,input,result) values(auth.uid(),request_id,input,response);
  return response;
end
$$;

-- The quick proposal remains available for ordinary assignment versions. A contract-backed version
-- is changed through an explicit replacement or a subsequent bilateral agreement.
create function public.commercial_assignment_price_conflict(assignment uuid, proposed integer)
returns boolean language sql stable set search_path=''
as $$
  select exists (
    select from public.catalog_vendor_assignments a where a.id=assignment and a.ended_at is null and (
      (proposed<>a.supply_price_paise and exists(select from public.commercial_quote_applications applied
        where applied.assignment_id=a.id))
      or exists (
        select from public.commercial_quotes q join public.commercial_quote_lines l on l.version_id=q.accepted_version
        where q.vendor_id=a.vendor_id and q.state='accepted' and l.variant_id is null and proposed<>l.unit_price_paise
          and not exists(select from public.commercial_quote_applications applied where applied.line_id=l.id)
          and ((l.catalogue_id=a.product_id and l.baseline_assignment=a.id) or exists(
            select from public.catalogue_product_sources src where src.product_id=a.product_id and src.ended_at is null
              and src.submission_id=l.submission_id and src.dataset_event_id=l.dataset_event_id and src.vendor_id=a.vendor_id
          ))
      )
    )
  )
$$;

create or replace function public.propose_catalog_supply_price(assignment uuid, price_paise integer)
returns void language plpgsql security definer set search_path = '' as $$
declare a public.catalog_vendor_assignments%rowtype;
begin
  if price_paise is null or price_paise<=0 then raise exception 'Enter a positive supply price'; end if;
  select * into strict a from public.catalog_vendor_assignments where id=assignment;
  perform from public.products where id=a.product_id for update;
  if not coalesce(public.is_vendor_member(a.vendor_id),false) or not exists (
    select from public.products p where p.id=a.product_id and public.catalog_vendor_eligible(a.vendor_id,p.category_id)
  ) then raise exception 'Assignment unavailable' using errcode='42501'; end if;
  if public.commercial_assignment_price_conflict(a.id,price_paise) then
    raise exception 'This price conflicts with accepted commercial terms';
  end if;
  update public.catalog_vendor_assignments set proposed_price_paise=price_paise
    where id=assignment and ended_at is null and proposed_price_paise is distinct from price_paise;
  if found then
    perform public.catalog_assignment_admin_notice('catalog.vendor_price_proposed','Vendor proposed a supply price',
      'Review the proposal in Vendor Product Assignment.',a.product_id);
  end if;
end
$$;

create or replace function public.admin_review_catalog_supply_price(assignment uuid, proposal integer, approved boolean)
returns void language plpgsql security definer set search_path = '' as $$
declare
  a public.catalog_vendor_assignments%rowtype;
  existing_note text;
begin
  perform public.require_vendor_admin();
  select * into strict a from public.catalog_vendor_assignments where id=assignment;
  perform public.require_vendor_admin(a.vendor_id);
  perform from public.products where id=a.product_id for update;
  select * into strict a from public.catalog_vendor_assignments where id=assignment;
  if a.ended_at is not null or proposal is null or a.proposed_price_paise is distinct from proposal or approved is null then
    raise exception 'Price proposal has changed';
  end if;
  if approved and public.commercial_assignment_price_conflict(a.id,proposal) then
    raise exception 'This price conflicts with accepted commercial terms';
  end if;
  if approved then
    select log.new_data->>'notes' into existing_note from public.audit_logs log
      where log.record_id=a.id::text and log.table_name='catalog_vendor_assignments' and log.action='catalog.vendor_assignment'
      order by log.created_at desc,log.id desc limit 1;
    perform public.admin_save_catalog_assignments(a.vendor_id,jsonb_build_array(jsonb_build_object('product_id',a.product_id,
      'expected_assignment_id',a.id,'supply_price_paise',proposal,'preparation_days',a.preparation_days,
      'customization_available',a.customization_available,'notes',existing_note)));
  end if;
  update public.catalog_vendor_assignments set proposed_price_paise=null where id=a.id;
  insert into public.audit_logs(actor_id,action,table_name,record_id,new_data)
    values(auth.uid(),'catalog.vendor_proposed_price_review','catalog_vendor_assignments',a.id::text,
      jsonb_build_object('approved',approved,'proposal_paise',proposal));
  insert into public.vendor_notifications(vendor_id,title,body)
    values(a.vendor_id,'Supply price proposal reviewed',case when approved then 'The proposed supply price was approved.'
      else 'The proposed supply price was declined.' end);
end
$$;
revoke all on function public.commercial_offer_eligible(uuid,uuid),public.commercial_product_has_variant_terms(uuid,uuid),
  public.commercial_assignment_price_conflict(uuid,integer),public.commercial_quote_authorize(text,uuid),public.commercial_quote_today(),
  public.commercial_quote_status(text,date),public.commercial_write_draft(public.commercial_quotes,text,jsonb,boolean),
  public.commercial_quote_notice(uuid,uuid,uuid,text,text,text),public.commercial_apply_line(public.commercial_quotes,jsonb),
  public.commercial_quote_products(uuid,text,text),public.commercial_quote_detail(uuid,text,uuid),
  public.commercial_quote_list(text,uuid,text,text,date,date,integer),public.commercial_quote_review_context(uuid,uuid),
  public.commercial_quote_command(uuid,uuid,text,text,integer,uuid,uuid,jsonb) from public,anon,authenticated;
grant execute on function public.commercial_quote_products(uuid,text,text),public.commercial_quote_detail(uuid,text,uuid),
  public.commercial_quote_list(text,uuid,text,text,date,date,integer),public.commercial_quote_review_context(uuid,uuid),
  public.commercial_quote_command(uuid,uuid,text,text,integer,uuid,uuid,jsonb) to authenticated;
commit;
