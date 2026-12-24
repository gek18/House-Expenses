-- House Expenses · initial schema for a new Supabase project.
-- Apply once as postgres. Keep house_private outside the exposed API schemas.
begin;

create schema house_private;
revoke all on schema house_private from public, anon, authenticated;
grant usage on schema house_private to authenticated;

create table public.houses (
  id uuid primary key default gen_random_uuid(),
  name text not null check (length(name) between 1 and 40 and name ~ '[^[:space:]]'),
  owner_id uuid references auth.users(id) on delete set null default auth.uid(),
  currency text not null check (currency in
    ('TRY','SYP','USD','EUR','JOD','SAR','AED','KWD','QAR','BHD','OMR')),
  invite_code text not null unique check (invite_code ~ '^[ABCDEFGHJKMNPQRSTUVWXYZ23456789]{8}$'),
  revision bigint not null default 0,
  created_at timestamptz not null default now()
);
create index houses_owner on public.houses(owner_id);

-- Membership survives departure for financial history. Never reassign an ID.
create table public.house_members (
  id uuid primary key default gen_random_uuid(),
  house_id uuid not null references public.houses(id),
  user_id uuid references auth.users(id) on delete set null,
  name text not null check (length(name) between 1 and 40 and name ~ '[^[:space:]]'),
  joined_at timestamptz not null default now(),
  left_at timestamptz,
  unique (house_id, user_id),
  unique (house_id, id)
);
create unique index one_active_house on public.house_members(user_id)
  where left_at is null and user_id is not null;
create index house_members_user on public.house_members(user_id);

create table public.expenses (
  id uuid primary key default gen_random_uuid(),
  house_id uuid not null references public.houses(id),
  payer_id uuid not null,
  amount bigint check (amount between 1 and 999999999999999),
  description text check (length(description) between 1 and 100 and description ~ '[^[:space:]]'),
  day date check (day >= date '1900-01-01'),
  version bigint not null default 1,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  deleted_at timestamptz,
  check ((deleted_at is null and amount is not null and description is not null and day is not null)
      or (deleted_at is not null and amount is null and description is null and day is null)),
  unique (house_id,id),
  foreign key (house_id,payer_id) references public.house_members(house_id,id)
);
create index monthly_expenses on public.expenses(house_id,day desc,id) where deleted_at is null;
create index expenses_payer on public.expenses(house_id,payer_id);

create table public.expense_participants (
  house_id uuid not null,
  expense_id uuid not null,
  member_id uuid not null,
  share bigint not null check (share >= 0),
  primary key (expense_id,member_id),
  foreign key (house_id,expense_id) references public.expenses(house_id,id) on delete cascade,
  foreign key (house_id,member_id) references public.house_members(house_id,id)
);
create index participants_member on public.expense_participants(house_id,member_id);

-- Notification tokens and payloads are never readable by mobile clients.
create table public.push_devices (
  token text primary key check (length(token) between 1 and 4096),
  user_id uuid not null references auth.users(id) on delete cascade,
  created_enabled boolean not null default true,
  updated_enabled boolean not null default true,
  deleted_enabled boolean not null default true,
  updated_at timestamptz not null default now()
);
create index push_devices_user on public.push_devices(user_id);
create table public.push_events (
  id uuid primary key default gen_random_uuid(),
  house_id uuid not null references public.houses(id),
  actor_id uuid not null,
  expense_id uuid not null,
  operation text not null check (operation in ('created','updated','deleted')),
  version bigint not null,
  before_data jsonb,
  after_data jsonb,
  created_at timestamptz not null default now(),
  due_at timestamptz not null default now(),
  attempts integer not null default 0 check (attempts >= 0),
  unique (expense_id,version),
  foreign key (house_id,actor_id) references public.house_members(house_id,id),
  foreign key (house_id,expense_id) references public.expenses(house_id,id)
);
create index push_events_due on public.push_events(due_at);

-- Only trusted store verification code can issue or change entitlements.
create table public.subscriptions (
  id uuid primary key default gen_random_uuid(),
  buyer_id uuid references auth.users(id) on delete set null,
  house_id uuid references public.houses(id),
  platform text not null check (platform in ('android','ios')),
  store_ref text not null check (length(store_ref)>0),
  product_id text not null check (product_id in
    ('personal_monthly','house4_monthly','house6_monthly','house8_monthly')),
  capacity smallint generated always as
    (case product_id when 'personal_monthly' then 1 when 'house4_monthly' then 4
      when 'house6_monthly' then 6 else 8 end) stored,
  expires_at timestamptz not null,
  revoked_at timestamptz,
  verified_at timestamptz not null default now(),
  unique (platform,store_ref),
  unique (id,house_id,capacity),
  check ((product_id='personal_monthly') = (house_id is null))
);
create index subscriptions_buyer on public.subscriptions(buyer_id);
create index subscriptions_house on public.subscriptions(house_id);
create table public.subscription_seats (
  subscription_id uuid not null,
  house_id uuid not null,
  capacity smallint not null,
  seat_no smallint not null check (seat_no between 1 and capacity),
  member_id uuid not null,
  primary key (subscription_id,seat_no),
  unique (subscription_id,member_id),
  foreign key (subscription_id,house_id,capacity)
    references public.subscriptions(id,house_id,capacity) on update cascade on delete cascade,
  foreign key (house_id,member_id) references public.house_members(house_id,id)
);
create index seats_member on public.subscription_seats(house_id,member_id);

alter table public.houses enable row level security;
alter table public.house_members enable row level security;
alter table public.expenses enable row level security;
alter table public.expense_participants enable row level security;
alter table public.push_devices enable row level security;
alter table public.push_events enable row level security;
alter table public.subscriptions enable row level security;
alter table public.subscription_seats enable row level security;

revoke all on public.houses,public.house_members,public.expenses,public.expense_participants,
  public.push_devices,public.push_events,public.subscriptions,public.subscription_seats
  from public,anon,authenticated;
grant select on public.houses,public.house_members,public.expenses,public.expense_participants
  to authenticated;
grant select,insert,update,delete on public.houses,public.house_members,public.expenses,
  public.expense_participants,public.push_devices,public.push_events,public.subscriptions,
  public.subscription_seats to service_role;

create function house_private.actor() returns uuid
language sql stable security definer set search_path = '' as $$
  select id from auth.users where id=auth.uid() and not is_anonymous
    and (email_confirmed_at is not null or
      (email is null and raw_app_meta_data->>'provider'='apple'))
$$;

create function house_private.current_house() returns uuid
language sql stable security definer set search_path = '' as $$
  select house_id from public.house_members
    where user_id=house_private.actor() and left_at is null
$$;

create policy read_house on public.houses for select to authenticated
  using (id=(select house_private.current_house()));
create policy read_residents on public.house_members for select to authenticated
  using (house_id=(select house_private.current_house()) and left_at is null and user_id is not null);
create policy read_expenses on public.expenses for select to authenticated
  using (house_id=(select house_private.current_house()) and deleted_at is null);
create policy read_participants on public.expense_participants for select to authenticated
  using (house_id=(select house_private.current_house()));

-- All membership mutations serialize on the house row. No role parameter from clients.
create function house_private.membership(
  action text, home uuid, resident text, title text, money text, code text, target uuid
) returns uuid language plpgsql security definer set search_path = '' as $$
declare
  actor uuid := house_private.actor();
  owner_uid uuid;
  me uuid;
begin
  if actor is null then raise exception 'unauthorized'; end if;
  if action in ('create','join') and house_private.current_house() is not null then
    raise exception 'already_member';
  end if;
  if action='create' then
    insert into public.houses(name,owner_id,currency,invite_code)
      values(btrim(title),actor,money,code) returning id into home;
  elsif action='join' then
    select id into home from public.houses where invite_code=upper(btrim(code)) for update;
    if not found then raise exception 'invalid_invite'; end if;
  elsif action in ('leave','remove') then
    if house_private.current_house() is distinct from home then raise exception 'not_a_member'; end if;
    select owner_id into owner_uid from public.houses where id=home for update;
    select id into me from public.house_members
      where house_id=home and user_id=actor and left_at is null;
    if me is null then raise exception 'not_a_member'; end if;
    if action='leave' then target := me;
    elsif owner_uid is distinct from actor or target=me then
      raise exception 'not_authorized';
    end if;
    update public.house_members set left_at=now(), name='ساكن سابق'
      where house_id=home and id=target and left_at is null;
    if not found then raise exception 'member_missing'; end if;
    delete from public.subscription_seats where house_id=home and member_id=target;
    update public.houses set revision=revision+1 where id=home;
    return home;
  else raise exception 'invalid_action';
  end if;
  insert into public.house_members as resident_row(house_id,user_id,name)
    values(home,actor,btrim(resident))
    on conflict(house_id,user_id) do update set
      left_at=null,joined_at=now(),name=excluded.name
      where resident_row.left_at is not null;
  if not found then raise exception 'already_member'; end if;
  update public.houses set revision=revision+1 where id=home;
  return home;
end $$;

-- Only financial fields needed by the eventual notification sender.
create function house_private.snapshot(expense uuid) returns jsonb
language sql stable set search_path = '' as $$
  select jsonb_build_object('amount',e.amount,'description',e.description,'day',e.day,
    'shares',(select jsonb_object_agg(p.member_id,p.share)
      from public.expense_participants p where p.expense_id=e.id))
  from public.expenses e where e.id=expense and e.deleted_at is null
$$;

-- Version 0 creates a client-generated expense ID. A stale edit cannot overwrite
-- another device's change or recreate a deleted expense.
create function house_private.write_expense(
  home uuid, expense uuid, expected bigint, deleting boolean,
  total bigint, label text, spent_on date, people uuid[]
) returns bigint language plpgsql security definer set search_path = '' as $$
declare
  me uuid;
  previous public.expenses%rowtype;
  old_data jsonb;
  new_data jsonb;
  n integer := cardinality(people);
  op text;
begin
  if house_private.current_house() is distinct from home then raise exception 'not_a_member'; end if;
  perform 1 from public.houses where id=home for update;
  select id into me from public.house_members where house_id=home
    and user_id=house_private.actor() and left_at is null;
  if me is null then raise exception 'not_a_member'; end if;
  if deleting is null or expected is null or expected<0 or expense is null then raise exception 'invalid_version'; end if;
  select * into previous from public.expenses where house_id=home and id=expense;
  if found then
    if previous.payer_id<>me then raise exception 'not_the_author'; end if;
    if previous.deleted_at is not null or previous.version<>expected then
      raise exception 'expense_conflict';
    end if;
    old_data := house_private.snapshot(expense);
  elsif expected<>0 or deleting then raise exception 'expense_missing';
  end if;

  if deleting then
    op := 'deleted';
    delete from public.expense_participants where expense_id=expense and house_id=home;
    -- Keep only an ID/version tombstone for offline conflict resolution.
    update public.expenses set deleted_at=now(),updated_at=now(),version=version+1,
      description=null,amount=null,day=null
      where house_id=home and id=expense;
  else
    if spent_on > ((now() at time zone 'UTC') + interval '14 hours')::date then
      raise exception 'future_day';
    end if;
    if n is null or n=0 or n<>(select count(distinct id) from unnest(people) t(id)) then
      raise exception 'invalid_participants';
    end if;
    -- An old participant may remain after departure but cannot be added anew.
    if exists (
      select 1 from unnest(people) t(id)
      where not exists (select 1 from public.house_members m where m.house_id=home
        and m.id=t.id and m.left_at is null and m.user_id is not null)
      and not exists (select 1 from public.expense_participants p
        where p.house_id=home and p.expense_id=expense and p.member_id=t.id)
    ) then raise exception 'invalid_participants'; end if;

    if expected=0 then
      op := 'created';
      insert into public.expenses(id,house_id,payer_id,amount,description,day)
        values(expense,home,me,total,btrim(label),spent_on);
    else
      op := 'updated';
      update public.expenses set amount=total,description=btrim(label),day=spent_on,
        version=version+1,updated_at=now() where house_id=home and id=expense;
      delete from public.expense_participants where expense_id=expense and house_id=home;
    end if;
    -- Match Dart shareOf: distribute indivisible minor units in stable ID order.
    insert into public.expense_participants(house_id,expense_id,member_id,share)
      select home,expense,id,total/n +
        case when row_number() over(order by id) <= total%n then 1 else 0 end
      from unnest(people) t(id);
    new_data := house_private.snapshot(expense);
  end if;
  if old_data is distinct from new_data and exists (
    select 1 from public.house_members m where m.house_id=home and m.id<>me
      and m.left_at is null and m.user_id is not null and
      ((old_data->'shares') ? m.id::text or (new_data->'shares') ? m.id::text)
  ) then
    insert into public.push_events(house_id,actor_id,expense_id,version,operation,before_data,after_data)
      values(home,me,expense,expected+1,op,old_data,new_data);
  end if;
  update public.houses set revision=revision+1 where id=home;
  return expected+1;
end $$;

-- Public RPCs use invoker privileges. Privileged helpers stay outside PostgREST.
create function public.create_house(house_name text,member_name text,currency_code text,invite text)
returns uuid language sql security invoker set search_path = '' as $$
  select house_private.membership('create',null,member_name,house_name,currency_code,invite,null)
$$;
create function public.join_house(invite text,member_name text)
returns uuid language sql security invoker set search_path = '' as $$
  select house_private.membership('join',null,member_name,null,null,invite,null)
$$;
create function public.leave_house(house_id uuid)
returns uuid language sql security invoker set search_path = '' as $$
  select house_private.membership('leave',house_id,null,null,null,null,null)
$$;
create function public.remove_member(house_id uuid,member_id uuid)
returns uuid language sql security invoker set search_path = '' as $$
  select house_private.membership('remove',house_id,null,null,null,null,member_id)
$$;
create function public.save_expense(house_id uuid,expense_id uuid,expected_version bigint,
  amount bigint,description text,day date,participant_ids uuid[])
returns bigint language sql security invoker set search_path = '' as $$
  select house_private.write_expense(house_id,expense_id,expected_version,false,
    amount,description,day,participant_ids)
$$;
create function public.delete_expense(house_id uuid,expense_id uuid,expected_version bigint)
returns bigint language sql security invoker set search_path = '' as $$
  select house_private.write_expense(house_id,expense_id,expected_version,true,null,null,null,null)
$$;

revoke execute on all functions in schema house_private from public,anon,authenticated;
grant execute on function house_private.current_house(),
  house_private.membership(text,uuid,text,text,text,text,uuid),
  house_private.write_expense(uuid,uuid,bigint,boolean,bigint,text,date,uuid[]) to authenticated;
revoke execute on function public.create_house(text,text,text,text),public.join_house(text,text),
  public.leave_house(uuid),public.remove_member(uuid,uuid),
  public.save_expense(uuid,uuid,bigint,bigint,text,date,uuid[]),
  public.delete_expense(uuid,uuid,bigint) from public,anon,authenticated;
grant execute on function public.create_house(text,text,text,text),public.join_house(text,text),
  public.leave_house(uuid),public.remove_member(uuid,uuid),
  public.save_expense(uuid,uuid,bigint,bigint,text,date,uuid[]),
  public.delete_expense(uuid,uuid,bigint) to authenticated;

-- A single house revision signals a consistent refetch after commit.
-- Never publish device tokens, deleted expenses or billing records.
alter publication supabase_realtime add table public.houses;
notify pgrst, 'reload schema';
commit;
