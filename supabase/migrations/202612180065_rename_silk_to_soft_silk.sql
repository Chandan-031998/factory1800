begin;

update public.fabrics
set name = 'Soft Silk'
where name = 'Silk';

update public.products
set metadata = jsonb_set(metadata, '{specifications,fabric}', '"Soft Silk"')
where metadata #>> '{specifications,fabric}' = 'Silk';

-- Keep option values stable for saved requests, defaults and visibility rules.
update public.customisation_field_options as choice
set label = 'Soft Silk'
from public.customisation_fields as field
where choice.field_id = field.id
  and field.section = 'design'
  and field.field_key = 'fabric'
  and choice.label = 'Silk';

commit;
