begin;

-- The correction relies on the column UPDATE allowlist and restrictive RLS
-- introduced by 057. Fail closed if the browser cutover is absent.
do $$
begin
  if not exists (
    select from pg_catalog.pg_policy p join pg_catalog.pg_class c on c.oid=p.polrelid
    where c.oid='public.vendors'::regclass and c.relrowsecurity
      and p.polname='vendor_browser_account_update' and not p.polpermissive and p.polcmd='w'
  ) or exists (
    select from pg_catalog.pg_attribute a
    where a.attrelid='public.vendors'::regclass and a.attnum>0 and not a.attisdropped
      and a.attname not in ('business_name','store_name','business_description','business_type',
        'year_established','website_url','business_email','business_phone','logo_url','banner_url','onboarding_step')
      and pg_catalog.has_column_privilege('authenticated',a.attrelid,a.attnum,'UPDATE')
  ) then
    raise exception 'Apply the 057 Vendor profile column grants and restrictive policy before 059';
  end if;
end
$$;

-- Both inherited permissive profile policies require draft or pending status
-- on the updated row. Add an independent, member-scoped path for rejected rows.
create policy vendor_browser_rejected_profile_update on public.vendors
as permissive for update to authenticated
using (status='rejected' and public.is_vendor_member(id))
with check (status='rejected' and public.is_vendor_member(id));

create or replace function public.vendor_onboarding_status(target uuid)
returns jsonb language plpgsql stable security definer set search_path=''
as $$
declare v public.vendors; blockers text[];
begin
  if not public.vendor_verification_member(target) then raise exception 'Vendor unavailable' using errcode='42501'; end if;
  select * into strict v from public.vendors where id=target;
  blockers:=public.vendor_onboarding_submission_blockers(target);
  return jsonb_build_object('id',target,'status',v.status,'store_name',v.store_name,'business_name',v.business_name,
    'onboarding_step',v.onboarding_step,'completed',v.onboarding_completed,'updated_at',v.updated_at,
    'submitted_at',v.submitted_at,'reviewed_at',v.reviewed_at,'remarks',v.verification_remarks,
    'submission_blockers',blockers,'review_blockers',public.vendor_review_requirements(target),
    'can_edit',v.status in ('draft','pending_verification')
      or (v.status='rejected' and coalesce(public.is_vendor_member(target),false)),
    'can_upload',(public.vendor_verification_storage(target)->>'can_upload')::boolean,
    'can_submit',v.created_by_user_id=auth.uid() and v.status in ('draft','rejected') and cardinality(blockers)=0,
    'bank_on_file',exists(select from public.vendor_bank_accounts b where b.vendor_id=target and nullif(btrim(b.encrypted_account_number),'') is not null),
    'history',coalesce((select jsonb_agg(row_to_json(e) order by e.created_at desc,e.id desc) from (
      select l.id,l.created_at,l.action,l.old_data->>'status' as from_status,l.new_data->>'status' as status,l.new_data->>'note' as note
      from public.audit_logs l where l.table_name='vendors' and l.record_id=target::text and l.action like 'vendor.%'
      order by l.created_at desc,l.id desc limit 100
    ) e),'[]'));
end
$$;

commit;
