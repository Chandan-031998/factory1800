-- Assign the managed category-image objects without overwriting later admin choices.
update public.categories
set image_path = case slug
  when 'sarees' then 'defaults/sarees.jpg'
  when 'blouses' then 'defaults/blouses.jpg'
  when 'jewellery' then 'defaults/jewellery.jpg'
  when 'accessories' then 'defaults/accessories.jpg'
  when 'saree-essentials' then 'defaults/saree-essentials.jpg'
  else image_path
end
where slug in ('sarees', 'blouses', 'jewellery', 'accessories', 'saree-essentials')
  and nullif(trim(image_path), '') is null;
