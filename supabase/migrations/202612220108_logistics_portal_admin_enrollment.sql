begin;

create function public.core_logistics_portal_rollout(target uuid default null, desired boolean default null)
returns jsonb language plpgsql security definer set search_path = '' as $$
declare
  pilot_enabled boolean;
  partner_enrolled boolean;
  partner_eligible boolean;
begin
  perform public.require_vendor_admin();

  if desired is not null then
    perform 1 from public.core_lp2_settings where singleton for update;
  end if;
  select enabled into strict pilot_enabled from public.core_lp2_settings where singleton;

  if target is null then
    if desired is not null and pilot_enabled is distinct from desired then
      update public.core_lp2_settings set enabled = desired where singleton;
      insert into public.audit_logs(actor_id, action, table_name, old_data, new_data)
      values (auth.uid(), 'logistics_portal_pilot', 'core_lp2_settings',
        jsonb_build_object('enabled', pilot_enabled), jsonb_build_object('enabled', desired));
      pilot_enabled := desired;
    end if;
  else
    select exists (
      select from public.delivery_partners p
      join public.core_logistics_applications a on a.partner_id = p.id and a.status = 'approved'
      join auth.users u on u.id = a.user_id and u.email_confirmed_at is not null and lower(btrim(u.email)) = a.email
      where p.id = target and p.active and p.suspended_at is null
    ) into partner_eligible;
    select exists (
      select from public.core_lp2_enrolled_partners where partner_id = target
    ) into partner_enrolled;

    if desired is true and not partner_eligible then
      raise exception 'Enrollment requires an active partner with an approved application and verified email' using errcode = 'PT409';
    end if;
    if desired is not null and partner_enrolled is distinct from desired then
      if desired then
        insert into public.core_lp2_enrolled_partners(partner_id) values (target) on conflict do nothing;
      else
        delete from public.core_lp2_enrolled_partners where partner_id = target;
      end if;
      if found then
        insert into public.audit_logs(actor_id, action, table_name, record_id, old_data, new_data)
        values (auth.uid(), 'logistics_portal_enrollment', 'core_lp2_enrolled_partners', target::text,
          jsonb_build_object('enrolled', partner_enrolled), jsonb_build_object('enrolled', desired));
      end if;
      partner_enrolled := desired;
    end if;
  end if;

  return jsonb_build_object('pilot_enabled', pilot_enabled,
    'partner_enrolled', partner_enrolled, 'partner_eligible', partner_eligible);
end;
$$;

revoke all on function public.core_logistics_portal_rollout(uuid,boolean) from public, anon, authenticated, service_role;
grant execute on function public.core_logistics_portal_rollout(uuid,boolean) to authenticated;

commit;
