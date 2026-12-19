# CRM schema for PostgreSQL

Four files, for PostgreSQL 15 or newer. The [main guide](../README.md#the-data-model) explains the choices.

| File | What it does |
|---|---|
| [`01_tables.sql`](01_tables.sql) | The tables and the links between them |
| [`02_triggers.sql`](02_triggers.sql) | Stage history, closing times, custom field checks and the audit log, all kept by the database |
| [`03_row_security.sql`](03_row_security.sql) | Keeps workspaces apart. Skip it if only one business will ever use the database |
| [`checks.sql`](checks.sql) | Tries to break the rules and reports what was blocked |

## Load it

Load it into an empty database:

```bash
psql -d your_database -v ON_ERROR_STOP=1 -f schema/01_tables.sql -f schema/02_triggers.sql -f schema/03_row_security.sql
```

You need permission to create the `btree_gist` extension, and the `crm_app` role in the third file.

## Check it

With Docker installed, this starts an empty PostgreSQL, loads the files, runs 31 checks and removes the container:

```bash
sh schema/check.sh
```

## What your app has to do

- Connect as a login that has the `crm_app` role, never as a superuser. Superusers skip row security.
- Start each transaction by saying who is acting:

```sql
BEGIN;
SET LOCAL app.workspace_id = '1';
SET LOCAL app.user_id = '7';
-- your queries
COMMIT;
```

- Check `role_permissions`. The database keeps workspaces apart, but it doesn't enforce roles inside one.
- Handle sign-up, login and new workspaces with a separate, trusted role.

## What it leaves out

- **Passwords and login.** Use a login service or a well-known library.
- **Email sync, files, automations, products and quotes.** Add them when you need them.
- **Matching similar names.** Exact duplicates are blocked by email address and website domain. "Demo Co" and "Demo Company" still need a person to decide.
- **A merge button.** The columns are there (`merged_into_id`). Moving emails, deals and activities to the surviving record is your app's job, in one transaction.
- **Deleting someone for good.** `deleted_at` only hides a record. If a person has a legal right to be erased, you also need to clear their details from `audit_log`, `import_rows` and your backups. The audit log blocks edits on purpose, so plan an approved way to do this early.
- **Load testing.** We haven't tested it with millions of rows.
