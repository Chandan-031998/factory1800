-- Migration 020 defines admin as the sole privileged application role.
begin;

create or replace function public.studio_commerce_notify() returns trigger language plpgsql security definer set search_path='' as $$
declare p public.customisation_production_orders; r public.customisation_requests; x uuid; target uuid; vendor uuid; name text; source text;
begin
  if tg_table_name='customisation_requests' then
    if old.status is not distinct from new.status then return null; end if;
    name:=case new.status when 'submitted' then 'submitted' when 'quotation_accepted' then 'quotation_accepted'
      when 'quotation_rejected' then 'quotation_rejected' when 'design_approved' then 'design_approved' end;
    if name is null then return null; end if;
    select id::text into source from public.customisation_status_history where request_id=new.id and status=new.status order by created_at desc,id desc limit 1;
    for x in select ur.user_id from public.user_roles ur join public.roles e on e.id=ur.role_id where e.code='admin' loop
      perform public.studio_notice(x,name,coalesce(source,new.id::text),new.id);
    end loop;
    return null;
  elsif tg_table_name='customisation_vendor_assignments' then
    for x in select u.user_id from public.vendor_users u where u.vendor_id=new.vendor_id loop
      perform public.studio_notice(x,'assignment',new.id::text,new.request_id,new.vendor_id);
    end loop;
    return null;
  elsif tg_table_name='customisation_production_orders' then
    select * into r from public.customisation_requests where id=new.request_id;
    if new.verified_payment_paise>0 then perform public.studio_notice(r.customer_id,'advance',new.id::text,r.id); end if;
    if exists(select from public.customisation_quotations where id=new.quotation_id and new.verified_payment_paise<total_paise) then
      perform public.studio_notice(r.customer_id,'balance_due',new.id::text,r.id);
    end if;
    return null;
  elsif tg_table_name='customisation_shipments' then
    select request_id into target from public.customisation_production_orders where id=new.production_id;
    if new.dispatched_on is not null and (tg_op='INSERT' or old.dispatched_on is null) then name:='dispatch'; end if;
    if new.delivered_on is not null and (tg_op='INSERT' or old.delivered_on is null) then name:='deliver'; end if;
  elsif tg_table_name='customisation_quality_inspections' then
    select request_id into target from public.customisation_production_orders where id=new.production_id;
    if new.status='passed' and old.status<>'passed' then name:='quality'; end if;
  elsif tg_table_name='customisation_production_updates' then
    select request_id into target from public.customisation_production_orders where id=new.production_id;
    if new.kind='extension' and new.review_status='approved' and old.review_status<>'approved' then name:='delay'; end if;
  elsif tg_table_name='customisation_vendor_settlements' then
    if new.outstanding_paise=0 and old.outstanding_paise>0 then
      select request_id into target from public.customisation_production_orders where id=new.production_id;
      for x in select u.user_id from public.vendor_users u where u.vendor_id=new.vendor_id loop
        perform public.studio_notice(x,'settled',new.id::text||':'||new.paid_paise,target,new.vendor_id);
      end loop;
    end if;
    return null;
  elsif tg_table_name='customisation_order_service_requests' then
    target:=new.request_id;
    if tg_op='INSERT' then
      for x in select ur.user_id from public.user_roles ur join public.roles e on e.id=ur.role_id where e.code='admin' loop
        perform public.studio_notice(x,'support_received',new.id::text,target);
      end loop;
      return null;
    elsif new.status is distinct from old.status then name:='support'; end if;
  end if;
  if name is not null then
    select * into r from public.customisation_requests where id=target;
    perform public.studio_notice(r.customer_id,name,coalesce(to_jsonb(new)->>'id',target::text),target);
  end if;
  return null;
end $$;
revoke all on function public.studio_commerce_notify() from public, anon, authenticated;

commit;
