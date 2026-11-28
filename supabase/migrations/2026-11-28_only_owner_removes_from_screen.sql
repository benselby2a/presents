-- Only the person who added a recipient can take them off the shared screen.
-- Anyone can still add a recipient to the screen, and anyone can hide a recipient from their own
-- view (recipients.hidden_from). Safe to re-run; the trigger itself already exists from schema.sql.

create or replace function presents.recipients_guard()
returns trigger
language plpgsql
as $$
begin
  if tg_op = 'INSERT' then
    if auth.uid() is not null then
      new.added_by := auth.uid();
      new.added_by_email := coalesce(auth.jwt() ->> 'email', '');
    end if;
  else
    new.added_by := old.added_by;
    new.added_by_email := old.added_by_email;
    if auth.uid() is not null
       and new.hidden is distinct from old.hidden
       and old.added_by is distinct from auth.uid() then
      raise exception 'Only the person who added this recipient can change whether their presents are hidden'
        using errcode = '42501';
    end if;
    -- Anyone can put a recipient on the shared screen, but only the person who added them can take them off it.
    -- (Someone else who just wants them out of their own view uses hidden_from instead.)
    if auth.uid() is not null
       and old.on_screen and not new.on_screen
       and old.added_by is distinct from auth.uid() then
      raise exception 'Only the person who added this recipient can remove them from the screen'
        using errcode = '42501';
    end if;
  end if;
  return new;
end;
$$;

notify pgrst, 'reload schema';
