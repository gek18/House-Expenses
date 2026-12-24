-- Run after 20261221000100_house_foundation.sql. Installing this trigger
-- does not remove any accounts or modify existing expenses.
begin;

-- A refreshed access token is not evidence of a new login.
create function public.recent_account_login(subject_id uuid, login_id uuid)
returns boolean language sql stable security definer set search_path = '' as $$
  select exists (
    select 1 from auth.sessions s where s.user_id=subject_id and s.id=login_id
      and s.created_at >= now() - interval '5 minutes'
      and (s.not_after is null or s.not_after > now())
  )
$$;
revoke all on function public.recent_account_login(uuid,uuid) from public,anon,authenticated;
grant execute on function public.recent_account_login(uuid,uuid) to service_role;

-- Keep the stable per-house member ID and historical shares. The user_id and
-- owner_id foreign keys become NULL automatically when Auth deletes the user.
create function house_private.detach_deleted_account() returns trigger
language plpgsql security definer set search_path = '' as $$
declare
  resident record;
begin
  for resident in
    select id,house_id from public.house_members where user_id=old.id order by house_id
  loop
    update public.houses set revision=revision+1 where id=resident.house_id;
    delete from public.subscription_seats where member_id=resident.id;
    delete from public.push_events where house_id=resident.house_id and
      (actor_id=resident.id or (before_data->'shares') ? resident.id::text
       or (after_data->'shares') ? resident.id::text);
    delete from public.expenses e where e.house_id=resident.house_id
      and e.payer_id=resident.id and not exists (
        select 1 from public.expense_participants p
        where p.expense_id=e.id and p.member_id<>resident.id
      );
    update public.expenses set description='مصروف ساكن سابق',
      updated_at=now(),version=version+1
      where house_id=resident.house_id and payer_id=resident.id and deleted_at is null;
    update public.house_members set name='ساكن سابق',left_at=coalesce(left_at,now())
      where id=resident.id;
  end loop;
  return old;
end;
$$;
revoke all on function house_private.detach_deleted_account() from public,anon,authenticated;
create trigger detach_house_account before delete on auth.users
  for each row execute function house_private.detach_deleted_account();
notify pgrst, 'reload schema';
commit;
