-- Link the owner codes BBS / LRB to signed-in users. Safe to re-run.
create table if not exists presents.assignees (
  code text primary key check (code in ('BBS', 'LRB')),
  user_id uuid,
  user_email text,
  display_name text,
  updated_at timestamptz not null default now(),
  updated_by text
);
insert into presents.assignees (code) values ('BBS'), ('LRB') on conflict (code) do nothing;
create unique index if not exists assignees_user_unique on presents.assignees (user_id) where user_id is not null;

drop trigger if exists assignees_touch on presents.assignees;
create trigger assignees_touch before update on presents.assignees
  for each row execute function presents.touch_row();

alter table presents.assignees enable row level security;
drop policy if exists "authenticated read assignees" on presents.assignees;
create policy "authenticated read assignees" on presents.assignees for select to authenticated using (true);
drop policy if exists "authenticated update assignees" on presents.assignees;
create policy "authenticated update assignees" on presents.assignees for update to authenticated using (true) with check (true);

grant select, update on presents.assignees to authenticated, service_role;
revoke all on presents.assignees from anon;

do $$
begin
  alter publication supabase_realtime add table presents.assignees;
exception
  when duplicate_object then null;
end $$;

notify pgrst, 'reload schema';
