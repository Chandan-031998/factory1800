-- Guardrails that are easier to enforce below the API layer than in UI code.
create or replace function public.prevent_product_delete()
returns trigger language plpgsql set search_path = '' as $$
begin
  raise exception 'Products must be archived with archive_product(); hard deletion is disabled.' using errcode = '23503';
end;
$$;
create trigger products_prevent_delete before delete on public.products
for each row execute function public.prevent_product_delete();

drop policy if exists return_requests_insert_own on public.return_requests;
create policy return_requests_insert_own on public.return_requests for insert to authenticated with check (
  user_id = (select auth.uid()) and status = 'requested' and
  exists(select 1 from public.orders o where o.id = order_id and o.user_id = (select auth.uid()) and o.status in ('delivered','returned'))
);

drop policy if exists contact_messages_public_insert on public.contact_messages;
create policy contact_messages_public_insert on public.contact_messages for insert to anon, authenticated
with check ((user_id is null or user_id = (select auth.uid())) and status = 'new');

drop policy if exists notifications_update_own on public.notifications;
create or replace function public.mark_notification_read(notification_id uuid)
returns void language sql security definer set search_path = '' as $$
  update public.notifications set read_at = coalesce(read_at, now())
  where id = notification_id and user_id = (select auth.uid());
$$;
revoke all on function public.mark_notification_read(uuid) from public;
grant execute on function public.mark_notification_read(uuid) to authenticated;
