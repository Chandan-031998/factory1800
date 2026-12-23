-- Includes the existing LP2–LP4, inventory and manual shipment regression chain.
\ir core_logistics_portal_lp4.sql

begin;
insert into auth.users(id,email,email_confirmed_at) values
  (pg_temp.uid(970),'hd1-rider@example.test',now()),
  (pg_temp.uid(971),'hd1-other@example.test',now()),
  (pg_temp.uid(972),'hd1-unverified@example.test',null);
create function pg_temp.hd1_application() returns jsonb language sql as $$
  select '{"kind":"managed_individual_rider","name":"Synthetic Rider","phone":"9876543210",
    "office_address":"Fixture residential address","city":"Mysuru","state":"Karnataka","pins":["570001"],
    "vehicle_type":"two_wheeler","vehicle_registration":"KA01HD1234"}'::jsonb
$$;

set local role authenticated;
select pg_temp.actor(12);
select pg_temp.denied($$select public.core_hd1_admin()$$,'42501');
select pg_temp.actor(13,'aal2');
select pg_temp.denied($$select public.core_hd1_admin()$$,'42501');
select pg_temp.actor(12,'aal2');
insert into context select 'hd1-invite',public.core_hd1_admin('invite','{"email":"hd1-rider@example.test"}')->>'id';
select pg_temp.actor(971,'aal2');
select pg_temp.denied($$select public.core_logistics_portal_accept_invite(pg_temp.v('hd1-invite')::uuid)$$,'PT404');
select pg_temp.actor(972);
select pg_temp.denied($$select public.core_logistics_portal_profile(pg_temp.hd1_application())$$,'42501');
select pg_temp.actor(970);
select pg_temp.ok(public.core_logistics_portal_accept_invite(pg_temp.v('hd1-invite')::uuid) @>
  '{"status":"unregistered","rider_invited":true}', 'recruitment invitation preserves the review requirement');
select pg_temp.denied($$select public.core_logistics_portal_accept_invite(pg_temp.v('hd1-invite')::uuid)$$,'PT404');
select pg_temp.ok(public.core_logistics_portal_profile(pg_temp.hd1_application()) @>
  '{"status":"pending_verification","profile":{"name":"Synthetic Rider","kind":"managed_individual_rider","vehicle_registration":"KA01HD1234"}}',
  'invited rider can apply with a personal name and no company or GST');
select pg_temp.ok(public.core_logistics_portal_profile(pg_temp.hd1_application()||'{"phone":"9876501234"}') @>
  '{"profile":{"phone":"9876501234"}}','pending rider can correct contact details');
select pg_temp.actor(970,'aal2');
select pg_temp.ok(not public.core_lp2_access(),'pending rider cannot access shipment operations');
select pg_temp.denied($$select * from public.core_hd1_riders$$,'42501');
select pg_temp.actor(12,'aal2');
select pg_temp.ok((public.core_hd1_admin('applications')->>'count')::int=1,'Admin can find pending rider applications');
select public.core_logistics_portal_review('status',pg_temp.uid(970),jsonb_build_object('status','under_review',
  'version',public.core_logistics_portal_review('detail',pg_temp.uid(970))->'updated_at'));
select pg_temp.denied($$select public.core_logistics_portal_review('status',pg_temp.uid(970),jsonb_build_object('status','approved',
  'version',public.core_logistics_portal_review('detail',pg_temp.uid(970))->'updated_at'))$$,'at least one verification document');

-- Synthetic metadata represents files already verified by the private upload path.
reset role;
insert into storage.objects(bucket_id,name,metadata)
select 'logistics-applications',pg_temp.uid(970)::text||'/'||kind,jsonb_build_object('mimetype',mime)
from (values ('driving_licence','application/pdf'),('vehicle','application/pdf'),('profile_photo','image/jpeg'),('invalid_photo','application/pdf')) f(kind,mime);
select pg_temp.denied($$insert into public.core_logistics_application_documents(user_id,kind,object_path)
  values(pg_temp.uid(970),'profile_photo',pg_temp.uid(970)::text||'/invalid_photo')$$,'Choose a JPEG');
insert into public.core_logistics_application_documents(user_id,kind,object_path)
select pg_temp.uid(970),kind,pg_temp.uid(970)::text||'/'||kind
from unnest(array['driving_licence','profile_photo']) kind;
select pg_temp.ok((select not public from storage.buckets where id='logistics-applications'),'rider evidence stays in the private application bucket');
set local role authenticated;
select pg_temp.actor(971,'aal2');
select pg_temp.ok(not public.core_logistics_applicant_document_read(pg_temp.uid(970)::text||'/profile_photo'),
  'another rider cannot read the photo');
select pg_temp.actor(12,'aal2');
select pg_temp.denied($$select public.core_logistics_portal_review('status',pg_temp.uid(970),jsonb_build_object('status','approved',
  'version',public.core_logistics_portal_review('detail',pg_temp.uid(970))->'updated_at'))$$,'Review the driving licence and vehicle document');
reset role;
insert into public.core_logistics_application_documents(user_id,kind,object_path)
values(pg_temp.uid(970),'vehicle',pg_temp.uid(970)::text||'/vehicle');
set local role authenticated;
select pg_temp.actor(12,'aal2');
insert into context select 'hd1-partner',public.core_logistics_portal_review('status',pg_temp.uid(970),
  jsonb_build_object('status','approved','version',public.core_logistics_portal_review('detail',pg_temp.uid(970))->'updated_at'))->>'partner_id';
select pg_temp.ok(public.core_hd1_admin()#>>'{riders,0,status}'='inactive','approval creates an inactive rider with a unique code');
select pg_temp.actor(970);
select pg_temp.ok(public.core_logistics_portal_profile()->'rider'='null'::jsonb,'rider details require MFA');
select pg_temp.actor(970,'aal2');
select pg_temp.ok(not public.core_lp2_access(),'approval alone does not enroll a managed rider');
select pg_temp.ok(public.core_logistics_portal_profile()#>>'{rider,rider_id}' like 'F18-R-%','rider sees the assigned rider identity after MFA');
select pg_temp.actor(12,'aal2');
insert into context select 'hd1-city',public.core_hd1_admin('city','{"name":"Mysuru","state":"Karnataka"}')->>'id';
insert into context select 'hd1-other-city',public.core_hd1_admin('city','{"name":"Bengaluru","state":"Karnataka"}')->>'id';
insert into context select 'hd1-zone',public.core_hd1_admin('zone',
  jsonb_build_object('parent',pg_temp.v('hd1-city'),'name','Central','pins',array['570001']))->>'id';
insert into context select 'hd1-other-zone',public.core_hd1_admin('zone',
  jsonb_build_object('parent',pg_temp.v('hd1-other-city'),'name','North','pins',array['560001']))->>'id';
select pg_temp.denied($$select public.core_hd1_admin('zone',
  jsonb_build_object('parent',pg_temp.v('hd1-city'),'name','Overlap','pins',array['570001']))$$,'already belong');
insert into context select 'hd1-hub',public.core_hd1_admin('hub',
  jsonb_build_object('parent',pg_temp.v('hd1-zone'),'name','Mysuru dispatch','address','Fixture pickup hub','opens_at','08:00','closes_at','18:00'))->>'id';

create function pg_temp.hd1_edit(status text, zone text, hub text) returns jsonb language sql as $$
  select jsonb_build_object('id',r->>'id','version',r->>'updated_at','partner_version',r->>'partner_version',
    'name','Synthetic Rider Updated','address','Updated residential address','phone','9876501234',
    'parent',zone,'hub_id',hub,'status',status,'available',true,'vehicle_type','two_wheeler','vehicle_registration','KA01HD1234')
  from jsonb_array_elements(public.core_hd1_admin()->'riders') r where r->>'id'=pg_temp.v('hd1-partner')
$$;
select pg_temp.denied($$select public.core_hd1_admin('rider',pg_temp.hd1_edit('active',null,null))$$,'assigned zone');
select pg_temp.denied($$select public.core_hd1_admin('rider',pg_temp.hd1_edit('active',pg_temp.v('hd1-other-zone'),pg_temp.v('hd1-hub')))$$,
  'hub must belong');
select public.core_hd1_admin('rider',pg_temp.hd1_edit('active',pg_temp.v('hd1-zone'),pg_temp.v('hd1-hub'))||
  '{"bank_account":"1234567890","beneficiary":"Synthetic Rider","ifsc":"TEST0123456"}');
select pg_temp.ok(public.core_hd1_admin()#>'{riders,0}' @>
  '{"status":"active","available":true,"name":"Synthetic Rider Updated","bank_last4":"7890"}',
  'Admin saves an active rider profile, zone and payout details');
select pg_temp.ok(public.core_hd1_admin()::text not like '%1234567890%','rider list masks the account number');
select public.core_logistics_portal_rollout(pg_temp.v('hd1-partner')::uuid,true);
select pg_temp.actor(970,'aal2');
select pg_temp.ok(public.core_lp2_access() and public.core_logistics_portal_profile()#>'{rider}' @>
  '{"city":"Mysuru","zone":"Central","hub":"Mysuru dispatch","available":true}','approved enrolled rider sees their assigned zone and hub');

reset role;
select public.core_hd1_validate_assignment(pg_temp.v('hd1-partner')::uuid,pg_temp.address());
select pg_temp.denied($$select public.core_hd1_validate_assignment(pg_temp.v('hd1-partner')::uuid,
  pg_temp.address()||'{"city":"Bengaluru","postal_code":"560001"}')$$,'PT409');
select pg_temp.denied($$select public.core_hd1_validate_assignment(pg_temp.v('hd1-partner')::uuid,
  pg_temp.address()||'{"postal_code":"570002"}')$$,'PT409');
set local role authenticated;
select pg_temp.actor(12,'aal2');
select public.core_logistics_config('coverage',jsonb_build_object('method_code','standard','partner_id',pg_temp.v('hd1-partner'),
  'city','Mysuru','state','Karnataka','pin','570001','priority','backup','capability','local','prepaid',true,'active',true,'days_min',1,'days_max',4));
select pg_temp.actor(13,'aal2');
select pg_temp.ok(public.core_fulfilment_operation(pg_temp.order_id(19),pg_temp.uid(1969),'assign_delivery_partner',
  pg_temp.assign(19,1,pg_temp.v('hd1-partner')::uuid)||'{"pickup_location":"Mysuru dispatch","note":"Synthetic rider dispatch"}')->>'shipment_id'
  =pg_temp.v('shipment-19-1'),'in-zone rider assignment uses the canonical shipment and preserves its reference');
select pg_temp.actor(12,'aal2');
select public.core_hd1_admin('rider',pg_temp.hd1_edit('active',pg_temp.v('hd1-other-zone'),null));
select pg_temp.actor(970,'aal2');
select pg_temp.ok((public.core_lp2_shipments(queue=>'all')->>'count')::integer>0,
  'zone changes preserve the previously assigned parcel for the same rider');
select pg_temp.actor(13,'aal2');
select pg_temp.denied($$select public.core_fulfilment_operation(pg_temp.order_id(19),pg_temp.uid(1970),'assign_delivery_partner',
  pg_temp.assign(19,1,pg_temp.v('hd1-partner')::uuid))$$,'PT409');
select pg_temp.actor(12,'aal2');
select pg_temp.denied($$select public.core_schedule_local_return(pg_temp.v('lp3-return')::uuid,pg_temp.v('hd1-partner')::uuid)$$,'PT409');
select public.core_hd1_admin('rider',pg_temp.hd1_edit('suspended',pg_temp.v('hd1-zone'),pg_temp.v('hd1-hub')));
select pg_temp.actor(970,'aal2');
select pg_temp.ok(not public.core_lp2_access() and public.core_logistics_portal_profile()->>'status'='suspended',
  'suspending an enrolled rider revokes operations');
select pg_temp.ok(not public.core_logistics_applicant_document_read(pg_temp.uid(970)::text||'/profile_photo'),
  'suspension also revokes the rider document read grant');

rollback;
