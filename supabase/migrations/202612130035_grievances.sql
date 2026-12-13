create table public.grievance_complaints (
  id uuid primary key,
  reference text generated always as ('GR-' || upper(replace(id::text,'-',''))) stored unique,
  name text not null check (length(name) between 2 and 160),
  email text not null check (length(email) between 3 and 254 and email ~ '^[^[:space:]@]+@[^[:space:]@]+\.[^[:space:]@]+$'),
  mobile text not null check (mobile ~ '^\+?[0-9][0-9 ()-]{5,23}$'),
  order_reference text check (length(order_reference) <= 100),
  category text not null check (category in ('Order or delivery','Product quality','Return or refund','Payment','Privacy','Other')),
  description text not null check (length(description) between 10 and 6000),
  attachments jsonb not null default '[]',
  status text not null default 'Submitted' check (status in
    ('Submitted','Acknowledged','Under Review','Awaiting Customer Response','Resolved','Closed')),
  created_at timestamptz not null default now(),
  acknowledgement_due timestamptz not null default (now() + interval '48 hours'),
  resolution_due timestamptz not null default (((now() at time zone 'Asia/Kolkata') + interval '1 month') at time zone 'Asia/Kolkata'),
  acknowledged_at timestamptz,
  resolved_at timestamptz
);
create index grievance_recent_email on public.grievance_complaints(email, created_at desc);
create index grievance_queue on public.grievance_complaints(created_at desc);

create table public.grievance_history (
  id bigint generated always as identity primary key,
  complaint_id uuid not null references public.grievance_complaints(id),
  actor_id uuid references auth.users(id) on delete set null,
  status text not null,
  note text not null default '',
  created_at timestamptz not null default now()
);
create index grievance_history_complaint on public.grievance_history(complaint_id, id);
alter table public.grievance_complaints enable row level security;
alter table public.grievance_history enable row level security;
revoke all on public.grievance_complaints, public.grievance_history from anon,authenticated;
grant select on public.grievance_complaints, public.grievance_history to authenticated;
grant select,insert on public.grievance_complaints to service_role;

create function public.can_manage_grievances() returns boolean
language sql stable security definer set search_path = ''
as $$
  select coalesce(auth.jwt()->>'aal' = 'aal2' and
    (public.is_administrator() or public.has_permission('support.manage')), false);
$$;
revoke all on function public.can_manage_grievances() from public;
grant execute on function public.can_manage_grievances() to authenticated;

create policy grievance_staff_read on public.grievance_complaints for select to authenticated
using ((select public.can_manage_grievances()));
create policy grievance_history_staff_read on public.grievance_history for select to authenticated
using ((select public.can_manage_grievances()));

insert into storage.buckets(id,name,public,file_size_limit,allowed_mime_types)
values ('grievance-evidence','grievance-evidence',false,5242880,array['image/jpeg','image/png','application/pdf'])
on conflict(id) do nothing;
create policy grievance_evidence_staff_read on storage.objects for select to authenticated
using (bucket_id='grievance-evidence' and (select public.can_manage_grievances()));

create function public.grievance_record_submission() returns trigger
language plpgsql security definer set search_path = ''
as $$
begin
  perform pg_advisory_xact_lock(hashtextextended('grievance:'||new.email,0));
  if (select count(*) from public.grievance_complaints where email=new.email and created_at>now()-interval '1 hour') >= 5 then
    raise exception 'Submission limit reached' using errcode='54000';
  end if;
  insert into public.grievance_history(complaint_id,status) values(new.id,'Submitted');
  return new;
end;
$$;
create trigger grievance_record_submission after insert on public.grievance_complaints
for each row execute function public.grievance_record_submission();

create function public.grievance_update(target uuid, next_status text, note text, expected_status text)
returns void language plpgsql security definer set search_path = ''
as $$
declare
  current_row public.grievance_complaints;
  recorded_at timestamptz := now();
begin
  if not public.can_manage_grievances() then raise exception 'Grievance access denied' using errcode='42501'; end if;
  select * into strict current_row from public.grievance_complaints where id=target for update;
  if current_row.status is distinct from expected_status then raise exception 'Complaint changed. Reload the queue.' using errcode='40001'; end if;
  if length(coalesce(note,'')) > 3000 then raise exception 'History note is too long'; end if;
  if not (next_status=current_row.status or
    (current_row.status='Submitted' and next_status='Acknowledged') or
    (current_row.status in ('Acknowledged','Under Review','Awaiting Customer Response') and
      next_status in ('Under Review','Awaiting Customer Response','Resolved')) or
    (current_row.status='Resolved' and next_status in ('Under Review','Closed'))) then
    raise exception 'Invalid complaint status transition';
  end if;
  if next_status = current_row.status and coalesce(btrim(note),'') = '' then return; end if;
  update public.grievance_complaints set status=next_status,
    acknowledged_at=coalesce(acknowledged_at,case when next_status='Acknowledged' then recorded_at end),
    resolved_at=case when next_status in ('Resolved','Closed') then coalesce(resolved_at,recorded_at) end
  where id=target;
  insert into public.grievance_history(complaint_id,actor_id,status,note)
  values(target,auth.uid(),next_status,coalesce(btrim(note),''));
end;
$$;
revoke all on function public.grievance_record_submission(), public.grievance_update(uuid,text,text,text) from public;
grant execute on function public.grievance_update(uuid,text,text,text) to authenticated;
