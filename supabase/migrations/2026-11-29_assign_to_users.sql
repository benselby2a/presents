-- Assign presents to a signed-in user (shown by initials from finance_app.household_members), replacing the earlier
-- BBS / LRB codes. Safe to re-run, and safe whether or not the earlier BBS / LRB changes were ever applied.
alter table presents.gifts add column if not exists assigned_user uuid references auth.users(id) on delete set null;
alter table presents.gifts drop column if exists assigned_to;
drop table if exists presents.assignees;
notify pgrst, 'reload schema';
