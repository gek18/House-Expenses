-- Apply once after 20261221000600_expense_notifications.sql as postgres.
begin;
alter table public.houses add column billing_revision bigint not null default 0;

-- A store account token is permanently scoped to one buyer and one target.
create table house_private.store_bindings(
  id uuid primary key default gen_random_uuid(),
  buyer uuid references auth.users(id) on delete set null,
  home uuid references public.houses(id) on delete cascade,
  platform text not null check(platform in ('android','ios')),
  sandbox boolean not null
);
-- Deleted buyers must never collide or allow their binding to be reused.
create unique index store_personal on house_private.store_bindings(buyer,platform,sandbox) where home is null;
create unique index store_home on house_private.store_bindings(buyer,home,platform,sandbox) where home is not null;
create table house_private.checkout_locks(
  home uuid primary key references public.houses(id) on delete cascade,
  buyer uuid not null references auth.users(id) on delete cascade,
  until_at timestamptz not null
);
alter table house_private.store_bindings enable row level security;
alter table house_private.checkout_locks enable row level security;
revoke all on house_private.checkout_locks,house_private.store_bindings from public,anon,authenticated;
alter table public.subscriptions
  add column binding uuid references house_private.store_bindings(id) on delete cascade,
  add column check_after timestamptz,
  add column superseded boolean not null default false;
create index store_recheck on public.subscriptions(check_after) where check_after is not null;

create function house_private.assign_seats(target uuid) returns void
language plpgsql security definer set search_path='' as $$
declare plan public.subscriptions%rowtype;
begin
  delete from public.subscription_seats where house_id=target;
  select * into plan from public.subscriptions where house_id=target and not superseded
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

create function house_private.roster_billing() returns trigger
language plpgsql security definer set search_path='' as $$
begin
  if new.left_at is not null then
    delete from house_private.checkout_locks where home=new.house_id and buyer=new.user_id;
  end if;
  perform house_private.assign_seats(new.house_id);
  return null;
end $$;
create trigger update_billing_roster after insert or update of left_at on public.house_members
  for each row execute function house_private.roster_billing();
create function house_private.cleanup_personal_plan() returns trigger
language plpgsql security definer set search_path='' as $$
begin
  delete from house_private.store_bindings where buyer=old.id and home is null;
  return old;
end $$;
create trigger cleanup_individual_billing before delete on auth.users
  for each row execute function house_private.cleanup_personal_plan();

-- Expose only the requesting member's coverage, never receipts or store identifiers.
create function house_private.plan_status(target uuid) returns jsonb
language plpgsql stable security definer set search_path='' as $$
declare who uuid:=house_private.actor(); me uuid; plan public.subscriptions%rowtype; personal_end timestamptz;
begin
  select id into me from public.house_members where house_id=target and user_id=who and left_at is null;
  if me is null then raise exception 'not_a_member'; end if;
  select max(expires_at) into personal_end from public.subscriptions
    where house_id is null and buyer_id=who and revoked_at is null and not superseded and expires_at>now();
  select * into plan from public.subscriptions where house_id=target and revoked_at is null
    and not superseded and expires_at>now() order by verified_at desc limit 1;
  return jsonb_build_object('personal_end',personal_end,'house_end',plan.expires_at,
    'capacity',coalesce(plan.capacity,0),'buyer',coalesce(plan.buyer_id=who,false),
    'platform',plan.platform,'covered',exists(select 1 from public.subscription_seats
      where member_id=me and subscription_id=plan.id));
end $$;
create function public.plan_status(target uuid) returns jsonb
language sql stable security invoker set search_path='' as $$ select house_private.plan_status($1) $$;

-- Service only. The Edge function derives the buyer from the verified access token.
create function public.begin_store_purchase(who uuid,target uuid,store text,product text,testing boolean)
returns uuid language plpgsql security definer set search_path='' as $$
declare
  slots int:=case product when 'personal_monthly' then 1 when 'house4_monthly' then 4
    when 'house6_monthly' then 6 when 'house8_monthly' then 8 end;
  plan public.subscriptions%rowtype; me uuid; destination uuid; result uuid;
begin
  if slots is null then raise exception 'invalid_product'; end if;
  perform 1 from public.houses where id=target for update;
  select id into me from public.house_members where house_id=target and user_id=who and left_at is null;
  if me is null then raise exception 'not_a_member'; end if;
  select * into plan from public.subscriptions where house_id=target and not superseded
    and revoked_at is null and expires_at>now() order by verified_at desc limit 1;
  if slots=1 then
    if exists(select 1 from public.subscription_seats where subscription_id=plan.id and member_id=me)
      or exists(select 1 from public.subscriptions where house_id is null and buyer_id=who
        and not superseded and revoked_at is null and expires_at>now()) then
      raise exception 'already_covered';
    end if;
  else
    destination:=target;
    if (select count(*) from public.house_members where house_id=target and left_at is null and user_id is not null)<2
      then raise exception 'need_residents'; end if;
    if plan.id is not null and (plan.buyer_id is distinct from who or plan.platform<>store or plan.capacity>=slots)
      then raise exception 'already_covered'; end if;
    if exists(select 1 from public.subscriptions where buyer_id=who and house_id<>target
      and not superseded and revoked_at is null and expires_at>now()) then raise exception 'other_home'; end if;
    insert into house_private.checkout_locks as l values(target,who,now()+interval '10 minutes')
      on conflict(home) do update set buyer=who,until_at=excluded.until_at
      where l.buyer=who or l.until_at<=now();
    if not found then raise exception 'checkout_busy'; end if;
  end if;
  insert into house_private.store_bindings(buyer,home,platform,sandbox)
    values(who,destination,store,testing) on conflict do nothing;
  select id into strict result from house_private.store_bindings where buyer=who
    and home is not distinct from destination and platform=store and sandbox=testing;
  return result;
end $$;

create function public.apply_store_purchase(who uuid,store text,account_key uuid,receipt text,
  product text,until_at timestamptz,testing boolean,linked text,revisit boolean,started timestamptz)
returns boolean language plpgsql security definer set search_path='' as $$
declare b house_private.store_bindings%rowtype; old_plan public.subscriptions%rowtype;
  other public.subscriptions%rowtype; valid boolean:=until_at>now(); changed boolean;
begin
  select * into b from house_private.store_bindings where id=account_key and platform=store and sandbox=testing;
  if not found or (who is not null and who is distinct from b.buyer) or
    (b.home is null)<>(product='personal_monthly') then raise exception 'wrong_owner'; end if;
  if b.home is not null then
    perform 1 from public.houses where id=b.home for update;
  end if;
  perform 1 from house_private.store_bindings where id=b.id for update;
  if not found then raise exception 'wrong_owner'; end if;
  select * into old_plan from public.subscriptions where platform=store and store_ref=receipt for update;
  if found then
    if old_plan.binding is distinct from b.id then raise exception 'wrong_owner'; end if;
    if old_plan.superseded then return false; end if;
    if old_plan.verified_at>started then return old_plan.revoked_at is null and old_plan.expires_at>now(); end if;
  else
    if who is null or not valid then return false; end if;
    if store='android' and linked is not null and exists(select 1 from public.subscriptions
        where platform=store and store_ref=linked and binding is distinct from b.id)
      then raise exception 'wrong_owner'; end if;
    if b.home is not null and (not exists(select 1 from public.house_members where house_id=b.home
      and user_id=who and left_at is null) or (select count(*) from public.house_members
      where house_id=b.home and left_at is null and user_id is not null)<2) then raise exception 'need_residents'; end if;
  end if;
  if valid then
    select * into other from public.subscriptions where not superseded and id is distinct from old_plan.id
      and ((b.home is null and buyer_id=b.buyer and house_id is null) or house_id=b.home)
      order by verified_at desc limit 1 for update;
    if found then
      if other.expires_at>now() and other.revoked_at is null and
        (other.binding is distinct from b.id or store<>'android' or linked is distinct from other.store_ref)
        then raise exception 'already_covered'; end if;
      update public.subscriptions set superseded=true,check_after=null where id=other.id;
    end if;
  end if;
  changed:=old_plan.id is null or old_plan.product_id<>product or old_plan.expires_at<>until_at
    or (old_plan.revoked_at is null)<>valid;
  -- Clear old seats before updating generated capacity, including downgrades.
  if changed and b.home is not null then
    delete from public.subscription_seats where subscription_id=old_plan.id;
  end if;
  insert into public.subscriptions(buyer_id,house_id,platform,store_ref,product_id,expires_at,
    revoked_at,verified_at,binding,check_after)
  values(b.buyer,b.home,store,receipt,product,until_at,case when not valid then now() end,
    now(),b.id,case when valid then least(until_at,now()+interval '6 hours')
      when revisit then now()+interval '1 hour' end)
  on conflict(platform,store_ref) do update set product_id=excluded.product_id,
    expires_at=excluded.expires_at,revoked_at=excluded.revoked_at,verified_at=excluded.verified_at,
    check_after=excluded.check_after where subscriptions.binding=excluded.binding;
  if not found then raise exception 'wrong_owner'; end if;
  if b.home is not null then
    delete from house_private.checkout_locks where home=b.home and buyer=b.buyer;
    if changed then perform house_private.assign_seats(b.home); end if;
  elsif changed then
    update public.houses set billing_revision=billing_revision+1 where id in
      (select house_id from public.house_members where user_id=b.buyer and left_at is null);
  end if;
  return valid;
end $$;

create function public.claim_store_checks() returns jsonb
language sql security definer set search_path='' as $$
  with due as (
    select id from public.subscriptions where check_after<=now() and not superseded
      order by check_after limit 20 for update skip locked
  ), rows_due as (
    update public.subscriptions s set check_after=now()+interval '10 minutes' from due
      where s.id=due.id returning s.platform,s.store_ref,s.binding
  )
  select coalesce(jsonb_agg(jsonb_build_object('store',r.platform,'proof',r.store_ref,'sandbox',b.sandbox)),'[]'::jsonb)
    from rows_due r join house_private.store_bindings b on b.id=r.binding
$$;
do $$
begin
  if not exists(select 1 from vault.secrets where name='sajelha_billing_hook') then
    perform vault.create_secret(gen_random_uuid()::text || gen_random_uuid()::text,
      'sajelha_billing_hook','Copy to BILLING_HOOK_SECRET');
  end if;
end $$;
create function house_private.refresh_store_plans() returns void
language plpgsql security definer set search_path='' as $$
begin
  if exists(select 1 from public.subscriptions where check_after<=now() and not superseded) then
    perform net.http_post(url:='https://seaolkjiomaehcptyauh.supabase.co/functions/v1/store-billing',
      headers:=jsonb_build_object('Content-Type','application/json','x-billing-hook',
        (select decrypted_secret from vault.decrypted_secrets where name='sajelha_billing_hook')),
      body:='{}'::jsonb,timeout_milliseconds:=60000);
  end if;
end $$;
revoke all on function house_private.assign_seats(uuid),house_private.roster_billing(),
  house_private.cleanup_personal_plan(),house_private.refresh_store_plans(),
  house_private.plan_status(uuid),public.plan_status(uuid),public.claim_store_checks(),
  public.begin_store_purchase(uuid,uuid,text,text,boolean),
  public.apply_store_purchase(uuid,text,uuid,text,text,timestamptz,boolean,text,boolean,timestamptz)
  from public,anon,authenticated;
grant execute on function house_private.plan_status(uuid),public.plan_status(uuid) to authenticated;
grant execute on function public.claim_store_checks(),public.begin_store_purchase(uuid,uuid,text,text,boolean),
  public.apply_store_purchase(uuid,text,uuid,text,text,timestamptz,boolean,text,boolean,timestamptz) to service_role;
do $$ begin
  perform cron.schedule('sajelha-check-subscriptions','*/5 * * * *','select house_private.refresh_store_plans()');
end $$;
notify pgrst,'reload schema';
commit;
