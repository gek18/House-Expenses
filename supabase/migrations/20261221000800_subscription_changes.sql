-- Run once after 20261221000700_store_billing.sql. Start in sandbox.
begin;

-- Only the database administrator can change the active store environment.
create table house_private.billing_environment (
  singleton boolean primary key default true check (singleton),
  sandbox boolean not null
);
insert into house_private.billing_environment(sandbox) values(true);
alter table house_private.billing_environment enable row level security;
revoke all on house_private.billing_environment from public,anon,authenticated;
create view house_private.current_plans as
  select s.* from public.subscriptions s
  join house_private.store_bindings b on b.id=s.binding
  join house_private.billing_environment e on e.sandbox=b.sandbox
  where not s.superseded;
revoke all on house_private.current_plans from public,anon,authenticated;

-- A reviewer can see ad-free service only in the assigned demonstration house.
-- Never authorize a user by email, metadata, device or build configuration.
create table house_private.review_access (
  reviewer uuid primary key references auth.users(id) on delete cascade,
  home uuid not null references public.houses(id) on delete cascade,
  expires_at timestamptz not null
);
alter table house_private.review_access enable row level security;
revoke all on house_private.review_access from public,anon,authenticated;

-- Record which product was requested if Apple retains the old personal token
-- during a group upgrade. No target comes from the receipt verification request.
alter table house_private.checkout_locks add column product_id text;
create index checkout_by_buyer on house_private.checkout_locks(buyer);

create or replace function house_private.plan_status(target uuid) returns jsonb
language plpgsql stable security definer set search_path='' as $$
declare
  who uuid:=house_private.actor();
  me uuid;
  plan public.subscriptions%rowtype;
  personal public.subscriptions%rowtype;
  demo_end timestamptz;
begin
  select id into me from public.house_members where house_id=target and user_id=who and left_at is null;
  if me is null then raise exception 'not_a_member'; end if;
  select * into personal from house_private.current_plans
    where house_id is null and buyer_id=who and revoked_at is null and expires_at>now()
    order by expires_at desc limit 1;
  select * into plan from house_private.current_plans where house_id=target
    and revoked_at is null and expires_at>now() order by verified_at desc limit 1;
  select expires_at into demo_end from house_private.review_access
    where reviewer=who and home=target and expires_at>now();
  return jsonb_build_object('personal_end',personal.expires_at,'personal_platform',personal.platform,
    'review_end',demo_end,'house_end',plan.expires_at,'capacity',coalesce(plan.capacity,0),
    'buyer',coalesce(plan.buyer_id=who,false),'platform',plan.platform,
    'other_home_end',(select max(expires_at) from house_private.current_plans
      where buyer_id=who and house_id<>target and revoked_at is null and expires_at>now()),
    'covered',exists(select 1 from public.subscription_seats
      where member_id=me and subscription_id=plan.id));
end $$;

-- Serialize purchases for each buyer and house. Require the exact old Play
-- token, even when switching from the personal tier. Never return it to a client.
drop function public.begin_store_purchase(uuid,uuid,text,text,boolean);
create function public.begin_store_purchase(who uuid,target uuid,store text,product text,
  testing boolean,previous_receipt text default null)
returns uuid language plpgsql security definer set search_path='' as $$
declare
  slots int:=case product when 'personal_monthly' then 1 when 'house4_monthly' then 4
    when 'house6_monthly' then 6 when 'house8_monthly' then 8 end;
  plan public.subscriptions%rowtype;
  mine public.subscriptions%rowtype;
  me uuid; destination uuid; result uuid;
begin
  if slots is null or store not in ('ios','android') then raise exception 'invalid_product'; end if;
  if not exists(select 1 from house_private.billing_environment where sandbox=testing for share)
    then raise exception 'unavailable'; end if;
  perform pg_advisory_xact_lock(hashtextextended(who::text,81));
  perform 1 from public.houses where id=target for update;
  select id into me from public.house_members where house_id=target and user_id=who and left_at is null;
  if me is null then raise exception 'not_a_member'; end if;
  if exists(select 1 from house_private.review_access where reviewer=who and home=target and expires_at>now())
    then raise exception 'already_covered'; end if;
  select * into plan from house_private.current_plans where house_id=target
    and revoked_at is null and expires_at>now() order by verified_at desc limit 1;
  select * into mine from house_private.current_plans where buyer_id=who
    and revoked_at is null and expires_at>now() order by verified_at desc limit 1;
  if mine.house_id<>target then raise exception 'other_home'; end if;
  if mine.platform<>store then raise exception 'other_store'; end if;
  if mine.product_id=product then raise exception 'already_covered'; end if;
  if store='android' and previous_receipt is distinct from mine.store_ref then
    raise exception 'restore_first';
  end if;
  if slots=1 then
    if plan.buyer_id is distinct from who and exists(select 1 from public.subscription_seats
      where subscription_id=plan.id and member_id=me) then raise exception 'already_covered'; end if;
  else
    destination:=target;
    if (select count(*) from public.house_members where house_id=target and left_at is null and user_id is not null)<2
      then raise exception 'need_residents'; end if;
    if plan.id is not null and plan.buyer_id is distinct from who then raise exception 'already_covered'; end if;
  end if;
  if slots>1 or plan.buyer_id=who then
    delete from house_private.checkout_locks where buyer=who and home<>target;
    insert into house_private.checkout_locks as l(home,buyer,until_at,product_id)
      values(target,who,now()+interval '10 minutes',product)
      on conflict(home) do update set buyer=who,until_at=excluded.until_at,product_id=product
      where l.buyer=who or l.until_at<=now();
    if not found then raise exception 'checkout_busy'; end if;
  end if;
  insert into house_private.store_bindings(buyer,home,platform,sandbox)
    values(who,destination,store,testing) on conflict do nothing;
  select id into strict result from house_private.store_bindings where buyer=who
    and home is not distinct from destination and platform=store and sandbox=testing;
  return result;
end $$;
revoke all on function public.begin_store_purchase(uuid,uuid,text,text,boolean,text) from public,anon,authenticated;
grant execute on function public.begin_store_purchase(uuid,uuid,text,text,boolean,text) to service_role;

-- Receipts stay bound to the verified buyer. Apple can reuse an original
-- transaction across a level change. Play issues a new, linked purchase token.
create or replace function public.apply_store_purchase(who uuid,store text,account_key uuid,receipt text,
  product text,until_at timestamptz,testing boolean,linked text,revisit boolean,started timestamptz)
returns boolean language plpgsql security definer set search_path='' as $$
declare
  token_owner house_private.store_bindings%rowtype;
  previous public.subscriptions%rowtype;
  replaced public.subscriptions%rowtype;
  destination uuid; resolved uuid; active_home uuid; affected uuid;
  valid boolean:=until_at>now(); changed boolean; switching boolean;
begin
  if not exists(select 1 from house_private.billing_environment where sandbox=testing for share)
    then raise exception 'unavailable'; end if;
  select * into token_owner from house_private.store_bindings
    where id=account_key and platform=store and sandbox=testing;
  if not found or (who is not null and who is distinct from token_owner.buyer)
    then raise exception 'wrong_owner'; end if;
  perform pg_advisory_xact_lock(hashtextextended(coalesce(token_owner.buyer,account_key)::text,81));
  select * into previous from public.subscriptions where platform=store and store_ref=receipt;
  if previous.id is not null then
    if previous.buyer_id is distinct from token_owner.buyer
      or (previous.buyer_id is null and previous.binding<>account_key)
      or not exists(select 1 from house_private.store_bindings where id=previous.binding and sandbox=testing)
      then raise exception 'wrong_owner'; end if;
    if previous.superseded then return false; end if;
    if previous.verified_at>started then return previous.revoked_at is null and previous.expires_at>now(); end if;
  elsif who is null or not valid then
    return false;
  end if;

  if store='android' and linked is not null and previous.id is null then
    select * into replaced from public.subscriptions where platform=store and store_ref=linked;
    if found and (replaced.buyer_id is distinct from token_owner.buyer or replaced.superseded
      or not exists(select 1 from house_private.store_bindings where id=replaced.binding and sandbox=testing))
      then raise exception 'wrong_owner'; end if;
  end if;
  -- A revocation only removes the current grant. Never move it to another target.
  if not valid then
    product:=previous.product_id;
    destination:=previous.house_id;
  elsif product<>'personal_monthly' then
    destination:=coalesce(previous.house_id,replaced.house_id,token_owner.home);
    if destination is null and store='ios' then
      select home into destination from house_private.checkout_locks where buyer=token_owner.buyer
        and product_id=product and until_at>now();
    end if;
    if destination is null or (token_owner.home is not null and destination<>token_owner.home)
      then raise exception 'wrong_owner'; end if;
  end if;
  if token_owner.buyer is null and destination is distinct from token_owner.home then
    raise exception 'wrong_owner';
  end if;
  switching:=previous.id is null or previous.house_id is distinct from destination;
  select house_id into active_home from public.house_members where user_id=token_owner.buyer and left_at is null;
  perform 1 from public.houses where id in (previous.house_id,replaced.house_id,destination,active_home)
    order by id for update;
  perform 1 from house_private.store_bindings where id=account_key and buyer is not distinct from token_owner.buyer for update;
  if not found then raise exception 'wrong_owner'; end if;
  -- Ordinary renewals stay with the original house even if the buyer moved.
  if valid and destination is not null and switching then
    if not exists(select 1 from public.house_members where house_id=destination
      and user_id=token_owner.buyer and left_at is null)
      then raise exception 'other_home'; end if;
    if (select count(*) from public.house_members where house_id=destination
      and left_at is null and user_id is not null)<2 then raise exception 'need_residents'; end if;
  end if;
  if previous.id is not null then
    perform 1 from public.subscriptions where id=previous.id and not superseded for update;
    if not found then return false; end if;
  end if;
  if valid and exists(select 1 from house_private.current_plans s
    where s.id is distinct from previous.id and s.id is distinct from replaced.id
      and (s.buyer_id=token_owner.buyer or s.house_id=destination)
      and s.revoked_at is null and s.expires_at>now())
    then raise exception 'already_covered'; end if;

  resolved:=account_key;
  if destination is distinct from token_owner.home then
    insert into house_private.store_bindings(buyer,home,platform,sandbox)
      values(token_owner.buyer,destination,store,testing) on conflict do nothing;
    select id into strict resolved from house_private.store_bindings where buyer=token_owner.buyer
      and home is not distinct from destination and platform=store and sandbox=testing;
  end if;
  if replaced.id is not null then
    delete from public.subscription_seats where subscription_id=replaced.id;
    update public.subscriptions set superseded=true,check_after=null where id=replaced.id;
  end if;
  changed:=switching or previous.product_id<>product or previous.expires_at<>until_at
    or (previous.revoked_at is null)<>valid;
  if changed then
    delete from public.subscription_seats where subscription_id=previous.id;
  end if;
  insert into public.subscriptions as saved(buyer_id,house_id,platform,store_ref,product_id,expires_at,
    revoked_at,verified_at,binding,check_after)
  values(token_owner.buyer,destination,store,receipt,product,until_at,case when not valid then now() end,
    started,resolved,case when valid then least(until_at,now()+case when testing then interval '5 minutes'
      else interval '1 hour' end) when revisit then now()+case when testing then interval '5 minutes'
      else interval '1 hour' end end)
  on conflict(platform,store_ref) do update set product_id=excluded.product_id,house_id=excluded.house_id,
    binding=excluded.binding,expires_at=excluded.expires_at,revoked_at=excluded.revoked_at,
    verified_at=excluded.verified_at,check_after=excluded.check_after
    where saved.id=previous.id and not saved.superseded and saved.verified_at<=started;
  if not found then raise exception 'wrong_owner'; end if;
  delete from house_private.checkout_locks where buyer=token_owner.buyer and product_id=product and valid;
  if changed then
    for affected in select distinct x from unnest(array[previous.house_id,replaced.house_id,destination,active_home]) x
      where x is not null order by x
    loop
      perform house_private.assign_seats(affected);
    end loop;
  end if;
  return valid;
end $$;

create or replace function house_private.assign_seats(target uuid) returns void
language plpgsql security definer set search_path='' as $$
declare plan public.subscriptions%rowtype;
begin
  delete from public.subscription_seats where house_id=target;
  select * into plan from house_private.current_plans where house_id=target
    and revoked_at is null and expires_at>now() order by verified_at desc limit 1;
  if found then
    insert into public.subscription_seats(subscription_id,house_id,capacity,seat_no,member_id)
      select plan.id,target,plan.capacity,
        row_number() over(order by (m.user_id=plan.buyer_id) desc,m.joined_at,m.id),m.id
      from public.house_members m where m.house_id=target and m.left_at is null and m.user_id is not null
      order by (m.user_id=plan.buyer_id) desc,m.joined_at,m.id limit plan.capacity;
  end if;
  update public.houses set billing_revision=billing_revision+1 where id=target;
end $$;

create or replace function public.claim_store_checks() returns jsonb
language sql security definer set search_path='' as $$
  with due as (
    select id from public.subscriptions where check_after<=now() and not superseded
      and id in (select id from house_private.current_plans)
      order by check_after limit 20 for update skip locked
  ), rows_due as (
    update public.subscriptions s set check_after=now()+interval '5 minutes' from due
      where s.id=due.id returning s.platform,s.store_ref,s.binding
  )
  select coalesce(jsonb_agg(jsonb_build_object('store',r.platform,'proof',r.store_ref,'sandbox',b.sandbox)),'[]'::jsonb)
    from rows_due r join house_private.store_bindings b on b.id=r.binding
$$;
create or replace function house_private.refresh_store_plans() returns void
language plpgsql security definer set search_path='' as $$
begin
  if exists(select 1 from house_private.current_plans where check_after<=now()) then
    perform net.http_post(url:='https://seaolkjiomaehcptyauh.supabase.co/functions/v1/store-billing',
      headers:=jsonb_build_object('Content-Type','application/json','x-billing-hook',
        (select decrypted_secret from vault.decrypted_secrets where name='sajelha_billing_hook')),
      body:='{}'::jsonb,timeout_milliseconds:=60000);
  end if;
end $$;

-- Recompute seats when the administrator switches environments.
create function house_private.billing_environment_changed() returns trigger
language plpgsql security definer set search_path='' as $$
declare target uuid;
begin
  if new.sandbox is distinct from old.sandbox then
    delete from house_private.checkout_locks;
    for target in select id from public.houses order by id for update loop
      perform house_private.assign_seats(target);
    end loop;
  end if;
  return null;
end $$;
revoke all on function house_private.billing_environment_changed() from public,anon,authenticated;
create trigger change_billing_environment after update on house_private.billing_environment
  for each row execute function house_private.billing_environment_changed();
notify pgrst, 'reload schema';
commit;
