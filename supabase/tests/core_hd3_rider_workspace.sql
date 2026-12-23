\ir core_hd2_same_day_delivery.sql

begin;
select pg_temp.ok(not has_function_privilege('anon','public.core_hd3_home()','execute')
  and not has_function_privilege('service_role','public.core_hd3_job_windows(uuid[])','execute'),
  'HD3 reads require an authenticated portal session');
insert into context
select 'hd3-eligible',coalesce(sum((detail->>'amount_paise')::bigint),0)::text
from public.core_lp4_report_rows where partner_id=pg_temp.uid(1110) and report='eligible_charges';

set local role authenticated;
select pg_temp.actor(1100,'aal2');
select pg_temp.ok(public.core_hd3_home()->>'eligible_paise'=pg_temp.v('hd3-eligible'),
  'rider home reflects actual unsettled eligible fees');
select pg_temp.ok(public.core_hd3_home()->>'active'=public.core_lp2_shipments('active')->>'count'
  and public.core_hd3_home()->>'pending_pickups'=public.core_lp2_shipments('pickup')->>'count',
  'rider home uses operational queue counts');
select pg_temp.ok(
  public.core_hd3_job_windows(array[pg_temp.assignment(1103,1),pg_temp.assignment(1103,2)])
    #>>array[pg_temp.assignment(1103,2)::text,'starts_at']
  =pg_temp.v('hd2-quote-c')::jsonb#>>'{delivery_promise,starts_at}',
  'own historical split parcel retains the original promised delivery window');
select pg_temp.denied($$select public.core_hd3_job_windows(array_fill(pg_temp.uid(1),array[27]))$$,'22023');

select pg_temp.actor(11,'aal2');
select pg_temp.ok(public.core_hd3_job_windows(array[pg_temp.assignment(1103,1)])='{}'::jsonb,
  'another enrolled partner cannot read the rider promise');
select pg_temp.actor(1100);
select pg_temp.denied($$select public.core_hd3_home()$$,'42501');
select pg_temp.actor(1103,'aal2');
select pg_temp.denied($$select public.core_hd3_home()$$,'42501');

reset role;
update public.delivery_partners set active=false,suspended_at=now() where id=pg_temp.uid(1110);
set local role authenticated;
select pg_temp.actor(1100,'aal2');
select pg_temp.denied($$select public.core_hd3_job_windows(array[pg_temp.assignment(1103,1)])$$,'42501');
rollback;
