-- MPT: couples. A recipient can be an individual (default) or a couple with two named people.
-- `name` keeps holding the combined display name ("Sam & Alex"), so nothing else changes.
-- Couples have no birthday. Each present can be for both (null) or for one of the two (1 or 2).
-- Safe to re-run.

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

-- null = for both of them; 1 = the first person, 2 = the second.
alter table presents.gifts add column if not exists for_member smallint;
alter table presents.gifts drop constraint if exists gifts_for_member_valid;
alter table presents.gifts add constraint gifts_for_member_valid check (for_member is null or for_member in (1, 2));

notify pgrst, 'reload schema';
