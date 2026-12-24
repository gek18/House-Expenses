-- Apply after account_lifecycle. No changes to existing memberships on install.
begin;

-- A former resident cannot read the house revision through RLS. Give each
-- account a private change signal, with no house ID, invite or member data.
create table public.membership_changes (
  id uuid primary key default gen_random_uuid(),
  user_id uuid not null unique references auth.users(id) on delete cascade,
  changed_at timestamptz not null default clock_timestamp()
);
alter table public.membership_changes enable row level security;
revoke all on public.membership_changes from public, anon, authenticated;
grant select on public.membership_changes to authenticated;
create policy read_own_signal on public.membership_changes for select to authenticated
  using (user_id = (select auth.uid()));
alter publication supabase_realtime add table public.membership_changes;

-- Both membership() and detach_deleted_account() lock the house before
-- changing a resident. Finish cleanup in that same transaction.
create function house_private.membership_changed() returns trigger
language plpgsql security definer set search_path = '' as $$
begin
  if tg_op = 'UPDATE' and old.left_at is not distinct from new.left_at then
    return null;
  end if;
  if new.user_id is not null then
    insert into public.membership_changes(user_id) values (new.user_id)
      on conflict(user_id) do update set changed_at = clock_timestamp();
  end if;
  if new.left_at is not null and not exists (
    select 1 from public.house_members
    where house_id = new.house_id and left_at is null and user_id is not null
  ) then
    delete from public.push_events where house_id = new.house_id;
    -- Seats and participant shares cascade from their parent rows.
    delete from public.subscriptions where house_id = new.house_id;
    delete from public.expenses where house_id = new.house_id;
    delete from public.house_members where house_id = new.house_id;
    delete from public.houses where id = new.house_id;
  end if;
  return null;
end;
$$;
revoke all on function house_private.membership_changed() from public, anon, authenticated;
create trigger signal_house_membership after insert or update of left_at on public.house_members
  for each row execute function house_private.membership_changed();

notify pgrst, 'reload schema';
commit;
