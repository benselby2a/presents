-- Optional link on each gift (shop page etc.). Safe to re-run.
alter table presents.gifts add column if not exists url text;
do $$
begin
  alter table presents.gifts add constraint gifts_url_check
    check (url is null or (char_length(url) <= 500 and url ~* '^https?://'));
exception
  when duplicate_object then null;
end $$;
notify pgrst, 'reload schema';
