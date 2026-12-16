-- Use the existing immutable Studio price record and acceptance/payment gates for fixed-price customization.
begin;

alter table public.product_customisation_settings add column fixed_customer_price_paise bigint
  check (fixed_customer_price_paise between 1 and 10000000000);
alter table public.customisation_quotations add column pricing_basis text not null default 'quoted'
  check (pricing_basis in ('quoted','configured'));

create function public.admin_studio_configured_price(target uuid)
returns jsonb language plpgsql stable security definer set search_path = '' as $$
begin
  if not coalesce(public.customisation_admin(),false) then raise exception 'Administrator verification required' using errcode='42501'; end if;
  return (
    select jsonb_build_object('unit_price_paise',s.fixed_customer_price_paise,
      'tax_bps',public.commerce_setting_int('tax_rate_basis_points',0),'production_days',s.production_days)
    from public.customisation_requests r join public.product_customisation_settings s on s.product_id=r.product_id
    join public.products p on p.id=r.product_id
    where r.id=target and r.status='under_review' and r.customisation_type='existing' and r.quantity=1
      and p.status='published' and s.is_active and s.fixed_customer_price_paise is not null and s.production_days is not null
      and not exists(select from public.customisation_quotations q where q.request_id=r.id and q.status in ('draft','sent','accepted'))
  );
end
$$;

create function public.admin_send_studio_configured_price(target uuid, expected_unit_price_paise bigint)
returns uuid language plpgsql security definer set search_path = '' as $$
declare
  r public.customisation_requests%rowtype;
  price jsonb;
  invoice uuid;
  revision text;
begin
  if not coalesce(public.customisation_admin(),false) then raise exception 'Administrator verification required' using errcode='42501'; end if;
  select * into strict r from public.customisation_requests where id=target for update;
  if r.customer_id=auth.uid() then raise exception 'Use an independent administrator' using errcode='42501'; end if;
  select id into invoice from public.customisation_quotations where request_id=target and pricing_basis='configured'
    and status in ('sent','accepted') and subtotal_paise=expected_unit_price_paise;
  if invoice is not null then return invoice; end if;
  perform from public.product_customisation_settings where product_id=r.product_id for share;
  price := public.admin_studio_configured_price(target);
  if price is null or (price->>'unit_price_paise')::bigint is distinct from expected_unit_price_paise then
    raise exception 'The configured price is unavailable or changed. Review the current price.' using errcode='22023';
  end if;
  invoice := (public.customisation_workflow_action(target,'save_quote',jsonb_build_object(
    'items',jsonb_build_array(jsonb_build_object('component','customisation','description','Configured price for one customized product',
      'quantity',1,'unit_price_paise',expected_unit_price_paise,'unit_internal_paise',0)),
    'production_days',price->'production_days','tax_bps',price->'tax_bps'
  ))->>'id')::uuid;
  update public.customisation_quotations set pricing_basis='configured' where id=invoice;
  -- Preserve the established JSON timestamp comparison used for draft delivery.
  select to_jsonb(updated_at)#>>'{}' into revision from public.customisation_quotations where id=invoice;
  perform public.customisation_workflow_action(target,'send_quote',jsonb_build_object('id',invoice,'updated_at',revision));
  update public.notifications set title='Your Custom Studio price is ready to confirm'
    where user_id=r.customer_id and type='studio.send_quote' and data->>'customisation_request_id'=target::text and created_at=now();
  return invoice;
end
$$;
create or replace function public.studio_quote_json(q public.customisation_quotations)
returns jsonb language sql stable security definer set search_path = ''
as $$
  select jsonb_build_object(
    'id',q.id,'request_id',q.request_id,'version',q.version,'number',q.number,'status',q.status,'pricing_basis',q.pricing_basis,
    'quotation_date',q.quotation_date,'valid_until',q.valid_until,'production_days',q.production_days,
    'estimated_delivery',q.estimated_delivery,'terms',q.terms,'advance_bps',q.advance_bps,'tax_bps',q.tax_bps,
    'discount_paise',q.discount_paise,'subtotal_paise',q.subtotal_paise,'tax_paise',q.tax_paise,'total_paise',q.total_paise,
    'advance_paise',q.advance_paise,'remaining_paise',q.remaining_paise,'customer_name',q.customer_name,
    'product_name',q.product_name,'request_reference',q.request_reference,'sent_at',q.sent_at,
    'customer_decision_at',q.customer_decision_at,'customer_comment',q.customer_comment,
    'items',coalesce((select jsonb_agg(jsonb_build_object(
      'id',i.id,'component',i.component,'description',i.description,'quantity',i.quantity,
      'unit_price_paise',i.unit_price_paise,'line_total_paise',i.line_total_paise
    ) order by i.sort_order) from public.customisation_quotation_items i where i.quotation_id=q.id),'[]')
  )
$$;

create function public.admin_select_studio_agreed_supplier(target uuid, assignment uuid, agreed_supply_paise bigint, production_days integer, agreement text)
returns void language plpgsql security definer set search_path = '' as $$
declare
  r public.customisation_requests%rowtype;
  a public.customisation_vendor_assignments%rowtype;
  price_id uuid;
  today date := timezone('Asia/Kolkata',now())::date;
  version integer;
begin
  if not coalesce(public.customisation_admin(),false) then raise exception 'Administrator verification required' using errcode='42501'; end if;
  if not coalesce(agreed_supply_paise between 1 and 10000000000,false) or
    not coalesce(production_days between 1 and 730,false) or length(coalesce(btrim(agreement),'')) not between 5 and 4000 then
    raise exception 'Enter the agreed supply price, production time and approval reference';
  end if;
  select * into strict r from public.customisation_requests where id=target for update;
  select * into strict a from public.customisation_vendor_assignments where id=assignment and request_id=target for update;
  perform public.require_vendor_admin(a.vendor_id);
  if a.status='selected' and exists(
    select from public.customisation_vendor_quotations where id=a.latest_quote_id and total_paise=agreed_supply_paise
      and terms=btrim(agreement)
  ) then return; end if;
  if a.status<>'accepted' or a.quote_deadline<today or r.quantity<>1 or r.customer_id=auth.uid() or not exists(
    select from public.customisation_quotations where request_id=target and pricing_basis='configured' and status in ('sent','accepted')
  ) then raise exception 'An accepted vendor assignment and a configured customer price are required'; end if;
  select coalesce(max(q.version),0)+1 into version from public.customisation_vendor_quotations q where q.assignment_id=a.id;
  insert into public.customisation_vendor_quotations(assignment_id,version,total_paise,production_days,minimum_quantity,
    valid_until,estimated_completion_on,terms,created_by)
    values(a.id,version,agreed_supply_paise,production_days,1,a.quote_deadline,today+production_days,btrim(agreement),auth.uid())
    returning id into price_id;
  insert into public.customisation_vendor_quotation_items(quotation_id,component,amount_paise)
    values(price_id,'manufacturing',agreed_supply_paise),(price_id,'material',0),(price_id,'customisation',0);
  update public.customisation_vendor_assignments set latest_quote_id=price_id,status='quoted',updated_at=now() where id=a.id;
  perform public.studio_assignment_action(target,'select_vendor',jsonb_build_object('assignment_id',a.id));
  insert into public.audit_logs(actor_id,action,table_name,record_id,new_data)
    values(auth.uid(),'studio.agreed_supply_price','customisation_vendor_quotations',price_id::text,
      jsonb_build_object('assignment_id',a.id,'agreed_supply_paise',agreed_supply_paise,'agreement',btrim(agreement)));
end
$$;
revoke all on function public.admin_select_studio_agreed_supplier(uuid,uuid,bigint,integer,text) from public,anon,authenticated;
grant execute on function public.admin_select_studio_agreed_supplier(uuid,uuid,bigint,integer,text) to authenticated;

revoke all on function public.admin_studio_configured_price(uuid),public.admin_send_studio_configured_price(uuid,bigint) from public,anon,authenticated;
grant execute on function public.admin_studio_configured_price(uuid),public.admin_send_studio_configured_price(uuid,bigint) to authenticated;

commit;
