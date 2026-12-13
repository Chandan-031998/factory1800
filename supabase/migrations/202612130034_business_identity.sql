insert into public.website_settings(key, value, is_public, description)
values
  ('business_identity', '{
    "brand_name":"Factory1800","tagline":"The Art of Draping","parent_brand":"Arha Groups",
    "legal_name":"ARHA GROUPS (OPC) PRIVATE LIMITED","parent_website":"https://arhagroups.com/",
    "constitution":"One Person Company (OPC) Private Limited"
  }'::jsonb, true, 'Public business disclosures'),
  ('business_invoice_series', '"F1800"'::jsonb, false, 'Factory1800 invoice series')
on conflict (key) do nothing;

create function public.can_manage_business() returns boolean
language sql stable security definer set search_path = ''
as $$
  select coalesce(auth.jwt()->>'aal' = 'aal2' and
    (public.is_administrator() or public.has_permission('settings.manage')), false);
$$;
revoke all on function public.can_manage_business() from public;
grant execute on function public.can_manage_business() to authenticated;

-- Reserve these keys for the audited update path.
create policy business_settings_insert_guard on public.website_settings as restrictive for insert to authenticated
with check (key not in ('business_identity','business_invoice_series'));
create policy business_settings_update_guard on public.website_settings as restrictive for update to authenticated
using (key not in ('business_identity','business_invoice_series'))
with check (key not in ('business_identity','business_invoice_series'));
create policy business_settings_delete_guard on public.website_settings as restrictive for delete to authenticated
using (key not in ('business_identity','business_invoice_series'));

create function public.save_business_setting(setting_key text, payload jsonb, expected_updated_at timestamptz)
returns void language plpgsql security definer set search_path = ''
as $$
declare
  old_row public.website_settings;
  entry record;
  value_text text;
begin
  if not public.can_manage_business() then raise exception 'Business settings access denied' using errcode='42501'; end if;
  if setting_key = 'business_invoice_series' then
    if jsonb_typeof(payload) <> 'string' or coalesce(payload #>> '{}','') !~ '^[A-Z0-9]{1,5}$' then
      raise exception 'Use one to five uppercase letters or digits for the invoice series';
    end if;
  elsif setting_key = 'business_identity' then
    if jsonb_typeof(payload) <> 'object' then raise exception 'Invalid disclosure fields'; end if;
    for entry in select * from jsonb_each(payload) loop
      if entry.key not in ('brand_name','tagline','parent_brand','legal_name','parent_website','constitution',
        'registered_office','principal_address','branch_addresses','return_address','cin','gstin','business_email',
        'support_email','support_mobile','telephone','fax','support_hours','grievance_name','grievance_designation',
        'grievance_email','grievance_mobile','grievance_telephone','instagram','facebook','pinterest','youtube')
        or jsonb_typeof(entry.value) <> 'string' then
        raise exception 'Invalid disclosure field';
      end if;
      value_text := entry.value #>> '{}';
      if length(value_text) > 1800 then raise exception 'Disclosure field is too long'; end if;
      if entry.key in ('brand_name','tagline','parent_brand','legal_name','parent_website','constitution') and btrim(value_text) = '' then
        raise exception 'Complete the supplied brand and company identity';
      end if;
      if value_text = '' then continue; end if;
      if entry.key in ('parent_website','instagram','facebook','pinterest','youtube') and value_text !~ '^https://[A-Za-z0-9.-]+([/?#][^[:space:]]*)?$' then
        raise exception 'Enter a valid HTTPS website';
      end if;
      if entry.key in ('business_email','support_email','grievance_email') and value_text !~ '^[^[:space:]@]+@[^[:space:]@]+\.[^[:space:]@]+$' then
        raise exception 'Enter a valid email address';
      end if;
      if entry.key in ('support_mobile','telephone','fax','grievance_mobile','grievance_telephone')
        and value_text !~ '^\+?[0-9][0-9 ()-]{5,23}$' then raise exception 'Enter a valid contact number'; end if;
      if entry.key = 'cin' and value_text !~ '^[LU][0-9]{5}[A-Z]{2}[0-9]{4}[A-Z]{3}[0-9]{6}$' then
        raise exception 'Enter a valid CIN format';
      end if;
      if entry.key = 'gstin' and value_text !~ '^[0-9]{2}[A-Z]{5}[0-9]{4}[A-Z][1-9A-Z]Z[0-9A-Z]$' then
        raise exception 'Enter a valid GSTIN format';
      end if;
    end loop;
    if not payload ?& array['brand_name','tagline','parent_brand','legal_name','parent_website','constitution'] then
      raise exception 'Complete the supplied brand and company identity';
    end if;
    select coalesce(jsonb_object_agg(key,value),'{}') into payload from jsonb_each(payload) where value <> '""';
  else
    raise exception 'Unknown business setting';
  end if;
  select * into strict old_row from public.website_settings where key = setting_key for update;
  if old_row.updated_at is distinct from expected_updated_at then
    raise exception 'Settings have changed. Reload before saving.' using errcode='40001';
  end if;
  if old_row.value is distinct from payload then
    update public.website_settings set value=payload, updated_by=auth.uid() where key=setting_key;
    insert into public.audit_logs(actor_id,action,table_name,record_id,old_data,new_data)
    values(auth.uid(),'update','website_settings',setting_key,old_row.value,payload);
  end if;
end;
$$;
revoke all on function public.save_business_setting(text,jsonb,timestamptz) from public;
grant execute on function public.save_business_setting(text,jsonb,timestamptz) to authenticated;

create function public.business_policy_admin(page_slug text, payload jsonb default null)
returns jsonb language plpgsql security definer set search_path = ''
as $$
declare
  previous public.content_pages;
  result public.content_pages;
  effective_date date;
  approved boolean;
begin
  if not public.can_manage_business() then raise exception 'Business settings access denied' using errcode='42501'; end if;
  if page_slug not in ('privacy','terms','shipping','returns','cancellation','exchange-policy','customisation-policy',
    'grievance-redressal','vendor-terms','intellectual-property-policy','cookie-policy') then raise exception 'Unknown policy'; end if;
  perform pg_advisory_xact_lock(hashtextextended('business-policy:'||page_slug, 0));
  select * into previous from public.content_pages where slug=page_slug for update;
  if payload is null then return to_jsonb(previous); end if;
  if previous.updated_at is distinct from (payload->>'expected_updated_at')::timestamptz then
    raise exception 'Policy has changed. Reload before saving.' using errcode='40001';
  end if;
  approved := coalesce((payload->>'approved')::boolean,false);
  effective_date := nullif(payload->>'effective_date','')::date;
  if coalesce(length(btrim(payload->>'title')),0) not between 1 and 160
    or coalesce(length(btrim(payload->>'text')),0) not between 1 and 30000
    or (approved and effective_date is null) then
    raise exception 'Enter policy content and an effective date before publishing';
  end if;
  insert into public.content_pages(slug,title,excerpt,body,is_published,published_at)
  values(page_slug,btrim(payload->>'title'),nullif(btrim(payload->>'excerpt'),''),
    jsonb_build_object('text',btrim(payload->>'text'),'legal_reviewed',approved,'effective_date',effective_date),
    approved,case when approved then greatest(now(),effective_date::timestamp at time zone 'Asia/Kolkata') end)
  on conflict(slug) do update set title=excluded.title,excerpt=excluded.excerpt,body=excluded.body,
    is_published=excluded.is_published,published_at=excluded.published_at
  returning * into result;
  insert into public.audit_logs(actor_id,action,table_name,record_id,old_data,new_data)
  values(auth.uid(),'save legal policy','content_pages',page_slug,to_jsonb(previous),to_jsonb(result));
  return to_jsonb(result);
end;
$$;
revoke all on function public.business_policy_admin(text,jsonb) from public;
grant execute on function public.business_policy_admin(text,jsonb) to authenticated;
