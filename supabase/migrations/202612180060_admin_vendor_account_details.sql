begin;

-- Extend the existing AAL2 profile with read-only details for independent review.
create or replace function public.admin_vendor_profile(target uuid)
returns jsonb language plpgsql stable security definer set search_path = ''
as $$
declare result jsonb;
begin
  perform public.require_vendor_admin();
  select jsonb_build_object(
    'account',to_jsonb(v) - 'created_by_user_id' || jsonb_build_object('owner_name',p.full_name),
    'requirements',public.vendor_review_requirements(v.id),
    'addresses',coalesce((select jsonb_agg(to_jsonb(a) - 'vendor_id' order by a.address_type,a.created_at) from public.vendor_addresses a where a.vendor_id=v.id),'[]'),
    'documents',coalesce((select jsonb_agg(to_jsonb(d)||jsonb_build_object(
        'request_reference',q.reference,'history',coalesce((select jsonb_agg(jsonb_build_object('action',l.action,
          'date',l.created_at,'note',l.new_data->>'note','status',l.new_data->>'status') order by l.id desc)
          from public.audit_logs l where l.table_name='vendor_documents' and l.record_id=d.id::text),'[]'))
      order by d.created_at desc,d.id) from public.vendor_document_rows(v.id) d
      left join public.vendor_category_requests q on q.id=d.category_request_id
      where q.state is distinct from 'draft'),'[]'),
    'categories',coalesce((select jsonb_agg(jsonb_build_object('id',c.id,'name',c.name,'is_active',c.is_active,'approved_at',vc.approved_at)
      order by c.name) from public.vendor_categories vc join public.categories c on c.id=vc.category_id where vc.vendor_id=v.id),'[]'),
    'bank_accounts',coalesce((select jsonb_agg(jsonb_build_object('id',b.id,'account_holder_name',b.account_holder_name,
      'bank_name',b.bank_name,'branch',b.branch,'account_on_file',nullif(btrim(b.encrypted_account_number),'') is not null,
      'status',case when reviewer.independent then b.status end,
      'masked_account_number',case when reviewer.independent and b.masked_account_number ~ '[0-9]{4}$'
        then '••••'||right(b.masked_account_number,4) end) order by b.created_at,b.id)
      from public.vendor_bank_accounts b where b.vendor_id=v.id),'[]'),
    'memberships',case when reviewer.independent then coalesce((select jsonb_agg(jsonb_build_object(
      'user_id',m.user_id,'role',m.role,'created_at',m.created_at,
      'is_account_creator',coalesce(m.user_id=v.created_by_user_id,false))
      order by (m.role='owner') desc,m.created_at,m.user_id)
      from public.vendor_users m where m.vendor_id=v.id),'[]') end,
    'agreements',coalesce((select jsonb_agg(jsonb_build_object('id',a.id,'agreement_version',a.agreement_version,'accepted_at',a.accepted_at)
      order by a.accepted_at desc) from public.vendor_agreements a where a.vendor_id=v.id),'[]'),
    'activity',coalesce((select jsonb_agg(to_jsonb(a) order by a.created_at desc) from (
      select l.id,l.created_at,l.action,l.actor_id,l.new_data->>'note' as note
      from public.audit_logs l where l.action like 'vendor.%' and (
        (l.table_name='vendors' and l.record_id=v.id::text) or l.new_data->>'vendor_id'=v.id::text
      )
      order by l.created_at desc limit 100
    ) a),'[]')
  ) into strict result
  from public.vendors v left join public.profiles p on p.id=v.created_by_user_id
  cross join lateral (
    select v.created_by_user_id is distinct from auth.uid()
      and not coalesce(public.is_vendor_member(v.id),false) as independent
  ) reviewer
  where v.id=target;
  return result;
end
$$;

commit;
