begin;

create table public.core_logistics_partner_documents (
  id uuid primary key default gen_random_uuid(),
  partner_id uuid not null references public.delivery_partners(id),
  kind text not null check(kind in ('registration','gst','agreement','bank')),
  object_path text not null unique,
  recorded_by uuid not null references auth.users(id),
  created_at timestamptz not null default now()
);
alter table public.core_logistics_partner_documents enable row level security;
revoke all on public.core_logistics_partner_documents from public,anon,authenticated,service_role;
insert into storage.buckets(id,name,public,file_size_limit,allowed_mime_types)
values('logistics-partner-documents','logistics-partner-documents',false,10485760,array['application/pdf','image/jpeg','image/png','image/webp']);

create function public.core_logistics_can_manage_partners() returns boolean
language sql stable security definer set search_path='' as $$
  select auth.uid() is not null and coalesce(auth.jwt()->>'aal','')='aal2'
    and (public.is_administrator() or public.has_permission('settings.manage'))
$$;
revoke all on function public.core_logistics_can_manage_partners() from public,anon,authenticated,service_role;
grant execute on function public.core_logistics_can_manage_partners() to anon,authenticated;

create policy logistics_partner_doc_insert on storage.objects for insert to authenticated with check(
  bucket_id='logistics-partner-documents' and public.core_logistics_can_manage_partners() and (storage.foldername(name))[1]=auth.uid()::text);
create policy logistics_partner_doc_select on storage.objects for select to authenticated using(
  bucket_id='logistics-partner-documents' and public.core_logistics_can_manage_partners());
create policy logistics_partner_doc_read_guard on storage.objects as restrictive for select to anon,authenticated using(
  bucket_id<>'logistics-partner-documents' or public.core_logistics_can_manage_partners());
create policy logistics_partner_doc_insert_guard on storage.objects as restrictive for insert to anon,authenticated with check(
  bucket_id<>'logistics-partner-documents' or (public.core_logistics_can_manage_partners() and (storage.foldername(name))[1]=auth.uid()::text));
create policy logistics_partner_doc_update_guard on storage.objects as restrictive for update to anon,authenticated using(
  bucket_id<>'logistics-partner-documents') with check(bucket_id<>'logistics-partner-documents');
create policy logistics_partner_doc_delete_guard on storage.objects as restrictive for delete to anon,authenticated using(
  bucket_id<>'logistics-partner-documents');

create function public.core_logistics_partner_document(target uuid,change jsonb default null) returns jsonb
language plpgsql security definer set search_path='' as $$
declare path text; document uuid;
begin
  if not public.core_logistics_can_manage_partners() then raise exception 'Settings authorization and MFA required' using errcode='42501'; end if;
  if change is not null then
    path:=change->>'object_path';
    if not exists(select from storage.objects where bucket_id='logistics-partner-documents' and name=path
      and (storage.foldername(name))[1]=auth.uid()::text and (storage.foldername(name))[2]=target::text)
      then raise exception 'Upload the partner document first'; end if;
    insert into public.core_logistics_partner_documents(partner_id,kind,object_path,recorded_by)
    values(target,change->>'kind',path,auth.uid()) on conflict(object_path) do nothing returning id into document;
    if document is not null then
      insert into public.audit_logs(actor_id,action,table_name,record_id,new_data)
      values(auth.uid(),'logistics.partner_document','delivery_partners',target::text,jsonb_build_object('document_id',document,'kind',change->>'kind'));
    end if;
  end if;
  return coalesce((select jsonb_agg(to_jsonb(d) order by created_at desc) from public.core_logistics_partner_documents d
    where d.partner_id=target),'[]');
end
$$;

create function public.core_logistics_add_method(method text) returns void
language plpgsql security definer set search_path='' as $$
begin
  if not public.core_logistics_can_manage_partners() then raise exception 'Settings authorization and MFA required' using errcode='42501'; end if;
  if method not in ('standard','express','local') then raise exception 'Select a supported shipping method'; end if;
  insert into public.shipping_methods(code,name,is_active,charge_paise,estimated_days_min,estimated_days_max,sort_order)
  values(method,initcap(method)||' delivery',false,0,1,3,20) on conflict(code) do nothing;
  if found then
    insert into public.audit_logs(actor_id,action,table_name,record_id,new_data)
    values(auth.uid(),'logistics.add_method','shipping_methods',method,'{"is_active":false}');
  end if;
end
$$;

revoke all on function public.core_logistics_partner_document(uuid,jsonb),public.core_logistics_add_method(text)
  from public,anon,authenticated,service_role;
grant execute on function public.core_logistics_partner_document(uuid,jsonb),public.core_logistics_add_method(text) to authenticated;
commit;
