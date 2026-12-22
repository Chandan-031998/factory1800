begin;

alter function public.core_shipping_settings(jsonb) rename to core_shipping_settings_base;
revoke all on function public.core_shipping_settings_base(jsonb) from public,anon,authenticated,service_role;

create function public.core_shipping_settings(p_change jsonb default null) returns jsonb
language plpgsql security definer set search_path='' as $$
declare base jsonb; minimum_days integer; maximum_days integer; previous jsonb;
begin
  base:=public.core_shipping_settings_base(p_change);
  if p_change->>'kind'='method' and (p_change?'estimated_days_min' or p_change?'estimated_days_max') then
    minimum_days:=(p_change->>'estimated_days_min')::integer;
    maximum_days:=(p_change->>'estimated_days_max')::integer;
    if minimum_days is null or maximum_days is null or minimum_days not between 0 and 60
      or maximum_days not between minimum_days and 60 then raise exception 'Enter a valid delivery estimate'; end if;
    select jsonb_build_object('estimated_days_min',m.estimated_days_min,'estimated_days_max',m.estimated_days_max)
      into previous from public.shipping_methods m where m.code=p_change->>'code' for update;
    update public.shipping_methods set estimated_days_min=minimum_days,estimated_days_max=maximum_days,updated_at=now()
      where code=p_change->>'code';
    insert into public.audit_logs(actor_id,action,table_name,record_id,old_data,new_data)
      values(auth.uid(),'core.delivery_eta','shipping_methods',p_change->>'code',previous,
        jsonb_build_object('estimated_days_min',minimum_days,'estimated_days_max',maximum_days));
  end if;
  return jsonb_set(base,'{methods}',coalesce((select jsonb_agg(j.value||jsonb_build_object(
    'estimated_days_min',m.estimated_days_min,'estimated_days_max',m.estimated_days_max
  ) order by j.position) from jsonb_array_elements(base->'methods') with ordinality j(value,position)
    join public.shipping_methods m on m.code=j.value->>'code'),'[]'));
end
$$;
revoke all on function public.core_shipping_settings(jsonb) from public,anon,authenticated,service_role;
grant execute on function public.core_shipping_settings(jsonb) to authenticated;
commit;
