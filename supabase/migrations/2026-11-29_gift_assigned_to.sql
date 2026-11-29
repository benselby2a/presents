-- Assign each present to BBS or LRB (blank = not assigned). Safe to re-run.
alter table presents.gifts add column if not exists assigned_to text;
do $$
begin
  alter table presents.gifts add constraint gifts_assigned_to_check
    check (assigned_to is null or assigned_to in ('BBS', 'LRB'));
exception
  when duplicate_object then null;
end $$;
notify pgrst, 'reload schema';
