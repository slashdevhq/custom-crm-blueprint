-- Keep workspaces apart, even when a developer forgets a WHERE clause.
-- Only needed if more than one business or brand shares the database.
--
-- The app must connect as a normal role, such as crm_app below. PostgreSQL
-- superusers and roles with BYPASSRLS skip these rules completely.

DO $$
BEGIN
  IF NOT EXISTS (SELECT FROM pg_roles WHERE rolname = 'crm_app') THEN
    CREATE ROLE crm_app NOLOGIN;  -- grant this to the login your app uses
  END IF;
END $$;

CREATE FUNCTION app_workspace_id() RETURNS bigint LANGUAGE sql STABLE AS
$$ SELECT nullif(current_setting('app.workspace_id', true), '')::bigint $$;

-- Every table with a workspace_id gets the same rule: you see and write only the
-- workspace set for this transaction. If none is set, you see nothing.
-- This runs once. A table you add later needs the same three commands by hand.
DO $$
DECLARE
  t text;
BEGIN
  FOR t IN
    SELECT c.table_name FROM information_schema.columns c
      JOIN information_schema.tables USING (table_schema, table_name)
     WHERE c.table_schema = current_schema() AND c.column_name = 'workspace_id' AND table_type = 'BASE TABLE'
  LOOP
    EXECUTE format('ALTER TABLE %I ENABLE ROW LEVEL SECURITY', t);
    EXECUTE format('ALTER TABLE %I FORCE ROW LEVEL SECURITY', t);
    EXECUTE format('CREATE POLICY one_workspace ON %I USING (workspace_id = app_workspace_id()) '
                   'WITH CHECK (workspace_id = app_workspace_id())', t);
  END LOOP;
END $$;

ALTER TABLE workspaces ENABLE ROW LEVEL SECURITY;
ALTER TABLE workspaces FORCE ROW LEVEL SECURITY;
CREATE POLICY one_workspace ON workspaces USING (id = app_workspace_id());

-- Logins are shared between workspaces, so a user is visible only to the
-- workspaces they belong to. Sign-up and login run as a separate, trusted role.
ALTER TABLE users ENABLE ROW LEVEL SECURITY;
ALTER TABLE users FORCE ROW LEVEL SECURITY;
CREATE POLICY same_workspace ON users FOR SELECT
  USING (EXISTS (SELECT FROM memberships m WHERE m.user_id = users.id AND m.workspace_id = app_workspace_id()));

GRANT SELECT, INSERT, UPDATE, DELETE ON ALL TABLES IN SCHEMA public TO crm_app;
REVOKE INSERT, UPDATE, DELETE ON workspaces, users FROM crm_app;
REVOKE INSERT, UPDATE, DELETE ON audit_log, deal_stage_history FROM crm_app;  -- only the triggers write here
-- Adding a member would reveal any user's email, so invites go through the trusted role.
REVOKE INSERT, UPDATE, DELETE ON memberships FROM crm_app;
GRANT UPDATE (role_id, deactivated_at) ON memberships TO crm_app;
REVOKE DELETE ON companies, people, deals FROM crm_app;  -- set deleted_at instead
