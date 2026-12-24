-- Keep the existing reviewer and demo home. No new accounts or purchases.
begin;

-- The app expects a parseable timestamp for its refresh timer. Give it a
-- rolling refresh deadline, while the actual grant never expires in Postgres.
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
  select least(expires_at,now()+interval '1 day') into demo_end
    from house_private.review_access where reviewer=who and home=target and expires_at>now();
  return jsonb_build_object('personal_end',personal.expires_at,'personal_platform',personal.platform,
    'review_end',demo_end,'house_end',plan.expires_at,'capacity',coalesce(plan.capacity,0),
    'buyer',coalesce(plan.buyer_id=who,false),'platform',plan.platform,
    'other_home_end',(select max(expires_at) from house_private.current_plans
      where buyer_id=who and house_id<>target and revoked_at is null and expires_at>now()),
    'covered',exists(select 1 from public.subscription_seats
      where member_id=me and subscription_id=plan.id));
end $$;

-- Only promote an existing, explicitly provisioned review grant. Never
-- create a grant from an email address or from editable user metadata.
do $$
declare demo uuid;
begin
  -- Fresh installations provision the reviewer later via setup_review_house.sql.
  if not exists(select 1 from house_private.review_access) then return; end if;
  update house_private.review_access r set expires_at='infinity'::timestamptz
    from auth.users u
    where r.reviewer=u.id and lower(u.email)='review@structacode.dev'
      and u.email_confirmed_at is not null and not u.is_anonymous
      and exists(select 1 from public.house_members m
        where m.house_id=r.home and m.user_id=r.reviewer and m.left_at is null)
    returning r.home into demo;
  if not found then
    raise exception 'No active demo membership with a review grant for review@structacode.dev';
  end if;
  update public.houses set billing_revision=billing_revision+1 where id=demo;
end $$;
commit;

select exists(
  select 1 from house_private.review_access r join auth.users u on u.id=r.reviewer
  where lower(u.email)='review@structacode.dev' and r.expires_at='infinity'::timestamptz
) as permanent_review_access;
