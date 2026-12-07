-- MPT: planned shopping trip marker on a present that is still in Research, with an optional date.
-- (The app clears it when the present moves past Research.) Safe to re-run.
alter table presents.gifts add column if not exists trip boolean not null default false;
alter table presents.gifts add column if not exists trip_date date;
-- (an earlier in-store experiment added this column; it is no longer used)
alter table presents.gifts drop column if exists in_store;
notify pgrst, 'reload schema';
