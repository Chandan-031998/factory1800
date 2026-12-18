begin;

create table public.vendor_profile_change_requests (
  id uuid primary key,
  vendor_id uuid not null references public.vendors(id) on delete restrict,
  requested_by uuid not null references auth.users(id) on delete restrict,
  proposed jsonb not null,
  baseline jsonb not null,
  state text not null default 'pending' check (state in ('pending','approved','rejected')),
  created_at timestamptz not null default clock_timestamp(),
  reviewed_at timestamptz,
  reviewed_by uuid references auth.users(id) on delete restrict,
  review_note text,
  check ((state='pending')=(reviewed_at is null and reviewed_by is null and review_note is null))
);
create unique index vendor_profile_change_one_pending on public.vendor_profile_change_requests(vendor_id) where state='pending';
create index vendor_profile_change_history on public.vendor_profile_change_requests(vendor_id,created_at desc,id desc);
alter table public.vendor_profile_change_requests enable row level security;
revoke all on public.vendor_profile_change_requests from public,anon,authenticated;

create function public.vendor_reviewed_profile_scope(profile public.vendors)
returns jsonb language sql immutable set search_path='' as $$
  select jsonb_build_object('store_name',profile.store_name,'business_description',profile.business_description,
    'website_url',profile.website_url,'business_email',profile.business_email,'business_phone',profile.business_phone)
$$;

create function public.vendor_profile_change_inbox(target uuid, side text, page_number integer default 1, change_id uuid default null)
returns jsonb language plpgsql stable security definer set search_path='' as $$
declare current_profile public.vendors; can_submit boolean;
begin
  if side='admin' then perform public.require_vendor_admin(target);
  elsif side is distinct from 'vendor' or not coalesce(public.is_vendor_member(target),false) then
    raise exception 'Profile changes unavailable' using errcode='42501';
  end if;
  select * into current_profile from public.vendors where id=target;
  if not found then raise exception 'Profile changes unavailable' using errcode='42501'; end if;
  if not coalesce(page_number between 1 and 100000,false) then raise exception 'Invalid page' using errcode='22023'; end if;
  can_submit:=side='vendor' and current_profile.status='approved' and exists(select from public.vendor_users m
    where m.vendor_id=target and m.user_id=auth.uid() and m.role='owner');
  return jsonb_build_object('profile',public.vendor_reviewed_profile_scope(current_profile),
    'can_submit',can_submit and not exists(select from public.vendor_profile_change_requests r where r.vendor_id=target and r.state='pending'),
    'count',(select count(*) from public.vendor_profile_change_requests r where r.vendor_id=target and (change_id is null or r.id=change_id)),
    'rows',coalesce((select jsonb_agg(to_jsonb(p) order by p.created_at desc,p.id desc) from (
      select id,state,proposed,baseline,review_note,created_at,reviewed_at from public.vendor_profile_change_requests r
      where r.vendor_id=target and (change_id is null or r.id=change_id)
      order by created_at desc,id desc limit 25 offset (page_number-1)*25
    ) p),'[]'));
end
$$;

create function public.vendor_submit_profile_change(target uuid, request_id uuid, changes jsonb)
returns jsonb language plpgsql security definer set search_path='' as $$
declare v public.vendors; existing public.vendor_profile_change_requests; patch jsonb; profile jsonb;
begin
  select * into v from public.vendors where id=target for update;
  if v.status is distinct from 'approved' or not exists(select from public.vendor_users m
    where m.vendor_id=target and m.user_id=auth.uid() and m.role='owner') then
    raise exception 'Approved account owner required' using errcode='42501';
  end if;
  if request_id is null or jsonb_typeof(changes) is distinct from 'object' or octet_length(changes::text)>12000
    or changes='{}'::jsonb
    or (changes - array['store_name','business_description','website_url','business_email','business_phone'])<>'{}'::jsonb
    or exists(select from jsonb_each(changes) e where jsonb_typeof(e.value) not in ('string','null')) then
    raise exception 'Invalid profile changes' using errcode='22023';
  end if;
  select jsonb_object_agg(e.key,nullif(btrim(e.value),'')) into patch from jsonb_each_text(changes) e;
  if (patch ? 'store_name' and not coalesce(length(patch->>'store_name') between 2 and 120,false))
    or length(patch->>'business_description')>2000 or length(patch->>'website_url')>500
    or (patch->>'website_url' is not null and patch->>'website_url' !~ '^https://[^[:space:]@]+$')
    or length(patch->>'business_email')>254
    or (patch->>'business_email' is not null and patch->>'business_email' !~ '^[^[:space:]@]+@[^[:space:]@]+\.[^[:space:]@]+$')
    or (patch ? 'business_email' and v.business_email is not null and patch->>'business_email' is null)
    or (patch ? 'business_phone' and v.business_phone is not null and patch->>'business_phone' is null)
    or (patch->>'business_phone' is not null and
      (patch->>'business_phone' !~ '^[+0-9 ().-]{7,32}$' or length(regexp_replace(patch->>'business_phone','[^0-9]','','g')) not between 7 and 18)) then
    raise exception 'Check the profile fields' using errcode='22023';
  end if;
  select * into existing from public.vendor_profile_change_requests r where r.id=request_id;
  if found then
    if existing.vendor_id=target and existing.requested_by=auth.uid() and existing.proposed=patch then
      return jsonb_build_object('id',existing.id,'state',existing.state);
    end if;
    raise exception 'Request unavailable' using errcode='40001';
  end if;
  profile:=public.vendor_reviewed_profile_scope(v);
  if profile||patch=profile then raise exception 'Enter at least one change' using errcode='22023'; end if;
  if exists(select from public.vendor_profile_change_requests r where r.vendor_id=target and r.state='pending') then
    raise exception 'A profile change is already pending' using errcode='40001';
  end if;
  insert into public.vendor_profile_change_requests(id,vendor_id,requested_by,proposed,baseline)
    values(request_id,target,auth.uid(),patch,profile);
  insert into public.audit_logs(actor_id,action,table_name,record_id,new_data)
    values(auth.uid(),'vendor.profile_change_requested','vendor_profile_change_requests',request_id::text,jsonb_build_object('vendor_id',target));
  insert into public.notifications(user_id,type,title,body,data)
    select distinct ur.user_id,'vendor.profile_change','Vendor profile change requested','Review the proposed changes.',
      jsonb_build_object('url','/admin/vendors/'||target||'?tab=profile-changes&change='||request_id)
    from public.user_roles ur join public.roles role on role.id=ur.role_id
    where role.code ='admin' and ur.user_id is distinct from v.created_by_user_id
      and not exists(select from public.vendor_users m where m.vendor_id=target and m.user_id=ur.user_id);
  return jsonb_build_object('id',request_id,'state','pending');
end
$$;

create function public.admin_review_vendor_profile_change(target uuid, change_id uuid, approve boolean, note text)
returns jsonb language plpgsql security definer set search_path='' as $$
declare v public.vendors; request public.vendor_profile_change_requests; next_state text; patch jsonb;
begin
  perform public.require_vendor_admin(target);
  if approve is null or not coalesce(length(btrim(note)) between 3 and 1000,false) then
    raise exception 'Enter a review reason' using errcode='22023';
  end if;
  select * into v from public.vendors where id=target for update;
  select * into request from public.vendor_profile_change_requests r where r.id=change_id and r.vendor_id=target for update;
  if not found then raise exception 'Request unavailable' using errcode='42501'; end if;
  next_state:=case when approve then 'approved' else 'rejected' end;
  if request.state<>'pending' then
    if request.state=next_state and request.reviewed_by=auth.uid() and request.review_note=btrim(note) then
      return jsonb_build_object('id',change_id,'state',next_state);
    end if;
    raise exception 'The profile request has already been reviewed' using errcode='40001';
  end if;
  if approve then
    patch:=request.proposed;
    if v.status is distinct from 'approved' or exists(select from jsonb_object_keys(patch) k
      where (public.vendor_reviewed_profile_scope(v)->k) is distinct from (request.baseline->k)) then
      raise exception 'The profile has changed since submission' using errcode='40001';
    end if;
    update public.vendors set
      store_name=coalesce(patch->>'store_name',v.store_name),
      business_description=case when patch ? 'business_description' then patch->>'business_description' else v.business_description end,
      website_url=case when patch ? 'website_url' then patch->>'website_url' else v.website_url end,
      business_email=case when patch ? 'business_email' then patch->>'business_email' else v.business_email end,
      business_phone=case when patch ? 'business_phone' then patch->>'business_phone' else v.business_phone end,
      updated_at=clock_timestamp()
    where id=target;
  end if;
  update public.vendor_profile_change_requests set state=next_state,reviewed_by=auth.uid(),
    reviewed_at=clock_timestamp(),review_note=btrim(note) where id=change_id;
  insert into public.audit_logs(actor_id,action,table_name,record_id,new_data)
    values(auth.uid(),'vendor.profile_change_'||next_state,'vendor_profile_change_requests',change_id::text,jsonb_build_object('vendor_id',target));
  insert into public.vendor_notifications(vendor_id,title,body,destination)
    values(target,'Profile change '||next_state,'Open your profile change history to view the decision.','/settings?section=profile&change='||change_id);
  return jsonb_build_object('id',change_id,'state',next_state);
end
$$;

create function public.vendor_performance_report(target uuid, start_day date, end_day date, page_number integer default 1)
returns jsonb language plpgsql stable security definer set search_path='' as $$
declare summary jsonb; since timestamptz; until timestamptz;
begin
  if not public.vendor_operational_member(target) then raise exception 'Vendor report unavailable' using errcode='42501'; end if;
  if not coalesce(page_number between 1 and 100000,false) then raise exception 'Invalid page' using errcode='22023'; end if;
  select b.since,b.until into since,until from public.vendor_dashboard_bounds(start_day,end_day) b;
  summary:=public.vendor_dashboard_summary(target,start_day,end_day);
  return (with work as (
    select w.id from public.vendor_orders w where w.vendor_id=target and w.catalog_order_id is not null
      and w.created_at>=since and w.created_at<until
  ), rows as (
    select a.id as assignment_id,a.product_id,i.product_name,count(distinct i.vendor_order_id) as fulfilments,
      sum(i.quantity) as ordered_units,
      coalesce(sum(i.quantity) filter(where i.status='delivered'),0) as delivered_units,
      coalesce(sum(i.quantity) filter(where i.status='cancelled'),0) as cancelled_units
    from work w join public.vendor_order_items i on i.vendor_order_id=w.id
    left join public.catalog_vendor_assignments a on a.id=i.catalog_assignment_id and a.vendor_id=target
    group by a.id,a.product_id,i.product_name
  )
  select summary||jsonb_build_object(
    'invoices',public.supplier_invoice_list('vendor',target,null,'',start_day,end_day)->'summary',
    'submission_stock',(select jsonb_build_object('units',coalesce(sum(p.available_quantity),0),
      'low_stock_products',count(*) filter(where p.available_quantity>0 and p.available_quantity<=p.low_stock_threshold),
      'out_of_stock_products',count(*) filter(where p.available_quantity=0))
      from public.vendor_products p where p.vendor_id=target and p.approval_status='approved'),
    'assignment_count',(select count(*) from rows),
    'assignments',coalesce((select jsonb_agg(to_jsonb(p) order by p.ordered_units desc,p.product_name,p.assignment_id) from (
      select * from rows order by ordered_units desc,product_name,assignment_id limit 25 offset (page_number-1)*25) p),'[]'),
    'posted_earning_paise',(select coalesce(sum(t.amount*100),0)::numeric(30,0)::text from public.vendor_transactions t
      join public.vendor_orders w on w.id=t.vendor_order_id and w.vendor_id=target and w.catalog_order_id is not null
      where t.vendor_id=target and t.currency='INR' and t.transaction_type='earning'
        and t.source_reference='catalog:'||w.id and t.occurred_at>=since and t.occurred_at<until)));
end
$$;

-- Public review text and ratings remain readable under the existing RLS.
-- Buyer and order-line identifiers are not needed by either review screen.
revoke select on public.product_reviews from public,anon,authenticated;
revoke select(user_id,order_item_id) on public.product_reviews from public,anon,authenticated;
grant select(id,product_id,rating,title,body,status,published_at,created_at,updated_at)
  on public.product_reviews to anon,authenticated;

create function public.vendor_published_review_ratings(target uuid, page_number integer default 1)
returns jsonb language plpgsql stable security definer set search_path='' as $$
begin
  if not public.vendor_operational_member(target) then raise exception 'Reviews unavailable' using errcode='42501'; end if;
  if not coalesce(page_number between 1 and 100000,false) then raise exception 'Invalid page' using errcode='22023'; end if;
  return (with rows as (
    select p.id as product_id,p.name as product_name,count(*) as review_count,round(avg(r.rating),2) as average_rating,
      jsonb_build_object('1',count(*) filter(where r.rating=1),'2',count(*) filter(where r.rating=2),
        '3',count(*) filter(where r.rating=3),'4',count(*) filter(where r.rating=4),'5',count(*) filter(where r.rating=5)) as ratings
    from public.product_reviews r join public.products p on p.id=r.product_id
    where r.status='published' and r.published_at<=now() and exists(select from public.catalog_vendor_assignments a
      where a.vendor_id=target and a.product_id=p.id and a.ended_at is null and a.confirmed_at is not null)
    group by p.id,p.name
  )
  select jsonb_build_object('count',(select count(*) from rows),
    'rows',coalesce((select jsonb_agg(to_jsonb(p) order by p.product_name,p.product_id) from (
      select * from rows order by product_name,product_id limit 25 offset (page_number-1)*25) p),'[]')));
end
$$;

revoke all on function public.vendor_reviewed_profile_scope(public.vendors),public.vendor_profile_change_inbox(uuid,text,integer,uuid),
  public.vendor_submit_profile_change(uuid,uuid,jsonb),public.admin_review_vendor_profile_change(uuid,uuid,boolean,text),
  public.vendor_performance_report(uuid,date,date,integer),public.vendor_published_review_ratings(uuid,integer)
from public,anon,authenticated;
grant execute on function public.vendor_profile_change_inbox(uuid,text,integer,uuid),
  public.vendor_submit_profile_change(uuid,uuid,jsonb),public.admin_review_vendor_profile_change(uuid,uuid,boolean,text),
  public.vendor_performance_report(uuid,date,date,integer),public.vendor_published_review_ratings(uuid,integer) to authenticated;

commit;
