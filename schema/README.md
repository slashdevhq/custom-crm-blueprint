# CRM schema for PostgreSQL

Four files, for PostgreSQL 15 or newer. The [main guide](../README.md#the-data-model) explains the choices.

| File | What it does |
|---|---|
| [`01_tables.sql`](01_tables.sql) | The tables and the links between them |
| [`02_triggers.sql`](02_triggers.sql) | Stage history, closing times, custom field checks and the audit log, written by the database |
| [`03_row_security.sql`](03_row_security.sql) | Keeps workspaces apart. Skip it if only one business will ever use the database |
| [`checks.sql`](checks.sql) | Tries to break the rules and reports what was blocked |

## Load it

Load it into an empty database:

```bash
psql -d your_database -v ON_ERROR_STOP=1 -f schema/01_tables.sql -f schema/02_triggers.sql -f schema/03_row_security.sql
```

You need permission to create the `btree_gist` extension, and the `crm_app` role in the third file.

## Check it

With Docker installed, this starts an empty PostgreSQL, loads the files, runs 82 checks and removes the container:

```bash
sh schema/check.sh
```

## What your app has to do

- Connect as a login that has the `crm_app` role, never as a superuser or the owner of the tables.
- Start each transaction by saying who is acting:

```sql
BEGIN;
SET LOCAL app.workspace_id = '1';
SET LOCAL app.user_id = '7';
-- your queries
COMMIT;
```

- Check `role_permissions`. The database keeps workspaces apart, but it doesn't enforce roles inside one.
- Set those two values itself, from the logged-in session. The database can't check them, so an app that can be tricked into setting another workspace or user can still read and log the wrong thing.

## Two logins

| | The app's login | The trusted login |
|---|---|---|
| **Used for** | Everything people do on screen | Sign-up, new workspaces, invites, and imports with old stage dates |
| **Row security** | Always applies | Skipped, so its code has to check the workspace itself |
| **Can add a member** | No. It could add any user and then read their email. It can change a member's role and deactivate them | Yes, after the invite is accepted |
| **Can write stage history** | No. Moving a deal does it | Yes, to replace the row an import creates with the real dates |
| **Can write to the audit log** | No. Changing a record does it | Keep this to the triggers too |

```sql
CREATE ROLE crm_app_login LOGIN IN ROLE crm_app;
CREATE ROLE crm_trusted LOGIN BYPASSRLS;
GRANT SELECT, INSERT, UPDATE, DELETE ON ALL TABLES IN SCHEMA public TO crm_trusted;
REVOKE INSERT, UPDATE, DELETE ON audit_log FROM crm_trusted;
```

Give each a password from your secret store, and keep the trusted one in a small, separate part of your code. It should set `app.workspace_id` and `app.user_id` too, because the triggers need them.

## When you add a table or a view

Row security isn't automatic. The loop in `03_row_security.sql` runs once, so a table you add later is **open to every workspace** until you protect it by hand. For a table called `quotes` with a `workspace_id`:

```sql
ALTER TABLE quotes ENABLE ROW LEVEL SECURITY;
ALTER TABLE quotes FORCE ROW LEVEL SECURITY;
CREATE POLICY one_workspace ON quotes
  USING (workspace_id = app_workspace_id()) WITH CHECK (workspace_id = app_workspace_id());
GRANT SELECT, INSERT, UPDATE, DELETE ON quotes TO crm_app;
```

**Start every unique key with `workspace_id`,** such as `UNIQUE (workspace_id, number)`. A plain `id` is the one exception: it can only show that a number is in use. Otherwise a "duplicate" error can tell one workspace what another one has.

**Create views with `security_invoker`.** A normal view reads its tables with the rights of whoever created it, so it can skip row security:

```sql
CREATE VIEW open_deals WITH (security_invoker = true) AS
  SELECT * FROM deals WHERE status = 'open' AND deleted_at IS NULL;
GRANT SELECT ON open_deals TO crm_app;
```

A materialized view can't have row security at all, so don't let the app's role read one.

Then add a row for both test workspaces in `checks.sql`. The checks fail if a table with a `workspace_id` isn't protected or has no test rows, if a unique key other than a plain `id` doesn't start with `workspace_id`, or if a view skips `security_invoker`.

## What the audit log covers

It records changes to companies, people, their email addresses and phone numbers, deals, roles, permissions and memberships. **It doesn't cover** anything else, such as notes, activities, tasks, teams, the links between people and deals, pipelines or custom field definitions. It also doesn't record who looked at something or exported it.

The app's role can't add, change or delete log rows. **The owner of the tables still can:** they can `TRUNCATE` the log or switch its trigger off, and so can a superuser. If you need proof that holds up against your own administrators, copy the log to a separate system they can't edit.

## What it leaves out

- **Passwords and login.** Use a login service or a well-known library.
- **Email sync, files, automations, products and quotes.** Add them when you need them.
- **Matching similar names.** Exact duplicates are blocked by email address and website domain. "Demo Co" and "Demo Company" still need a person to decide.
- **A merge button.** The columns are there (`merged_into_id`). Moving emails, deals and activities to the surviving record is your app's job, in one transaction.
- **Deleting someone for good.** `deleted_at` only hides a record. If a person has a legal right to be erased, you also need to clear their details from `audit_log`, `import_rows` and your backups. The audit log blocks edits on purpose, so plan an approved way to do this early.
- **Load testing.** We haven't tested it with millions of rows.
