-- MPT: present bought in store (statuses Planned / Purchased / Wrapped) as opposed to online
-- (Research / Ordered / Arrived / Wrapped). The saved `stage` values are unchanged:
-- in-store uses research (Planned), arrived (Purchased) and wrapped. Safe to re-run.
alter table presents.gifts add column if not exists in_store boolean not null default false;
notify pgrst, 'reload schema';
