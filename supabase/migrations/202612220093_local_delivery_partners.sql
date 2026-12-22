begin;

create table public.delivery_partners (
  id uuid primary key default gen_random_uuid(),
  name text not null check(length(name) between 2 and 120),
  contact_person text not null check(length(contact_person) between 2 and 120),
  phone text not null check(phone ~ '^[+0-9 ()-]{7,24}$'),
  email text check(email is null or (length(email)<=254 and email ~ '^[^[:space:]@]+@[^[:space:]@]+\.[^[:space:]@]+$')),
  office_address text not null check(length(office_address) between 4 and 450),
  city text not null check(length(city) between 2 and 100),
  state text not null check(length(state) between 2 and 100),
  pins text[] not null check(cardinality(pins) between 1 and 250),
  delivery_type text not null check(delivery_type in ('local_courier','local_fleet','store_delivery')),
  charge_paise integer not null check(charge_paise>=0),
  days_min integer not null check(days_min between 0 and 60),
  days_max integer not null check(days_max between days_min and 60),
  tracking_website text check(tracking_website is null or (length(tracking_website)<=500 and
    tracking_website ~* '^https://[a-z0-9][a-z0-9.-]*([/?#][^[:space:][:cntrl:]\\]*)?$')),
  active boolean not null default true,
  remarks text not null default '' check(length(remarks)<=2000),
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);
create index delivery_partners_coverage on public.delivery_partners(lower(city),lower(state)) where active;
alter table public.delivery_partners enable row level security;
revoke all on public.delivery_partners from public,anon,authenticated,service_role;
alter table public.orders add column local_delivery_required boolean not null default false;

create function public.core_delivery_partner_admin(change jsonb default null, search text default '',
  status text default 'all', page integer default 1) returns jsonb
language plpgsql security definer set search_path='' as $$
declare old_partner public.delivery_partners; partner public.delivery_partners; partner_id uuid; pins_input text[];
begin
  if auth.uid() is null or not coalesce(auth.jwt()->>'aal'='aal2',false) or
    not (public.is_administrator() or public.has_permission('settings.manage')) then
    raise exception 'Settings authorization and MFA required' using errcode='42501';
  end if;
  if change is not null then
    if jsonb_typeof(change)<>'object' or octet_length(change::text)>12500 then raise exception 'Invalid partner details'; end if;
    partner_id:=nullif(change->>'id','')::uuid;
    if partner_id is not null then
      select * into strict old_partner from public.delivery_partners where id=partner_id for update;
      if old_partner.updated_at is distinct from (change->>'updated_at')::timestamptz
        then raise exception 'Delivery partner changed. Reload and try again.' using errcode='PT409'; end if;
    end if;

    if change->>'action'='deactivate' and partner_id is not null then
      update public.delivery_partners set active=false,updated_at=clock_timestamp() where id=partner_id returning * into partner;
    else
      if jsonb_typeof(change->'pins') is distinct from 'array' then raise exception 'Enter serviceable PIN codes'; end if;
      select array_agg(distinct trim(pin) order by trim(pin)) into pins_input from jsonb_array_elements_text(change->'pins') pin;
      if pins_input is null or cardinality(pins_input)>250 or exists(select 1 from unnest(pins_input) pin
        where pin is null or pin !~ '^[1-9][0-9]{5}$') then raise exception 'Enter up to 250 valid delivery PIN codes'; end if;
      insert into public.delivery_partners(id,name,contact_person,phone,email,office_address,city,state,pins,delivery_type,
        charge_paise,days_min,days_max,tracking_website,active,remarks,updated_at)
      values(coalesce(partner_id,gen_random_uuid()),trim(change->>'name'),trim(change->>'contact_person'),
        trim(change->>'phone'),nullif(trim(change->>'email'),''),trim(change->>'office_address'),trim(change->>'city'),
        trim(change->>'state'),pins_input,change->>'delivery_type',(change->>'charge_paise')::integer,
        (change->>'days_min')::integer,(change->>'days_max')::integer,nullif(trim(change->>'tracking_website'),''),
        coalesce((change->>'active')::boolean,true),coalesce(trim(change->>'remarks'),''),clock_timestamp())
      on conflict(id) do update set name=excluded.name,contact_person=excluded.contact_person,phone=excluded.phone,
        email=excluded.email,office_address=excluded.office_address,city=excluded.city,state=excluded.state,
        pins=excluded.pins,delivery_type=excluded.delivery_type,charge_paise=excluded.charge_paise,
        days_min=excluded.days_min,days_max=excluded.days_max,tracking_website=excluded.tracking_website,
        active=excluded.active,remarks=excluded.remarks,updated_at=excluded.updated_at returning * into partner;
    end if;
    -- Log changes without copying private contact information.
    insert into public.audit_logs(actor_id,action,table_name,record_id,old_data,new_data)
    values(auth.uid(),'core.delivery_partner','delivery_partners',partner.id::text,
      jsonb_build_object('active',old_partner.active,'updated_at',old_partner.updated_at),
      jsonb_build_object('active',partner.active,'updated_at',partner.updated_at));
    return to_jsonb(partner);
  end if;

  if status not in ('all','active','inactive') or page not between 1 and 10000 or length(search)>120
    then raise exception 'Invalid delivery partner search'; end if;
  return (with filtered as (
    select p.* from public.delivery_partners p where
      (status='all' or (p.active=(status='active'))) and strpos(lower(concat_ws(' ',p.name,p.city,p.state,array_to_string(p.pins,' '))),
        lower(trim(search)))>0
  ), visible as (select * from filtered order by lower(name),id limit 25 offset (page-1)*25)
  select jsonb_build_object('count',(select count(*) from filtered),
    'rows',coalesce(jsonb_agg(to_jsonb(visible) order by lower(name),id),'[]')) from visible);
end
$$;

create function public.core_check_local_delivery(method text, city text, region text, pin text, payment text)
returns boolean language sql stable security definer set search_path='' as $$
  select coalesce(payment in ('cod','cashfree') and exists(
    select 1 from public.core_shipping_pins rule join public.shipping_methods m on m.code=rule.method_code
    where m.is_active and rule.method_code=method and rule.pin=core_check_local_delivery.pin
      and (payment<>'cod' or rule.cod_enabled)
  ) and exists(
    select 1 from public.delivery_partners p where p.active and lower(p.city)=lower(trim(core_check_local_delivery.city))
      and lower(p.state)=lower(trim(region)) and core_check_local_delivery.pin=any(p.pins)
  ),false)
$$;

create function public.core_delivery_checkout(method text, city text, region text, pin text, payment text)
returns boolean language sql stable security definer set search_path='' as $$
  select (select auth.uid()) is not null and public.core_check_local_delivery(method,city,region,pin,payment)
$$;

create function public.core_storefront_cod_enabled() returns boolean
language sql stable security definer set search_path='' as $$
  select exists(select 1 from public.website_settings where key='cod_eligible' and value='true'::jsonb)
$$;

create function public.core_require_local_delivery() returns trigger
language plpgsql security definer set search_path='' as $$
declare pilot boolean; qualified uuid;
begin
  if new.checkout_intent is null then return new; end if;
  select enabled into pilot from public.core_fulfilment_config where singleton for share;
  new.local_delivery_required:=new.payment_method='cashfree' or (pilot and new.payment_method='cod');
  if new.local_delivery_required then
    perform 1 from public.core_shipping_pins r join public.shipping_methods m on m.code=r.method_code
      where r.method_code=new.delivery_method and r.pin=new.shipping_address->>'postal_code' and m.is_active
      and (new.payment_method<>'cod' or r.cod_enabled) for share of r,m;
    if not found then raise exception 'Delivery is unavailable for this PIN and payment method'; end if;
    select p.id into qualified from public.delivery_partners p where p.active
      and lower(p.city)=lower(trim(new.shipping_address->>'city')) and lower(p.state)=lower(trim(new.shipping_address->>'state'))
      and new.shipping_address->>'postal_code'=any(p.pins) order by p.id limit 1 for share;
    if qualified is null then raise exception 'Delivery is unavailable for this city, state and PIN' using errcode='PT422'; end if;
  end if;
  return new;
end
$$;
create trigger core_require_local_delivery before insert on public.orders
  for each row execute function public.core_require_local_delivery();

create function public.core_delivery_partners_for_order(target uuid) returns jsonb
language plpgsql stable security definer set search_path='' as $$
begin
  if not public.core_can_manage_orders() then raise exception 'Warehouse MFA required' using errcode='42501'; end if;
  return coalesce((select jsonb_agg(jsonb_build_object('id',p.id,'name',p.name,'city',p.city,'charge_paise',p.charge_paise,
    'days_min',p.days_min,'days_max',p.days_max) order by p.name,p.id)
    from public.orders o join public.core_fulfilments f on f.order_id=o.id join public.delivery_partners p
      on p.active and lower(p.city)=lower(trim(o.shipping_address->>'city')) and lower(p.state)=lower(trim(o.shipping_address->>'state'))
        and o.shipping_address->>'postal_code'=any(p.pins)
    where o.id=target),'[]');
end
$$;
revoke all on function public.core_delivery_partner_admin(jsonb,text,text,integer),
  public.core_check_local_delivery(text,text,text,text,text),public.core_delivery_checkout(text,text,text,text,text),
  public.core_storefront_cod_enabled(),public.core_require_local_delivery(),public.core_delivery_partners_for_order(uuid)
  from public,anon,authenticated,service_role;
grant execute on function public.core_delivery_partner_admin(jsonb,text,text,integer),
  public.core_delivery_checkout(text,text,text,text,text),public.core_storefront_cod_enabled(),
  public.core_delivery_partners_for_order(uuid) to authenticated;
commit;
