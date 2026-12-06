-- Preserve the approved editorial line breaks on the seeded hero headings.
-- Exact-value guards ensure an administrator's later edits are never replaced.
update public.banners
set heading = case id
  when '18000000-0000-4000-8000-000000000201'::uuid then E'Tradition,\nReimagined.'
  when '18000000-0000-4000-8000-000000000202'::uuid then E'Emerald,\nin full light.'
  when '18000000-0000-4000-8000-000000000203'::uuid then E'Quietly,\nunforgettable.'
  when '18000000-0000-4000-8000-000000000204'::uuid then E'Made for\nthe moment.'
  else heading
end
where (id = '18000000-0000-4000-8000-000000000201'::uuid and heading = 'Tradition, Reimagined.')
   or (id = '18000000-0000-4000-8000-000000000202'::uuid and heading = 'Emerald, in full light.')
   or (id = '18000000-0000-4000-8000-000000000203'::uuid and heading = 'Quietly, unforgettable.')
   or (id = '18000000-0000-4000-8000-000000000204'::uuid and heading = 'Made for the moment.');
