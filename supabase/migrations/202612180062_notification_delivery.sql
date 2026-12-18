begin;

-- The inherited account flags for email, settlements and global in-app delivery
-- have no supported opt-out. Only the two optional event classes below consult preferences.
alter table public.vendor_notifications
  add column event_kind text not null default 'mandatory'
  check (event_kind in ('mandatory','fulfilment_reminder','low_stock'));
create index vendor_notification_recent_idx on public.vendor_notifications(vendor_id,created_at desc,id desc);
create index vendor_notification_unread_idx on public.vendor_notifications(vendor_id) where read_at is null;

revoke all on public.vendor_notification_preferences from public, anon, authenticated;

create function public.vendor_inbox_preferences(target uuid, low_stock boolean default null, reminders boolean default null)
returns jsonb language plpgsql security definer set search_path='' as $$
declare settings public.vendor_notification_preferences; owner_access boolean;
begin
  if not public.vendor_operational_member(target) then
    raise exception 'Notification settings unavailable' using errcode='42501';
  end if;
  select exists(select from public.vendor_users m where m.vendor_id=target and m.user_id=auth.uid() and m.role='owner') into owner_access;
  if low_stock is not null or reminders is not null then
    if not owner_access then raise exception 'Account owner required' using errcode='42501'; end if;
    insert into public.vendor_notification_preferences(vendor_id,low_stock_enabled,order_enabled)
    values(target,coalesce(low_stock,true),coalesce(reminders,true))
    on conflict (vendor_id) do update set
      low_stock_enabled=coalesce(low_stock,vendor_notification_preferences.low_stock_enabled),
      order_enabled=coalesce(reminders,vendor_notification_preferences.order_enabled),updated_at=clock_timestamp();
  end if;
  select * into settings from public.vendor_notification_preferences where vendor_id=target;
  return jsonb_build_object('low_stock',coalesce(settings.low_stock_enabled,true),
    'reminders',coalesce(settings.order_enabled,true),'can_edit',owner_access);
end
$$;

create function public.filter_optional_vendor_notice()
returns trigger language plpgsql security definer set search_path='' as $$
begin
  if exists(select from public.vendor_notification_preferences p where p.vendor_id=new.vendor_id
    and ((new.event_kind='low_stock' and not p.low_stock_enabled)
      or (new.event_kind='fulfilment_reminder' and not p.order_enabled))) then
    return null;
  end if;
  return new;
end
$$;

create trigger filter_optional_vendor_notice before insert on public.vendor_notifications
for each row when (new.event_kind<>'mandatory') execute function public.filter_optional_vendor_notice();

create function public.vendor_dataset_low_stock_notice()
returns trigger language plpgsql security definer set search_path='' as $$
begin
  if new.available_quantity<=new.low_stock_threshold and old.available_quantity>new.low_stock_threshold
    and new.approval_status='approved'
    and exists(select from public.vendors v where v.id=new.vendor_id and v.status='approved') then
    insert into public.vendor_notifications(vendor_id,title,body,destination,event_kind)
      values(new.vendor_id,'Submission stock is low',new.name,'/products/'||new.id,'low_stock');
  end if;
  return new;
end
$$;
create trigger vendor_dataset_low_stock_notice after update of available_quantity on public.vendor_products
for each row when (old.available_quantity is distinct from new.available_quantity)
execute function public.vendor_dataset_low_stock_notice();

create function public.vendor_notification_inbox(target uuid, page_number integer default 1)
returns jsonb language plpgsql stable security definer set search_path='' as $$
begin
  if not coalesce(public.is_vendor_member(target),false) then
    raise exception 'Inbox unavailable' using errcode='42501';
  end if;
  if not coalesce(page_number between 1 and 100000,false) then
    raise exception 'Invalid page' using errcode='22023';
  end if;
  return jsonb_build_object(
    'unread',(select count(*) from public.vendor_notifications n where n.vendor_id=target and n.read_at is null),
    'count',(select count(*) from public.vendor_notifications n where n.vendor_id=target),
    'rows',coalesce((select jsonb_agg(to_jsonb(p) order by p.created_at desc,p.id desc) from (
      select id,title,body,destination,event_kind,read_at,created_at
      from public.vendor_notifications n where n.vendor_id=target order by created_at desc,id desc
      limit 25 offset (page_number-1)*25) p),'[]'));
end
$$;

create function public.vendor_mark_notifications_read(target uuid, notification_id uuid default null)
returns integer language plpgsql security definer set search_path='' as $$
declare changed integer;
begin
  if not coalesce(public.is_vendor_member(target),false) then
    raise exception 'Inbox unavailable' using errcode='42501';
  end if;
  update public.vendor_notifications n set read_at=clock_timestamp()
    where n.vendor_id=target and n.read_at is null and (notification_id is null or n.id=notification_id);
  get diagnostics changed=row_count;
  return changed;
end
$$;

create function public.studio_vendor_notification_access(details jsonb)
returns boolean language sql stable security definer set search_path='' as $$
  select exists(select from public.vendor_users m join public.vendors v on v.id=m.vendor_id
    where v.status='approved' and m.user_id=auth.uid() and m.vendor_id::text=details->>'vendor_id')
$$;

create policy studio_vendor_notification_current_membership on public.notifications as restrictive for select to authenticated
using (coalesce(data->>'audience','')<>'vendor' or public.studio_vendor_notification_access(data));

create function public.studio_vendor_notification_inbox(target uuid, page_number integer default 1)
returns jsonb language plpgsql stable security definer set search_path='' as $$
begin
  if not public.vendor_operational_member(target) then raise exception 'Inbox unavailable' using errcode='42501'; end if;
  if not coalesce(page_number between 1 and 100000,false) then raise exception 'Invalid page' using errcode='22023'; end if;
  return (with scoped as materialized (
    select id,title,body,type,read_at,created_at,data->>'customisation_request_id' as request_id
    from public.notifications n where n.user_id=auth.uid() and n.data->>'audience'='vendor'
      and n.data->>'vendor_id'=target::text and n.type like 'studio.%'
  )
  select jsonb_build_object('count',(select count(*) from scoped),'unread',(select count(*) from scoped where read_at is null),
    'rows',coalesce((select jsonb_agg(to_jsonb(p) order by p.created_at desc,p.id desc) from (
      select * from scoped order by created_at desc,id desc limit 25 offset (page_number-1)*25) p),'[]')));
end
$$;

create function public.mark_inbox_read(scope text default 'personal', target uuid default null, notification_id uuid default null)
returns integer language plpgsql security definer set search_path='' as $$
declare changed integer;
begin
  if auth.uid() is null or scope is null or scope not in ('personal','studio')
    or (scope='studio' and not public.vendor_operational_member(target)) then
    raise exception 'Inbox unavailable' using errcode='42501';
  end if;
  update public.notifications n set read_at=clock_timestamp() where n.user_id=auth.uid() and n.read_at is null
    and (notification_id is null or n.id=notification_id)
    and (case when scope='studio' then n.type like 'studio.%' and n.data->>'audience'='vendor' and n.data->>'vendor_id'=target::text
      else coalesce(n.data->>'audience','')<>'vendor' end);
  get diagnostics changed=row_count;
  return changed;
end
$$;

-- Keep exact retry and cooldown behavior; classify the existing reminder at the producer.
create or replace function public.catalog_vendor_order_message(target uuid,event text,note text default null)
returns void language plpgsql security definer set search_path = '' as $$
declare w public.vendor_orders%rowtype;
begin
  select * into strict w from public.vendor_orders where id=target and catalog_order_id is not null for update;
  if event='reminder' then
    perform public.require_vendor_admin(w.vendor_id);
    if w.status not in ('new','accepted','processing') then raise exception 'This fulfilment does not need an acceptance or preparation reminder'; end if;
  elsif event in ('stock_unavailable','preparation_delay') then
    if not coalesce(public.is_vendor_member(w.vendor_id),false) or not exists(
      select from public.vendors where id=w.vendor_id and status='approved'
    ) then raise exception 'Fulfilment unavailable' using errcode='42501'; end if;
    if w.status not in ('new','accepted','processing') or length(coalesce(btrim(note),'')) not between 3 and 2000 then
      raise exception 'Report the issue before pickup and include details';
    end if;
  else raise exception 'Unknown fulfilment message'; end if;
  if length(note)>2000 then raise exception 'Message exceeds 2000 characters'; end if;
  if exists (select from public.audit_logs where table_name='vendor_orders' and record_id=target::text
    and action='catalog.'||event and created_at>=now()-interval '1 day') then return; end if;
  insert into public.audit_logs(actor_id,action,table_name,record_id,new_data)
    values(auth.uid(),'catalog.'||event,'vendor_orders',target::text,jsonb_build_object('note',nullif(btrim(note),'')));
  insert into public.vendor_order_status_history(vendor_order_id,from_status,to_status,note,changed_by)
    values(target,w.status,w.status,initcap(replace(event,'_',' '))||coalesce(' · '||nullif(btrim(note),''),''),auth.uid());
  if event='reminder' then
    insert into public.vendor_notifications(vendor_id,title,body,destination,event_kind)
      values(w.vendor_id,'Fulfilment reminder',w.order_number,'/orders/'||w.id,'fulfilment_reminder');
  else
    insert into public.notifications(user_id,type,title,body,data)
      select ur.user_id,'catalog.'||event,initcap(replace(event,'_',' ')),w.order_number,
        jsonb_build_object('url','/admin/vendors/orders/'||w.id)
      from public.user_roles ur join public.roles r on r.id=ur.role_id where r.code='admin';
  end if;
end
$$;

create or replace function public.notify_admins_of_vendor_event()
returns trigger language plpgsql security definer set search_path = ''
as $$
declare
  row_data jsonb := to_jsonb(new);
  event_title text;
  destination text;
begin
  case tg_table_name
    when 'vendors' then
      if tg_op='INSERT' then
        event_title := 'New vendor registration';
        destination := '/admin/vendors/'||new.id;
      elsif new.status='pending_verification' and old.status is distinct from new.status then
        event_title := 'Vendor verification submitted';
        destination := '/admin/vendors/'||new.id;
      end if;
    when 'vendor_documents' then event_title := 'New vendor document';
      destination := '/admin/vendors/'||new.vendor_id||'?tab=documents&document='||new.id;
    when 'vendor_categories' then event_title := 'Vendor category request'; destination := '/admin/vendors/categories';
    when 'vendor_products' then
      if new.approval_status='submitted' and (tg_op='INSERT' or old.approval_status is distinct from new.approval_status) then
        event_title := 'Vendor product submitted';
        destination := '/admin/vendors/products/'||new.id;
      end if;
    when 'vendor_quotes' then
      if new.status='submitted' and (tg_op='INSERT' or old.status is distinct from new.status) then
        event_title := 'Vendor quotation submitted'; destination := '/admin/vendors/quotations/legacy/'||new.id;
      end if;
    when 'vendor_support_tickets' then event_title := 'New vendor support ticket'; destination := '/admin/vendors/support/'||new.id;
    when 'vendor_return_cases' then event_title := 'New vendor return case'; destination := '/admin/vendors/returns/'||new.id;
    when 'vendor_settlements' then
      if not new.catalog_managed then
        event_title := 'New legacy vendor settlement';
        destination := '/admin/vendors/settlements/legacy?vendor='||new.vendor_id||'&q='||new.id;
      end if;
    else return new;
  end case;

  if event_title is not null then
    insert into public.notifications(user_id,type,title,body,data)
      select distinct ur.user_id,'vendor_activity',event_title,'Open Vendor Management to review the record.',
        jsonb_build_object('url',destination,'record_id',row_data->>'id','vendor_id',coalesce(row_data->>'vendor_id',row_data->>'id'))
      from public.user_roles ur join public.roles r on r.id=ur.role_id where r.code ='admin'
          and not exists(select from public.vendor_users m where m.user_id=ur.user_id
            and m.vendor_id::text=coalesce(row_data->>'vendor_id',row_data->>'id'))
          and not exists(select from public.vendors v where v.created_by_user_id=ur.user_id
            and v.id::text=coalesce(row_data->>'vendor_id',row_data->>'id'));
  end if;
  return new;
end
$$;

create function public.vendor_return_status_notice()
returns trigger language plpgsql security definer set search_path='' as $$
begin
  insert into public.vendor_notifications(vendor_id,title,body,destination)
    values(new.vendor_id,'Return case '||replace(new.status,'_',' '),
      'Open the return case for its current status.','/returns?case='||new.id);
  return new;
end
$$;
create trigger vendor_return_status_notice after update of status on public.vendor_return_cases
for each row when (old.status is distinct from new.status and new.status in ('approved','rejected','picked_up','received','closed'))
execute function public.vendor_return_status_notice();

create function public.vendor_pickup_ready_notice()
returns trigger language plpgsql security definer set search_path='' as $$
begin
  insert into public.notifications(user_id,type,title,body,data)
    select distinct ur.user_id,'catalog.ready_for_pickup','Vendor fulfilment ready for pickup',new.order_number,
      jsonb_build_object('url','/admin/vendors/orders/'||new.id)
    from public.user_roles ur join public.roles r on r.id=ur.role_id
    where r.code='admin' and not exists(select from public.vendor_users m where m.vendor_id=new.vendor_id and m.user_id=ur.user_id)
      and not exists(select from public.vendors v where v.id=new.vendor_id and v.created_by_user_id=ur.user_id);
  return new;
end
$$;
create trigger vendor_pickup_ready_notice after update of status on public.vendor_orders
for each row when (old.status is distinct from new.status and new.status='ready_to_ship' and new.catalog_order_id is not null)
execute function public.vendor_pickup_ready_notice();

-- The delivery ledger references a registered event.
insert into public.customisation_notification_templates(event,title,body)
values
  ('supplier_accepted','Studio invitation accepted','Open Custom Studio to review the request.'),
  ('supplier_declined','Studio invitation declined','Open Custom Studio to review the request.'),
  ('supplier_quote','Studio supplier quotation received','Open Custom Studio to review the request.'),
  ('supplier_shortage','Studio production update','Open Custom Studio to review the request.'),
  ('supplier_extension','Studio production update','Open Custom Studio to review the request.'),
  ('supplier_issue','Studio production update','Open Custom Studio to review the request.'),
  ('supplier_extra_charge','Studio production update','Open Custom Studio to review the request.'),
  ('supplier_stage','Studio production update','Open Custom Studio to review the request.'),
  ('supplier_shipment','Studio production update','Open Custom Studio to review the request.'),
  ('production_released','Studio production released','Open Custom Studio to review the request.')
on conflict (event) do nothing;

create function public.keep_studio_operational_templates()
returns trigger language plpgsql set search_path='' as $$
begin
  if starts_with(old.event,'supplier_') or old.event='production_released' then
    raise exception 'Mandatory Studio notices are fixed' using errcode='42501';
  end if;
  return new;
end
$$;
create trigger keep_studio_operational_templates before update on public.customisation_notification_templates
for each row execute function public.keep_studio_operational_templates();

-- Reuse the Studio delivery ledger for new events that need a mandatory recipient alert.
create function public.studio_work_notice()
returns trigger language plpgsql security definer set search_path='' as $$
declare request_id uuid; supplier uuid; event text; heading text; recipient uuid;
begin
  if tg_table_name='customisation_vendor_assignments' then
    request_id:=new.request_id; supplier:=new.vendor_id;
    event:='supplier_'||new.status;
    heading:=case new.status when 'accepted' then 'Studio invitation accepted' else 'Studio invitation declined' end;
  elsif tg_table_name='customisation_vendor_quotations' then
    select a.request_id,a.vendor_id into request_id,supplier from public.customisation_vendor_assignments a where a.id=new.assignment_id;
    event:='supplier_quote'; heading:='Studio supplier quotation received';
  elsif tg_table_name='customisation_production_updates' then
    select p.request_id,a.vendor_id into request_id,supplier from public.customisation_production_orders p
      join public.customisation_vendor_assignments a on a.id=p.vendor_assignment_id where p.id=new.production_id;
    if not exists(select from public.vendor_users m where m.vendor_id=supplier and m.user_id=new.created_by) then return new; end if;
    event:='supplier_'||new.kind; heading:='Studio production update';
  else
    select a.request_id,a.vendor_id into request_id,supplier from public.customisation_vendor_assignments a where a.id=new.vendor_assignment_id;
    event:='production_released'; heading:='Studio production released';
  end if;
  if supplier is null or request_id is null then return new; end if;
  for recipient in
    select distinct m.user_id from public.vendor_users m join public.vendors v on v.id=m.vendor_id
      where event='production_released' and m.vendor_id=supplier and v.status='approved'
    union
    select ur.user_id from public.user_roles ur join public.roles r on r.id=ur.role_id
      where event<>'production_released' and r.code ='admin'
        and not exists(select from public.vendor_users m where m.vendor_id=supplier and m.user_id=ur.user_id)
        and not exists(select from public.vendors v where v.id=supplier and v.created_by_user_id=ur.user_id)
  loop
    insert into public.customisation_notification_deliveries(user_id,event,source)
      values(recipient,event,new.id::text) on conflict do nothing;
    if found then
      insert into public.notifications(user_id,type,title,body,data)
        values(recipient,'studio.'||event,heading,'Open Custom Studio to review the request.',
          jsonb_build_object('customisation_request_id',request_id,'vendor_id',supplier,'in_app_only',true,
            'audience',case when event='production_released' then 'vendor' else 'admin' end));
    end if;
  end loop;
  return new;
end
$$;

create trigger studio_supplier_response_notice after update of status on public.customisation_vendor_assignments
for each row when (old.status is distinct from new.status and new.status in ('accepted','declined'))
execute function public.studio_work_notice();
create trigger studio_supplier_quote_notice after insert on public.customisation_vendor_quotations
for each row execute function public.studio_work_notice();
create trigger studio_supplier_update_notice after insert on public.customisation_production_updates
for each row when (new.kind in ('shortage','extension','issue','extra_charge','stage','shipment'))
execute function public.studio_work_notice();
-- The existing production guard can set released_at from a status update.
create trigger studio_production_release_notice after update on public.customisation_production_orders
for each row when (old.released_at is null and new.released_at is not null)
execute function public.studio_work_notice();

create or replace function public.studio_enqueue_email() returns trigger
language plpgsql security definer set search_path='' as $$
begin
  if (new.type like 'studio.%' and new.data->>'in_app_only' is distinct from 'true'
      and exists(select from public.customisation_settings where key='studio' and email_notifications))
    or (new.type='order.confirmed' and exists(select from public.website_settings
      where key='order_confirmation_email_enabled' and value='true'::jsonb)) then
    insert into public.customisation_email_outbox(notification_id,recipient)
      select new.id,u.email from auth.users u where u.id=new.user_id and u.email_confirmed_at is not null and u.email is not null;
  end if;
  return null;
end;
$$;

revoke all on function public.vendor_inbox_preferences(uuid,boolean,boolean),public.filter_optional_vendor_notice(),
  public.vendor_dataset_low_stock_notice(),public.vendor_return_status_notice(),public.vendor_pickup_ready_notice(),
  public.keep_studio_operational_templates(),public.studio_work_notice(),public.vendor_notification_inbox(uuid,integer),
  public.vendor_mark_notifications_read(uuid,uuid),public.studio_vendor_notification_access(jsonb),
  public.studio_vendor_notification_inbox(uuid,integer),public.mark_inbox_read(text,uuid,uuid)
from public,anon,authenticated;
grant execute on function public.vendor_inbox_preferences(uuid,boolean,boolean),public.vendor_notification_inbox(uuid,integer),
  public.vendor_mark_notifications_read(uuid,uuid),public.studio_vendor_notification_access(jsonb),
  public.studio_vendor_notification_inbox(uuid,integer),public.mark_inbox_read(text,uuid,uuid) to authenticated;

commit;
