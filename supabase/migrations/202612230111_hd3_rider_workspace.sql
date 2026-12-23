begin;

-- Reuse LP2 membership/MFA and the existing settlement eligibility rules.
create function public.core_hd3_home() returns jsonb
language plpgsql stable security definer set search_path='' as $$
declare
  partner uuid := public.core_lp4_partner_required();
  today date := (statement_timestamp() at time zone 'Asia/Kolkata')::date;
  totals jsonb := public.core_lp4_dashboard(today,today);
  active jsonb := public.core_lp2_shipments('active');
  pickups jsonb := public.core_lp2_shipments('pickup');
  incoming jsonb := public.core_lp2_shipments('new');
begin
  return jsonb_build_object(
    'assigned', totals->'assigned',
    'pending_pickups', pickups->'count',
    'active', active->'count',
    'completed', totals->'completed',
    'eligible_paise', (select coalesce(sum((detail->>'amount_paise')::bigint),0)
      from public.core_lp4_report_rows where partner_id=partner and report='eligible_charges'),
    'current', coalesce(nullif(active#>'{rows,0}','null'),nullif(pickups#>'{rows,0}','null'),incoming#>'{rows,0}')
      - 'recipient' - 'instructions' - 'history'
  );
end
$$;

create function public.core_hd3_job_windows(targets uuid[]) returns jsonb
language plpgsql stable security definer set search_path='' as $$
declare partner uuid := public.core_lp4_partner_required();
begin
  if targets is null or cardinality(targets)>26 then
    raise exception 'Choose up to 26 assignments' using errcode='22023';
  end if;
  return coalesce((select jsonb_object_agg(a.id,jsonb_build_object(
    'starts_at',r.starts_at,'ends_at',r.ends_at,
    'hub',case when a.superseded_at is null and m.partner_id=partner and a.response<>'declined' then h.name end))
    from public.core_lp2_assignments a join public.shipments s on s.id=a.shipment_id
    join public.core_manual_shipment_details m on m.shipment_id=s.id
    join public.core_hd2_reservations r on r.order_id=s.order_id
    join public.core_hd1_hubs h on h.id=r.hub_id
    where a.partner_id=partner and a.id=any(targets)),'{}');
end
$$;

revoke all on function public.core_hd3_home(),public.core_hd3_job_windows(uuid[])
  from public,anon,authenticated,service_role;
grant execute on function public.core_hd3_home(),public.core_hd3_job_windows(uuid[]) to authenticated;

commit;
