begin;

-- Keep the fabric record for products that already reference it.
update public.fabrics
set is_active = false
where is_active and (slug = 'mysore-silk' or lower(name) = 'mysore silk');

commit;
