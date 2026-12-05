-- MPT: secret presents. Safe to re-run.

-- Secret presents: a single present on an otherwise shared recipient that only the person who added it can see
-- (no row, no count, no realtime event for anyone else: the policies below stop the database returning it).
-- created_by is filled in from the signed-in user and can't be changed; only the creator can change `secret`.
alter table presents.gifts add column if not exists secret boolean not null default false;
alter table presents.gifts add column if not exists created_by uuid;

create or replace function presents.gifts_guard()
returns trigger
language plpgsql
as $$
begin
  if tg_op = 'INSERT' then
    if auth.uid() is not null then
      new.created_by := auth.uid();
    end if;
  else
    new.created_by := old.created_by;
    if auth.uid() is not null and new.secret is distinct from old.secret
       and old.created_by is distinct from auth.uid() then
      raise exception 'Only the person who added a present can change whether it is secret'
        using errcode = '42501';
    end if;
  end if;
  return new;
end;
$$;

drop trigger if exists gifts_guard on presents.gifts;
create trigger gifts_guard before insert or update on presents.gifts
  for each row execute function presents.gifts_guard();

drop policy if exists "read visible gifts" on presents.gifts;
create policy "read visible gifts" on presents.gifts
  for select to authenticated
  using (
    (not secret or created_by = auth.uid())
    and exists (
      select 1 from presents.recipients r
      where r.id = gifts.recipient_id and (not r.hidden or r.added_by = auth.uid())
    )
  );

drop policy if exists "write visible gifts" on presents.gifts;
create policy "write visible gifts" on presents.gifts
  for all to authenticated
  using (
    (not secret or created_by = auth.uid())
    and exists (
      select 1 from presents.recipients r
      where r.id = gifts.recipient_id and (not r.hidden or r.added_by = auth.uid())
    )
  )
  with check (
    (not secret or created_by = auth.uid())
    and exists (
      select 1 from presents.recipients r
      where r.id = gifts.recipient_id and (not r.hidden or r.added_by = auth.uid())
    )
  );

notify pgrst, 'reload schema';
