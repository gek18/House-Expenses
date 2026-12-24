-- Optional, run manually as postgres after 20261221000800_subscription_changes.
-- Replace BOTH placeholders with the UIDs of dedicated, confirmed Supabase
-- Auth users. Do not use real customer accounts or store tester credentials.
-- Run after 20261221000900_permanent_review_access. Re-running is safe.
begin;
do $$
declare
  reviewer_id uuid := 'REVIEW_USER_UUID';
  resident_id uuid := 'DEMO_RESIDENT_UUID';
  demo uuid;
  member_a uuid := gen_random_uuid();
  member_b uuid := gen_random_uuid();
  groceries uuid := gen_random_uuid();
  supplies uuid := gen_random_uuid();
  personal_bill uuid := gen_random_uuid();
  alphabet constant text := 'ABCDEFGHJKMNPQRSTUVWXYZ23456789';
  code text;
begin
  if reviewer_id=resident_id or (select count(*) from auth.users
    where id in (reviewer_id,resident_id) and email_confirmed_at is not null and not is_anonymous)<>2
    then raise exception 'Use two different confirmed demo accounts'; end if;
  select home into demo from house_private.review_access where reviewer=reviewer_id;
  if demo is not null then
    if (select count(*) from public.house_members where house_id=demo
      and user_id in (reviewer_id,resident_id) and left_at is null)<>2
      then raise exception 'Review membership changed. Check the demo house first.'; end if;
    update house_private.review_access set expires_at='infinity' where reviewer=reviewer_id;
  else
    if exists(select 1 from public.house_members where user_id in (reviewer_id,resident_id))
      then raise exception 'Use dedicated accounts without prior household memberships'; end if;
    select string_agg(substr(alphabet,1+get_byte(uuid_send(gen_random_uuid()),0)%length(alphabet),1),'')
      into code from generate_series(1,8);
    insert into public.houses(name,owner_id,currency,invite_code)
      values('بيت المراجعة',reviewer_id,'TRY',code) returning id into demo;
    insert into public.house_members(id,house_id,user_id,name) values
      (member_a,demo,reviewer_id,'المراجع'),(member_b,demo,resident_id,'سامر');
    insert into public.expenses(id,house_id,payer_id,amount,description,day) values
      (groceries,demo,member_a,60000,'مواد غذائية',current_date),
      (supplies,demo,member_b,24000,'مستلزمات منزلية',current_date),
      (personal_bill,demo,member_a,8500,'قهوة',current_date);
    insert into public.expense_participants(house_id,expense_id,member_id,share) values
      (demo,groceries,member_a,30000),(demo,groceries,member_b,30000),
      (demo,supplies,member_a,12000),(demo,supplies,member_b,12000),
      (demo,personal_bill,member_a,8500);
    insert into house_private.review_access(reviewer,home,expires_at)
      values(reviewer_id,demo,'infinity');
    update public.houses set revision=revision+1 where id=demo;
  end if;
  update public.houses set billing_revision=billing_revision+1 where id=demo;
end $$;
commit;
