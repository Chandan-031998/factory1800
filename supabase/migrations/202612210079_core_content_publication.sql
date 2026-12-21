begin;

create function public.core_protect_legal_pages() returns trigger
language plpgsql set search_path='' as $$
declare protected_slugs text[]:=array['privacy','terms','shipping','returns','cancellation','exchange-policy','customisation-policy',
  'grievance-redressal','vendor-terms','intellectual-property-policy','cookie-policy'];
begin
  if current_user='authenticated' and ((tg_op<>'INSERT' and old.slug=any(protected_slugs))
    or (tg_op<>'DELETE' and new.slug=any(protected_slugs))) then
    raise exception 'Publish legal policies in Business and Legal Information' using errcode='42501';
  end if;
  if tg_op='DELETE' then return old; end if;
  return new;
end
$$;
create trigger core_protect_legal_pages before insert or update or delete on public.content_pages
  for each row execute function public.core_protect_legal_pages();
revoke all on function public.core_protect_legal_pages() from public,anon,authenticated;


create function public.core_set_content_publication_date() returns trigger
language plpgsql set search_path='' as $$
begin
  if new.is_published then
    new.published_at:=coalesce(new.published_at,now());
  else
    new.published_at:=null;
  end if;
  return new;
end
$$;
create trigger core_content_publication_date before insert or update of is_published,published_at on public.content_pages
  for each row execute function public.core_set_content_publication_date();
-- Recover previously published generic pages with missing dates. Legal rows retain their existing guard.
update public.content_pages set published_at=updated_at
where is_published and published_at is null and slug not in (
  'privacy','terms','shipping','returns','exchange-policy','cancellation','grievance-redressal','legal-information',
  'customisation-policy','vendor-terms','intellectual-property-policy','cookie-policy','privacy-policy','terms-and-conditions','shipping-policy','return-refund-policy','cancellation-policy'
);
revoke all on function public.core_set_content_publication_date() from public,anon,authenticated;

commit;
