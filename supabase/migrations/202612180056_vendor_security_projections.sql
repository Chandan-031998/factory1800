begin;

-- Publish replacement contracts before restricting the old browser grants.
create function public.vendor_fulfilment_list(
  target uuid default null, page_size integer default 25,
  before_created_at timestamptz default null, before_id uuid default null
)
returns table (
  id uuid, vendor_id uuid, order_number text, status text, payment_status text, currency text,
  vendor_earnings numeric, created_at timestamptz, updated_at timestamptz,
  accepted_at timestamptz, shipped_at timestamptz, delivered_at timestamptz,
  vendor_invoice_number text, vendor_invoice_received_at timestamptz, items jsonb, pickups jsonb, history jsonb
)
language plpgsql stable security definer set search_path = ''
as $$
begin
  if auth.uid() is null or not exists (
    select from public.vendor_users m join public.vendors v on v.id=m.vendor_id
    where m.user_id=auth.uid() and v.status='approved'
  ) then
    raise exception 'Vendor fulfilment is unavailable' using errcode='42501';
  end if;
  if page_size is null or page_size not between 1 and 100
    or (before_created_at is null) <> (before_id is null)
    or (target is not null and before_id is not null) then
    raise exception 'Invalid fulfilment pagination' using errcode='22023';
  end if;

  return query
  select w.id,w.vendor_id,w.order_number,w.status,w.payment_status,w.currency::text,
    w.vendor_earnings,w.created_at,w.updated_at,w.accepted_at,w.shipped_at,w.delivered_at,
    w.vendor_invoice_number,w.vendor_invoice_received_at,
    coalesce((select jsonb_agg(jsonb_build_object(
      'id',i.id,'product_name',i.product_name,'variant_description',i.variant_description,
      'quantity',i.quantity,'unit_price',i.unit_price,'supply_price_paise',i.supply_price_paise,
      'vendor_earnings',i.vendor_earnings,'preparation_days',a.preparation_days,
      'status',i.status,'return_eligible',i.return_eligible
    ) order by i.id) from public.vendor_order_items i
    left join public.catalog_vendor_assignments a on a.id=i.catalog_assignment_id and a.vendor_id=w.vendor_id
    where i.vendor_order_id=w.id),'[]'::jsonb),
    coalesce((select jsonb_agg(jsonb_build_object(
      'id',s.id,'status',s.status,'pickup_scheduled_at',s.pickup_scheduled_at,'picked_up_at',s.picked_up_at,
      'inspection_result',s.inspection_result,'dispatch_at',s.dispatch_at,'expected_delivery_at',s.expected_delivery_at
    ) order by s.created_at,s.id) from public.vendor_shipments s
    where s.vendor_order_id=w.id and s.fulfilment_type='factory1800'),'[]'::jsonb),
    coalesce((select jsonb_agg(jsonb_build_object(
      'id',h.id,'from_status',h.from_status,'to_status',h.to_status,'created_at',h.created_at
    ) order by h.created_at desc,h.id desc) from public.vendor_order_status_history h where h.vendor_order_id=w.id),'[]'::jsonb)
  from (
    select o.* from public.vendor_orders o
    where public.vendor_operational_member(o.vendor_id)
      and (target is null or o.id=target)
      and (before_id is null or (o.created_at,o.id)<(before_created_at,before_id))
    order by o.created_at desc,o.id desc limit page_size
  ) w
  order by w.created_at desc,w.id desc;
end
$$;

-- A constant default backfills legacy rows without rewriting the table.
alter table public.vendor_bank_accounts add column revision uuid not null default '00000000-0000-0000-0000-000000000000';
alter table public.vendor_bank_accounts alter column revision set default gen_random_uuid();

create function public.bump_vendor_bank_revision()
returns trigger language plpgsql set search_path = ''
as $$
begin
  new.revision := gen_random_uuid();
  return new;
end
$$;
revoke all on function public.bump_vendor_bank_revision() from public,anon,authenticated,service_role;
create trigger bump_vendor_bank_revision before update on public.vendor_bank_accounts
for each row execute function public.bump_vendor_bank_revision();

-- Retain access protection on a superseded legacy bank document without
-- treating that document as evidence for the replacement account.
create table public.vendor_bank_verification_history (
  account_id uuid not null references public.vendor_bank_accounts(id) on delete restrict,
  storage_path text not null,
  superseded_at timestamptz not null default now(),
  primary key (storage_path,account_id)
);
alter table public.vendor_bank_verification_history enable row level security;
revoke all on table public.vendor_bank_verification_history from public,anon,authenticated;
create index vendor_registered_document_path on public.vendor_documents(storage_path);
create index vendor_bank_verification_path on public.vendor_bank_accounts(verification_document_path)
  where verification_document_path is not null;

-- A superseded bank document stays excluded from the legacy media fallback.
create or replace function public.vendor_product_media_bucket_for_object(object_name text)
returns text language sql stable security definer set search_path = ''
as $$
  select o.bucket_id
  from storage.objects o
  cross join (select public.vendor_media_bucket() as media, public.vendor_review_bucket() as documents) buckets
  where o.name = object_name
    and o.metadata->>'mimetype' in ('image/jpeg','image/png','image/webp','image/avif','video/mp4','video/webm')
    and (
      o.bucket_id = buckets.media
      or (
        o.bucket_id = buckets.documents
        and not exists (select from public.vendor_documents d where d.storage_path = object_name)
        and not exists (select from public.vendor_bank_accounts b where b.verification_document_path = object_name)
        and not exists (select from public.vendor_bank_verification_history h where h.storage_path = object_name)
      )
    )
  order by (o.bucket_id = buckets.media) desc nulls last
  limit 1
$$;

create function public.vendor_bank_accounts_status(target uuid)
returns table (
  id uuid, bank_name text, masked_account_number text, status text, account_on_file boolean,
  created_at timestamptz, revision uuid
)
language plpgsql stable security definer set search_path = ''
as $$
begin
  if not public.vendor_verification_member(target) then
    raise exception 'Vendor account unavailable' using errcode='42501';
  end if;
  return query select b.id,b.bank_name,
    case when b.masked_account_number ~ '[0-9]{4}$' then '••••'||right(b.masked_account_number,4) end,
    b.status,nullif(btrim(b.encrypted_account_number),'') is not null,b.created_at,b.revision
  from public.vendor_bank_accounts b where b.vendor_id=target
  order by b.created_at desc,b.id desc;
end
$$;

-- The account number is write-only over the authenticated API. The server
-- encrypts it before persistence using a separately provisioned Vault secret.
create function public.vendor_save_bank_account(
  target uuid, account_id uuid, expected_revision uuid, holder_name text,
  new_bank_name text, account_number text, ifsc_code text default null, branch text default null
)
returns table (
  id uuid, bank_name text, masked_account_number text, status text, account_on_file boolean,
  created_at timestamptz, revision uuid
)
language plpgsql security definer set search_path = ''
as $$
declare
  account_state text;
  stored_id uuid;
  encryption_key text;
  ciphertext text;
begin
  if auth.uid() is null then
    raise exception 'Vendor account unavailable' using errcode='42501';
  end if;
  select v.status into account_state from public.vendors v where v.id=target
    and v.created_by_user_id=auth.uid() and exists (
      select from public.vendor_users m where m.vendor_id=v.id and m.user_id=auth.uid() and m.role='owner'
    ) for update;
  if account_state is null or account_state not in ('draft','pending_verification','rejected','approved') then
    raise exception 'Vendor account unavailable' using errcode='42501';
  end if;
  if (account_id is null) <> (expected_revision is null)
    or not coalesce(length(btrim(holder_name)) between 1 and 120,false)
    or not coalesce(length(btrim(new_bank_name)) between 1 and 120,false)
    or not coalesce(account_number ~ '^[0-9]{6,18}$',false)
    or (ifsc_code is not null and upper(btrim(ifsc_code)) !~ '^[A-Z]{4}0[A-Z0-9]{6}$')
    or length(branch)>120 then
    raise exception 'Invalid bank account details' using errcode='22023';
  end if;

  if account_id is null then
    if exists(select from public.vendor_bank_accounts b where b.vendor_id=target) then
      raise exception 'Bank details changed. Refresh before saving.' using errcode='40001';
    end if;
  else
    select b.id into stored_id from public.vendor_bank_accounts b
    where b.id=account_id and b.vendor_id=target and b.revision=expected_revision for update;
    if not found then raise exception 'Bank details changed. Refresh before saving.' using errcode='40001'; end if;
  end if;

  if to_regclass('vault.decrypted_secrets') is not null then
    execute 'select decrypted_secret from vault.decrypted_secrets where name = $1'
      into encryption_key using 'vendor_bank_encryption_v1';
  end if;
  if coalesce(length(encryption_key),0)<32 then
    raise exception 'Secure bank maintenance unavailable' using errcode='55000';
  end if;
  ciphertext := 'pgp-v1:'||encode(extensions.pgp_sym_encrypt(account_number,encryption_key,'cipher-algo=aes256'),'base64');

  if stored_id is null then
    insert into public.vendor_bank_accounts as b(vendor_id,account_holder_name,bank_name,encrypted_account_number,
      masked_account_number,ifsc_code,branch,status)
    values(target,btrim(holder_name),btrim(new_bank_name),ciphertext,'••••'||right(account_number,4),
      upper(btrim(vendor_save_bank_account.ifsc_code)),nullif(btrim(vendor_save_bank_account.branch),''),'pending')
    returning b.id into stored_id;
  else
    insert into public.vendor_bank_verification_history(account_id,storage_path)
    select b.id,b.verification_document_path from public.vendor_bank_accounts b
    where b.id=stored_id and b.verification_document_path is not null
    on conflict do nothing;
    update public.vendor_bank_accounts b set account_holder_name=btrim(holder_name), bank_name=btrim(new_bank_name),
      encrypted_account_number=ciphertext,masked_account_number='••••'||right(account_number,4),
      ifsc_code=upper(btrim(vendor_save_bank_account.ifsc_code)),branch=nullif(btrim(vendor_save_bank_account.branch),''),
      verification_document_path=null,status='pending'
    where b.id=stored_id;
  end if;

  insert into public.audit_logs(actor_id,action,table_name,record_id,new_data)
    values(auth.uid(),'vendor.bank_account_saved','vendor_bank_accounts',stored_id::text,
      jsonb_build_object('vendor_id',target,'status','pending'));
  return query select b.* from public.vendor_bank_accounts_status(target) b where b.id=stored_id;
end
$$;

-- Called exclusively after the signing function verifies the real bearer token.
-- The locator returns null for unknown, unauthorized and unavailable evidence.
create function public.vendor_verification_document_signing_location(
  evidence uuid, actor uuid, aal text, side text
)
returns table (bucket text, path text, mime_type text, filename text)
language sql stable security definer set search_path = ''
as $$
  select b.id,o.name,o.metadata->>'mimetype',regexp_replace(o.name,'^.*/','')
  from public.vendor_documents d join public.vendors v on v.id=d.vendor_id
  join storage.buckets b on b.id=public.vendor_review_bucket() and not b.public
  join storage.objects o on o.bucket_id=b.id and o.name=d.storage_path
  where actor is not null and d.id=evidence
    and public.vendor_document_available(d.vendor_id,d.storage_path)
    and o.metadata->>'mimetype' in ('application/pdf','image/jpeg','image/png','image/webp')
    and (
      (side='vendor' and exists(select from public.vendor_users m where m.vendor_id=d.vendor_id and m.user_id=actor)
        and split_part(o.name,'/',1) in (d.vendor_id::text,actor::text))
      or (side='admin' and aal='aal2' and v.created_by_user_id is distinct from actor
        and not exists(select from public.vendor_users m where m.vendor_id=d.vendor_id and m.user_id=actor)
        and exists(select from public.user_roles ur join public.roles r on r.id=ur.role_id where ur.user_id=actor and r.code='admin')
        and not exists(select from public.vendor_category_requests q where q.id=d.category_request_id and q.state='draft'))
    )
$$;

revoke all on function public.vendor_fulfilment_list(uuid,integer,timestamptz,uuid),
  public.vendor_bank_accounts_status(uuid),public.vendor_save_bank_account(uuid,uuid,uuid,text,text,text,text,text),
  public.vendor_verification_document_signing_location(uuid,uuid,text,text)
from public,anon,authenticated,service_role;
grant execute on function public.vendor_fulfilment_list(uuid,integer,timestamptz,uuid),
  public.vendor_bank_accounts_status(uuid),public.vendor_save_bank_account(uuid,uuid,uuid,text,text,text,text,text) to authenticated;
grant execute on function public.vendor_verification_document_signing_location(uuid,uuid,text,text) to service_role;

commit;
