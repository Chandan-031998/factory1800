begin;

create function public.vendor_can_read_category_schema(category uuid)
returns boolean language sql stable security definer set search_path=''
as $$
  select auth.uid() is not null and exists (
    select from public.vendor_users member
    join public.vendors v on v.id=member.vendor_id and v.status='approved'
    join public.vendor_categories vc on vc.vendor_id=v.id and vc.approved_at is not null
    join public.categories permitted on permitted.id=vc.category_id and permitted.is_active
    join public.categories requested on requested.id=category and requested.is_active
    where member.user_id=auth.uid() and (permitted.id=requested.id or permitted.parent_id=requested.id)
  )
$$;

revoke all on function public.vendor_can_read_category_schema(uuid) from public,anon,authenticated;
grant execute on function public.vendor_can_read_category_schema(uuid) to authenticated;

create policy approved_vendor_attribute_read on public.category_attributes for select to authenticated
  using (is_active and public.vendor_can_read_category_schema(category_id));
create policy approved_vendor_attribute_group_read on public.category_attribute_groups for select to authenticated
  using (is_active and public.vendor_can_read_category_schema(category_id));
create policy approved_vendor_attribute_option_read on public.attribute_options for select to authenticated
  using (is_active and exists (
    select from public.category_attributes a where a.id=attribute_id and a.is_active
      and public.vendor_can_read_category_schema(a.category_id)
  ));

create function public.admin_vendor_category_attributes(category uuid)
returns jsonb language plpgsql stable security definer set search_path=''
as $$
begin
  perform public.require_vendor_admin();
  return jsonb_build_object(
    'attributes',coalesce((select jsonb_agg(to_jsonb(a) || jsonb_build_object(
      'options',coalesce((select jsonb_agg(to_jsonb(o) order by o.display_order,o.id)
        from public.attribute_options o where o.attribute_id=a.id and o.is_active),'[]'))
      order by a.display_order,a.name,a.id) from public.category_attributes a where a.category_id=category),'[]'),
    'groups',coalesce((select jsonb_agg(jsonb_build_object('id',g.id,'name',g.name) order by g.display_order,g.name)
      from public.category_attribute_groups g where g.category_id=category and g.is_active),'[]')
  );
end
$$;

create function public.admin_save_vendor_category_attribute(category uuid, attribute uuid, definition jsonb, choices jsonb)
returns uuid language plpgsql security definer set search_path=''
as $$
declare
  attribute_name text := btrim(definition->>'name');
  key_name text := btrim(definition->>'attribute_key');
  kind text := definition->>'input_type';
  group_key uuid := nullif(definition->>'group_id','')::uuid;
  rules jsonb := coalesce(definition->'validation_rules','{}');
  previous public.category_attributes;
  next_id uuid;
begin
  perform public.require_vendor_admin();
  perform 1 from public.categories where id=category for update;
  if not found then raise exception 'Category was not found'; end if;
  if nullif(attribute_name,'') is null or length(attribute_name)>120 or key_name is null or key_name !~ '^[a-z][a-z0-9_]{0,79}$'
    or kind is null or kind not in ('text','long_text','integer','decimal','currency','dropdown','multi_select','radio',
      'checkbox','boolean','date','colour','measurement','size','file')
    or length(coalesce(definition->>'unit',''))>32 or jsonb_typeof(rules)<>'object' then
    raise exception 'Enter a valid attribute name, key, type, unit and validation rules' using errcode='22023';
  end if;
  if group_key is not null and not exists (select from public.category_attribute_groups where id=group_key and category_id=category and is_active) then
    raise exception 'Select a group in this category';
  end if;
  if jsonb_typeof(choices) is distinct from 'array' or jsonb_array_length(choices)>100 then
    raise exception 'Enter up to 100 attribute options';
  end if;
  if kind in ('dropdown','multi_select','radio','size') and jsonb_array_length(choices)=0 then
    raise exception 'This input type requires at least one option';
  end if;
  if exists (
    select from jsonb_array_elements(choices) item
    where nullif(btrim(item->>'value'),'') is null or nullif(btrim(item->>'label'),'') is null
      or length(item->>'value')>120 or length(item->>'label')>120
  ) or (select count(distinct entry->>'value') from jsonb_array_elements(choices) entry)<>jsonb_array_length(choices) then
    raise exception 'Each option needs a unique, nonblank value and label of up to 120 characters';
  end if;

  if attribute is not null then
    select * into strict previous from public.category_attributes where id=attribute and category_id=category for update;
    if previous.attribute_key<>key_name or previous.input_type<>kind then
      raise exception 'Create a new attribute to change an existing key or input type';
    end if;
  end if;
  next_id := coalesce(attribute,gen_random_uuid());
  insert into public.category_attributes(id,category_id,group_id,attribute_key,name,input_type,unit,
    is_required,is_filterable,is_searchable,is_variant_attribute,is_active,display_order,validation_rules)
  values(next_id,category,group_key,key_name,attribute_name,kind,nullif(btrim(definition->>'unit'),''),
    coalesce((definition->>'is_required')::boolean,false),coalesce((definition->>'is_filterable')::boolean,false),
    coalesce((definition->>'is_searchable')::boolean,false),coalesce((definition->>'is_variant_attribute')::boolean,false),
    coalesce((definition->>'is_active')::boolean,true),greatest(0,coalesce((definition->>'display_order')::int,0)),rules)
  on conflict(id) do update set group_id=excluded.group_id,name=excluded.name,unit=excluded.unit,
    is_required=excluded.is_required,is_filterable=excluded.is_filterable,is_searchable=excluded.is_searchable,
    is_variant_attribute=excluded.is_variant_attribute,is_active=excluded.is_active,
    display_order=excluded.display_order,validation_rules=excluded.validation_rules;

  update public.attribute_options o set is_active=false where o.attribute_id=next_id and o.is_active
    and not exists (select from jsonb_array_elements(choices) item where item->>'value'=o.value);
  insert into public.attribute_options(attribute_id,value,label,display_order,is_active)
  select next_id,item->>'value',item->>'label',ordinality-1,true
  from jsonb_array_elements(choices) with ordinality as items(item,ordinality)
  on conflict(attribute_id,value) do update set label=excluded.label,display_order=excluded.display_order,is_active=true;

  insert into public.audit_logs(actor_id,action,table_name,record_id,old_data,new_data)
    values(auth.uid(),'vendor.category_attribute_saved','category_attributes',next_id::text,
      case when attribute is not null then to_jsonb(previous) end,
      jsonb_build_object('category_id',category,'definition',definition,'options',choices));
  return next_id;
end
$$;

revoke all on function public.admin_vendor_category_attributes(uuid) from public,anon,authenticated;
revoke all on function public.admin_save_vendor_category_attribute(uuid,uuid,jsonb,jsonb) from public,anon,authenticated;
grant execute on function public.admin_vendor_category_attributes(uuid) to authenticated;
grant execute on function public.admin_save_vendor_category_attribute(uuid,uuid,jsonb,jsonb) to authenticated;

commit;
