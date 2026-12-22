-- Run only with an explicitly named disposable database on a local Unix socket.
\if :{?HOST}
\else
  do $$ begin raise exception 'Pass a local Unix socket with psql -h'; end $$;
  \quit
\endif
select inet_server_addr() is null and left(:'HOST',1)='/' and current_database() like 'fact18_phase2c_%' as disposable \gset
\if :disposable
\else
  do $$ begin raise exception 'Disposable local fact18_phase2c_* database required'; end $$;
  \quit
\endif
create extension if not exists dblink with schema extensions;
set search_path=public,extensions;
create function pg_temp.fid(n integer) returns uuid language sql immutable as $$
  select ('2c000000-0000-4000-8000-'||lpad(n::text,12,'0'))::uuid
$$;
create function pg_temp.check(ok boolean,label text) returns text language plpgsql as $$
begin if ok is distinct from true then raise exception 'Failed: %',label; end if; return 'ok - '||label; end $$;
create function pg_temp.denied(statement text,expected text) returns text language plpgsql as $$
begin
  begin execute statement; exception when others then
    if position(expected in sqlerrm)>0 or expected=sqlstate then return 'ok - '||sqlerrm; end if;
    raise;
  end;
  raise exception 'Expected % for %',expected,statement;
end
$$;
create function pg_temp.actor(n integer,aal text default 'aal1') returns text language sql as $$
  select set_config('request.jwt.claims',jsonb_build_object('sub',pg_temp.fid(n),'aal',aal)::text,false)
$$;
create function pg_temp.addr(line text default 'Original store road',pin text default '570001') returns jsonb language sql immutable as $$
  select jsonb_build_object('recipient_name','Buyer One','line1',line,'city','Mysuru','state','Karnataka','postal_code',pin,
    'country_code','IN','phone','+91 9876543210','is_default',true)
$$;
create temporary table context(k text primary key,v text);
grant select,insert,update on context to authenticated,anon;
create function pg_temp.value(key text) returns text language sql as $$ select v from pg_temp.context where k=key $$;
create function pg_temp.image_path() returns text language sql as $$ select pg_temp.fid(41)::text||'/'||pg_temp.fid(91)::text||'.webp' $$;
create function pg_temp.product_json(status text default 'published',sku text default 'PHASE2C-1',price integer default 180000)
returns jsonb language sql as $$
  select jsonb_build_object('product',jsonb_build_object('category_id',pg_temp.fid(31),'name','Fixture Soft Silk Saree',
    'slug','fixture-soft-silk','description','Woven saree','status',status),
    'variants',jsonb_build_array(jsonb_build_object('sku',sku,'selling_price_paise',price,'original_price_paise',200000,
      'is_active',true,'quantity_on_hand',12,'reorder_level',2,'attributes','{}'::jsonb)),
    'collections',jsonb_build_array(pg_temp.fid(32)),'matches','[]'::jsonb,
    'images',jsonb_build_array(jsonb_build_object('storage_path',pg_temp.image_path(),'alt_text','Original weave','sort_order',0)))
$$;

begin;
insert into auth.users(id,email,raw_user_meta_data)
  select pg_temp.fid(n),'phase2c-'||n||'@example.test',jsonb_build_object('full_name','Fixture Customer '||n)
  from generate_series(1,8) n;
insert into public.user_roles(user_id,role_id)
  select pg_temp.fid(n),r.id from (values (4,'catalogue_staff'),(5,'admin'),(6,'warehouse_staff'),
    (7,'support_staff'),(8,'reporting_staff')) staff(n,code) join public.roles r on r.code::text=staff.code;
insert into public.categories(id,name,slug,parent_id) values
  (pg_temp.fid(30),'Fixture Sarees','fixture-sarees',null),
  (pg_temp.fid(31),'Fixture Soft Silk','fixture-soft-silk-child',pg_temp.fid(30));
insert into public.collections(id,name,slug,status) values(pg_temp.fid(32),'Fixture collection','phase2c-collection','published');
update public.website_settings set value='true'::jsonb where key='cod_eligible';
insert into storage.objects(bucket_id,name,metadata) values('product-images',pg_temp.image_path(),'{"mimetype":"image/webp","size":4000}');
commit;

set role authenticated;
select pg_temp.actor(4);
select pg_temp.denied($$select public.save_catalogue_product(pg_temp.fid(41),pg_temp.product_json())$$,'42501');
select pg_temp.actor(4,'aal2');
select pg_temp.denied($$select public.save_catalogue_product(pg_temp.fid(41),pg_temp.product_json('published','PHASE2C-1',-1))$$,'Invalid SKU');
select pg_temp.denied($$select public.save_catalogue_product(pg_temp.fid(41),jsonb_set(pg_temp.product_json(),'{images,0,storage_path}','"missing.webp"'))$$,
  'Staged product image unavailable');
select pg_temp.check(not exists(select 1 from public.products where id=pg_temp.fid(41)),'failed image leaves no product shell');
select public.save_catalogue_product(pg_temp.fid(41),pg_temp.product_json());
select pg_temp.check((select status='published' from public.products where id=pg_temp.fid(41)),'atomic product publication');
select pg_temp.actor(4);
select pg_temp.denied($$select public.adjust_inventory((select id from public.product_variants where product_id=pg_temp.fid(41)),
  1,'Fixture stock attempt')$$,'authorized MFA');
select pg_temp.denied($$select public.archive_product(pg_temp.fid(41))$$,'authorized MFA');
select pg_temp.actor(4,'aal2');
select pg_temp.denied($$select public.save_catalogue_product(pg_temp.fid(42),
  jsonb_set(pg_temp.product_json('draft'),'{product,slug}','"fixture-duplicate"')||'{"images":[]}'::jsonb)$$,'23505');
select pg_temp.denied($$update public.categories set parent_id=pg_temp.fid(31) where id=pg_temp.fid(30)$$,'own ancestor');
select pg_temp.denied($$update public.products set status='draft' where id=pg_temp.fid(41)$$,'publication operation');
insert into context values('copy',public.duplicate_catalogue_product(pg_temp.fid(41)));
select pg_temp.check((select status='draft' from public.products where id=pg_temp.value('copy')::uuid),'copy is draft');
select pg_temp.check((select quantity_on_hand=0 and quantity_reserved=0 from public.inventory i join public.product_variants v
  on v.id=i.variant_id where v.product_id=pg_temp.value('copy')::uuid),'copy does not clone stock');

reset role;
set role anon;
select pg_temp.check((public.search_catalog(p_category=>'fixture-sarees')->>'total')::integer=1,'parent includes child and hides draft copy');
select pg_temp.check((public.search_catalog(p_category=>'fixture-soft-silk-child')->>'total')::integer=1,'child shows its own product');
select pg_temp.check((public.search_catalog(p_category=>'fixture-sarees',p_subcategory=>'fixture soft silk')->>'total')::integer=1,'subcategory filter uses taxonomy');
select pg_temp.check((public.search_catalog(p_collection=>'phase2c-collection',p_query=>'silk')->>'total')::integer=1,'collection slug and search agree');
select pg_temp.check((public.search_catalog(p_slug=>'fixture-soft-silk')#>>'{items,0,variants,0,available}')::boolean,'stock is available publicly');

reset role;
set role authenticated;
select pg_temp.actor(5,'aal2');
insert into public.content_pages(id,slug,title,body,is_published) values(pg_temp.fid(33),'saree-care','Fixture care','{"text":"Care text"}',true);
insert into public.homepage_sections(id,section_key,section_type,heading,content,is_published,sort_order)
values(pg_temp.fid(34),'fixture-home','promotion','Fixture promotion','{"copy":"Homepage text"}',true,1);
insert into public.navigation_menus(id,menu_key,label,url,is_published)
values(pg_temp.fid(35),'primary','Fixture navigation','/saree-care',true);
insert into public.faqs(id,question,answer,is_published)
values(pg_temp.fid(36),'Fixture question?','The initial answer.',true);
insert into public.promotions(id,name,slug,starts_at,ends_at)
values(pg_temp.fid(37),'Fixture promotion','phase2c-promotion',now()-interval '1 day',now()+interval '1 day');
insert into public.coupons(id,code,discount_type,discount_value,starts_at,ends_at)
values(pg_temp.fid(38),'PHASE2CCOUPON','fixed',100,now()-interval '1 day',now()+interval '1 day');
insert into public.categories(id,name,slug,parent_id) values
  (pg_temp.fid(39),'Fixture public parent','phase2c-extra-parent',null),
  (pg_temp.fid(40),'Fixture public child','phase2c-extra-child',pg_temp.fid(39));
update public.navigation_menus set label='Updated navigation' where id=pg_temp.fid(35);
update public.faqs set answer='The updated answer.' where id=pg_temp.fid(36);
update public.content_pages set title='Updated fixture care' where id=pg_temp.fid(33);
update public.promotions set name='Updated promotion' where id=pg_temp.fid(37);
update public.coupons set discount_value=200 where id=pg_temp.fid(38);
update public.categories set name='Updated child' where id=pg_temp.fid(40);
select pg_temp.denied($$insert into public.content_pages(slug,title,body,is_published) values('vendor-terms','Unapproved','{}',true)$$,
  'Business and Legal Information');
reset role;
set role anon;
select pg_temp.check((select published_at is not null from public.content_pages where id=pg_temp.fid(33)), 'published page visible anonymously');
select pg_temp.check((select count(*)=1 from public.homepage_sections where id=pg_temp.fid(34)),'published homepage section visible anonymously');
select pg_temp.check((select label='Updated navigation' from public.navigation_menus where id=pg_temp.fid(35))
  and (select answer='The updated answer.' from public.faqs where id=pg_temp.fid(36))
  and (select title='Updated fixture care' from public.content_pages where id=pg_temp.fid(33)),
  'navigation, FAQ and information page edits are visible anonymously');
select pg_temp.check((select name='Updated promotion' from public.promotions where id=pg_temp.fid(37)),
  'Admin promotion edits reach the public promotion list');
select pg_temp.check((select name='Updated child' and parent_id=pg_temp.fid(39) from public.categories
  where id=pg_temp.fid(40)), 'public reads reflect the edited subcategory and retain the parent');
reset role;
set role authenticated;
select pg_temp.actor(5,'aal2');
update public.content_pages set is_published=false where id=pg_temp.fid(33);
update public.homepage_sections set is_published=false where id=pg_temp.fid(34);
update public.navigation_menus set is_published=false where id=pg_temp.fid(35);
update public.faqs set is_published=false where id=pg_temp.fid(36);
update public.promotions set is_active=false where id=pg_temp.fid(37);
update public.categories set is_active=false where id in (pg_temp.fid(39),pg_temp.fid(40));
reset role;
set role anon;
select pg_temp.check((select count(*)=0 from public.content_pages where id=pg_temp.fid(33)),'hidden page excluded');
select pg_temp.check((select count(*)=0 from public.homepage_sections where id=pg_temp.fid(34)),'hidden homepage section excluded');
select pg_temp.check(not exists(select from public.navigation_menus where id=pg_temp.fid(35))
  and not exists(select from public.faqs where id=pg_temp.fid(36))
  and not exists(select from public.promotions where id=pg_temp.fid(37))
  and not exists(select from public.categories where id in (pg_temp.fid(39),pg_temp.fid(40))),
  'hidden navigation and FAQ and inactive promotion and categories leave public reads');

reset role;
set role authenticated;
select pg_temp.actor(1);
insert into context values('address_a',(public.manage_my_address('save',null,pg_temp.addr())).id);
insert into context values('address_b',(public.manage_my_address('save',null,pg_temp.addr('Second store road'))).id);
select pg_temp.check((select count(*)=1 from public.addresses where is_default),'default address remains unique');
select pg_temp.denied($$select public.manage_my_address('save',null,pg_temp.addr('Invalid','070001'))$$,'invalid_checkout_address');
select pg_temp.actor(2);
select pg_temp.denied($$select public.manage_my_address('make_default',pg_temp.value('address_a')::uuid)$$,'Address unavailable');
select pg_temp.denied($$select public.manage_my_address('delete',pg_temp.value('address_b')::uuid)$$,'Address unavailable');
select pg_temp.actor(1);
select public.manage_my_address('delete',pg_temp.value('address_b')::uuid);
select pg_temp.check((select is_default from public.addresses where id=pg_temp.value('address_a')::uuid),'deleting default promotes the remaining address');
reset role;

-- The first session leaves its default change uncommitted while a second waits on the same buyer.
select dblink_connect('first',format('host=%L port=%L dbname=%L user=%L',:'HOST',:'PORT',:'DBNAME',:'USER'));
select dblink_connect('second',format('host=%L port=%L dbname=%L user=%L',:'HOST',:'PORT',:'DBNAME',:'USER'));
do $$
declare
  setup text:=format('begin; set local role authenticated; set local statement_timeout=''12s''; set local request.jwt.claims=%L',
    jsonb_build_object('sub',pg_temp.fid(1),'aal','aal1'));
  first_cmd text:=format('select (public.manage_my_address(''save'',null,%L)).id',pg_temp.addr('Concurrent first'));
  second_cmd text:=format('select (public.manage_my_address(''save'',null,%L)).id',pg_temp.addr('Concurrent second'));
  holder integer;
  waiter integer;
  deadline timestamptz:=clock_timestamp()+interval '5 seconds';
begin
  perform dblink_exec('first',setup);
  perform dblink_exec('second',setup);
  select pid into holder from dblink('first','select pg_backend_pid()') x(pid integer);
  select pid into waiter from dblink('second','select pg_backend_pid()') x(pid integer);
  perform id from dblink('first',first_cmd) x(id uuid);
  perform dblink_send_query('second',second_cmd);
  while not holder=any(pg_blocking_pids(waiter)) loop
    if clock_timestamp()>deadline then raise exception 'Default address saves did not serialize'; end if;
    perform pg_sleep(.02);
  end loop;
  perform dblink_exec('first','commit');
  perform id from dblink_get_result('second') x(id uuid);
  perform * from dblink_get_result('second') x(id uuid);
  perform dblink_exec('second','commit');
end
$$;
select dblink_disconnect('first'),dblink_disconnect('second');
select pg_temp.check((select count(*)=1 and bool_and(line1='Concurrent second') from public.addresses
  where user_id=pg_temp.fid(1) and is_default),'concurrent default address saves serialize');

set role authenticated;
select pg_temp.actor(1);
insert into public.carts(id,user_id) values(pg_temp.fid(70),pg_temp.fid(1));
insert into public.cart_items(cart_id,variant_id,quantity)
  select pg_temp.fid(70),id,1 from public.product_variants where product_id=pg_temp.fid(41);
select pg_temp.check((public.calculate_cart('PHASE2CCOUPON')->>'discount_paise')::integer=200,
  'checkout uses the edited Admin coupon value');
select pg_temp.actor(5,'aal2');
update public.coupons set is_active=false where id=pg_temp.fid(38);
select pg_temp.actor(1);
select pg_temp.denied($$select public.calculate_cart('PHASE2CCOUPON')$$,'coupon_invalid_or_expired');
insert into context values('order',public.create_order(pg_temp.addr(),'phase2c-checkout'));
select public.manage_my_address('save',pg_temp.value('address_a')::uuid,pg_temp.addr('Edited store road'));
select pg_temp.check(public.my_storefront_order_detail(pg_temp.value('order')::uuid)#>>'{shipping_address,line1}'='Original store road','order retains original address snapshot');
select pg_temp.actor(2);
select pg_temp.denied($$select public.my_storefront_order_detail(pg_temp.value('order')::uuid)$$,'Order unavailable');

select pg_temp.actor(4,'aal2');
select public.save_catalogue_product(pg_temp.fid(41),pg_temp.product_json()||jsonb_build_object(
  'version',(select updated_at from public.products where id=pg_temp.fid(41)),
  'variants',(select jsonb_build_array(jsonb_build_object('id',id,'sku',sku,'selling_price_paise',190000,'original_price_paise',200000,
    'is_active',true,'quantity_on_hand',12,'expected_quantity',12,'reorder_level',2)) from public.product_variants where product_id=pg_temp.fid(41)),
  'images',(select jsonb_build_array(jsonb_build_object('id',id,'alt_text','Updated weave','sort_order',0)) from public.product_images where product_id=pg_temp.fid(41))));
reset role;
set role anon;
select pg_temp.check((public.search_catalog(p_slug=>'fixture-soft-silk')#>>'{items,0,price}')::integer=190000,'price update is visible on independent public read');
select pg_temp.check(public.search_catalog(p_slug=>'fixture-soft-silk')#>>'{items,0,images,0,alt}'='Updated weave','image alt text updated');
reset role;
set role authenticated;
select pg_temp.actor(4,'aal2');
select public.set_catalogue_product_status(array[pg_temp.fid(41)],'archived');
reset role;
set role anon;
select pg_temp.check((public.search_catalog(p_slug=>'fixture-soft-silk')->>'total')::integer=0,'archive hides catalogue item');
reset role;
set role authenticated;
select pg_temp.actor(1);
select pg_temp.check((public.my_storefront_order_detail(pg_temp.value('order')::uuid)#>>'{items,0,unit_price_paise}')::integer=180000,
  'archive and price changes preserve order line snapshots');

select pg_temp.actor(8,'aal2');
select pg_temp.denied($$select public.admin_storefront_customers(1)$$,'42501');
select pg_temp.denied($$select public.admin_storefront_orders(1)$$,'42501');
select pg_temp.actor(7,'aal2');
select pg_temp.check(public.admin_storefront_customer(pg_temp.fid(1))#>>'{orders,0,payment_method}'='cod','support reads authorized order summary');
select pg_temp.actor(5,'aal2');
select public.core_shipping_settings('{"kind":"method","code":"standard","charge_paise":5000,"free_threshold_paise":200000,"is_active":true,"pins":[]}'::jsonb);
select pg_temp.actor(4,'aal2');
select public.set_catalogue_product_status(array[pg_temp.fid(41)],'published');
select pg_temp.actor(3);
insert into public.carts(id,user_id) values(pg_temp.fid(72),pg_temp.fid(3));
insert into public.cart_items(cart_id,variant_id,quantity) select pg_temp.fid(72),id,1 from public.product_variants where product_id=pg_temp.fid(41);
select pg_temp.check((public.calculate_cart()->>'shipping_paise')::integer=5000,'shipping rate is authoritative for a below-threshold cart');
update public.cart_items set quantity=2 where cart_id=pg_temp.fid(72);
select pg_temp.check((public.calculate_cart()->>'shipping_paise')::integer=0,'shipping becomes free at the saved threshold');
select pg_temp.check((public.calculate_cart()->>'subtotal_paise')::integer=380000,'checkout uses the adjusted public variant price');
select pg_temp.actor(6,'aal2');
select pg_temp.check((public.admin_storefront_orders(1)->>'count')::integer>=1,'warehouse has authorized order list');
select pg_temp.denied($$select public.admin_storefront_customer(pg_temp.fid(1))$$,'42501');
reset role;

insert into auth.users(id,email,raw_user_meta_data)
  select pg_temp.fid(n),'phase2c-page-'||n||'@example.test','{"full_name":"Paging Fixture"}'
  from generate_series(200,804) n;
set role authenticated;
select pg_temp.actor(5,'aal2');
select pg_temp.check((public.admin_storefront_customers(1,'Paging Fixture')->>'count')::integer=605,'customer count exceeds former silent caps');
select pg_temp.check(jsonb_array_length(public.admin_storefront_customers(13,'Paging Fixture')->'rows')=5,'server returns final page past row 600');
reset role;
