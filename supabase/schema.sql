-- MPT (presents tracker) schema.
--
-- Same Supabase project as the hub and the other apps, in its own `presents` schema,
-- set up the same way as `shopping_list`, `packing_list` and `holidaycalendar`:
--   * schema + tables created idempotently (safe to re-run)
--   * row level security ON, every policy scoped `to authenticated` -- nothing is
--     readable or writable without a signed-in user, and `anon` is revoked entirely
--   * grants to authenticated + service_role only
--   * `notify pgrst` at the end so PostgREST picks the new tables up
--
-- Only two people use this (you and your partner), so there is no household id: any
-- signed-in user may see recipients. What IS private is a recipient's presents when
-- "hide presents from others" is on -- that is enforced here in the database, not just
-- in the app.
--
-- The `presents` schema must still be added under Project Settings -> API ->
-- "Exposed schemas" at least once. That can't be done from SQL.

create schema if not exists presents;

grant usage on schema presents to authenticated, service_role;

-- ---------------------------------------------------------------------------
-- Recipients: everyone you might buy a present for (the "Recipients" list).
-- One shared screen: `on_screen` says who is currently being shopped for.
-- ---------------------------------------------------------------------------
create table if not exists presents.recipients (
  id uuid primary key default gen_random_uuid(),
  name text not null check (char_length(btrim(name)) between 1 and 80),

  -- Birthday: day + month are required together; the year is optional (not always known).
  birth_day smallint,
  birth_month smallint,
  birth_year smallint,

  -- "Buy a Christmas present each year": included when adding all outstanding Christmas gifts.
  christmas boolean not null default false,

  -- When true, only the person who added this recipient can see or change their presents.
  -- Everyone can still see the name (and who added them).
  hidden boolean not null default false,
  added_by uuid not null,
  added_by_email text not null default '',

  -- Shared screen.
  on_screen boolean not null default false,
  on_screen_at timestamptz,

  -- People who chose "hide from my list" for someone whose presents they can't see.
  -- (Only affects their own view of the shared screen.)
  hidden_from uuid[] not null default '{}',

  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  updated_by text,

  constraint recipients_birthday_valid check (
    (birth_day is null and birth_month is null and birth_year is null)
    or (
      birth_month is not null and birth_day is not null
      and birth_month between 1 and 12
      and birth_day between 1 and
        case birth_month when 2 then 29 when 4 then 30 when 6 then 30 when 9 then 30 when 11 then 30 else 31 end
      and (birth_year is null or birth_year between 1900 and 2100)
      -- a known year must make the date real (29 Feb only in a leap year)
      and (birth_year is null or birth_month <> 2 or birth_day <= 28
           or (birth_year % 4 = 0 and (birth_year % 100 <> 0 or birth_year % 400 = 0)))
    )
  )
);

-- Two people adding the same recipient would just make a duplicate.
-- Individual or couple. A couple has two named people (the combined display name, e.g. "Sam & Alex", is in `name`) and no birthday.
alter table presents.recipients add column if not exists kind text not null default 'person';
alter table presents.recipients add column if not exists member1_name text;
alter table presents.recipients add column if not exists member2_name text;
alter table presents.recipients drop constraint if exists recipients_kind_valid;
alter table presents.recipients add constraint recipients_kind_valid check (
  (kind = 'person' and member1_name is null and member2_name is null)
  or (kind = 'couple'
      and char_length(btrim(coalesce(member1_name, ''))) between 1 and 40
      and char_length(btrim(coalesce(member2_name, ''))) between 1 and 40
      and birth_day is null and birth_month is null and birth_year is null)
);

create unique index if not exists recipients_name_unique on presents.recipients (lower(btrim(name)));
create index if not exists recipients_on_screen_idx on presents.recipients (on_screen);

-- ---------------------------------------------------------------------------
-- Gifts: the line items under a recipient.
-- `for_year` is the year the present is for (Christmas 2026 -> 2026). The app only
-- shows the current year's gifts, so a recipient added again next Christmas starts
-- blank while last year's presents stay in the table, hidden.
-- ---------------------------------------------------------------------------
create table if not exists presents.gifts (
  id uuid primary key default gen_random_uuid(),
  recipient_id uuid not null references presents.recipients(id) on delete cascade,
  name text not null check (char_length(btrim(name)) between 1 and 120),
  stage text not null default 'research' check (stage in ('research', 'ordered', 'arrived', 'wrapped')),
  -- Optional link to the item (shop page etc.).
  url text check (url is null or (char_length(url) <= 500 and url ~* '^https?://')),

  -- Who the present is assigned to: a signed-in user (the finance app's household_members lists them by name).
  assigned_user uuid references auth.users(id) on delete set null,
  for_year smallint not null default (extract(year from now())::smallint),
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  updated_by text
);

-- (for databases created before the link column existed)
alter table presents.gifts add column if not exists url text;
alter table presents.gifts add column if not exists assigned_user uuid references auth.users(id) on delete set null;
-- earlier versions used BBS/LRB codes: no longer needed
alter table presents.gifts drop column if exists assigned_to;
drop table if exists presents.assignees;

-- For a couple: null = both of them, 1 = the first person, 2 = the second.
alter table presents.gifts add column if not exists for_member smallint;
alter table presents.gifts drop constraint if exists gifts_for_member_valid;
alter table presents.gifts add constraint gifts_for_member_valid check (for_member is null or for_member in (1, 2));

-- A planned shopping trip for a present still in Research, with an optional date. The app clears it when the present moves on.
alter table presents.gifts add column if not exists trip boolean not null default false;
alter table presents.gifts add column if not exists trip_date date;
alter table presents.gifts drop column if exists in_store;

create index if not exists gifts_recipient_year_idx on presents.gifts (recipient_id, for_year);
create index if not exists gifts_stage_idx on presents.gifts (stage);

-- ---------------------------------------------------------------------------
-- Triggers
--   * stamp updated_at / updated_by on every write
--   * recipients: take the author from the signed-in user (the client can't spoof it),
--     never let it change, and only let the author change the "hidden" setting
--   (auth.uid() is null for SQL-editor / service-role writes, which are left alone.)
-- ---------------------------------------------------------------------------
create or replace function presents.touch_row()
returns trigger
language plpgsql
as $$
begin
  new.updated_at := now();
  if auth.uid() is not null then
    new.updated_by := auth.uid()::text;
  end if;
  return new;
end;
$$;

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

drop trigger if exists recipients_guard on presents.recipients;
create trigger recipients_guard before insert or update on presents.recipients
  for each row execute function presents.recipients_guard();

drop trigger if exists recipients_touch on presents.recipients;
create trigger recipients_touch before insert or update on presents.recipients
  for each row execute function presents.touch_row();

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

drop trigger if exists gifts_touch on presents.gifts;
create trigger gifts_touch before insert or update on presents.gifts
  for each row execute function presents.touch_row();


-- ---------------------------------------------------------------------------
-- Row level security. Everything is `to authenticated`: no login, no data.
-- ---------------------------------------------------------------------------
alter table presents.recipients enable row level security;
alter table presents.gifts enable row level security;

-- Recipients: both of you can see and edit the shared list; names are never secret.
drop policy if exists "authenticated read recipients" on presents.recipients;
create policy "authenticated read recipients" on presents.recipients
  for select to authenticated using (true);

drop policy if exists "authenticated add recipients" on presents.recipients;
create policy "authenticated add recipients" on presents.recipients
  for insert to authenticated with check (true);

drop policy if exists "authenticated edit recipients" on presents.recipients;
create policy "authenticated edit recipients" on presents.recipients
  for update to authenticated using (true) with check (true);

-- A recipient whose presents are hidden can only be deleted by the person who added them.
drop policy if exists "authenticated delete recipients" on presents.recipients;
create policy "authenticated delete recipients" on presents.recipients
  for delete to authenticated using (not hidden or added_by = auth.uid());

-- Gifts: visible and editable only when the recipient isn't hidden (or you added them), and a secret present only to its creator.
-- This is what stops the other person ever receiving a hidden recipient's presents or a secret one.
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

grant select, insert, update, delete on all tables in schema presents to authenticated, service_role;
revoke all on all tables in schema presents from anon;
revoke usage on schema presents from anon;

-- Realtime so the other person's changes appear straight away (it respects the policies above).
do $$
begin
  alter publication supabase_realtime add table presents.recipients;
exception
  when duplicate_object then null;
end $$;

do $$
begin
  alter publication supabase_realtime add table presents.gifts;
exception
  when duplicate_object then null;
end $$;

-- Expose the schema to the API. On this project the `authenticator` role carries its own
-- pgrst.db_schemas list (which overrides the dashboard's "Exposed schemas" box), so add
-- `presents` to that list instead, keeping every schema already in it. Safe to re-run.
do $$
declare
  current_list text;
  schemas text[];
begin
  select substr(c, length('pgrst.db_schemas=') + 1)
    into current_list
  from pg_db_role_setting s
  join pg_roles r on r.oid = s.setrole
  cross join lateral unnest(s.setconfig) as c
  where r.rolname = 'authenticator' and s.setdatabase = 0 and c like 'pgrst.db_schemas=%';

  if current_list is not null then
    select array_agg(btrim(x)) into schemas from unnest(string_to_array(current_list, ',')) as x;
    if not ('presents' = any (schemas)) then
      execute format('alter role authenticator set pgrst.db_schemas = %L', current_list || ', presents');
    end if;
  end if;
  -- If the role has no override, the dashboard's "Exposed schemas" setting applies instead.
end $$;

-- Nudge PostgREST to drop its cached schema (and re-read the exposed list) so the new tables are visible immediately.
notify pgrst, 'reload config';
notify pgrst, 'reload schema';
