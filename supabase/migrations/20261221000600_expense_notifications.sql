-- Apply once after 20261221000500_offline_sync.sql, as postgres.
begin;
create extension if not exists pg_net with schema extensions;
create extension if not exists pg_cron;
create extension if not exists supabase_vault with schema vault;

-- Dedicated wake credential, never returned to the app or embedded in cron.
do $$
begin
  if not exists(select 1 from vault.secrets where name='sajelha_push_hook') then
    perform vault.create_secret(gen_random_uuid()::text || gen_random_uuid()::text,
      'sajelha_push_hook','Copy this value to the PUSH_HOOK_SECRET Edge secret');
  end if;
end $$;

alter table public.push_devices add column installation uuid unique,
  add column login_id uuid;
create index push_devices_login on public.push_devices(login_id);
-- Registration is tied to the caller's verified session. Never return tokens.
create function house_private.set_push_device(device uuid, registration text,
  created boolean, updated boolean, deleted boolean)
returns void language plpgsql security definer set search_path='' as $$
declare
  who uuid := house_private.actor();
  login uuid := (auth.jwt()->>'session_id')::uuid;
begin
  if who is null or device is null or login is null or not exists (
    select 1 from auth.sessions s where s.id=login and s.user_id=who
      and (s.not_after is null or s.not_after>now())
  ) then raise exception 'unauthorized'; end if;
  if registration is null or not (created or updated or deleted) then
    delete from public.push_devices where installation=device and user_id=who;
    return;
  end if;
  if house_private.current_house() is null then raise exception 'not_a_member'; end if;
  if registration !~ '^[A-Za-z0-9_-]{22}$' then raise exception 'invalid_registration'; end if;
  -- Token rotation or account switch must invalidate old pending deliveries.
  delete from public.push_devices where (installation=device or token=registration)
    and (token<>registration or user_id<>who or installation is distinct from device);
  insert into public.push_devices(token,user_id,installation,login_id,
    created_enabled,updated_enabled,deleted_enabled)
    values(registration,who,device,login,created,updated,deleted)
  on conflict(token) do update set login_id=excluded.login_id,
    created_enabled=excluded.created_enabled,updated_enabled=excluded.updated_enabled,
    deleted_enabled=excluded.deleted_enabled,updated_at=now()
  where push_devices.user_id=who and push_devices.installation=device;
end;
$$;
create function public.set_push_device(device uuid,registration text,
  created boolean,updated boolean,deleted boolean)
returns void language sql security invoker set search_path='' as $$
  select house_private.set_push_device($1,$2,$3,$4,$5)
$$;
revoke all on function public.set_push_device(uuid,text,boolean,boolean,boolean),
  house_private.set_push_device(uuid,text,boolean,boolean,boolean) from public,anon,authenticated;
grant execute on function public.set_push_device(uuid,text,boolean,boolean,boolean),
  house_private.set_push_device(uuid,text,boolean,boolean,boolean) to authenticated;

create table house_private.push_jobs (
  id uuid primary key default gen_random_uuid(),
  event_id uuid not null references public.push_events(id) on delete cascade,
  token text not null references public.push_devices(token) on delete cascade,
  recipient uuid not null,
  due_at timestamptz not null default now(),
  attempts integer not null default 0,
  unique(event_id,token)
);
alter table house_private.push_jobs enable row level security;
revoke all on house_private.push_jobs from public,anon,authenticated;
create index push_jobs_due on house_private.push_jobs(due_at);
create index push_jobs_device on house_private.push_jobs(token);

-- pg_net dispatches after commit. An unavailable relay cannot roll back a bill.
create function house_private.wake_push() returns void
language plpgsql security definer set search_path='' as $$
declare hook text;
begin
  select decrypted_secret into hook from vault.decrypted_secrets where name='sajelha_push_hook';
  if hook is null then return; end if;
  perform net.http_post(
    url:='https://seaolkjiomaehcptyauh.supabase.co/functions/v1/expense-push',
    headers:=jsonb_build_object('Content-Type','application/json','x-push-hook',hook),
    body:='{}'::jsonb,timeout_milliseconds:=60000);
exception when others then
  raise warning 'Expense push deferred to the next scheduled retry';
end;
$$;

create function house_private.enqueue_push() returns trigger
language plpgsql security definer set search_path='' as $$
begin
  insert into house_private.push_jobs(event_id,token,recipient)
  select new.id,d.token,m.id
    from public.house_members m join public.push_devices d on d.user_id=m.user_id
    where m.house_id=new.house_id and m.left_at is null and m.id<>new.actor_id
      and ((new.before_data->'shares') ? m.id::text or (new.after_data->'shares') ? m.id::text)
      and case new.operation when 'created' then d.created_enabled
        when 'deleted' then d.deleted_enabled else d.updated_enabled end
      and (new.operation<>'updated' or
        (new.before_data->'shares'->m.id::text) is distinct from (new.after_data->'shares'->m.id::text)
        or new.before_data->'description' is distinct from new.after_data->'description'
        or new.before_data->'day' is distinct from new.after_data->'day');
  if found then
    perform house_private.wake_push();
  else
    delete from public.push_events where id=new.id;
  end if;
  return null;
end;
$$;
create trigger enqueue_expense_push after insert on public.push_events
  for each row execute function house_private.enqueue_push();

-- Recheck consent, session and membership at delivery, including retries.
create view house_private.live_push_jobs as
  select j.id,j.token,j.due_at,j.attempts,e.id as event_id,e.operation,e.house_id,
    m.user_id,a.name as actor,h.currency,
    coalesce(e.after_data,e.before_data)->>'description' as description,
    coalesce(e.after_data,e.before_data)->>'amount' as amount,
    e.after_data->'shares'->>m.id::text as share
  from house_private.push_jobs j
  join public.push_events e on e.id=j.event_id
  join public.houses h on h.id=e.house_id
  join public.house_members a on a.house_id=h.id and a.id=e.actor_id
  join public.house_members m on m.house_id=h.id and m.id=j.recipient
  join public.push_devices d on d.token=j.token and d.user_id=m.user_id
  join auth.sessions s on s.id=d.login_id and s.user_id=m.user_id
  where m.left_at is null and m.joined_at<=e.created_at and m.id<>e.actor_id
    and (s.not_after is null or s.not_after>now())
    and e.created_at>now()-interval '1 hour'
    and case e.operation when 'created' then d.created_enabled
      when 'deleted' then d.deleted_enabled else d.updated_enabled end;
revoke all on house_private.live_push_jobs from public,anon,authenticated;

create function public.claim_expense_push() returns jsonb
language sql security definer set search_path='' as $$
  with candidates as (
    select j.id from house_private.push_jobs j
    join house_private.live_push_jobs v on v.id=j.id
    where j.due_at<=now() and j.attempts<6
    order by j.due_at,j.id limit 20 for update of j skip locked
  ), leased as (
    update house_private.push_jobs j set attempts=j.attempts+1,
      due_at=now()+interval '2 minutes'
    from candidates c where j.id=c.id returning j.id,j.attempts
  )
  select coalesce(jsonb_agg(to_jsonb(v)||jsonb_build_object('attempts',l.attempts)),'[]'::jsonb)
    from leased l join house_private.live_push_jobs v on v.id=l.id
$$;

create function public.finish_expense_push(job uuid,attempt integer,outcome text)
returns void language plpgsql security definer set search_path='' as $$
declare item house_private.push_jobs%rowtype;
begin
  select * into item from house_private.push_jobs where id=job and attempts=attempt for update;
  if not found then return; end if;
  if outcome='retry' and attempt<6 then
    update house_private.push_jobs set due_at=now()+make_interval(secs=>least(900,30*(2^attempt)::int))
      where id=job;
    return;
  end if;
  if outcome='unregistered' then
    delete from public.push_devices where token=item.token;
  else
    delete from house_private.push_jobs where id=job;
  end if;
  delete from public.push_events e where e.id=item.event_id
    and not exists(select 1 from house_private.push_jobs j where j.event_id=e.id);
end;
$$;

create function house_private.retry_push() returns void
language plpgsql security definer set search_path='' as $$
begin
  delete from house_private.push_jobs j where j.due_at<=now() and (j.attempts>=6 or
    not exists(select 1 from house_private.live_push_jobs v where v.id=j.id));
  delete from public.push_events e where e.created_at<now()-interval '1 hour'
    or not exists(select 1 from house_private.push_jobs j where j.event_id=e.id);
  if exists(select 1 from house_private.push_jobs where due_at<=now()) then
    perform house_private.wake_push();
  end if;
end;
$$;
revoke all on function house_private.wake_push(),house_private.enqueue_push(),
  house_private.retry_push(),public.claim_expense_push(),
  public.finish_expense_push(uuid,integer,text) from public,anon,authenticated;
grant execute on function public.claim_expense_push(),public.finish_expense_push(uuid,integer,text)
  to service_role;
do $$
begin
  perform cron.schedule('sajelha-push-retry','* * * * *','select house_private.retry_push()');
end $$;
notify pgrst,'reload schema';
commit;
