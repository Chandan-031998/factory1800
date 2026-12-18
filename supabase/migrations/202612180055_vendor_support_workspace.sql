begin;

create sequence public.vendor_support_reference_seq;
alter table public.vendor_support_tickets
  add column reference text not null unique default ('VST-'||nextval('public.vendor_support_reference_seq')),
  add column revision integer not null default 0,
  add column origin text not null default 'legacy' check (origin in ('legacy','admin','vendor')),
  add column related_kind text,
  add column related_id uuid,
  add column admin_inbox_revision integer not null default 0,
  add column vendor_inbox_revision integer not null default 0,
  add constraint vendor_support_related_pair check ((related_kind is null)=(related_id is null));
alter table public.vendor_support_messages
  add column author_role text not null default 'legacy' check (author_role in ('legacy','admin','vendor'));

create function public.vendor_support_categories() returns jsonb
language sql immutable set search_path='' as $$
  select jsonb_build_object('account_verification','Account and onboarding','document_verification','Document verification',
    'category_approval','Category approval','product_approval','Product submission','product_images','Product images',
    'product_assignment','Product assignment','inventory','Inventory','order_issue','Orders and fulfilment',
    'quotations','Commercial quotations','custom_studio','Custom Studio','shipping_issue','Shipping and pickup',
    'return_issue','Returns and refunds','supplier_invoices','Supplier invoices','payment_issue','Payments',
    'settlement_issue','Settlements','technical_support','Technical issue','general_enquiry','General enquiry')
$$;

do $$
declare name text;
begin
  for name in select c.conname from pg_constraint c join pg_attribute a
    on a.attrelid=c.conrelid and c.conkey=array[a.attnum]
    where c.conrelid='public.vendor_support_tickets'::regclass and c.contype='c' and a.attname in ('category','status')
  loop
    execute format('alter table public.vendor_support_tickets drop constraint %I',name);
  end loop;
end
$$;
alter table public.vendor_support_tickets
  -- Existing categories remain readable on installations with extended historical taxonomies.
  add constraint vendor_support_category_v7 check (origin='legacy' or public.vendor_support_categories() ? category) not valid,
  add constraint vendor_support_status_v7 check (status in ('open','in_progress','awaiting_vendor','resolved','closed')) not valid;
create index vendor_support_queue on public.vendor_support_tickets(updated_at desc,id);
create index vendor_support_vendor_queue on public.vendor_support_tickets(vendor_id,updated_at desc,id);
create index vendor_support_message_cursor on public.vendor_support_messages(ticket_id,created_at desc,id desc);

create table public.vendor_support_attachments (
  id uuid primary key default gen_random_uuid(),
  ticket_id uuid not null references public.vendor_support_tickets(id) on delete restrict,
  message_id uuid references public.vendor_support_messages(id) on delete restrict,
  object_path text not null unique,
  filename text not null,
  mime_type text not null check(mime_type in ('image/jpeg','image/png','image/webp','application/pdf')),
  size_bytes integer not null check (size_bytes between 1 and 5242880),
  created_at timestamptz not null default clock_timestamp()
);
create index vendor_support_attachment_scope on public.vendor_support_attachments(ticket_id,message_id);
create table public.vendor_support_reads (
  ticket_id uuid not null references public.vendor_support_tickets(id) on delete cascade,
  actor uuid not null references auth.users(id) on delete cascade,
  side text not null check (side in ('admin','vendor')),
  seen_revision integer not null check(seen_revision>=0),
  primary key(ticket_id,actor,side)
);
alter table public.vendor_support_attachments enable row level security;
alter table public.vendor_support_reads enable row level security;
alter table public.vendor_support_tickets enable row level security;
alter table public.vendor_support_messages enable row level security;
revoke all on public.vendor_support_tickets,public.vendor_support_messages,public.vendor_support_attachments,public.vendor_support_reads
  from public,anon,authenticated;
revoke all on sequence public.vendor_support_reference_seq from public,anon,authenticated;

-- All user-originated mutations, including calls through older definer RPCs, go through the scoped command.
create or replace function public.guard_vendor_support_message()
returns trigger language plpgsql set search_path='' as $$
begin
  if current_user in ('authenticated','anon') or (
    auth.uid() is not null and current_setting('app.vendor_support_write',true) is distinct from 'on'
  ) then raise exception 'Use the authorized support command' using errcode='42501'; end if;
  if tg_table_name='vendor_support_messages' and tg_op<>'INSERT' then
    raise exception 'Sent support messages are immutable' using errcode='42501';
  end if;
  if tg_op='DELETE' then return old; end if;
  return new;
end
$$;
create trigger guard_vendor_support_ticket before insert or update or delete on public.vendor_support_tickets
for each row execute function public.guard_vendor_support_message();

-- The new command sends the correct inbox event after the ticket and its attachments are committed together.
drop trigger vendor_event_admin_notice on public.vendor_support_tickets;
revoke all on function public.admin_update_vendor_support(uuid,text,text,text) from public,anon,authenticated;

create function public.vendor_support_can_access(side text,supplier uuid)
returns boolean language sql stable security definer set search_path=''
as $$
  select case when side='admin' then coalesce(public.vendor_admin_authorized(),false) and (
      supplier is null or (not coalesce(public.is_vendor_member(supplier),false) and
        not exists(select from public.vendors v where v.id=supplier and v.created_by_user_id=auth.uid())))
    when side='vendor' then supplier is not null and auth.uid() is not null and coalesce(public.is_vendor_member(supplier),false)
    else false end
$$;

create function public.vendor_support_authorize(side text,supplier uuid)
returns void language plpgsql stable security definer set search_path='' as $$
begin
  if not public.vendor_support_can_access(side,supplier) then raise exception 'Support ticket unavailable' using errcode='42501'; end if;
end
$$;

create function public.vendor_support_related(supplier uuid,kind text,target uuid)
returns boolean language plpgsql stable set search_path='' as $$
begin
  return case kind
    when 'product' then exists(select from public.vendor_products p where p.id=target and p.vendor_id=supplier)
    when 'assignment' then exists(select from public.catalog_vendor_assignments a where a.id=target and a.vendor_id=supplier)
    when 'order' then exists(select from public.vendor_orders o where o.id=target and o.vendor_id=supplier)
    when 'quotation' then exists(select from public.commercial_quotes q where q.id=target and q.vendor_id=supplier and q.latest_version is not null)
    when 'studio' then exists(select from public.customisation_vendor_assignments a where a.request_id=target and a.vendor_id=supplier)
    when 'return' then exists(select from public.vendor_return_cases r where r.id=target and r.vendor_id=supplier)
    when 'invoice' then exists(select from public.supplier_invoices i where i.id=target and i.vendor_id=supplier and i.version>0)
    when 'settlement' then exists(select from public.vendor_settlements s where s.id=target and s.vendor_id=supplier
      and exists(select from public.vendor_transactions t where t.catalog_settlement_id=s.id and t.vendor_id=supplier
        and t.transaction_type='earning' and t.source_reference='catalog:'||t.vendor_order_id))
    when 'category_request' then exists(select from public.vendor_category_requests r where r.id=target and r.vendor_id=supplier and r.state<>'draft')
    else false end;
end
$$;

create function public.vendor_support_config(side text,supplier uuid default null)
returns jsonb language plpgsql stable security definer set search_path='' as $$
begin
  perform public.vendor_support_authorize(side,supplier);
  return jsonb_build_object('categories',public.vendor_support_categories(),'priorities',array['low','normal','high','urgent'],
    'states',array['open','in_progress','awaiting_vendor','resolved','closed'],
    'related_types',jsonb_build_object('product','Product submission','assignment','Catalogue assignment','order','Vendor order',
      'quotation','Commercial quotation','studio','Custom Studio request','return','Return case','invoice','Supplier invoice',
      'settlement','Vendor settlement','category_request','Category request'),
    'attachment_max_count',4,'attachment_max_bytes',5242880,
    'attachment_mime_types',array['image/jpeg','image/png','image/webp','application/pdf']);
end
$$;

insert into storage.buckets(id,name,public,file_size_limit,allowed_mime_types)
values('vendor-support-attachments','vendor-support-attachments',false,5242880,array['image/jpeg','image/png','image/webp','application/pdf']);

create or replace function public.guard_vendor_storage_settings()
returns trigger language plpgsql set search_path = ''
as $$
begin
  if tg_op in ('INSERT','UPDATE') and new.key in ('vendor_document_bucket','vendor_product_media_bucket')
    and new.value #>> '{}' in ('supplier-invoice-originals','catalog-settlement-proofs','vendor-support-attachments') then
    raise exception 'This private bucket is reserved for its dedicated workspace';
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
      where not public and id not in ('customer-avatars','invoices','return-attachments','supplier-invoice-originals','catalog-settlement-proofs','vendor-support-attachments')
    ),'[]')
  );
end
$$;

create function public.vendor_support_upload_allowed(object_name text)
returns boolean language sql stable security definer set search_path='' as $$
  select auth.uid() is not null and object_name ~
    '^[0-9a-f-]{36}/[0-9a-f-]{36}/[0-9a-f-]{36}/[0-9a-f-]{36}\.(jpg|png|webp|pdf)$'
    and split_part(object_name,'/',2)=auth.uid()::text
    and exists(select from public.vendors v where v.id::text=split_part(object_name,'/',1)
      and (public.vendor_support_can_access('admin',v.id) or public.vendor_support_can_access('vendor',v.id)))
$$;
revoke all on function public.vendor_support_upload_allowed(text) from public,anon,authenticated;
grant execute on function public.vendor_support_upload_allowed(text) to authenticated;
create policy vendor_support_upload on storage.objects for insert to authenticated
  with check(bucket_id='vendor-support-attachments' and public.vendor_support_upload_allowed(name));
create policy vendor_support_upload_scope on storage.objects as restrictive for insert to authenticated
  with check(bucket_id<>'vendor-support-attachments' or public.vendor_support_upload_allowed(name));
create policy vendor_support_no_anon_upload on storage.objects as restrictive for insert to anon
  with check(bucket_id<>'vendor-support-attachments');
create policy vendor_support_no_raw_reads on storage.objects as restrictive for select to anon,authenticated
  using(bucket_id<>'vendor-support-attachments');
create policy vendor_support_no_overwrite on storage.objects as restrictive for update to anon,authenticated
  using(bucket_id<>'vendor-support-attachments') with check(bucket_id<>'vendor-support-attachments');
create policy vendor_support_no_delete on storage.objects as restrictive for delete to anon,authenticated
  using(bucket_id<>'vendor-support-attachments');

-- Only the authenticated Edge signer supplies actor and MFA after verifying the access token.
create function public.vendor_support_attachment_location(target uuid,attachment uuid,actor uuid,aal text)
returns jsonb language sql stable security definer set search_path='' as $$
  select jsonb_build_object('path',a.object_path,'filename',a.filename,'mime_type',a.mime_type,'size_bytes',a.size_bytes)
  from public.vendor_support_attachments a join public.vendor_support_tickets t on t.id=a.ticket_id
    join public.vendors v on v.id=t.vendor_id
    join storage.buckets b on b.id='vendor-support-attachments' and not b.public
    join storage.objects o on o.bucket_id=b.id and o.name=a.object_path
  where a.id=attachment and a.ticket_id=target and actor is not null
    and o.metadata->>'mimetype'=a.mime_type and o.metadata->>'size'=a.size_bytes::text
    and (exists(select from public.vendor_users u where u.vendor_id=t.vendor_id and u.user_id=actor)
      or (aal='aal2' and v.created_by_user_id is distinct from actor
        and exists(select from public.user_roles u join public.roles r on r.id=u.role_id where u.user_id=actor and r.code='admin')))
$$;
revoke all on function public.vendor_support_attachment_location(uuid,uuid,uuid,text) from public,anon,authenticated,service_role;
grant execute on function public.vendor_support_attachment_location(uuid,uuid,uuid,text) to service_role;

create function public.vendor_support_bind_attachments(t public.vendor_support_tickets,reply uuid,scope uuid,files jsonb)
returns void language plpgsql set search_path='' as $$
declare f record; metadata jsonb; mime text; bytes integer; ext text;
begin
  if jsonb_typeof(files) is distinct from 'array' or jsonb_array_length(files)>4 then raise exception 'Attach at most four files' using errcode='22023'; end if;
  for f in select * from jsonb_to_recordset(files) as items(path text,filename text) loop
    if not coalesce(public.vendor_support_upload_allowed(f.path),false)
      or split_part(f.path,'/',1) is distinct from t.vendor_id::text
      or split_part(f.path,'/',3) is distinct from scope::text
      or not coalesce(length(btrim(f.filename)) between 1 and 180 and f.filename !~ '[[:cntrl:]/\\]',false) then
      raise exception 'Attachment unavailable for this support command' using errcode='42501';
    end if;
    select o.metadata into metadata from storage.objects o join storage.buckets b on b.id=o.bucket_id and not b.public
      where o.bucket_id='vendor-support-attachments' and o.name=f.path and o.owner_id=auth.uid()::text
        and o.created_at>=now()-interval '24 hours';
    mime:=metadata->>'mimetype';
    bytes:=case when metadata->>'size' ~ '^[0-9]{1,8}$' then (metadata->>'size')::int end;
    ext:=case mime when 'image/jpeg' then 'jpg' when 'image/png' then 'png' when 'image/webp' then 'webp' when 'application/pdf' then 'pdf' end;
    if ext is null or right(f.path,length(ext)+1)<>'.'||ext or not coalesce(bytes between 1 and 5242880,false) then
      raise exception 'Upload a JPEG, PNG, WebP or PDF within 5 MiB before submission' using errcode='22023';
    end if;
    insert into public.vendor_support_attachments(ticket_id,message_id,object_path,filename,mime_type,size_bytes)
      values(t.id,reply,f.path,btrim(f.filename),mime,bytes);
  end loop;
end
$$;

create function public.vendor_support_next_states(state text)
returns text[] language sql immutable set search_path='' as $$
  select case state when 'open' then array['in_progress','awaiting_vendor','resolved']
    when 'in_progress' then array['awaiting_vendor','resolved']
    when 'awaiting_vendor' then array['in_progress','resolved']
    when 'resolved' then array['closed','open']
    when 'closed' then array['open'] else '{}'::text[] end
$$;

create function public.vendor_support_command(target uuid,supplier uuid,side text,operation text,expected_revision integer,
  request_id uuid,body jsonb default '{}')
returns jsonb language plpgsql security definer set search_path='' as $$
declare t public.vendor_support_tickets; input jsonb; result jsonb; subject text; description text; category text; new_priority text;
  next_state text; before_state text; before_priority text; related_kind text; related_id uuid; note text; reply uuid; title text;
begin
  perform public.vendor_support_authorize(side,supplier);
  if supplier is null or jsonb_typeof(body) is distinct from 'object' then raise exception 'Provide a support command' using errcode='22023'; end if;
  input:=jsonb_build_array('vendor_support_v7',target,supplier,side,operation,expected_revision,body);
  result:=public.vendor_verification_replay(request_id,input);
  if result is not null then return result; end if;
  perform set_config('app.vendor_support_write','on',true);
  if target is null then
    if operation is distinct from 'create' or expected_revision is distinct from 0 then
      raise exception 'Create a new support ticket' using errcode='22023';
    end if;
    subject:=nullif(btrim(body->>'subject'),'');
    description:=nullif(btrim(body->>'description'),'');
    category:=body->>'category';
    new_priority:=coalesce(body->>'priority','normal');
    related_kind:=nullif(body->>'related_kind','');
    related_id:=nullif(body->>'related_id','')::uuid;
    if not coalesce(length(subject) between 3 and 160,false) or not coalesce(length(description) between 1 and 4000,false)
      or not coalesce(public.vendor_support_categories() ? category,false) or new_priority not in ('low','normal','high','urgent')
      or (related_kind is null)<>(related_id is null) then raise exception 'Check subject, description, category, priority and related record' using errcode='22023'; end if;
    if related_id is not null and ((side='vendor' and not public.vendor_operational_member(supplier))
      or not public.vendor_support_related(supplier,related_kind,related_id)) then raise exception 'Related record unavailable' using errcode='42501'; end if;
    insert into public.vendor_support_tickets(vendor_id,category,priority,subject,description,origin,revision,related_kind,related_id,
      admin_inbox_revision,vendor_inbox_revision)
    values(supplier,category,new_priority,subject,description,side,1,related_kind,related_id,
      case when side='vendor' then 1 else 0 end,case when side='admin' then 1 else 0 end)
    returning * into t;
    perform public.vendor_support_bind_attachments(t,null,request_id,coalesce(body->'attachments','[]'));
    title:=case side when 'admin' then 'New ticket from Factory1800' else 'New vendor support ticket' end;
  else
    select * into t from public.vendor_support_tickets h where h.id=target and h.vendor_id=supplier for update;
    if not found then raise exception 'Support ticket unavailable' using errcode='42501'; end if;
    if t.revision is distinct from expected_revision then raise exception 'Ticket changed. Refresh before continuing.' using errcode='40001'; end if;
    before_state:=t.status;
    before_priority:=t.priority;
    next_state:=t.status;
    new_priority:=t.priority;
    note:=nullif(btrim(body->>'reason'),'');
    if length(note)>2000 then raise exception 'Use at most 2,000 characters for the reason' using errcode='22023'; end if;
    if operation='reply' then
      if t.status not in ('open','in_progress','awaiting_vendor') then raise exception 'Reopen the ticket before replying' using errcode='22023'; end if;
      description:=nullif(btrim(body->>'body'),'');
      if not coalesce(length(description) between 1 and 4000,false) then raise exception 'Enter a reply of up to 4,000 characters' using errcode='22023'; end if;
      insert into public.vendor_support_messages(ticket_id,author_id,author_role,body,created_at)
        values(t.id,auth.uid(),side,description,clock_timestamp()) returning id into reply;
      perform public.vendor_support_bind_attachments(t,reply,t.id,coalesce(body->'attachments','[]'));
      if side='vendor' and t.status='awaiting_vendor' then next_state:='in_progress'; end if;
      title:='New support reply';
    elsif operation='status' and side='admin' then
      next_state:=body->>'status';
      if not coalesce(next_state=any(public.vendor_support_next_states(t.status)),false)
        or (next_state in ('resolved','closed','open') and note is null) then
        raise exception 'Invalid transition or missing resolution, closure or reopening reason' using errcode='22023'; end if;
      title:=case next_state when 'resolved' then 'Support ticket resolved' when 'closed' then 'Support ticket closed'
        when 'open' then 'Support ticket reopened' when 'awaiting_vendor' then 'Support ticket awaiting your response'
        else 'Support ticket status changed' end;
    elsif operation='reopen' and side='vendor' then
      if t.status<>'resolved' or note is null then raise exception 'Only resolved tickets can be reopened by the Vendor with a reason' using errcode='22023'; end if;
      next_state:='open';
      title:='Vendor reopened support ticket';
    elsif operation='priority' and side='admin' then
      new_priority:=body->>'priority';
      if not coalesce(new_priority in ('low','normal','high','urgent'),false) or t.status='closed' or new_priority=t.priority then
        raise exception 'Choose a different priority on an eligible ticket' using errcode='22023'; end if;
      title:='Support ticket priority changed';
    else raise exception 'Support action unavailable' using errcode='42501';
    end if;
    update public.vendor_support_tickets h set status=next_state,priority=new_priority,
      revision=h.revision+1,updated_at=clock_timestamp(),
      admin_inbox_revision=case when side='vendor' then h.revision+1 else h.admin_inbox_revision end,
      vendor_inbox_revision=case when side='admin' then h.revision+1 else h.vendor_inbox_revision end
    where h.id=target returning * into t;
  end if;
  perform set_config('app.vendor_support_write','off',true);

  insert into public.audit_logs(actor_id,action,table_name,record_id,old_data,new_data)
  values(auth.uid(),'vendor.support_'||operation,'vendor_support_tickets',t.id::text,
    jsonb_build_object('status',before_state,'priority',before_priority),
    jsonb_strip_nulls(jsonb_build_object('vendor_id',supplier,'status',t.status,'priority',t.priority,
      'side',side,'reason',note,'message_id',reply,'revision',t.revision)));
  if side='vendor' then
    insert into public.notifications(user_id,type,title,body,data)
    select distinct ur.user_id,'vendor.support_'||operation,title,t.reference,
      jsonb_build_object('url','/admin/vendors/support/'||t.id,'ticket_id',t.id)
    from public.user_roles ur join public.roles r on r.id=ur.role_id where r.code='admin'
      and not exists(select from public.vendor_users m where m.vendor_id=supplier and m.user_id=ur.user_id)
      and not exists(select from public.vendors v where v.id=supplier and v.created_by_user_id=ur.user_id);
  else
    insert into public.vendor_notifications(vendor_id,title,body,destination)
    values(supplier,title,t.reference,'/support/'||t.id);
  end if;
  result:=jsonb_build_object('id',t.id,'reference',t.reference,'status',t.status,'revision',t.revision,'message_id',reply);
  insert into public.vendor_verification_commands values(auth.uid(),request_id,input,result);
  return result;
end
$$;

create function public.vendor_support_mark_read(target uuid,side text,seen_revision integer)
returns void language plpgsql security definer set search_path='' as $$
declare t public.vendor_support_tickets;
begin
  select * into t from public.vendor_support_tickets where id=target;
  if not found then raise exception 'Support ticket unavailable' using errcode='42501'; end if;
  perform public.vendor_support_authorize(side,t.vendor_id);
  if not coalesce(seen_revision between 0 and t.revision,false) then raise exception 'Invalid read revision' using errcode='22023'; end if;
  insert into public.vendor_support_reads(ticket_id,actor,side,seen_revision) values(t.id,auth.uid(),side,seen_revision)
  on conflict on constraint vendor_support_reads_pkey do update
    set seen_revision=greatest(vendor_support_reads.seen_revision,excluded.seen_revision);
end
$$;

create function public.vendor_support_attachments_for(target uuid,reply uuid)
returns jsonb language sql stable set search_path='' as $$
  select coalesce(jsonb_agg(jsonb_build_object('id',a.id,'filename',a.filename,'mime_type',a.mime_type,'size_bytes',a.size_bytes)
    order by a.created_at,a.id),'[]') from public.vendor_support_attachments a
  where a.ticket_id=target and a.message_id is not distinct from reply
$$;

create function public.vendor_support_detail(target uuid,side text,before_message uuid default null)
returns jsonb language plpgsql stable security definer set search_path='' as $$
declare t public.vendor_support_tickets; cursor_at timestamptz; vendor_name text; related jsonb;
begin
  select * into t from public.vendor_support_tickets h where h.id=target;
  if not found then raise exception 'Support ticket unavailable' using errcode='42501'; end if;
  perform public.vendor_support_authorize(side,t.vendor_id);
  if before_message is not null then
    select m.created_at into cursor_at from public.vendor_support_messages m where m.ticket_id=target and m.id=before_message;
    if not found then raise exception 'Invalid conversation cursor' using errcode='22023'; end if;
  end if;
  select v.store_name into vendor_name from public.vendors v where v.id=t.vendor_id;
  if t.related_id is not null and (side='admin' or public.vendor_operational_member(t.vendor_id))
    and public.vendor_support_related(t.vendor_id,t.related_kind,t.related_id) then
    related:=jsonb_build_object('kind',t.related_kind,'id',t.related_id,
      'product_id',case when t.related_kind='assignment' then
        (select a.product_id from public.catalog_vendor_assignments a where a.id=t.related_id) end);
  end if;
  return (with recent as materialized (
    select m.id,m.body,m.author_role,m.created_at,m.attachment_path is not null as legacy_attachment
    from public.vendor_support_messages m where m.ticket_id=target
      and (before_message is null or (m.created_at,m.id)<(cursor_at,before_message))
    order by m.created_at desc,m.id desc limit 31
  ), page as (
    select * from recent order by created_at desc,id desc limit 30
  )
  select jsonb_build_object(
    'ticket',(to_jsonb(t)-'related_id'-'related_kind'-'vendor_inbox_revision'-'admin_inbox_revision')||
      jsonb_build_object('store_name',vendor_name,'related',related,
        'unread',(case side when 'admin' then t.admin_inbox_revision else t.vendor_inbox_revision end)>
          coalesce((select r.seen_revision from public.vendor_support_reads r where r.ticket_id=t.id and r.actor=auth.uid() and r.side=vendor_support_detail.side),0),
        'attachments',public.vendor_support_attachments_for(t.id,null)),
    'messages',coalesce((select jsonb_agg(to_jsonb(p)||jsonb_build_object('attachments',public.vendor_support_attachments_for(t.id,p.id))
      order by p.created_at,p.id) from page p),'[]'),
    'next_before',case when (select count(*) from recent)>30 then (select id from page order by created_at,id limit 1) end,
    'actions',jsonb_build_object('reply',t.status in ('open','in_progress','awaiting_vendor'),
      'reopen',side='vendor' and t.status='resolved','priority',side='admin' and t.status<>'closed',
      'statuses',case when side='admin' then public.vendor_support_next_states(t.status) else '{}'::text[] end),
    'history',coalesce((select jsonb_agg(to_jsonb(e) order by e.id desc) from (
      select a.id,a.created_at,a.action,a.new_data->>'side' as side,a.old_data->>'status' as previous_status,
        a.new_data->>'status' as status,a.new_data->>'priority' as priority,a.new_data->>'reason' as reason
      from public.audit_logs a where a.table_name='vendor_support_tickets' and a.record_id=target::text
        and a.action in ('vendor.support_create','vendor.support_status','vendor.support_priority','vendor.support_reopen',
          'vendor.support_update','vendor.support_reply')
        and (a.action<>'vendor.support_reply' or a.old_data->>'status' is distinct from a.new_data->>'status')
      order by a.id desc limit 100
    ) e),'[]')));
end
$$;

create function public.vendor_support_list(side text,supplier uuid default null,search text default '',category_filter text default null,
  priority_filter text default null,status_filter text default null,from_day date default null,through_day date default null,
  page_number integer default 1)
returns jsonb language plpgsql stable security definer set search_path='' as $$
begin
  perform public.vendor_support_authorize(side,supplier);
  if not coalesce(page_number between 1 and 100000,false) or length(coalesce(search,''))>120 or from_day>through_day
    or (category_filter is not null and not (public.vendor_support_categories() ? category_filter))
    or (priority_filter is not null and priority_filter not in ('low','normal','high','urgent'))
    or (status_filter is not null and status_filter not in ('open','in_progress','awaiting_vendor','resolved','closed','unread'))
    then raise exception 'Invalid support filters' using errcode='22023'; end if;
  return (with base as materialized (
    select h.id,h.reference,h.vendor_id,h.subject,h.category,h.priority,h.status,h.created_at,h.updated_at,v.store_name,
      (case when vendor_support_list.side='admin' then h.admin_inbox_revision else h.vendor_inbox_revision end)>coalesce(r.seen_revision,0) as unread
    from public.vendor_support_tickets h join public.vendors v on v.id=h.vendor_id
    left join public.vendor_support_reads r on r.ticket_id=h.id and r.actor=auth.uid() and r.side=vendor_support_list.side
    where (supplier is null or h.vendor_id=supplier) and public.vendor_support_can_access(vendor_support_list.side,h.vendor_id)
      and (category_filter is null or h.category=category_filter) and (priority_filter is null or h.priority=priority_filter)
      and strpos(lower(concat_ws(' ',h.reference,h.subject,v.store_name,v.business_name)),lower(trim(coalesce(search,''))))>0
      and (from_day is null or h.created_at>=(from_day::timestamp at time zone 'Asia/Kolkata'))
      and (through_day is null or h.created_at<((through_day+1)::timestamp at time zone 'Asia/Kolkata'))
  ), filtered as materialized (
    select * from base b where status_filter is null or b.status=status_filter or (status_filter='unread' and b.unread)
  ), page as (select * from filtered order by updated_at desc,id limit 25 offset (page_number-1)*25)
  select jsonb_build_object('count',(select count(*) from filtered),
    'rows',coalesce((select jsonb_agg(to_jsonb(p) order by p.updated_at desc,p.id) from page p),'[]'),
    'summary',(select jsonb_build_object('total',count(*),'open',count(*) filter(where status='open'),
      'in_progress',count(*) filter(where status='in_progress'),'awaiting_vendor',count(*) filter(where status='awaiting_vendor'),
      'resolved',count(*) filter(where status='resolved'),'closed',count(*) filter(where status='closed'),
      'urgent',count(*) filter(where priority='urgent'),'unread',count(*) filter(where unread)) from base)));
end
$$;

-- Keep the original Admin read signature, projecting only authorized data.
create or replace function public.admin_vendor_support_thread(target uuid)
returns jsonb language sql stable security definer set search_path=''
as $$ select public.vendor_support_detail(target,'admin') $$;

revoke all on function public.vendor_support_categories(),public.vendor_support_can_access(text,uuid),
  public.vendor_support_authorize(text,uuid),public.vendor_support_related(uuid,text,uuid),
  public.vendor_support_config(text,uuid),public.vendor_support_bind_attachments(public.vendor_support_tickets,uuid,uuid,jsonb),
  public.vendor_support_next_states(text),public.vendor_support_command(uuid,uuid,text,text,integer,uuid,jsonb),
  public.vendor_support_mark_read(uuid,text,integer),public.vendor_support_attachments_for(uuid,uuid),
  public.vendor_support_detail(uuid,text,uuid),public.vendor_support_list(text,uuid,text,text,text,text,date,date,integer)
from public,anon,authenticated;
grant execute on function public.vendor_support_categories(),public.vendor_support_config(text,uuid),
  public.vendor_support_command(uuid,uuid,text,text,integer,uuid,jsonb),public.vendor_support_mark_read(uuid,text,integer),
  public.vendor_support_detail(uuid,text,uuid),public.vendor_support_list(text,uuid,text,text,text,text,date,date,integer)
to authenticated;
commit;
