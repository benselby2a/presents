# MPT (Manatee Present Tracker)

A single-file PWA (`index.html`, vanilla JS, no build step) for tracking presents. It is a tile in the hub (`benselby2a/hub`, "Present Tracker") and uses the shared hub Supabase project, schema `presents`. Served from GitHub Pages (`main`).

## Workflow

- Always merge finished work into `main` (the user asked for this for this project) and push. No pull request unless asked.
- Develop on the branch named in the session instructions, and push `main` too: `git push -q origin main main:<session-branch>`.
- Run the existing browser checks before pushing. Don't commit scratch files or the local Christmas seed SQL (it's gitignored and must stay local).

## Product rules (from the user's feedback)

- **Phone first (iPhone).** Check every UI change at about 360, 390 and 430px wide. No horizontal scrolling and equal left/right margins. Inputs must be 16px on touch devices so iOS doesn't zoom.
- **Every change has an Undo toast** (thin dark pill at the top of the page, tap to undo). Undo must look things up by id, never hold on to old objects, because data is refreshed in the background.
- **Statuses:** Research / Ordered / Arrived / Wrapped. Three are shown on phones, all four on desktop. The current one is outlined; earlier and later ones are fainter. The user can tap or drag between them.
- **On Shop:** a present can be marked "On Shop" (bought in a shop, "🛍 Shop" filter; no date). It then has three statuses, Shop / Arrived / Wrapped, saved as research / arrived / wrapped (no Ordered step). It is set while the present is at the first status and can be switched off at any time. The user asked for exactly these names and steps. Don't add other status sets without being asked.
- **Wrapped presents** show a small bin to the right of the Wrapped status (an extra narrow column, only while something on screen is Wrapped). It asks to confirm, then deletes with an Undo toast. A "Remove All Wrapped" button at the bottom does the same for every wrapped present on screen (respecting filters), with one Undo. On phones the ⋯ button always stays on the same line as the present's name.
- **Presents are shown only for the current year** (`for_year`). Recipients with nothing added for two weeks and no birthday or Christmas coming up drop off the screen.
- **Privacy:**
  - A private recipient's presents are visible only to whoever added them. The database enforces it with RLS.
  - A secret present (a single present on a shared recipient) is visible only to its creator. It must never appear to anyone else in any form: no rows, counts or activity.
  - Only the author can remove someone from the shared screen. Anyone else can only hide them from their own list (`hidden_from`).
  - The hub's Recent Activity must never fetch or show present names, only the recipient's name.
- **Couples:** a couple is one recipient with two names. It has no birthday and keeps the Christmas flag. Saving a couple also creates each person as an individual recipient. A present on a couple can be for both (default) or one of them.
- **Names are never truncated** in the Recipients menu. Names and present names use Title Case, with small words kept lower case.
- **Filters:** a toggle chip "Assigned to Me" plus one drop down to pick a status (Research, Shop, Ordered, Arrived, Wrapped, No presents yet). They combine with AND, are remembered in local storage, and each is only offered while something matches, taking the other filter into account (with Assigned to Me on, the drop down lists only statuses your presents have; with a status chosen, the chip only appears if some of your presents match). A filter with nothing left to match switches itself off. Research excludes On Shop presents, which are under Shop.
- Keep controls consistent: small, quiet and aligned. Avoid dropdowns where a tap-to-cycle control will do. No bold where the user has asked for it removed.

## Database

- Only signed-in users may read or write anything. Every policy is `to authenticated`, and `anon` has no access.
- Any schema change needs both a dated file in `supabase/migrations/` and the same change folded into `supabase/schema.sql` (a fresh-install target that is safe to re-run). Tell the user which migration to run in the Supabase SQL editor. The app should fail clearly, not silently, if a migration hasn't been run. For privacy features it must never fall back to a less private save.
- Test SQL, RLS and triggers against a real Postgres (pglite) before pushing, including that a second user can't see or change private data.

## Hub wiring

- Supabase credentials, sign-in, standalone vs embedded mode and light/dark theme come from the hub. The theme follows the hub, the device setting or `hub-theme` in local storage.
- Changes to the hub (`benselby2a/hub`) go in its own repository.

## Testing

- Use Playwright with an in-memory stand-in for supabase-js to check behaviour, plus a pglite run for SQL. Include a slow-network case for anything that saves, since a refresh arriving after a save once put an old status back on screen.
- Take screenshots of UI changes at phone width and look at them.
- Report honestly if something couldn't be checked (for example, real iOS Safari isn't available in the sandbox).
