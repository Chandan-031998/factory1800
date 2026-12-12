begin;

create table public.customisation_categories (
  id uuid primary key default gen_random_uuid(),
  slug text not null unique check (slug ~ '^[a-z0-9-]{1,80}$'),
  label text not null check (length(btrim(label)) between 1 and 120),
  catalogue_category_id uuid references public.categories(id) on delete set null,
  subcategories text[] not null default '{}',
  sort_order integer not null default 0,
  is_active boolean not null default true,
  updated_by uuid references auth.users(id) on delete set null,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);
create unique index customisation_catalogue_category_idx on public.customisation_categories(catalogue_category_id)
  where catalogue_category_id is not null;

create table public.customisation_fields (
  id uuid primary key default gen_random_uuid(),
  category_id uuid not null references public.customisation_categories(id) on delete cascade,
  field_key text not null check (field_key ~ '^[A-Za-z][A-Za-z0-9_]{0,63}$'),
  section text not null default 'design' check (section in ('design','measurements')),
  label text not null check (length(btrim(label)) between 1 and 120),
  field_type text not null check (field_type in ('text','textarea','number','select','multiselect','radio','checkbox','colour','date','measurement','file')),
  placeholder text,
  description text,
  is_required boolean not null default false,
  default_value jsonb,
  validation jsonb not null default '{}' check (jsonb_typeof(validation)='object'),
  minimum numeric,
  maximum numeric,
  visibility jsonb check (visibility is null or (
    jsonb_typeof(visibility)='object' and visibility ? 'field' and visibility ? 'value'
    and visibility->>'field' ~ '^[A-Za-z][A-Za-z0-9_]{0,63}$' and visibility->>'field' <> field_key
  )),
  sort_order integer not null default 0,
  is_active boolean not null default true,
  updated_by uuid references auth.users(id) on delete set null,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  unique(category_id, section, field_key),
  check (maximum >= minimum),
  check (section <> 'measurements' or field_type <> 'file'),
  check (field_type <> 'file' or default_value is null)
);

create table public.customisation_field_options (
  id uuid primary key default gen_random_uuid(),
  field_id uuid not null references public.customisation_fields(id) on delete cascade,
  value text not null check (length(btrim(value)) between 1 and 160),
  label text not null check (length(btrim(label)) between 1 and 160),
  sort_order integer not null default 0,
  is_active boolean not null default true,
  updated_by uuid references auth.users(id) on delete set null,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  unique(field_id,value)
);

create table public.product_customisation_settings (
  id uuid primary key default gen_random_uuid(),
  product_id uuid not null unique references public.products(id) on delete cascade,
  category_id uuid references public.customisation_categories(id) on delete restrict,
  is_active boolean not null default true,
  updated_by uuid references auth.users(id) on delete set null,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);

create table public.customisation_settings (
  id uuid primary key default gen_random_uuid(),
  key text not null unique check (key='studio'),
  is_active boolean not null default true,
  max_quantity integer not null default 10000 check (max_quantity between 1 and 100000),
  max_attachments integer not null default 10 check (max_attachments between 1 and 10),
  abandon_after_days integer not null default 7 check (abandon_after_days between 1 and 90),
  updated_by uuid references auth.users(id) on delete set null,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);
insert into public.customisation_settings(key) values ('studio');

create sequence public.customisation_reference_seq;
create table public.customisation_requests (
  id uuid primary key default gen_random_uuid(),
  customer_id uuid not null references auth.users(id) on delete restrict,
  reference text unique,
  status text not null default 'draft' check (status in ('draft','submitted','under_review','cancelled','closed')),
  category_id uuid references public.customisation_categories(id) on delete restrict,
  catalogue_subcategory_id uuid references public.categories(id) on delete restrict,
  product_id uuid references public.products(id) on delete restrict,
  variant_id uuid references public.product_variants(id) on delete restrict,
  customisation_type text check (customisation_type in ('original','existing')),
  product_name text,
  category_label text,
  subcategory text,
  design_specifications jsonb not null default '{}',
  quantity integer check (quantity > 0),
  min_budget_paise bigint check (min_budget_paise >= 0),
  max_budget_paise bigint check (max_budget_paise >= 0),
  delivery_date date,
  occasion_date date,
  delivery_pin text check (delivery_pin ~ '^[1-9][0-9]{5}$'),
  contact_name text,
  contact_email text,
  contact_phone text,
  instructions text,
  draft_revision uuid not null default gen_random_uuid(),
  terms_accepted_at timestamptz,
  draft jsonb not null default '{}' check (jsonb_typeof(draft)='object' and octet_length(draft::text) <= 65536),
  submitted_at timestamptz,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  check (max_budget_paise >= min_budget_paise),
  check (occasion_date >= delivery_date),
  check ((submitted_at is null)=(reference is null)),
  check (status in ('draft','cancelled') or submitted_at is not null)
);
create index customisation_requests_customer_idx on public.customisation_requests(customer_id,created_at desc);
create index customisation_requests_status_idx on public.customisation_requests(status,updated_at);

create table public.customisation_responses (
  id uuid primary key default gen_random_uuid(),
  request_id uuid not null references public.customisation_requests(id) on delete cascade,
  field_id uuid references public.customisation_fields(id) on delete set null,
  section text not null check (section in ('design','measurements')),
  field_key text not null,
  definition jsonb not null,
  value jsonb not null,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  unique(request_id,section,field_key)
);

create table public.customer_measurements (
  id uuid primary key default gen_random_uuid(),
  request_id uuid not null unique references public.customisation_requests(id) on delete cascade,
  sizing_method text not null check (sizing_method in ('standard','custom')),
  unit text check (unit in ('cm','in')),
  standard_size text,
  measurements jsonb not null default '{}' check (jsonb_typeof(measurements)='object'),
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);

create table public.customisation_attachments (
  id uuid primary key default gen_random_uuid(),
  request_id uuid not null references public.customisation_requests(id) on delete cascade,
  field_key text check (field_key ~ '^[A-Za-z][A-Za-z0-9_]{0,63}$'),
  object_path text not null unique,
  filename text not null check (length(filename) between 1 and 255 and filename !~ '[[:cntrl:]]'),
  mime_type text not null check (mime_type in ('image/jpeg','image/png','image/webp','application/pdf')),
  byte_size integer not null check (byte_size between 1 and 10485760),
  sort_order integer not null default 0,
  cleanup_pending boolean not null default false,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  check (
    (mime_type='image/jpeg' and filename ~* '[.]jpe?g$')
    or (mime_type='image/png' and filename ~* '[.]png$')
    or (mime_type='image/webp' and filename ~* '[.]webp$')
    or (mime_type='application/pdf' and filename ~* '[.]pdf$')
  )
);
create index customisation_attachments_request_idx on public.customisation_attachments(request_id,sort_order);

create table public.customisation_status_history (
  id uuid primary key default gen_random_uuid(),
  request_id uuid not null references public.customisation_requests(id) on delete cascade,
  previous_status text,
  status text not null,
  changed_by uuid references auth.users(id) on delete set null,
  created_at timestamptz not null default now()
);
create index customisation_history_request_idx on public.customisation_status_history(request_id,created_at);

create function public.customisation_admin()
returns boolean language sql stable security definer set search_path = ''
as $$ select coalesce((select auth.jwt()->>'aal')='aal2',false) and public.is_administrator() $$;
revoke all on function public.customisation_admin() from public;
grant execute on function public.customisation_admin() to anon,authenticated;

create function public.customisation_audit()
returns trigger language plpgsql set search_path = ''
as $$
begin
  new.updated_at := now();
  if tg_table_name in ('customisation_categories','customisation_fields','customisation_field_options',
    'product_customisation_settings','customisation_settings') then
    new.updated_by := auth.uid();
  end if;
  return new;
end
$$;

create function public.customisation_record_status()
returns trigger language plpgsql security definer set search_path = ''
as $$
begin
  if tg_op='INSERT' or new.status is distinct from old.status then
    insert into public.customisation_status_history(request_id,previous_status,status,changed_by)
    values(new.id,case when tg_op='UPDATE' then old.status end,new.status,auth.uid());
  end if;
  return new;
end
$$;
create trigger customisation_request_status after insert or update of status on public.customisation_requests
  for each row execute function public.customisation_record_status();

do $$
declare t text;
begin
  foreach t in array array['customisation_categories','customisation_fields','customisation_field_options',
    'product_customisation_settings','customisation_settings','customisation_requests','customisation_responses',
    'customisation_attachments','customer_measurements','customisation_status_history']
  loop
    execute format('alter table public.%I enable row level security',t);
    execute format('revoke all on public.%I from anon, authenticated',t);
    execute format('grant select on public.%I to authenticated',t);
    execute format('create policy studio_admin_read on public.%I for select to authenticated using ((select public.customisation_admin()))',t);
    if t <> 'customisation_status_history' then
      execute format('create trigger customisation_audit before insert or update on public.%I for each row execute function public.customisation_audit()',t);
    end if;
  end loop;
  foreach t in array array['customisation_categories','customisation_fields','customisation_field_options',
    'product_customisation_settings','customisation_settings']
  loop
    execute format('grant insert, update, delete on public.%I to authenticated',t);
    execute format('create policy studio_admin_manage on public.%I for all to authenticated using ((select public.customisation_admin())) with check ((select public.customisation_admin()))',t);
  end loop;
  foreach t in array array['customisation_responses','customisation_attachments','customer_measurements','customisation_status_history']
  loop
    execute format('create policy studio_customer_read on public.%I for select to authenticated using (
      exists (select from public.customisation_requests r where r.id=request_id and r.customer_id=(select auth.uid())))',t);
  end loop;
end
$$;
create policy studio_customer_read on public.customisation_requests for select to authenticated using (customer_id=(select auth.uid()));

create function public.customisation_category_for_product(target uuid)
returns uuid language sql stable security definer set search_path = ''
as $$
  select c.id
  from public.products p
  join public.categories pc on pc.id=p.category_id and pc.is_active
  left join public.categories parent on parent.id=pc.parent_id
  left join public.product_customisation_settings s on s.product_id=p.id
  join public.customisation_categories c on c.is_active and (
    c.id=s.category_id or (s.category_id is null and c.catalogue_category_id in (pc.id,pc.parent_id))
  )
  where p.id=target and p.status='published' and (p.published_at is null or p.published_at<=now())
    and (pc.parent_id is null or parent.is_active)
    and coalesce(s.is_active,true)
  order by (c.catalogue_category_id=pc.id) desc nulls last, c.sort_order,c.id
  limit 1
$$;

create function public.customisation_field_definition(f public.customisation_fields)
returns jsonb language sql stable security definer set search_path = ''
as $$
  select jsonb_strip_nulls(jsonb_build_object(
    'id', f.field_key, 'label', f.label, 'type', f.field_type, 'hint', f.description,
    'required', f.is_required, 'placeholder', f.placeholder, 'defaultValue', f.default_value,
    'min', f.minimum, 'max', f.maximum, 'validation', f.validation, 'visibility', f.visibility,
    'options', coalesce((
      select jsonb_agg(jsonb_build_object('value',o.value,'label',o.label) order by o.sort_order,o.id)
      from public.customisation_field_options o where o.field_id=f.id and o.is_active
    ),'[]')
  ))
$$;

create function public.customisation_configuration(product uuid default null)
returns jsonb language sql stable security definer set search_path = ''
as $$
  select jsonb_build_object(
    'enabled',coalesce(s.is_active,false),'maxQuantity',s.max_quantity,'maxAttachments',s.max_attachments,
    'productCategory', (select slug from public.customisation_categories where id=public.customisation_category_for_product(product)),
    'categories',coalesce((
      select jsonb_agg(jsonb_build_object(
        'id', c.slug, 'label', c.label,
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
      ) f on true
      where c.is_active and s.is_active
    ),'[]')
  ) from public.customisation_settings s where s.key='studio'
$$;

create function public.customisation_catalogue_options(category text, page_number integer default 1)
returns jsonb language sql stable security definer set search_path = ''
as $$
  with category_rule as (
    select c.id,c.catalogue_category_id from public.customisation_categories c
    join public.customisation_settings s on s.key='studio' and s.is_active
    where c.slug=category and c.is_active
  ), matching as (
    select p.id,p.slug,p.name,case when pc.parent_id is not null then pc.name end as subcategory
    from category_rule c
    join public.products p on p.status='published'
    join public.categories pc on pc.id=p.category_id
    left join public.product_customisation_settings s on s.product_id=p.id
    where (s.category_id=c.id or c.catalogue_category_id in (pc.id,pc.parent_id))
      and public.customisation_category_for_product(p.id)=c.id
  )
  select jsonb_build_object('total',(select count(*) from matching),'items',coalesce((
    select jsonb_agg(to_jsonb(m) order by m.name,m.id)
    from (select * from matching order by name,id offset (least(greatest(page_number,1),10000)-1)*24 limit 24) m
  ),'[]'))
$$;

create function public.customisation_save_draft(target uuid, payload jsonb)
returns public.customisation_requests language plpgsql security definer set search_path = ''
as $$
declare result public.customisation_requests;
begin
  if auth.uid() is null then raise exception 'Sign in to save your request' using errcode='42501'; end if;
  insert into public.customisation_requests(id,customer_id,draft)
    values(target,auth.uid(),payload)
    on conflict(id) do update set draft=excluded.draft,draft_revision=gen_random_uuid()
    where customisation_requests.customer_id=auth.uid() and customisation_requests.status='draft'
    returning * into result;
  if not found then
    select * into result from public.customisation_requests r where r.id=target and r.customer_id=auth.uid()
      and r.submitted_at is not null;
    if not found then raise exception 'This draft cannot be edited' using errcode='42501'; end if;
  end if;
  return result;
end
$$;

create function public.customisation_reserve_attachment(target uuid, attachment uuid, field text, filename text, mime text, bytes integer)
returns public.customisation_attachments language plpgsql security definer set search_path = ''
as $$
declare result public.customisation_attachments; limit_files integer;
begin
  perform from public.customisation_requests where id=target and customer_id=auth.uid() and status='draft' for update;
  if not found then raise exception 'This draft cannot accept attachments' using errcode='42501'; end if;
  select * into result from public.customisation_attachments a where a.id=attachment and a.request_id=target;
  if found and not result.cleanup_pending then
    if row(result.field_key,result.filename,result.mime_type,result.byte_size) is distinct from row(field,filename,mime,bytes) then
      raise exception 'Attachment metadata has changed. Remove the attachment and add it again.' using errcode='22023';
    end if;
    return result;
  end if;
  select max_attachments into limit_files from public.customisation_settings where key='studio' and is_active;
  if limit_files is null or (select count(*) from public.customisation_attachments where request_id=target) >= limit_files then
    raise exception 'This draft has reached the attachment limit' using errcode='22023';
  end if;
  insert into public.customisation_attachments(id,request_id,field_key,object_path,filename,mime_type,byte_size,sort_order)
  values(attachment,target,field,auth.uid()||'/'||target||'/'||attachment,filename,mime,bytes,
    coalesce((select max(sort_order)+1 from public.customisation_attachments where request_id=target),0))
  returning * into result;
  update public.customisation_requests set updated_at=now() where id=target;
  return result;
end
$$;

create function public.customisation_remove_attachment(target uuid, attachment uuid)
returns void language plpgsql security definer set search_path = ''
as $$
begin
  perform from public.customisation_requests where id=target and customer_id=auth.uid() and status='draft' for update;
  if not found then raise exception 'This draft cannot be edited' using errcode='42501'; end if;
  delete from public.customisation_attachments a where a.id=attachment and a.request_id=target
    and not exists (select from storage.objects o where o.bucket_id='customisation-references' and o.name=a.object_path);
  if not found and exists(select from public.customisation_attachments a where a.id=attachment and a.request_id=target) then
    raise exception 'Remove the uploaded file first';
  end if;
end
$$;

create function public.customisation_storage_allowed(path text, writing boolean)
returns boolean language plpgsql volatile security definer set search_path = ''
as $$
begin
  if writing then
    -- Serialize changes to Storage objects with submission, cancellation and cleanup.
    perform from public.customisation_attachments a join public.customisation_requests r on r.id=a.request_id
    where a.object_path=path and not a.cleanup_pending and r.customer_id=auth.uid() and r.status='draft'
    for share of r;
    return found;
  end if;
  return exists (
    select from public.customisation_attachments a join public.customisation_requests r on r.id=a.request_id
    where a.object_path=path and not a.cleanup_pending and r.customer_id=auth.uid()
  );
end
$$;

do $$
begin
  if exists (select from storage.buckets b where b.id='customisation-references'
    and (b.public or coalesce(to_jsonb(b)->>'versioning_status','DISABLED')<>'DISABLED')) then
    raise exception 'Custom Studio requires a private, unversioned customisation-references bucket';
  end if;
end
$$;

insert into storage.buckets(id,name,public,file_size_limit,allowed_mime_types)
values('customisation-references','customisation-references',false,10485760,
  array['image/jpeg','image/png','image/webp','application/pdf'])
on conflict(id) do update set public=false,file_size_limit=excluded.file_size_limit,allowed_mime_types=excluded.allowed_mime_types;

create policy studio_storage_read on storage.objects for select to authenticated
  using (bucket_id='customisation-references' and (public.customisation_storage_allowed(name,false) or (select public.customisation_admin())));
create policy studio_storage_insert on storage.objects for insert to authenticated
  with check (bucket_id='customisation-references' and public.customisation_storage_allowed(name,true));
create policy studio_storage_delete on storage.objects for delete to authenticated
  using (bucket_id='customisation-references' and public.customisation_storage_allowed(name,true));
-- Restrictive policies also cover grants from unrelated modules.
create policy studio_storage_read_scope on storage.objects as restrictive for select to anon,authenticated
  using (bucket_id<>'customisation-references' or
    ((select auth.uid()) is not null and (public.customisation_storage_allowed(name,false) or (select public.customisation_admin()))));
create policy studio_storage_insert_scope on storage.objects as restrictive for insert to anon,authenticated
  with check (bucket_id<>'customisation-references' or public.customisation_storage_allowed(name,true));
create policy studio_storage_delete_scope on storage.objects as restrictive for delete to anon,authenticated
  using (bucket_id<>'customisation-references' or public.customisation_storage_allowed(name,true));
create policy studio_storage_immutable on storage.objects as restrictive for update to anon,authenticated
  using (bucket_id<>'customisation-references') with check (bucket_id<>'customisation-references');

create function public.customisation_value_valid(f public.customisation_fields, answer jsonb)
returns boolean language plpgsql stable security definer set search_path = ''
as $$
declare kind text := jsonb_typeof(answer); input text := answer #>> '{}'; number_value numeric;
begin
  if f.field_type='checkbox' then return kind='boolean' and (not f.is_required or answer='true'); end if;
  if f.field_type='multiselect' then
    return kind='array' and jsonb_array_length(answer) <= coalesce((f.validation->>'maxSelections')::integer,50)
      and not exists (
        select from jsonb_array_elements(answer) v
        where jsonb_typeof(v)<>'string' or not exists (
          select from public.customisation_field_options o where o.field_id=f.id and o.is_active and o.value=v #>> '{}'
        )
      ) and jsonb_array_length(answer)=(select count(distinct v) from jsonb_array_elements(answer) v);
  end if;
  if kind not in ('string','number') then return false; end if;
  if f.field_type in ('number','measurement') then
    if length(input)>24 or input !~ '^-?[0-9]+(\.[0-9]+)?$' then return false; end if;
    number_value := input::numeric;
    return (f.minimum is null or number_value>=f.minimum)
      and (f.maximum is null or number_value<=f.maximum)
      and (f.field_type<>'measurement' or number_value>=0.01);
  end if;
  if kind<>'string' then return false; end if;
  case f.field_type
    when 'select', 'radio' then return exists (
      select from public.customisation_field_options o where o.field_id=f.id and o.is_active and o.value=input);
    when 'colour' then return input ~ '^#[0-9A-Fa-f]{6}$';
    when 'date' then return input ~ '^[0-9]{4}-[0-9]{2}-[0-9]{2}$' and to_char(input::date,'YYYY-MM-DD')=input;
    else return length(btrim(input)) between coalesce((f.validation->>'minLength')::integer,0)
      and least(coalesce((f.validation->>'maxLength')::integer,2000),4000)
      and (not f.validation ? 'pattern' or input ~ (f.validation->>'pattern'));
  end case;
exception when data_exception then return false;
end
$$;

create function public.customisation_submit(target uuid, revision uuid)
returns public.customisation_requests language plpgsql security definer set search_path = ''
as $$
declare
  r public.customisation_requests; c public.customisation_categories; s public.customisation_settings;
  p public.products; f public.customisation_fields; d jsonb; answer jsonb; values_by_section jsonb;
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
  if pieces not between 1 and s.max_quantity then raise exception 'Quantity exceeds the allowed range' using errcode='22023'; end if;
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

create function public.customisation_update_status(target uuid, next_status text)
returns void language plpgsql security definer set search_path = ''
as $$
declare r public.customisation_requests;
begin
  select * into r from public.customisation_requests where id=target for update;
  if not found or not coalesce(r.customer_id=auth.uid() or public.customisation_admin(),false) then
    raise exception 'Request not found' using errcode='42501';
  end if;
  if r.status=next_status then return; end if;
  if (next_status='cancelled' and r.status in ('draft','submitted'))
    or (public.customisation_admin() and (
      (r.status='submitted' and next_status='under_review')
      or (r.status='under_review' and next_status in ('cancelled','closed'))
    )) then
    update public.customisation_requests set status=next_status,
      draft=case when next_status='cancelled' then '{}'::jsonb else draft end where id=target;
  else raise exception 'This request status cannot be changed' using errcode='22023';
  end if;
end
$$;

create function public.customisation_claim_cleanup(batch_size integer default 100)
returns table(id uuid,object_path text) language plpgsql security definer set search_path = ''
as $$
declare request_key uuid; remaining integer := least(greatest(batch_size,1),100); processed integer;
begin
  for request_key in
    select r.id from public.customisation_requests r cross join public.customisation_settings s
    where s.key='studio' and r.submitted_at is null
      and (r.status='cancelled' or (r.status='draft' and r.updated_at<now()-make_interval(days=>s.abandon_after_days)))
      and exists (select from public.customisation_attachments a where a.request_id=r.id)
    order by r.updated_at,r.id limit remaining for update of r skip locked
  loop
    return query update public.customisation_attachments a set cleanup_pending=true
      where a.id in (select f.id from public.customisation_attachments f where f.request_id=request_key
        order by f.created_at,f.id limit remaining)
      returning a.id,a.object_path;
    get diagnostics processed = row_count;
    remaining := remaining-processed;
    exit when remaining<=0;
  end loop;
end
$$;

create function public.customisation_finish_cleanup(attachment uuid)
returns void language sql security definer set search_path = ''
as $$
  delete from public.customisation_attachments a where a.id=attachment and a.cleanup_pending
    and not exists(select from storage.objects o where o.bucket_id='customisation-references' and o.name=a.object_path)
$$;

revoke all on function public.customisation_audit(), public.customisation_record_status(),
  public.customisation_storage_allowed(text,boolean), public.customisation_category_for_product(uuid),
  public.customisation_field_definition(public.customisation_fields), public.customisation_configuration(uuid),
  public.customisation_catalogue_options(text,integer),
  public.customisation_save_draft(uuid,jsonb), public.customisation_reserve_attachment(uuid,uuid,text,text,text,integer),
  public.customisation_remove_attachment(uuid,uuid), public.customisation_value_valid(public.customisation_fields,jsonb),
  public.customisation_submit(uuid,uuid), public.customisation_update_status(uuid,text),
  public.customisation_claim_cleanup(integer), public.customisation_finish_cleanup(uuid)
from public,anon,authenticated;
grant execute on function public.customisation_configuration(uuid),public.customisation_catalogue_options(text,integer),
  public.customisation_storage_allowed(text,boolean) to anon,authenticated;
grant execute on function public.customisation_save_draft(uuid,jsonb),public.customisation_reserve_attachment(uuid,uuid,text,text,text,integer),
  public.customisation_remove_attachment(uuid,uuid),public.customisation_submit(uuid,uuid),public.customisation_update_status(uuid,text) to authenticated;
grant execute on function public.customisation_claim_cleanup(integer),public.customisation_finish_cleanup(uuid) to service_role;

-- Import the original Studio fields as editable database configuration.
do $seed$
declare configuration jsonb := $json$[
  {"id": "sarees", "label": "Sarees", "subcategories": ["Silk sarees", "Cotton sarees", "Embroidered sarees", "Pre-stitched sarees"], "catalogue": {"slug": "sarees", "label": "Sarees"},
    "fields": [
      {"id": "sareeType", "label": "Saree type", "type": "select", "options": ["Traditional drape", "Pre-stitched", "Half saree", "Other"]},
      {"id": "fabric", "label": "Fabric", "type": "select", "options": ["Silk", "Cotton", "Linen", "Georgette", "Chiffon", "Velvet", "Other"]},
      {"id": "primaryColour", "label": "Primary colour", "type": "colour"},
      {"id": "secondaryColour", "label": "Secondary colour", "type": "colour"},
      {"id": "borderDesign", "label": "Border design", "type": "text"},
      {"id": "borderWidth", "label": "Border width (cm)", "type": "measurement"},
      {"id": "pallu", "label": "Pallu design", "type": "text"},
      {"id": "zariType", "label": "Zari type", "type": "select", "options": ["Gold tone", "Silver tone", "Antique tone", "No zari", "Other"]},
      {"id": "embroidery", "label": "Embroidery", "type": "multiselect", "options": ["Hand embroidery", "Machine embroidery", "Beadwork", "Mirror work"]},
      {"id": "motifs", "label": "Motifs and patterns", "type": "text"},
      {"id": "sareeLength", "label": "Saree length (m)", "type": "measurement"},
      {"id": "blousePiece", "label": "Blouse piece requirement", "type": "radio", "options": ["Include a blouse piece", "Saree only"]}
    ]
  },
  {"id": "blouses", "label": "Blouses", "subcategories": ["Saree blouse", "Occasion blouse", "Everyday blouse"], "catalogue": {"slug": "blouses", "label": "Blouses"},
    "fields": [
      {"id": "apparelType", "label": "Apparel type", "type": "text"},
      {"id": "fabric", "label": "Fabric", "type": "select", "options": ["Silk", "Cotton", "Linen", "Georgette", "Chiffon", "Velvet", "Other"]},
      {"id": "colour", "label": "Colour", "type": "colour"},
      {"id": "size", "label": "Size", "type": "select", "options": ["XS", "S", "M", "L", "XL", "XXL", "3XL", "Other", "Custom"]},
      {"id": "fit", "label": "Fit", "type": "select", "options": ["Fitted", "Regular", "Relaxed", "Oversized"]},
      {"id": "neck", "label": "Neck design", "type": "text"},
      {"id": "sleeve", "label": "Sleeve design", "type": "text"},
      {"id": "length", "label": "Garment length preference", "type": "text", "hint": "For example, cropped, ankle length or floor length."},
      {"id": "pattern", "label": "Pattern", "type": "text"},
      {"id": "printing", "label": "Printing", "type": "text"},
      {"id": "embroidery", "label": "Embroidery", "type": "multiselect", "options": ["Hand embroidery", "Machine embroidery", "Beadwork", "Mirror work"]},
      {"id": "stitching", "label": "Stitching preferences", "type": "textarea"}
    ],
    "measurements": [
      {"id": "bust", "label": "Chest / bust", "type": "measurement"},
      {"id": "waist", "label": "Waist", "type": "measurement"},
      {"id": "hip", "label": "Hip", "type": "measurement"},
      {"id": "shoulder", "label": "Shoulder", "type": "measurement"},
      {"id": "sleeveLength", "label": "Sleeve length", "type": "measurement"},
      {"id": "garmentLength", "label": "Garment length", "type": "measurement"}
    ]
  },
  {"id": "apparel", "label": "Apparel", "subcategories": ["Tops", "Trousers", "Dresses", "Co-ords", "Other"],
    "fields": [
      {"id": "apparelType", "label": "Apparel type", "type": "text"},
      {"id": "fabric", "label": "Fabric", "type": "select", "options": ["Silk", "Cotton", "Linen", "Georgette", "Chiffon", "Velvet", "Other"]},
      {"id": "colour", "label": "Colour", "type": "colour"},
      {"id": "size", "label": "Size", "type": "select", "options": ["XS", "S", "M", "L", "XL", "XXL", "3XL", "Other", "Custom"]},
      {"id": "fit", "label": "Fit", "type": "select", "options": ["Fitted", "Regular", "Relaxed", "Oversized"]},
      {"id": "neck", "label": "Neck design", "type": "text"},
      {"id": "sleeve", "label": "Sleeve design", "type": "text"},
      {"id": "length", "label": "Garment length preference", "type": "text", "hint": "For example, cropped, ankle length or floor length."},
      {"id": "pattern", "label": "Pattern", "type": "text"},
      {"id": "printing", "label": "Printing", "type": "text"},
      {"id": "embroidery", "label": "Embroidery", "type": "multiselect", "options": ["Hand embroidery", "Machine embroidery", "Beadwork", "Mirror work"]},
      {"id": "stitching", "label": "Stitching preferences", "type": "textarea"}
    ],
    "measurements": [
      {"id": "bust", "label": "Chest / bust", "type": "measurement"},
      {"id": "waist", "label": "Waist", "type": "measurement"},
      {"id": "hip", "label": "Hip", "type": "measurement"},
      {"id": "shoulder", "label": "Shoulder", "type": "measurement"},
      {"id": "sleeveLength", "label": "Sleeve length", "type": "measurement"},
      {"id": "garmentLength", "label": "Garment length", "type": "measurement"}
    ]
  },
  {"id": "kurtis", "label": "Kurtis", "subcategories": ["Straight-cut", "A-line", "Anarkali"],
    "fields": [
      {"id": "apparelType", "label": "Apparel type", "type": "text"},
      {"id": "fabric", "label": "Fabric", "type": "select", "options": ["Silk", "Cotton", "Linen", "Georgette", "Chiffon", "Velvet", "Other"]},
      {"id": "colour", "label": "Colour", "type": "colour"},
      {"id": "size", "label": "Size", "type": "select", "options": ["XS", "S", "M", "L", "XL", "XXL", "3XL", "Other", "Custom"]},
      {"id": "fit", "label": "Fit", "type": "select", "options": ["Fitted", "Regular", "Relaxed", "Oversized"]},
      {"id": "neck", "label": "Neck design", "type": "text"},
      {"id": "sleeve", "label": "Sleeve design", "type": "text"},
      {"id": "length", "label": "Garment length preference", "type": "text", "hint": "For example, cropped, ankle length or floor length."},
      {"id": "pattern", "label": "Pattern", "type": "text"},
      {"id": "printing", "label": "Printing", "type": "text"},
      {"id": "embroidery", "label": "Embroidery", "type": "multiselect", "options": ["Hand embroidery", "Machine embroidery", "Beadwork", "Mirror work"]},
      {"id": "stitching", "label": "Stitching preferences", "type": "textarea"}
    ],
    "measurements": [
      {"id": "bust", "label": "Chest / bust", "type": "measurement"},
      {"id": "waist", "label": "Waist", "type": "measurement"},
      {"id": "hip", "label": "Hip", "type": "measurement"},
      {"id": "shoulder", "label": "Shoulder", "type": "measurement"},
      {"id": "sleeveLength", "label": "Sleeve length", "type": "measurement"},
      {"id": "garmentLength", "label": "Garment length", "type": "measurement"}
    ]
  },
  {"id": "lehengas", "label": "Lehengas", "subcategories": ["Bridal", "Festive", "Lehenga set"],
    "fields": [
      {"id": "apparelType", "label": "Apparel type", "type": "text"},
      {"id": "fabric", "label": "Fabric", "type": "select", "options": ["Silk", "Cotton", "Linen", "Georgette", "Chiffon", "Velvet", "Other"]},
      {"id": "colour", "label": "Colour", "type": "colour"},
      {"id": "size", "label": "Size", "type": "select", "options": ["XS", "S", "M", "L", "XL", "XXL", "3XL", "Other", "Custom"]},
      {"id": "fit", "label": "Fit", "type": "select", "options": ["Fitted", "Regular", "Relaxed", "Oversized"]},
      {"id": "neck", "label": "Neck design", "type": "text"},
      {"id": "sleeve", "label": "Sleeve design", "type": "text"},
      {"id": "length", "label": "Garment length preference", "type": "text", "hint": "For example, cropped, ankle length or floor length."},
      {"id": "pattern", "label": "Pattern", "type": "text"},
      {"id": "printing", "label": "Printing", "type": "text"},
      {"id": "embroidery", "label": "Embroidery", "type": "multiselect", "options": ["Hand embroidery", "Machine embroidery", "Beadwork", "Mirror work"]},
      {"id": "stitching", "label": "Stitching preferences", "type": "textarea"}
    ],
    "measurements": [
      {"id": "bust", "label": "Chest / bust", "type": "measurement"},
      {"id": "waist", "label": "Waist", "type": "measurement"},
      {"id": "hip", "label": "Hip", "type": "measurement"},
      {"id": "shoulder", "label": "Shoulder", "type": "measurement"},
      {"id": "sleeveLength", "label": "Sleeve length", "type": "measurement"},
      {"id": "garmentLength", "label": "Garment length", "type": "measurement"}
    ]
  },
  {"id": "dresses", "label": "Dresses", "subcategories": ["Casual", "Occasion", "Gown"],
    "fields": [
      {"id": "apparelType", "label": "Apparel type", "type": "text"},
      {"id": "fabric", "label": "Fabric", "type": "select", "options": ["Silk", "Cotton", "Linen", "Georgette", "Chiffon", "Velvet", "Other"]},
      {"id": "colour", "label": "Colour", "type": "colour"},
      {"id": "size", "label": "Size", "type": "select", "options": ["XS", "S", "M", "L", "XL", "XXL", "3XL", "Other", "Custom"]},
      {"id": "fit", "label": "Fit", "type": "select", "options": ["Fitted", "Regular", "Relaxed", "Oversized"]},
      {"id": "neck", "label": "Neck design", "type": "text"},
      {"id": "sleeve", "label": "Sleeve design", "type": "text"},
      {"id": "length", "label": "Garment length preference", "type": "text", "hint": "For example, cropped, ankle length or floor length."},
      {"id": "pattern", "label": "Pattern", "type": "text"},
      {"id": "printing", "label": "Printing", "type": "text"},
      {"id": "embroidery", "label": "Embroidery", "type": "multiselect", "options": ["Hand embroidery", "Machine embroidery", "Beadwork", "Mirror work"]},
      {"id": "stitching", "label": "Stitching preferences", "type": "textarea"}
    ],
    "measurements": [
      {"id": "bust", "label": "Chest / bust", "type": "measurement"},
      {"id": "waist", "label": "Waist", "type": "measurement"},
      {"id": "hip", "label": "Hip", "type": "measurement"},
      {"id": "shoulder", "label": "Shoulder", "type": "measurement"},
      {"id": "sleeveLength", "label": "Sleeve length", "type": "measurement"},
      {"id": "garmentLength", "label": "Garment length", "type": "measurement"}
    ]
  },
  {"id": "womens-apparel", "label": "Women’s apparel", "subcategories": ["Tops", "Trousers", "Co-ords", "Outerwear"],
    "fields": [
      {"id": "apparelType", "label": "Apparel type", "type": "text"},
      {"id": "fabric", "label": "Fabric", "type": "select", "options": ["Silk", "Cotton", "Linen", "Georgette", "Chiffon", "Velvet", "Other"]},
      {"id": "colour", "label": "Colour", "type": "colour"},
      {"id": "size", "label": "Size", "type": "select", "options": ["XS", "S", "M", "L", "XL", "XXL", "3XL", "Other", "Custom"]},
      {"id": "fit", "label": "Fit", "type": "select", "options": ["Fitted", "Regular", "Relaxed", "Oversized"]},
      {"id": "neck", "label": "Neck design", "type": "text"},
      {"id": "sleeve", "label": "Sleeve design", "type": "text"},
      {"id": "length", "label": "Garment length preference", "type": "text", "hint": "For example, cropped, ankle length or floor length."},
      {"id": "pattern", "label": "Pattern", "type": "text"},
      {"id": "printing", "label": "Printing", "type": "text"},
      {"id": "embroidery", "label": "Embroidery", "type": "multiselect", "options": ["Hand embroidery", "Machine embroidery", "Beadwork", "Mirror work"]},
      {"id": "stitching", "label": "Stitching preferences", "type": "textarea"}
    ],
    "measurements": [
      {"id": "bust", "label": "Chest / bust", "type": "measurement"},
      {"id": "waist", "label": "Waist", "type": "measurement"},
      {"id": "hip", "label": "Hip", "type": "measurement"},
      {"id": "shoulder", "label": "Shoulder", "type": "measurement"},
      {"id": "sleeveLength", "label": "Sleeve length", "type": "measurement"},
      {"id": "garmentLength", "label": "Garment length", "type": "measurement"}
    ]
  },
  {"id": "mens-apparel", "label": "Men’s apparel", "subcategories": ["Kurtas", "Shirts", "Trousers", "Occasion wear"],
    "fields": [
      {"id": "apparelType", "label": "Apparel type", "type": "text"},
      {"id": "fabric", "label": "Fabric", "type": "select", "options": ["Silk", "Cotton", "Linen", "Georgette", "Chiffon", "Velvet", "Other"]},
      {"id": "colour", "label": "Colour", "type": "colour"},
      {"id": "size", "label": "Size", "type": "select", "options": ["XS", "S", "M", "L", "XL", "XXL", "3XL", "Other", "Custom"]},
      {"id": "fit", "label": "Fit", "type": "select", "options": ["Fitted", "Regular", "Relaxed", "Oversized"]},
      {"id": "neck", "label": "Neck design", "type": "text"},
      {"id": "sleeve", "label": "Sleeve design", "type": "text"},
      {"id": "length", "label": "Garment length preference", "type": "text", "hint": "For example, cropped, ankle length or floor length."},
      {"id": "pattern", "label": "Pattern", "type": "text"},
      {"id": "printing", "label": "Printing", "type": "text"},
      {"id": "embroidery", "label": "Embroidery", "type": "multiselect", "options": ["Hand embroidery", "Machine embroidery", "Beadwork", "Mirror work"]},
      {"id": "stitching", "label": "Stitching preferences", "type": "textarea"}
    ],
    "measurements": [
      {"id": "bust", "label": "Chest / bust", "type": "measurement"},
      {"id": "waist", "label": "Waist", "type": "measurement"},
      {"id": "hip", "label": "Hip", "type": "measurement"},
      {"id": "shoulder", "label": "Shoulder", "type": "measurement"},
      {"id": "sleeveLength", "label": "Sleeve length", "type": "measurement"},
      {"id": "garmentLength", "label": "Garment length", "type": "measurement"}
    ]
  },
  {"id": "kids-apparel", "label": "Kids’ apparel", "subcategories": ["Everyday wear", "Festive wear", "Sets"],
    "fields": [
      {"id": "apparelType", "label": "Apparel type", "type": "text"},
      {"id": "fabric", "label": "Fabric", "type": "select", "options": ["Silk", "Cotton", "Linen", "Georgette", "Chiffon", "Velvet", "Other"]},
      {"id": "colour", "label": "Colour", "type": "colour"},
      {"id": "size", "label": "Size", "type": "select", "options": ["XS", "S", "M", "L", "XL", "XXL", "3XL", "Other", "Custom"]},
      {"id": "fit", "label": "Fit", "type": "select", "options": ["Fitted", "Regular", "Relaxed", "Oversized"]},
      {"id": "neck", "label": "Neck design", "type": "text"},
      {"id": "sleeve", "label": "Sleeve design", "type": "text"},
      {"id": "length", "label": "Garment length preference", "type": "text", "hint": "For example, cropped, ankle length or floor length."},
      {"id": "pattern", "label": "Pattern", "type": "text"},
      {"id": "printing", "label": "Printing", "type": "text"},
      {"id": "embroidery", "label": "Embroidery", "type": "multiselect", "options": ["Hand embroidery", "Machine embroidery", "Beadwork", "Mirror work"]},
      {"id": "stitching", "label": "Stitching preferences", "type": "textarea"}
    ],
    "measurements": [
      {"id": "bust", "label": "Chest / bust", "type": "measurement"},
      {"id": "waist", "label": "Waist", "type": "measurement"},
      {"id": "hip", "label": "Hip", "type": "measurement"},
      {"id": "shoulder", "label": "Shoulder", "type": "measurement"},
      {"id": "sleeveLength", "label": "Sleeve length", "type": "measurement"},
      {"id": "garmentLength", "label": "Garment length", "type": "measurement"}
    ]
  },
  {"id": "jewellery", "label": "Jewellery", "subcategories": ["Earrings", "Necklaces", "Rings", "Bangles"], "catalogue": {"slug": "jewellery", "label": "Jewellery"},
    "fields": [
      {"id": "material", "label": "Material", "type": "text"},
      {"id": "colour", "label": "Colour", "type": "colour"},
      {"id": "size", "label": "Size", "type": "text"},
      {"id": "finish", "label": "Finish", "type": "text"},
      {"id": "design", "label": "Design preference", "type": "textarea"},
      {"id": "stones", "label": "Stone requirements", "type": "text"},
      {"id": "engraving", "label": "Engraving", "type": "text"},
      {"id": "designNotes", "label": "Additional instructions", "type": "textarea"}
    ]
  },
  {"id": "accessories", "label": "Accessories", "subcategories": ["Belts", "Scarves", "Hair accessories"], "catalogue": {"slug": "accessories", "label": "Accessories"},
    "fields": [
      {"id": "material", "label": "Material", "type": "text"},
      {"id": "colour", "label": "Colour", "type": "colour"},
      {"id": "size", "label": "Size", "type": "text"},
      {"id": "finish", "label": "Finish", "type": "text"},
      {"id": "design", "label": "Design preference", "type": "textarea"},
      {"id": "stones", "label": "Stone requirements", "type": "text"},
      {"id": "engraving", "label": "Engraving", "type": "text"},
      {"id": "designNotes", "label": "Additional instructions", "type": "textarea"}
    ]
  },
  {"id": "handbags", "label": "Handbags", "subcategories": ["Clutches", "Totes", "Crossbody bags"],
    "fields": [
      {"id": "material", "label": "Material", "type": "text"},
      {"id": "colour", "label": "Colour", "type": "colour"},
      {"id": "size", "label": "Size", "type": "text"},
      {"id": "finish", "label": "Finish", "type": "text"},
      {"id": "design", "label": "Design preference", "type": "textarea"},
      {"id": "stones", "label": "Stone requirements", "type": "text"},
      {"id": "engraving", "label": "Engraving", "type": "text"},
      {"id": "designNotes", "label": "Additional instructions", "type": "textarea"}
    ]
  },
  {"id": "footwear", "label": "Footwear", "subcategories": ["Flats", "Sandals", "Heels", "Juttis"],
    "fields": [
      {"id": "material", "label": "Material", "type": "text"},
      {"id": "colour", "label": "Colour", "type": "colour"},
      {"id": "size", "label": "Size", "type": "text"},
      {"id": "finish", "label": "Finish", "type": "text"},
      {"id": "design", "label": "Design preference", "type": "textarea"},
      {"id": "stones", "label": "Stone requirements", "type": "text"},
      {"id": "engraving", "label": "Engraving", "type": "text"},
      {"id": "designNotes", "label": "Additional instructions", "type": "textarea"}
    ]
  },
  {"id": "watches", "label": "Watches", "subcategories": ["Dress watches", "Everyday watches", "Watch straps"],
    "fields": [
      {"id": "material", "label": "Material", "type": "text"},
      {"id": "colour", "label": "Colour", "type": "colour"},
      {"id": "size", "label": "Size", "type": "text"},
      {"id": "finish", "label": "Finish", "type": "text"},
      {"id": "design", "label": "Design preference", "type": "textarea"},
      {"id": "stones", "label": "Stone requirements", "type": "text"},
      {"id": "engraving", "label": "Engraving", "type": "text"},
      {"id": "designNotes", "label": "Additional instructions", "type": "textarea"}
    ]
  },
  {"id": "other", "label": "Other products", "subcategories": ["Saree essentials", "Other"], "catalogue": {"slug": "saree-essentials", "label": "Saree Essentials"},
    "fields": [
      {"id": "material", "label": "Material", "type": "text"},
      {"id": "colour", "label": "Colour", "type": "colour"},
      {"id": "dimensions", "label": "Size or dimensions", "type": "text"},
      {"id": "design", "label": "Design preference", "type": "textarea"}
    ]
  }
]$json$; category jsonb; item jsonb;
  category_key uuid; field_uuid uuid; category_order integer := 0; field_order integer; area text;
begin
  for category in select value from jsonb_array_elements(configuration)
  loop
    insert into public.customisation_categories(slug,label,catalogue_category_id,subcategories,sort_order)
    values(category->>'id',category->>'label',
      (select id from public.categories where slug=category#>>'{catalogue,slug}'),
      array(select jsonb_array_elements_text(category->'subcategories')),category_order)
    returning id into category_key;
    category_order := category_order+1;
    foreach area in array array['fields','measurements']
    loop
      field_order := 0;
      for item in select value from jsonb_array_elements(coalesce(category->area,'[]'))
      loop
        insert into public.customisation_fields(category_id,field_key,section,label,field_type,description,minimum,sort_order)
        values(category_key,item->>'id',case area when 'fields' then 'design' else area end,
          item->>'label',item->>'type',item->>'hint',case when item->>'type'='measurement' then 0.01 end,field_order)
        returning id into field_uuid;
        field_order := field_order+1;
        insert into public.customisation_field_options(field_id,value,label,sort_order)
        select field_uuid,entry,entry,ordinality::integer
        from jsonb_array_elements_text(coalesce(item->'options','[]')) with ordinality as options(entry,ordinality);
      end loop;
    end loop;
  end loop;
end
$seed$;

commit;
