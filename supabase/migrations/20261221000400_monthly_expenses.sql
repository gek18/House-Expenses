-- Run after 20261221000300_house_membership.sql.
begin;

-- One consistent snapshot of the selected calendar month, including the
-- original shares of former residents. All tables retain the caller's RLS.
create or replace function public.expense_month(house_id uuid, month_start date)
returns jsonb language sql stable security invoker set search_path = '' as $$
  select jsonb_build_object(
    'revision', h.revision,
    'expenses', coalesce((
      select jsonb_agg(jsonb_build_object(
        'id', e.id, 'version', e.version, 'day', e.day,
        'payer_id', e.payer_id, 'amount', e.amount, 'description', e.description,
        'shares', (
          select jsonb_object_agg(p.member_id, p.share)
          from public.expense_participants p
          where p.expense_id = e.id and p.house_id = h.id
        )
      ) order by e.day desc, e.created_at desc, e.id)
      from public.expenses e
      where e.house_id = h.id and e.deleted_at is null
        and e.day >= $2 and e.day < ($2 + interval '1 month')::date
    ), '[]'::jsonb)
  )
  from public.houses h
  where h.id = $1 and extract(day from $2) = 1
$$;
revoke all on function public.expense_month(uuid,date) from public, anon, authenticated;
grant execute on function public.expense_month(uuid,date) to authenticated;
notify pgrst, 'reload schema';
commit;
