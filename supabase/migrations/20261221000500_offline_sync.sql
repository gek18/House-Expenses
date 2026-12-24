-- Run once after 20261221000400_monthly_expenses.sql.
begin;
-- One marker per expense. Writers already serialize on the house row.
-- A physical deletion also leaves a marker, without any expense details.
create table house_private.expense_changes (
  house_id uuid not null references public.houses(id) on delete cascade,
  expense_id uuid not null,
  position_id bigint generated always as identity,
  primary key(house_id,expense_id),
  unique(house_id,position_id)
);
create table house_private.write_receipts (
  house_id uuid not null references public.houses(id) on delete cascade,
  member_id uuid not null,
  operation_id uuid not null,
  expense_id uuid not null,
  result_version bigint not null,
  primary key(house_id,member_id,operation_id)
);
revoke all on house_private.expense_changes,house_private.write_receipts
  from public,anon,authenticated;
alter table house_private.expense_changes enable row level security;
alter table house_private.write_receipts enable row level security;

create function house_private.track_expense() returns trigger
language plpgsql security definer set search_path='' as $$
begin
  insert into house_private.expense_changes(house_id,expense_id)
    values(coalesce(new.house_id,old.house_id),coalesce(new.id,old.id))
    on conflict(house_id,expense_id) do update set position_id=default;
  return null;
end;
$$;
revoke all on function house_private.track_expense() from public,anon,authenticated;
create trigger track_expense after insert or update or delete on public.expenses
  for each row execute function house_private.track_expense();
insert into house_private.expense_changes(house_id,expense_id)
  select house_id,id from public.expenses where deleted_at is null order by created_at,id;

-- The membership check also prevents a queued operation crossing accounts.
create function house_private.sync_expenses(home uuid, resident uuid, since_id bigint)
returns jsonb language plpgsql stable security definer set search_path='' as $$
declare items jsonb;
begin
  if not exists (select 1 from public.house_members where house_id=home and id=resident
    and user_id=house_private.actor() and left_at is null) then
    raise exception 'not_a_member';
  end if;
  select coalesce(jsonb_agg(jsonb_build_object(
    'cursor',c.position_id,'id',c.expense_id,'deleted',e.id is null,
    'version',e.version,'payer_id',e.payer_id,'day',e.day,'amount',e.amount,
    'description',e.description,'created',floor(extract(epoch from e.created_at)*1000000)::bigint,
    'shares',(select jsonb_object_agg(p.member_id,p.share)
      from public.expense_participants p where p.expense_id=e.id and p.house_id=home)
    ) order by c.position_id),'[]'::jsonb) into items
  from (select position_id,expense_id from house_private.expense_changes
    where house_id=home and position_id>since_id order by position_id limit 200) c
  left join public.expenses e on e.id=c.expense_id and e.house_id=home and e.deleted_at is null;
  return items;
end;
$$;

create function house_private.apply_expense(home uuid,resident uuid,operation uuid,
  bill uuid,expected bigint,removing boolean,total bigint,label text,spent date,people uuid[])
returns bigint language plpgsql security definer set search_path='' as $$
declare receipt house_private.write_receipts%rowtype;
        result bigint;
begin
  if home is distinct from house_private.current_house() or home is null then
    raise exception 'not_a_member';
  end if;
  perform 1 from public.houses where id=home for update;
  if not exists (select 1 from public.house_members where house_id=home and id=resident
    and user_id=house_private.actor() and left_at is null) then
    raise exception 'not_a_member';
  end if;
  select * into receipt from house_private.write_receipts
    where house_id=home and member_id=resident and operation_id=operation;
  if found then
    if receipt.expense_id is distinct from bill or receipt.result_version is distinct from expected+1
      then raise exception 'expense_conflict'; end if;
    return receipt.result_version;
  end if;
  result := house_private.write_expense(home,bill,expected,removing,total,label,spent,people);
  insert into house_private.write_receipts values(home,resident,operation,bill,result);
  return result;
end;
$$;

create function public.sync_expenses(home uuid,resident uuid,since_id bigint)
returns jsonb language sql stable security invoker set search_path='' as $$
  select house_private.sync_expenses($1,$2,$3)
$$;
create function public.apply_expense(home uuid,resident uuid,operation uuid,
  bill uuid,expected bigint,removing boolean,total bigint,label text,spent date,people uuid[])
returns bigint language sql security invoker set search_path='' as $$
  select house_private.apply_expense($1,$2,$3,$4,$5,$6,$7,$8,$9,$10)
$$;
revoke all on function public.sync_expenses(uuid,uuid,bigint),
  house_private.sync_expenses(uuid,uuid,bigint),
  public.apply_expense(uuid,uuid,uuid,uuid,bigint,boolean,bigint,text,date,uuid[]),
  house_private.apply_expense(uuid,uuid,uuid,uuid,bigint,boolean,bigint,text,date,uuid[])
  from public,anon,authenticated;
grant execute on function public.sync_expenses(uuid,uuid,bigint),
  house_private.sync_expenses(uuid,uuid,bigint),
  public.apply_expense(uuid,uuid,uuid,uuid,bigint,boolean,bigint,text,date,uuid[]),
  house_private.apply_expense(uuid,uuid,uuid,uuid,bigint,boolean,bigint,text,date,uuid[])
  to authenticated;
notify pgrst,'reload schema';
commit;
