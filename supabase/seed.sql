-- Idempotent development-only seed derived from src/data/products.ts.
-- All catalogue records are explicitly marked as demonstration data.
begin;

insert into public.categories(name,slug,description,image_path,sort_order) values
('Sarees','sarees','Demonstration saree catalogue','defaults/sarees.jpg',1),('Blouses','blouses','Demonstration blouse catalogue','defaults/blouses.jpg',2),
('Jewellery','jewellery','Demonstration jewellery catalogue','defaults/jewellery.jpg',3),('Accessories','accessories','Demonstration accessories catalogue','defaults/accessories.jpg',4),
('Saree Essentials','saree-essentials','Demonstration saree essentials catalogue','defaults/saree-essentials.jpg',5)
on conflict(slug) do update set name=excluded.name,description=excluded.description,sort_order=excluded.sort_order,image_path=coalesce(public.categories.image_path,excluded.image_path);

insert into public.fabrics(name,slug) values
('Banarasi','banarasi'),('Kanjivaram','kanjivaram'),('Organza','organza'),('Linen','linen'),
('Cotton','cotton'),('Chiffon','chiffon'),('Georgette','georgette'),('Designer Sarees','designer-sarees'),
('Pre-Draped Sarees','pre-draped-sarees'),('Handloom','handloom'),('Bridal','bridal'),('Designer','designer'),
('Readymade','readymade'),('Embroidered','embroidered'),('Soft Silk','silk'),('Artisanal finish','artisanal-finish')
on conflict(slug) do update set name=excluded.name;

insert into public.fabrics(name,slug,is_active) values ('Mysore Silk','mysore-silk',false)
on conflict(slug) do update set name=excluded.name,is_active=excluded.is_active;

insert into public.occasions(name,slug) values
('Wedding','wedding'),('Festive','festive'),('Party','party'),('Office Wear','office-wear'),('Everyday','everyday'),
('Reception','reception'),('Bridal','bridal'),('Casual','casual'),('Engagement','engagement'),('Traditional','traditional')
on conflict(slug) do update set name=excluded.name;

insert into public.colours(name,slug,hex_code) values
('Maroon','maroon','#760F2B'),('Emerald','emerald','#254638'),('Rose','rose','#C98E94'),('Ivory','ivory','#EADFCF'),
('Navy','navy','#26314D'),('Saffron','saffron','#C67722'),('Blush','blush','#E8C8C8'),('Wine','wine','#5D1D32'),
('Pink','pink','#D45C7B'),('Gold','gold','#BFA36B'),('Indigo','indigo','#304A78'),('Sage','sage','#9DA68A'),
('White','white','#F7F3EC'),('Ruby','ruby','#9B1735'),('Teal','teal','#25706B'),('Cobalt','cobalt','#355AA5'),
('Ochre','ochre','#B57A26'),('Lavender','lavender','#B6A0C8'),('Charcoal','charcoal','#353132'),('Coral','coral','#D97968'),
('Forest','forest','#254638'),('Blue','blue','#8EAEC8'),('Red','red','#A5162E'),('Beige','beige','#CDBEAD'),
('Pearl','pearl','#E9E1D3'),('Burgundy','burgundy','#760F2B'),('Crimson','crimson','#9E1B32'),('Champagne','champagne','#D4BD8B')
on conflict(slug) do update set name=excluded.name,hex_code=excluded.hex_code;

insert into public.sizes(code,name,sort_order) values ('S','Small',1),('M','Medium',2),('L','Large',3),('XL','Extra Large',4)
on conflict(code) do update set name=excluded.name,sort_order=excluded.sort_order;

create temp table fact18_seed_products(
  idx integer, external_id text, name text, category text, subcategory text, collection_name text,
  occasion text, colour text, price_rupees integer, sizes text[]
) on commit drop;

insert into fact18_seed_products values
(1,'F18-001','Royal Maroon Banarasi Saree','Sarees','Banarasi','Banarasi','Wedding','Maroon',12990,'{}'),
(2,'F18-002','Emerald Temple Kanjivaram','Sarees','Kanjivaram','Heritage Silks','Wedding','Emerald',18990,'{}'),
(3,'F18-003','Rose Dawn Organza Saree','Sarees','Organza','New Season','Party','Rose',6290,'{}'),
(4,'F18-004','Ivory Zari Linen Saree','Sarees','Linen','Everyday Icons','Office Wear','Ivory',4990,'{}'),
(5,'F18-005','Midnight Mysore Silk Saree','Sarees','Mysore Silk','Heritage Silks','Festive','Navy',8990,'{}'),
(6,'F18-006','Saffron Handloom Cotton','Sarees','Cotton','Handloom Stories','Everyday','Saffron',3290,'{}'),
(7,'F18-007','Blush Garden Chiffon Saree','Sarees','Chiffon','Soft Occasions','Party','Blush',4290,'{}'),
(8,'F18-008','Wine Embroidered Georgette','Sarees','Georgette','Evening Edit','Reception','Wine',7490,'{}'),
(9,'F18-009','Lotus Pink Kanjivaram','Sarees','Kanjivaram','Bridal Edit','Bridal','Pink',22990,'{}'),
(10,'F18-010','Antique Gold Banarasi','Sarees','Banarasi','Bridal Edit','Bridal','Gold',24990,'{}'),
(11,'F18-011','Indigo Blockprint Cotton','Sarees','Cotton','Everyday Icons','Casual','Indigo',2990,'{}'),
(12,'F18-012','Sage Border Linen Saree','Sarees','Linen','Modern Classics','Office Wear','Sage',5290,'{}'),
(13,'F18-013','Pearl White Organza','Sarees','Organza','Modern Classics','Engagement','White',6790,'{}'),
(14,'F18-014','Ruby Drape Designer Saree','Sarees','Designer Sarees','Signature','Reception','Ruby',13990,'{}'),
(15,'F18-015','Teal Pleated Pre-Draped Saree','Sarees','Pre-Draped Sarees','Signature','Party','Teal',9990,'{}'),
(16,'F18-016','Cobalt Chanderi Silk Saree','Sarees','Handloom','Handloom Stories','Festive','Cobalt',7890,'{}'),
(17,'F18-017','Ochre Tissue Silk Saree','Sarees','Designer Sarees','Festive Light','Festive','Ochre',10990,'{}'),
(18,'F18-018','Lavender Floral Organza','Sarees','Organza','New Season','Engagement','Lavender',6990,'{}'),
(19,'F18-019','Charcoal Silver Linen','Sarees','Linen','Modern Classics','Office Wear','Charcoal',5890,'{}'),
(20,'F18-020','Coral Leheriya Georgette','Sarees','Georgette','Celebration','Festive','Coral',5490,'{}'),
(21,'F18-021','Forest Green Mysore Silk','Sarees','Mysore Silk','Heritage Silks','Traditional','Forest',9490,'{}'),
(22,'F18-022','Powder Blue Chiffon Saree','Sarees','Chiffon','Soft Occasions','Party','Blue',3990,'{}'),
(23,'F18-023','Vermilion Bridal Kanjivaram','Sarees','Bridal','Bridal Edit','Bridal','Red',28990,'{}'),
(24,'F18-024','Sandstone Handloom Saree','Sarees','Handloom','Handloom Stories','Everyday','Beige',5990,'{}'),
(25,'F18-025','Maroon Zari Designer Blouse','Blouses','Designer Blouses','Signature','Wedding','Maroon',2990,array['S','M','L','XL']),
(26,'F18-026','Emerald Silk Readymade Blouse','Blouses','Readymade Blouses','Heritage Silks','Festive','Emerald',2490,array['S','M','L','XL']),
(27,'F18-027','Ivory Embroidered Blouse','Blouses','Embroidered Blouses','Modern Classics','Reception','Ivory',3490,array['S','M','L','XL']),
(28,'F18-028','Gold Tissue Silk Blouse','Blouses','Silk Blouses','Bridal Edit','Bridal','Gold',3990,array['S','M','L','XL']),
(29,'F18-029','Indigo Cotton Blouse','Blouses','Cotton Blouses','Everyday Icons','Everyday','Indigo',1490,array['S','M','L','XL']),
(30,'F18-030','Ruby Sleeveless Blouse','Blouses','Designer Blouses','Evening Edit','Party','Ruby',2790,array['S','M','L','XL']),
(31,'F18-031','Temple Drop Earrings','Jewellery','Earrings','Temple Edit','Wedding','Gold',1790,'{}'),
(32,'F18-032','Pearl Crescent Jhumkas','Jewellery','Jhumkas','New Season','Festive','Pearl',1290,'{}'),
(33,'F18-033','Antique Lakshmi Necklace','Jewellery','Temple Jewellery','Temple Edit','Bridal','Gold',4990,'{}'),
(34,'F18-034','Emerald Choker Necklace','Jewellery','Chokers','Evening Edit','Reception','Emerald',3290,'{}'),
(35,'F18-035','Ruby Heritage Bangles','Jewellery','Bangles','Heritage Silks','Wedding','Ruby',1990,'{}'),
(36,'F18-036','Gold Lotus Jewellery Set','Jewellery','Jewellery Sets','Bridal Edit','Bridal','Gold',6990,'{}'),
(37,'F18-037','Pearl Vine Necklace','Jewellery','Necklaces','Soft Occasions','Engagement','Pearl',2890,'{}'),
(38,'F18-038','Antique Waist Belt','Accessories','Waist Belts','Temple Edit','Bridal','Gold',2490,'{}'),
(39,'F18-039','Burgundy Velvet Potli','Accessories','Potli Bags','Evening Edit','Wedding','Burgundy',1790,'{}'),
(40,'F18-040','Emerald Zari Potli','Accessories','Potli Bags','Heritage Silks','Festive','Emerald',1890,'{}'),
(41,'F18-041','Pearl Hair Pin Set','Accessories','Hair Accessories','Soft Occasions','Wedding','Pearl',890,'{}'),
(42,'F18-042','Gold Floral Hair Chain','Accessories','Hair Accessories','Bridal Edit','Bridal','Gold',1490,'{}'),
(43,'F18-043','Rose Embroidered Clutch','Accessories','Ethnic Clutches','New Season','Party','Rose',1990,'{}'),
(44,'F18-044','Classic Saree Shapewear','Saree Essentials','Saree Shapewear','Essentials','Everyday','Beige',1290,array['S','M','L','XL']),
(45,'F18-045','Cotton Petticoat — Maroon','Saree Essentials','Petticoats','Essentials','Everyday','Maroon',790,'{}'),
(46,'F18-046','Silk Finish Petticoat — Ivory','Saree Essentials','Petticoats','Essentials','Wedding','Ivory',990,'{}'),
(47,'F18-047','Antique Floral Saree Pins','Saree Essentials','Saree Pins','Essentials','Festive','Gold',490,'{}'),
(48,'F18-048','Pearl Brooch Set','Saree Essentials','Brooches','Essentials','Wedding','Pearl',690,'{}'),
(49,'F18-049','Pleating Clip Set','Saree Essentials','Pleating Clips','Essentials','Everyday','Gold',399,'{}'),
(50,'F18-050','Ruby Stone Maang Tikka','Jewellery','Maang Tikka','Bridal Edit','Bridal','Ruby',1590,'{}'),
(51,'F18-051','Textured Gold Bracelet','Jewellery','Bracelets','Modern Classics','Party','Gold',1390,'{}'),
(52,'F18-052','Midnight Beaded Clutch','Accessories','Ethnic Clutches','Evening Edit','Reception','Navy',2290,'{}'),
(53,'F18-053','Jasmine Gajra Hair Set','Accessories','Hair Accessories','Traditional','Wedding','White',599,'{}'),
(54,'F18-054','Crimson Bindi Collection','Accessories','Bindis','Essentials','Traditional','Crimson',299,'{}'),
(55,'F18-055','Champagne Embellished Flats','Accessories','Ethnic Footwear','Celebration','Wedding','Champagne',2490,array['S','M','L','XL']);

insert into public.collections(name,slug,description,status)
select distinct collection_name, lower(regexp_replace(collection_name,'[^a-zA-Z0-9]+','-','g')), 'Demonstration collection imported from the Phase 0 catalogue', 'published'::public.product_status
from fact18_seed_products
on conflict(slug) do update set name=excluded.name,status='published';

insert into public.products(external_id,category_id,fabric_id,occasion_id,primary_colour_id,name,slug,description,care_instructions,status,is_new,is_bestseller,seo_title,seo_description,metadata,published_at)
select s.external_id,c.id,f.id,o.id,co.id,s.name,trim(both '-' from lower(regexp_replace(s.name,'[^a-zA-Z0-9]+','-','g'))),
  s.name || ' is demonstration catalogue content for the FACT18 storefront.',
  case when s.category='Sarees' then 'Dry clean recommended. Store folded in a breathable cotton cover.' else 'Wipe gently with a soft dry cloth and store separately.' end,
  'published'::public.product_status,s.idx <= 12 or mod(s.idx-1,9)=0,mod(s.idx-1,5)=0,s.name,s.name || ' — demonstration FACT18 catalogue item.',
  jsonb_build_object('demonstration',true,'subcategory',s.subcategory,'source_external_id',s.external_id),now()
from fact18_seed_products s join public.categories c on c.name=s.category
left join public.fabrics f on f.name=case
  when s.category='Sarees' then replace(s.subcategory,' Sarees','')
  when s.category='Blouses' and s.subcategory='Silk Blouses' then 'Soft Silk'
  when s.category='Blouses' then replace(s.subcategory,' Blouses','')
  else 'Artisanal finish' end
join public.occasions o on o.name=s.occasion join public.colours co on co.name=s.colour
on conflict(external_id) do update set name=excluded.name,category_id=excluded.category_id,fabric_id=excluded.fabric_id,
occasion_id=excluded.occasion_id,primary_colour_id=excluded.primary_colour_id,description=excluded.description,care_instructions=excluded.care_instructions,
metadata=excluded.metadata,updated_at=now();

insert into public.collection_products(collection_id,product_id,sort_order)
select c.id,p.id,s.idx from fact18_seed_products s join public.collections c on c.name=s.collection_name join public.products p on p.external_id=s.external_id
on conflict(collection_id,product_id) do update set sort_order=excluded.sort_order;

insert into public.product_variants(product_id,colour_id,size_id,sku,title,selling_price_paise,original_price_paise,attributes)
select p.id,co.id,sz.id,s.external_id || case when size_code is null then '-DEFAULT' else '-'||size_code end,
  case when size_code is null then 'Default' else 'Size '||size_code end,s.price_rupees*100,
  case when mod(s.idx-1,3)=0 then ceil(s.price_rupees*1.18/100.0)::integer*10000 else null end,
  jsonb_build_object('demonstration',true,'size',size_code,'colour',s.colour)
from fact18_seed_products s join public.products p on p.external_id=s.external_id join public.colours co on co.name=s.colour
cross join lateral unnest(case when cardinality(s.sizes)=0 then array[null::text] else s.sizes end) size_code
left join public.sizes sz on sz.code=size_code
on conflict(sku) do update set selling_price_paise=excluded.selling_price_paise,original_price_paise=excluded.original_price_paise,attributes=excluded.attributes,is_active=true;

insert into public.inventory(variant_id,quantity_on_hand)
select v.id,case when s.idx in (1,18,35,52) then 0 else 25 end
from fact18_seed_products s join public.products p on p.external_id=s.external_id join public.product_variants v on v.product_id=p.id
on conflict(variant_id) do nothing;
insert into public.inventory_transactions(variant_id,transaction_type,quantity_delta,idempotency_key,note)
select i.variant_id,'initial',i.quantity_on_hand,'demo-seed:'||i.variant_id::text,'Initial demonstration inventory'
from public.inventory i join public.product_variants v on v.id=i.variant_id join public.products p on p.id=v.product_id
where (p.metadata->>'demonstration')::boolean and i.quantity_on_hand > 0 on conflict(idempotency_key) do nothing;

insert into public.product_images(product_id,storage_path,alt_text,sort_order,is_primary)
select p.id,'demo/product-'||((s.idx-1)%8+1)||'.jpg',s.name,0,true from fact18_seed_products s join public.products p on p.external_id=s.external_id
on conflict(product_id,storage_path) do update set alt_text=excluded.alt_text,is_primary=true;
insert into public.product_images(product_id,storage_path,alt_text,sort_order,is_primary)
select p.id,'demo/product-'||((s.idx+2)%8+1)||'.jpg',s.name||' alternate view',1,false from fact18_seed_products s join public.products p on p.external_id=s.external_id
on conflict(product_id,storage_path) do update set alt_text=excluded.alt_text,sort_order=1;

insert into public.matching_products(product_id,matching_product_id,sort_order)
select saree.id,match.id,m.ordinality::integer
from public.products saree cross join unnest(array['F18-025','F18-031','F18-033','F18-035','F18-039','F18-044','F18-045']) with ordinality m(external_id,ordinality)
join public.products match on match.external_id=m.external_id
join public.categories c on c.id=saree.category_id and c.slug='sarees'
on conflict(product_id,matching_product_id) do update set sort_order=excluded.sort_order;

-- Flexible category-specific attribute definitions.
insert into public.product_attributes(category_id,code,name,data_type,unit,is_required,is_filterable,allowed_values)
select c.id,a.code,a.name,a.data_type,a.unit,a.required,a.filterable,a.allowed_values from public.categories c join (values
('sarees','weaving_type','Weaving type','text',null,false,true,null::jsonb),('sarees','saree_length','Saree length','number','m',true,false,null),
('sarees','saree_width','Saree width','number','m',true,false,null),('sarees','border_type','Border type','text',null,false,true,null),
('sarees','pattern','Pattern','text',null,false,true,null),('sarees','blouse_piece_available','Blouse piece available','boolean',null,true,true,null),
('sarees','blouse_piece_length','Blouse piece length','number','m',false,false,null),('blouses','bust_measurement','Bust measurement','number','in',false,false,null),
('blouses','sleeve_type','Sleeve type','text',null,false,true,null),('blouses','neck_design','Neck design','text',null,false,true,null),
('blouses','padded','Padded','boolean',null,false,true,null),('jewellery','material','Material','text',null,false,true,null),
('jewellery','finish','Finish','text',null,false,true,null),('jewellery','dimensions','Dimensions','json',null,false,false,null),
('jewellery','weight','Weight','number','g',false,false,null),('jewellery','set_contents','Set contents','text',null,false,false,null)
) a(category_slug,code,name,data_type,unit,required,filterable,allowed_values) on a.category_slug=c.slug
on conflict(category_id,code) do update set name=excluded.name,data_type=excluded.data_type,unit=excluded.unit,is_required=excluded.is_required,is_filterable=excluded.is_filterable;

insert into public.product_attribute_values(product_id,attribute_id,value)
select p.id,a.id,case a.code when 'saree_length' then '5.5'::jsonb when 'saree_width' then '1.1'::jsonb when 'blouse_piece_available' then 'true'::jsonb end
from public.products p join public.categories c on c.id=p.category_id and c.slug='sarees'
join public.product_attributes a on a.category_id=c.id and a.code in ('saree_length','saree_width','blouse_piece_available')
on conflict(product_id,variant_id,attribute_id) do update set value=excluded.value;

insert into public.website_settings(key,value,is_public,description) values
('storefront',jsonb_build_object('brand','FACT18','currency','INR','demonstration',true),true,'Public storefront defaults')
on conflict(key) do update set value=excluded.value,is_public=excluded.is_public;

commit;
