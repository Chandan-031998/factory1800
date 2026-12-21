begin;

create function public.admin_storefront_orders(p_page integer,p_search text default '',p_stage text default 'all')
returns jsonb language plpgsql stable security definer set search_path='' as $$
begin
  if not public.core_can_manage_orders() then raise exception 'insufficient_privilege' using errcode='42501'; end if;
  if p_page not between 1 and 100000 or length(p_search)>160 then raise exception 'Invalid order search'; end if;
  return (
    with candidates as (
      select o.id,o.order_number,o.email,o.phone,o.user_id,o.status,o.payment_status,o.total_paise,o.created_at,
        case when f.order_id is not null then public.core_fulfilment_stage(o)
          when o.status='processing' then 'preparing' else o.status::text end stage
      from public.orders o left join public.core_fulfilments f on f.order_id=o.id
      where strpos(lower(concat_ws(' ',o.order_number,o.email,o.phone)),lower(btrim(coalesce(p_search,''))))>0
        or coalesce(btrim(p_search),'')=''
    ), filtered as (
      select * from candidates where p_stage='all' or stage=p_stage or (p_stage='shipped' and stage in ('in_transit','out_for_delivery'))
    ), page as (
      select * from filtered order by created_at desc,id offset (p_page-1)*50 limit 50
    )
    select jsonb_build_object('count',(select count(*) from filtered),
      'rows',coalesce((select jsonb_agg(to_jsonb(page) order by created_at desc,id) from page),'[]'::jsonb))
  );
end
$$;

create function public.core_can_view_customers() returns boolean
language sql stable security definer set search_path='' as $$
  select auth.uid() is not null and coalesce(auth.jwt()->>'aal','')='aal2'
    and (public.is_administrator() or public.has_permission('support.manage'))
$$;

create function public.admin_storefront_customers(p_page integer,p_search text default '') returns jsonb
language plpgsql stable security definer set search_path='' as $$
begin
  if not public.core_can_view_customers() then raise exception 'insufficient_privilege' using errcode='42501'; end if;
  if p_page not between 1 and 100000 or length(p_search)>160 then raise exception 'Invalid customer search'; end if;
  return (
    with candidates as (
      select p.id,p.full_name,p.phone,p.created_at,p.marketing_consent
      from public.profiles p where coalesce(btrim(p_search),'')='' or
        strpos(lower(concat_ws(' ',p.full_name,p.phone,p.id)),lower(btrim(p_search)))>0
    ), page as (
      select * from candidates order by created_at desc,id offset (p_page-1)*50 limit 50
    )
    select jsonb_build_object('count',(select count(*) from candidates),'rows',coalesce((
      select jsonb_agg(to_jsonb(p)||to_jsonb(summary) order by p.created_at desc,p.id) from page p cross join lateral (
        select count(*) orders,coalesce(sum(total_paise) filter(where status<>'cancelled'),0) total_purchases
        from public.orders o where o.user_id=p.id
      ) summary),'[]'::jsonb))
  );
end
$$;

create function public.admin_storefront_customer(target uuid) returns jsonb
language plpgsql stable security definer set search_path='' as $$
declare result jsonb;
begin
  if not public.core_can_view_customers() then raise exception 'insufficient_privilege' using errcode='42501'; end if;
  select jsonb_build_object('profile',to_jsonb(p),'account_status',case when (to_jsonb(u)->>'banned_until')::timestamptz>now() then 'Suspended'
    when coalesce(u.email_confirmed_at,(to_jsonb(u)->>'phone_confirmed_at')::timestamptz) is null then 'Awaiting verification' else 'Verified' end,
    'orders',coalesce((select jsonb_agg(to_jsonb(o) order by o.created_at desc,o.id) from (
      select id,order_number,status,payment_method,payment_status,total_paise,created_at from public.orders where user_id=target
    ) o),'[]'::jsonb),
    'addresses',coalesce((select jsonb_agg(to_jsonb(a) order by a.is_default desc,a.created_at,a.id)
      from public.addresses a where a.user_id=target),'[]'::jsonb),
    'tickets',coalesce((select jsonb_agg(jsonb_build_object('id',t.id,'subject',t.subject,'status',t.status,'created_at',t.created_at)
      order by t.created_at desc,t.id) from public.support_tickets t where t.user_id=target),'[]'::jsonb),
    'returns',coalesce((select jsonb_agg(jsonb_build_object('id',r.id,'order_id',r.order_id,'status',r.status,'created_at',r.created_at)
      order by r.created_at desc,r.id) from public.return_requests r where r.user_id=target),'[]'::jsonb))
  into result from public.profiles p join auth.users u on u.id=p.id where p.id=target;
  if result is null then raise exception 'Customer unavailable'; end if;
  return result;
end
$$;

create function public.admin_storefront_inventory(p_page integer,p_search text default '',p_filter text default 'all')
returns jsonb language plpgsql stable security definer set search_path='' as $$
begin
  if auth.uid() is null or coalesce(auth.jwt()->>'aal','')<>'aal2' or
    not(public.is_administrator() or public.has_permission('catalog.manage') or public.has_permission('inventory.manage'))
  then raise exception 'insufficient_privilege' using errcode='42501'; end if;
  if p_page not between 1 and 100000 or length(p_search)>160 or p_filter not in ('all','low','out')
  then raise exception 'Invalid inventory search'; end if;
  return (
    with candidates as (
      select i.variant_id id,v.sku,p.name product,i.quantity_on_hand,i.quantity_reserved,i.reorder_level,i.updated_at,
        i.quantity_on_hand-i.quantity_reserved available
      from public.inventory i join public.product_variants v on v.id=i.variant_id join public.products p on p.id=v.product_id
      where coalesce(btrim(p_search),'')='' or strpos(lower(concat_ws(' ',p.name,v.sku)),lower(btrim(p_search)))>0
    ), filtered as (
      select * from candidates where p_filter='all' or (p_filter='out' and available=0)
        or (p_filter='low' and available>0 and available<=reorder_level)
    ), page as (
      select * from filtered order by updated_at desc,id offset (p_page-1)*50 limit 50
    )
    select jsonb_build_object('count',(select count(*) from filtered),
      'rows',coalesce((select jsonb_agg(to_jsonb(page) order by updated_at desc,id) from page),'[]'::jsonb))
  );
end
$$;
revoke all on function public.admin_storefront_inventory(integer,text,text) from public,anon,authenticated;
grant execute on function public.admin_storefront_inventory(integer,text,text) to authenticated;

create function public.save_catalogue_group_items(kind text,target uuid,items jsonb) returns void
language plpgsql security definer set search_path='' as $$
begin
  perform public.core_require_catalogue_editor();
  if jsonb_typeof(items) is distinct from 'array' or jsonb_array_length(items)>500 then raise exception 'Invalid catalogue group items'; end if;
  if kind='collection' then
    perform 1 from public.collections where id=target for update;
    if not found then raise exception 'Collection unavailable'; end if;
    delete from public.collection_products where collection_id=target;
    insert into public.collection_products(collection_id,product_id,sort_order)
      select target,j.value::uuid,j.ordinality-1 from jsonb_array_elements_text(items) with ordinality j;
  elsif kind='bundle' then
    perform 1 from public.product_bundles where id=target and status='draft' for update;
    if not found then raise exception 'Edit components in a draft bundle'; end if;
    if exists(select 1 from jsonb_array_elements(items) j where coalesce((j->>'quantity')::integer,0) not between 1 and 99
      or (j->>'variant_id' is not null and not exists(select 1 from public.product_variants v
        where v.id=(j->>'variant_id')::uuid and v.product_id=(j->>'product_id')::uuid and v.is_active)))
    then raise exception 'Invalid bundle variant or quantity'; end if;
    delete from public.bundle_items where bundle_id=target;
    insert into public.bundle_items(bundle_id,product_id,variant_id,quantity,is_required,sort_order)
      select target,(j.value->>'product_id')::uuid,(j.value->>'variant_id')::uuid,(j.value->>'quantity')::integer,
        coalesce((j.value->>'is_required')::boolean,true),j.ordinality-1 from jsonb_array_elements(items) with ordinality j;
  else raise exception 'Unknown catalogue group';
  end if;
end
$$;

create function public.core_keep_bundle_publication_gated() returns trigger
language plpgsql set search_path='' as $$
begin
  if current_user='authenticated' and new.status='published' then
    raise exception 'New bundle publication is gated pending checkout pricing review';
  end if;
  return new;
end
$$;
create trigger core_bundle_browser_publication before insert or update on public.product_bundles
  for each row execute function public.core_keep_bundle_publication_gated();

-- Role policies still decide read access. Require MFA on editor and marketing changes as well.
do $$
declare relation text;
begin
  foreach relation in array array['products','product_variants','product_images','collection_products','matching_products',
    'categories','collections','product_bundles','bundle_items','coupons','promotions','banners',
    'homepage_sections','navigation_menus','content_pages','faqs']
  loop
    execute format('create policy core_editor_mfa_insert on public.%I as restrictive for insert to authenticated with check ((select auth.jwt()->>''aal'')=''aal2'')',relation);
    execute format('create policy core_editor_mfa_update on public.%I as restrictive for update to authenticated using ((select auth.jwt()->>''aal'')=''aal2'') with check ((select auth.jwt()->>''aal'')=''aal2'')',relation);
    execute format('create policy core_editor_mfa_delete on public.%I as restrictive for delete to authenticated using ((select auth.jwt()->>''aal'')=''aal2'')',relation);
  end loop;
end
$$;

revoke all on function public.admin_storefront_orders(integer,text,text),public.admin_storefront_customers(integer,text),
  public.admin_storefront_customer(uuid),public.core_can_view_customers(),public.save_catalogue_group_items(text,uuid,jsonb),
  public.core_keep_bundle_publication_gated() from public,anon,authenticated;
grant execute on function public.admin_storefront_orders(integer,text,text),public.admin_storefront_customers(integer,text),
  public.admin_storefront_customer(uuid),public.save_catalogue_group_items(text,uuid,jsonb) to authenticated;
commit;
