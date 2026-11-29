-- Presents for a private recipient default to being assigned to the recipient's owner. Safe to re-run.

-- A present for a private recipient is assigned, by default, to the user who owns that recipient.
create or replace function presents.gift_default_assignee()
returns trigger
language plpgsql
security definer
set search_path = presents, auth, public
as $$
begin
  if new.assigned_user is null then
    -- (security definer so it can confirm the owner is still a real user: auth.users isn't readable by app users)
    select r.added_by into new.assigned_user
    from presents.recipients r
    where r.id = new.recipient_id and r.hidden
      and exists (select 1 from auth.users u where u.id = r.added_by);
  end if;
  return new;
end;
$$;

drop trigger if exists gifts_default_assignee on presents.gifts;
create trigger gifts_default_assignee before insert on presents.gifts
  for each row execute function presents.gift_default_assignee();

-- (one-off) presents that already belong to a private recipient and aren't assigned yet go to that recipient's owner
update presents.gifts g
set assigned_user = r.added_by
from presents.recipients r
where r.id = g.recipient_id and r.hidden and g.assigned_user is null
  and exists (select 1 from auth.users u where u.id = r.added_by);

notify pgrst, 'reload schema';
