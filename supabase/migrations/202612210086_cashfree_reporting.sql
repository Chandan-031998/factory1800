begin;

create table public.cashfree_settlements (
  id text primary key,
  status text not null,
  utr text,
  processed_at timestamptz,
  gross_paise integer not null,
  net_paise integer not null,
  gateway_fee_paise integer not null,
  gateway_tax_paise integer not null,
  settlement_fee_paise integer not null,
  settlement_tax_paise integer not null,
  adjustment_paise integer not null,
  split_fee_paise integer not null,
  split_tax_paise integer not null,
  vendor_commission_paise integer not null,
  checked_at timestamptz not null default now(),
  check(status<>'SUCCESS' or processed_at is not null)
);
alter table public.cashfree_settlements enable row level security;
revoke all on public.cashfree_settlements from public,anon,authenticated;

create function public.cashfree_record_settlements(entries jsonb) returns integer
language plpgsql security definer set search_path='' as $$
declare changed integer;
begin
  if jsonb_array_length(entries)>25 then raise exception 'Settlement page exceeds limit'; end if;
  insert into public.cashfree_settlements(id,status,utr,processed_at,gross_paise,net_paise,gateway_fee_paise,gateway_tax_paise,
    settlement_fee_paise,settlement_tax_paise,adjustment_paise,split_fee_paise,split_tax_paise,vendor_commission_paise)
    select id,status,utr,processed_at,gross_paise,net_paise,gateway_fee_paise,gateway_tax_paise,
      settlement_fee_paise,settlement_tax_paise,adjustment_paise,split_fee_paise,split_tax_paise,vendor_commission_paise
    from jsonb_populate_recordset(null::public.cashfree_settlements,entries)
  on conflict(id) do update set status=excluded.status,utr=excluded.utr,processed_at=excluded.processed_at,
    gross_paise=excluded.gross_paise,net_paise=excluded.net_paise,gateway_fee_paise=excluded.gateway_fee_paise,
    gateway_tax_paise=excluded.gateway_tax_paise,settlement_fee_paise=excluded.settlement_fee_paise,
    settlement_tax_paise=excluded.settlement_tax_paise,adjustment_paise=excluded.adjustment_paise,
    split_fee_paise=excluded.split_fee_paise,split_tax_paise=excluded.split_tax_paise,
    vendor_commission_paise=excluded.vendor_commission_paise,checked_at=now()
  where public.cashfree_settlements.status<>'SUCCESS' or excluded.status='SUCCESS';
  get diagnostics changed=row_count;
  return changed;
end
$$;

revoke all on function public.cashfree_record_settlements(jsonb) from public,anon,authenticated;
grant execute on function public.cashfree_record_settlements(jsonb) to service_role;

alter function public.admin_dashboard(timestamptz,timestamptz) rename to core_admin_dashboard_ledger;
revoke all on function public.core_admin_dashboard_ledger(timestamptz,timestamptz) from public,anon,authenticated;

create function public.admin_dashboard(
  p_from timestamptz default now()-interval '30 days',p_to timestamptz default now()
) returns jsonb language plpgsql stable security definer set search_path='' as $$
declare totals jsonb;
begin
  totals:=public.core_admin_dashboard_ledger(p_from,p_to);
  return totals||jsonb_build_object(
    'cashfreeCollections',coalesce((select sum(amount_paise) from public.payments
      where provider='cashfree' and status in ('paid','partially_refunded','refunded')
        and created_at>=p_from and created_at<p_to),0),
    'cashfreePendingRefunds',coalesce((select sum(amount_paise) from public.cashfree_refund_requests
      where state in ('requested','processing') and created_at>=p_from and created_at<p_to),0),
    'cashfreePaymentExceptions',(select count(*) from public.cashfree_exceptions where recorded_at>=p_from and recorded_at<p_to),
    'cashfreeSettlements',(select sum(net_paise) from public.cashfree_settlements
      where status='SUCCESS' and processed_at>=p_from and processed_at<p_to),
    'cashfreeSettlementGatewayFees',(select sum(gateway_fee_paise) from public.cashfree_settlements
      where status='SUCCESS' and processed_at>=p_from and processed_at<p_to),
    'cashfreeSettlementGatewayTaxes',(select sum(gateway_tax_paise) from public.cashfree_settlements
      where status='SUCCESS' and processed_at>=p_from and processed_at<p_to),
    'cashfreeSettlementFees',(select sum(settlement_fee_paise+split_fee_paise+vendor_commission_paise) from public.cashfree_settlements
      where status='SUCCESS' and processed_at>=p_from and processed_at<p_to),
    'cashfreeSettlementTaxes',(select sum(settlement_tax_paise+split_tax_paise) from public.cashfree_settlements
      where status='SUCCESS' and processed_at>=p_from and processed_at<p_to),
    'cashfreeSettlementAdjustments',(select sum(adjustment_paise) from public.cashfree_settlements
      where status='SUCCESS' and processed_at>=p_from and processed_at<p_to));
end
$$;
revoke all on function public.admin_dashboard(timestamptz,timestamptz) from public,anon,authenticated;
grant execute on function public.admin_dashboard(timestamptz,timestamptz) to authenticated;
commit;
