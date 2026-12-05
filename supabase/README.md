# MPT Supabase schema

Same Supabase project as the hub and the other apps, in its own `presents` schema
(same pattern as `shopping_list`, `packing_list` and `holidaycalendar`).

## Apply

1. Open the project's SQL editor and run `schema.sql`. It is safe to re-run.
2. Exposing the schema: this project's `authenticator` role has its own `pgrst.db_schemas` list, which overrides the
   dashboard's "Exposed schemas" box (the dashboard says so). `schema.sql` appends `presents` to that list for you,
   keeping the schemas already in it. If you ever need to do it by hand:
   `alter role authenticator set pgrst.db_schemas = '<existing list>, presents'; notify pgrst, 'reload config';`
3. Future changes go in dated files under `supabase/migrations/`, run in filename order,
   and are folded back into `schema.sql` so it always describes a fresh install.

Couples (`2026-12-04_couples.sql`): a recipient is either an individual or a couple (`kind`, `member1_name`, `member2_name`;
`name` holds the combined "Sam & Alex"). Couples have no birthday. A present's `for_member` is null for both, or 1 / 2 for one of them.

Secret presents (`2026-12-05_secret_presents.sql`): a present with `secret = true` is only visible to, and changeable by, the person who added it
(`created_by`, set from the signed-in user). The database enforces it, so nobody else's app ever receives the row.

## Access rules

- Every policy is `to authenticated`. Nothing is readable or writable without a signed-in user,
  and `anon` has no access to the schema at all.
- Only two people use the app, so there is no household id: any signed-in user can see and edit
  the shared recipients list.
- A recipient with `hidden = true` has presents that only the person who added them
  (`added_by`) can read, add, change or delete. Everyone still sees the name and who added them.
  The database enforces this, not just the app. Only the author can change `hidden` or delete a hidden recipient.
- `added_by` and `added_by_email` are filled in from the signed-in user's token and can't be spoofed or changed.

## Tables

| Table | Purpose |
| --- | --- |
| `presents.recipients` | The Recipients list: name, optional birthday (day + month, optional year), Christmas flag, hidden flag, shared on-screen state |
| `presents.gifts` | Line items per recipient: name, stage (`research`, `ordered`, `arrived`, `wrapped`), `for_year` |

`for_year` is the year the present is for. The app only shows the current year, so a recipient added
again next Christmas starts blank while earlier presents stay in the table, hidden.

## Hub

The hub's `DB_TABLES` list (SQL backup and Recent Activity) should get:
`{ schema: 'presents', table: 'recipients', app: 'MPT' }` and `{ schema: 'presents', table: 'gifts', app: 'MPT' }`.
Both tables have `created_at`, `updated_at` and `updated_by`, which the audit view reads.
Backups and the activity view run as the signed-in user, so they never include presents hidden from that user.
