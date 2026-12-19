-- Tries to break the rules in this schema, and stops with an error if one lets it through.
-- Run it with schema/check.sh. It leaves nothing behind: everything is rolled back.
--
-- Each check is one call with the answer as a subquery, so it runs even when no rows
-- are found. The last line fails if any check was skipped.
\set ON_ERROR_STOP on
\set QUIET on
SET client_min_messages = notice;
BEGIN;

CREATE FUNCTION pg_temp.passed(what text) RETURNS void LANGUAGE plpgsql AS $$
BEGIN
  PERFORM set_config('checks.passed', (coalesce(nullif(current_setting('checks.passed', true), ''), '0')::int + 1)::text, true);
  RAISE NOTICE 'ok  %', what;
END $$;

-- Runs a statement that must fail with a message containing the expected text.
CREATE FUNCTION pg_temp.must_fail(what text, statement text, expected text) RETURNS void LANGUAGE plpgsql AS $$
DECLARE
  got text;
BEGIN
  BEGIN
    EXECUTE statement;
    SET CONSTRAINTS ALL IMMEDIATE;
  EXCEPTION WHEN OTHERS THEN
    got := SQLERRM;
  END;
  IF got IS NULL THEN RAISE EXCEPTION 'NOT BLOCKED: %', what; END IF;
  IF position(expected IN got) = 0 THEN RAISE EXCEPTION 'WRONG ERROR for %: %', what, got; END IF;
  PERFORM pg_temp.passed('blocked: ' || what);
END $$;

-- Runs a statement that must work.
CREATE FUNCTION pg_temp.must_work(what text, statement text) RETURNS void LANGUAGE plpgsql AS $$
DECLARE
  got text;
BEGIN
  BEGIN
    EXECUTE statement;
  EXCEPTION WHEN OTHERS THEN
    got := SQLERRM;
  END;
  IF got IS NOT NULL THEN RAISE EXCEPTION 'SHOULD WORK: %, got: %', what, got; END IF;
  PERFORM pg_temp.passed(what);
END $$;

CREATE FUNCTION pg_temp.must_be(what text, got anyelement, wanted anyelement) RETURNS void LANGUAGE plpgsql AS $$
BEGIN
  IF got IS DISTINCT FROM wanted THEN RAISE EXCEPTION 'WRONG: %, got % but wanted %', what, got, wanted; END IF;
  PERFORM pg_temp.passed(what);
END $$;

-- Two guesses about another workspace's data, one right and one wrong. Both must fail
-- with the same foreign key error. If they differ, the error itself gives the answer away.
CREATE FUNCTION pg_temp.must_not_tell(what text, right_guess text, wrong_guess text) RETURNS void LANGUAGE plpgsql AS $$
DECLARE
  guess text;
  got   text[] := '{}';
BEGIN
  FOREACH guess IN ARRAY ARRAY[right_guess, wrong_guess] LOOP
    BEGIN
      EXECUTE guess;
      SET CONSTRAINTS ALL IMMEDIATE;
      RAISE EXCEPTION 'it worked';
    EXCEPTION WHEN OTHERS THEN
      got := got || SQLERRM;
    END;
  END LOOP;
  IF got[1] <> got[2] OR position('foreign key' IN got[1]) = 0 THEN
    RAISE EXCEPTION 'GIVES AWAY: %, right guess: %, wrong guess: %', what, got[1], got[2];
  END IF;
  PERFORM pg_temp.passed('errors give nothing away about ' || what);
END $$;

-- A deal's history in one line, such as "1 closed, 2 open"
CREATE FUNCTION pg_temp.history(deal bigint) RETURNS text LANGUAGE sql AS $$
  SELECT string_agg(stage_id || CASE WHEN left_at IS NULL THEN ' open' ELSE ' closed' END, ', ' ORDER BY id)
    FROM deal_stage_history WHERE deal_id = deal
$$;

-- Every table that belongs to a workspace
CREATE FUNCTION pg_temp.workspace_tables() RETURNS SETOF pg_class LANGUAGE sql AS $$
  SELECT c.* FROM pg_class c JOIN pg_attribute a ON a.attrelid = c.oid AND a.attname = 'workspace_id' AND NOT a.attisdropped
   WHERE c.relnamespace = 'public'::regnamespace AND c.relkind IN ('r', 'p')
$$;

-- The workspace tables where this role can see at least one row of the given workspace
CREATE FUNCTION pg_temp.tables_with_rows_of(workspace bigint) RETURNS text[] LANGUAGE plpgsql AS $$
DECLARE
  t     text;
  seen  boolean;
  found_in text[] := '{}';
BEGIN
  FOR t IN SELECT relname FROM pg_temp.workspace_tables() ORDER BY relname LOOP
    EXECUTE format('SELECT EXISTS (SELECT FROM public.%I WHERE workspace_id = $1)', t) INTO seen USING workspace;
    IF seen THEN found_in := found_in || t; END IF;
  END LOOP;
  RETURN found_in;
END $$;

-- Two workspaces, 1 and 2, with a row in every table. IDs are fixed so the checks are easy to read.
INSERT INTO workspaces (id, name) OVERRIDING SYSTEM VALUE VALUES (1, 'DEMO workspace A'), (2, 'DEMO workspace B');
INSERT INTO users (id, email, full_name) OVERRIDING SYSTEM VALUE VALUES (1, 'a@example.com', 'Demo User A'), (2, 'b@example.com', 'Demo User B');
INSERT INTO roles (id, workspace_id, name) OVERRIDING SYSTEM VALUE VALUES (1, 1, 'Admin'), (2, 2, 'Admin');
INSERT INTO role_permissions (workspace_id, role_id, resource, action, scope) VALUES (1, 1, 'deals', 'view', 'own'), (2, 2, 'deals', 'view', 'own');
INSERT INTO memberships (workspace_id, user_id, role_id) VALUES (1, 1, 1), (2, 2, 2);
INSERT INTO teams (id, workspace_id, name) OVERRIDING SYSTEM VALUE VALUES (1, 1, 'Sales'), (2, 2, 'Sales');
INSERT INTO team_members (workspace_id, team_id, user_id) VALUES (1, 1, 1), (2, 2, 2);
INSERT INTO companies (id, workspace_id, name, domain) OVERRIDING SYSTEM VALUE VALUES (1, 1, 'Demo Company 1', 'one.example.com'), (2, 2, 'Demo Company 2', 'one.example.com');
INSERT INTO people (id, workspace_id, full_name) OVERRIDING SYSTEM VALUE VALUES (1, 1, 'Demo Person 1'), (2, 1, 'Demo Person 2'), (3, 2, 'Demo Person 3');
INSERT INTO person_emails (workspace_id, person_id, email, is_primary) VALUES (1, 1, 'person1@example.com', true), (2, 3, 'person1@example.com', true);
INSERT INTO person_phones (workspace_id, person_id, phone_e164) VALUES (1, 1, '+12125550101'), (2, 3, '+12125550101');
INSERT INTO company_people (workspace_id, company_id, person_id) VALUES (1, 1, 1), (2, 2, 3);
INSERT INTO pipelines (id, workspace_id, name) OVERRIDING SYSTEM VALUE VALUES (1, 1, 'New business'), (2, 1, 'Renewals'), (3, 2, 'New business');
INSERT INTO stages (id, workspace_id, pipeline_id, name, position) OVERRIDING SYSTEM VALUE VALUES
  (1, 1, 1, 'New', 1), (2, 1, 1, 'Proposal', 2), (3, 1, 2, 'Due', 1), (4, 2, 3, 'New', 1);
INSERT INTO sources (workspace_id, name) VALUES (1, 'Referral'), (2, 'Referral');
INSERT INTO lost_reasons (id, workspace_id, name) OVERRIDING SYSTEM VALUE VALUES (1, 1, 'No reply'), (2, 2, 'No reply');
INSERT INTO deals (id, workspace_id, name, pipeline_id, stage_id) OVERRIDING SYSTEM VALUE VALUES (50, 2, 'DEMO-B1', 3, 4);
INSERT INTO deal_people (workspace_id, deal_id, person_id) VALUES (2, 50, 3);
INSERT INTO activities (id, workspace_id, kind, occurred_at) OVERRIDING SYSTEM VALUE VALUES (50, 2, 'note', now());
INSERT INTO activity_links (workspace_id, activity_id, deal_id) VALUES (2, 50, 50);
INSERT INTO notes (workspace_id, activity_id, body) VALUES (2, 50, 'Demo note');
INSERT INTO tasks (workspace_id, title, deal_id) VALUES (2, 'Call', 50);
INSERT INTO custom_field_definitions (workspace_id, entity, key, label, field_type, choices) VALUES
  (1, 'deals', 'plan', 'Plan', 'choice', ARRAY['Basic', 'Plus']), (1, 'deals', 'seats', 'Seats', 'number', NULL),
  (1, 'deals', 'go_live', 'Go live', 'date', NULL), (2, 'deals', 'seats', 'Seats', 'number', NULL);
INSERT INTO imports (id, workspace_id, source_system) OVERRIDING SYSTEM VALUE VALUES (2, 2, 'old_crm');
INSERT INTO import_rows (workspace_id, import_id, row_number, raw) VALUES (2, 2, 1, '{}');
INSERT INTO external_refs (workspace_id, source_system, entity, external_id, company_id) VALUES (2, 'old_crm', 'companies', '77', 2);
ALTER TABLE companies  ALTER COLUMN id RESTART WITH 1000;  -- new rows start after the fixed IDs
ALTER TABLE deals      ALTER COLUMN id RESTART WITH 1000;
ALTER TABLE activities ALTER COLUMN id RESTART WITH 1000;
ALTER TABLE stages     ALTER COLUMN id RESTART WITH 1000;
SELECT set_config('app.user_id', '1', true);

-- Links between workspaces
SELECT pg_temp.must_fail('a deal pointing at another workspace''s company',
  'INSERT INTO deals (workspace_id, name, company_id, pipeline_id, stage_id) VALUES (1, ''x'', 2, 1, 1)', 'foreign key');
SELECT pg_temp.must_fail('a deal in a stage from a different pipeline',
  'INSERT INTO deals (workspace_id, name, pipeline_id, stage_id) VALUES (1, ''x'', 1, 3)', 'foreign key');

-- Duplicates
SELECT pg_temp.must_fail('a second person with the same email in capitals',
  'INSERT INTO person_emails (workspace_id, person_id, email) VALUES (1, 2, ''PERSON1@example.com'')', 'person_emails_email_key');
SELECT pg_temp.must_fail('a second live company with the same domain',
  'INSERT INTO companies (workspace_id, name, domain) VALUES (1, ''x'', ''one.example.com'')', 'companies_domain_key');

-- Stage history
INSERT INTO deals (id, workspace_id, name, company_id, pipeline_id, stage_id, amount, created_at) OVERRIDING SYSTEM VALUE
  VALUES (1, 1, 'DEMO-D1', 1, 1, 1, 1000, now() - interval '10 days');
UPDATE deals SET amount = 1200 WHERE id = 1;
SELECT pg_temp.must_be('changing the amount adds no stage history', pg_temp.history(1), '1 open');
UPDATE deals SET stage_id = 2 WHERE id = 1;
SELECT pg_temp.must_be('moving a deal closes one row and opens another', pg_temp.history(1), '1 closed, 2 open');
SELECT pg_temp.must_be('the first stage lasted 10 days',
  (SELECT round(extract(epoch FROM left_at - entered_at) / 86400) FROM deal_stage_history WHERE deal_id = 1 AND stage_id = 1), 10::numeric);
SELECT pg_temp.must_be('there is no gap between the two stages',
  (SELECT a.left_at = b.entered_at FROM deal_stage_history a, deal_stage_history b WHERE a.deal_id = 1 AND a.stage_id = 1 AND b.deal_id = 1 AND b.stage_id = 2), true);
SELECT pg_temp.must_fail('a deal in two stages at once',
  'INSERT INTO deal_stage_history (workspace_id, deal_id, stage_id, entered_at) VALUES (1, 1, 1, now() - interval ''3 days'')', 'no_overlap');
UPDATE deals SET status = 'won' WHERE id = 1;
SELECT pg_temp.must_be('winning a deal ends its last stage', pg_temp.history(1), '1 closed, 2 closed');
SELECT pg_temp.must_be('the closing time matches the history',
  (SELECT d.closed_at = h.left_at FROM deals d JOIN deal_stage_history h ON h.deal_id = d.id AND h.stage_id = 2 WHERE d.id = 1), true);
SELECT pg_temp.must_fail('moving a closed deal to another stage', 'UPDATE deals SET stage_id = 1 WHERE id = 1', 'Reopen deal');
SELECT pg_temp.must_work('a closed deal can be reopened', 'UPDATE deals SET status = ''open'' WHERE id = 1');
SELECT pg_temp.must_be('reopening a deal starts a new visit', pg_temp.history(1), '1 closed, 2 closed, 2 open');

-- Old deals
INSERT INTO deals (id, workspace_id, name, pipeline_id, stage_id, status, created_at, closed_at) OVERRIDING SYSTEM VALUE
  VALUES (2, 1, 'DEMO-D2', 1, 2, 'lost', '2025-01-01', '2025-02-01');
SELECT pg_temp.must_be('an imported closed deal keeps its real dates', (SELECT (left_at - entered_at)::text FROM deal_stage_history WHERE deal_id = 2), '31 days');
UPDATE deals SET closed_at = '2025-01-31' WHERE id = 2;
SELECT pg_temp.must_be('correcting a closing date corrects the history', (SELECT (left_at - entered_at)::text FROM deal_stage_history WHERE deal_id = 2), '30 days');

-- Moving and closing in one step
INSERT INTO deals (id, workspace_id, name, pipeline_id, stage_id, created_at) OVERRIDING SYSTEM VALUE VALUES
  (3, 1, 'DEMO-D3', 1, 1, '2025-01-01'), (4, 1, 'DEMO-D4', 1, 1, '2025-01-01'), (5, 1, 'DEMO-D5', 1, 1, '2025-01-01');
UPDATE deals SET stage_id = 2, status = 'won' WHERE id = 3;
SELECT pg_temp.must_be('moving and winning in one step ends the history at the closing time',
  (SELECT pg_temp.history(3) || ' ' || (d.closed_at = (SELECT max(left_at) FROM deal_stage_history WHERE deal_id = 3)) FROM deals d WHERE id = 3), '1 closed, 2 closed true');
UPDATE deals SET stage_id = 2, status = 'won', closed_at = '2025-03-01' WHERE id = 4;
SELECT pg_temp.must_be('the same with an earlier closing date',
  (SELECT string_agg(entered_at::date || ' to ' || left_at::date, ', ' ORDER BY id) FROM deal_stage_history WHERE deal_id = 4),
  '2025-01-01 to 2025-03-01, 2025-03-01 to 2025-03-01');

INSERT INTO deals (id, workspace_id, name, pipeline_id, stage_id, created_at) OVERRIDING SYSTEM VALUE VALUES (6, 1, 'DEMO-D6', 1, 1, '2025-01-01');
UPDATE deals SET stage_id = 2 WHERE id = 6;
SELECT pg_temp.must_work('moving a deal, then closing it with now() in the same transaction', 'UPDATE deals SET status = ''won'', closed_at = now() WHERE id = 6');
SELECT pg_temp.must_be('and the deal and its history agree on the time',
  (SELECT pg_temp.history(6) || ' ' || (d.closed_at = (SELECT max(left_at) FROM deal_stage_history WHERE deal_id = 6)) FROM deals d WHERE id = 6), '1 closed, 2 closed true');
SELECT pg_temp.must_fail('a closing date before the deal entered its last stage', 'UPDATE deals SET closed_at = ''2025-06-01'' WHERE id = 6', 'before the deal entered');

-- Closing dates and lost reasons
SELECT pg_temp.must_fail('closing a deal that was created in the future', 'INSERT INTO deals (workspace_id, pipeline_id, stage_id, name, created_at, status) SELECT workspace_id, pipeline_id, stage_id, ''DEMO future'', now() + interval ''30 days'', ''won'' FROM deals WHERE id = 5', 'in the future, on');
SELECT pg_temp.must_fail('a closing date in the future', 'UPDATE deals SET status = ''won'', closed_at = now() + interval ''2 days'' WHERE id = 5', 'in the future');
UPDATE deals SET status = 'lost', lost_reason_id = 1 WHERE id = 5;
SELECT pg_temp.must_work('a lost deal with a reason can become won', 'UPDATE deals SET status = ''won'' WHERE id = 5');
SELECT pg_temp.must_be('a won deal has no lost reason', (SELECT status || ' ' || coalesce(lost_reason_id::text, 'none') FROM deals WHERE id = 5), 'won none');

-- Custom fields
SELECT pg_temp.must_work('good custom fields are saved', 'UPDATE deals SET custom_fields = ''{"plan": "Plus", "seats": 12, "go_live": "2026-03-31"}'' WHERE id = 1');
SELECT pg_temp.must_fail('a custom field nobody defined', 'UPDATE deals SET custom_fields = ''{"Plan": "Plus"}'' WHERE id = 1', 'Unknown custom field');
SELECT pg_temp.must_fail('text in a number field', 'UPDATE deals SET custom_fields = ''{"seats": "twelve"}'' WHERE id = 1', 'must be a number');
SELECT pg_temp.must_fail('a choice that isn''t on the list', 'UPDATE deals SET custom_fields = ''{"plan": "Gold"}'' WHERE id = 1', 'is not a choice');
SELECT pg_temp.must_fail('February 30', 'UPDATE deals SET custom_fields = ''{"go_live": "2026-02-30"}'' WHERE id = 1', 'out of range');

-- Timeline
INSERT INTO deal_people (workspace_id, deal_id, person_id) VALUES (1, 1, 1);
INSERT INTO activities (id, workspace_id, kind, occurred_at, source_system, external_id) OVERRIDING SYSTEM VALUE VALUES (1, 1, 'email', now(), 'mailbox', 'msg-1');
INSERT INTO activity_links (workspace_id, activity_id, deal_id) VALUES (1, 1, 1);
INSERT INTO activity_links (workspace_id, activity_id, person_id) VALUES (1, 1, 1), (1, 1, 2);
SELECT pg_temp.must_fail('the same email synced twice',
  'INSERT INTO activities (workspace_id, kind, occurred_at, source_system, external_id) VALUES (1, ''email'', now(), ''mailbox'', ''msg-1'')', 'external_id');
SELECT pg_temp.must_fail('the same link twice', 'INSERT INTO activity_links (workspace_id, activity_id, deal_id) VALUES (1, 1, 1)', 'activity_links_workspace_id');

-- Imports
INSERT INTO external_refs (workspace_id, source_system, entity, external_id, company_id) VALUES (1, 'old_crm', 'companies', '77', 1);
SELECT pg_temp.must_fail('importing the same old record twice',
  'INSERT INTO external_refs (workspace_id, source_system, entity, external_id, company_id) VALUES (1, ''old_crm'', ''companies'', ''77'', 1)', 'external_id');

-- Audit log
SELECT pg_temp.must_be('the audit log has who, before and after',
  (SELECT string_agg(user_id || ' ' || (before ->> 'amount') || ' ' || (after ->> 'amount'), ', ')
     FROM audit_log WHERE table_name = 'deals' AND record_id = 1 AND action = 'update' AND before ? 'amount'), '1 1000.00 1200.00');
SELECT pg_temp.must_be('these tables write to the audit log',
  (SELECT string_agg(DISTINCT table_name, ', ' ORDER BY table_name) FROM audit_log),
  'companies, deals, memberships, people, person_emails, person_phones, role_permissions, roles');
SELECT pg_temp.must_fail('editing the audit log', 'UPDATE audit_log SET user_id = 2', 'only be added to');
SELECT pg_temp.must_fail('deleting from the audit log', 'DELETE FROM audit_log', 'only be added to');

-- Row security is on everywhere. This also catches tables you add later.
SELECT pg_temp.must_be('every workspace table has row security enabled, forced, and one strict policy',
  (SELECT coalesce(string_agg(t.relname, ', ' ORDER BY t.relname), 'all') FROM pg_temp.workspace_tables() t
    WHERE NOT t.relrowsecurity OR NOT t.relforcerowsecurity
       OR (SELECT count(*) FROM pg_policy p WHERE p.polrelid = t.oid) <> 1
       OR NOT EXISTS (SELECT FROM pg_policy p WHERE p.polrelid = t.oid AND p.polcmd = '*'
                         AND pg_get_expr(p.polqual, t.oid) = '(workspace_id = app_workspace_id())'
                         AND pg_get_expr(p.polwithcheck, t.oid) = '(workspace_id = app_workspace_id())')), 'all');
SELECT pg_temp.must_be('so do users and workspaces',
  (SELECT count(*) FROM pg_class WHERE oid IN ('public.users'::regclass, 'public.workspaces'::regclass) AND relrowsecurity AND relforcerowsecurity), 2::bigint);
SELECT pg_temp.must_be('every workspace table has test rows in workspace 2, so the next checks mean something',
  pg_temp.tables_with_rows_of(2), (SELECT array_agg(relname::text ORDER BY relname) FROM pg_temp.workspace_tables()));

SELECT pg_temp.must_be('every unique key starts with workspace_id, apart from plain IDs',
  (SELECT coalesce(string_agg(i.indexrelid::regclass::text, ', ' ORDER BY i.indexrelid::regclass::text), 'all')
     FROM pg_temp.workspace_tables() t JOIN pg_index i ON i.indrelid = t.oid AND (i.indisunique OR i.indisexclusion)
    WHERE pg_get_indexdef(i.indexrelid, 1, true) <> 'workspace_id'
      AND NOT (i.indnkeyatts = 1 AND pg_get_indexdef(i.indexrelid, 1, true) = 'id')), 'all');
SELECT pg_temp.must_be('every SECURITY DEFINER function has a fixed search_path',
  (SELECT coalesce(string_agg(proname, ', ' ORDER BY proname), 'all') FROM pg_proc
    WHERE pronamespace = 'public'::regnamespace AND prosecdef
      AND 'search_path=pg_catalog, public, pg_temp' <> ALL (coalesce(proconfig, '{}'))), 'all');
-- A normal view runs as its owner and can skip row security. A materialized view always does.
SELECT pg_temp.must_be('every view uses security_invoker, and the app can read no materialized view',
  (SELECT coalesce(string_agg(c.relname, ', ' ORDER BY c.relname), 'all') FROM pg_class c
    WHERE c.relnamespace = 'public'::regnamespace
      AND (c.relkind = 'v' AND NOT EXISTS (SELECT FROM pg_options_to_table(c.reloptions) WHERE option_name = 'security_invoker' AND option_value::boolean)
        OR c.relkind = 'm' AND has_any_column_privilege('crm_app', c.oid, 'SELECT'))), 'all');
SELECT pg_temp.must_be('the app has no rights it should not have',
  (SELECT coalesce(string_agg(p || ' on ' || t, ', ' ORDER BY t, p), 'none')
     FROM (VALUES ('workspaces', 'INSERT'), ('workspaces', 'UPDATE'), ('workspaces', 'DELETE'), ('users', 'INSERT'), ('users', 'UPDATE'), ('users', 'DELETE'),
                  ('audit_log', 'INSERT'), ('audit_log', 'UPDATE'), ('audit_log', 'DELETE'),
                  ('deal_stage_history', 'INSERT'), ('deal_stage_history', 'UPDATE'), ('deal_stage_history', 'DELETE'),
                  ('memberships', 'INSERT'), ('memberships', 'DELETE'), ('companies', 'DELETE'), ('people', 'DELETE'), ('deals', 'DELETE')) AS v (t, p)
    WHERE CASE WHEN p = 'DELETE' THEN has_table_privilege('crm_app', 'public.' || t, p) ELSE has_any_column_privilege('crm_app', 'public.' || t, p) END), 'none');

-- From here on, as the app's own role
SET LOCAL ROLE crm_app;
SELECT pg_temp.must_be('with no workspace set, the app sees nothing', pg_temp.tables_with_rows_of(1) || pg_temp.tables_with_rows_of(2), '{}'::text[]);
SELECT set_config('app.workspace_id', '1', true);
SELECT pg_temp.must_be('in workspace 1, the app sees no row of workspace 2 in any table', pg_temp.tables_with_rows_of(2), '{}'::text[]);
SELECT pg_temp.must_be('the app does see its own companies', (SELECT array_agg(id) FROM companies), ARRAY[1::bigint]);
SELECT pg_temp.must_be('the app sees only its own users', (SELECT array_agg(id) FROM users), ARRAY[1::bigint]);
SELECT pg_temp.must_be('the app sees only its own workspace', (SELECT array_agg(id) FROM workspaces), ARRAY[1::bigint]);
SELECT pg_temp.must_fail('writing into another workspace', 'INSERT INTO companies (workspace_id, name) VALUES (2, ''x'')', 'row-level security');
SELECT pg_temp.must_fail('moving a company to another workspace', 'UPDATE companies SET workspace_id = 2 WHERE id = 1', 'row-level security');
SELECT pg_temp.must_fail('deleting a deal for good', 'DELETE FROM deals WHERE id = 1', 'permission denied');
SELECT pg_temp.must_fail('deleting a company for good', 'DELETE FROM companies WHERE id = 1', 'permission denied');
SELECT pg_temp.must_fail('deleting a person for good', 'DELETE FROM people WHERE id = 2', 'permission denied');
SELECT pg_temp.must_fail('renaming a workspace', 'UPDATE workspaces SET name = ''x''', 'permission denied');
SELECT pg_temp.must_fail('changing a user''s email', 'UPDATE users SET email = ''x@example.com''', 'permission denied');

-- Workspace 1 guesses what workspace 2 has. The first guess is right, the second is wrong.
SELECT pg_temp.must_not_tell('phone numbers', 'INSERT INTO person_phones (workspace_id, person_id, phone_e164) VALUES (1, 3, ''+12125550101'')',
                                              'INSERT INTO person_phones (workspace_id, person_id, phone_e164) VALUES (1, 3, ''+12125550199'')');
SELECT pg_temp.must_not_tell('primary emails', 'INSERT INTO person_emails (workspace_id, person_id, email, is_primary) VALUES (1, 3, ''x@example.com'', true)',
                                               'INSERT INTO person_emails (workspace_id, person_id, email, is_primary) VALUES (1, 999, ''x@example.com'', true)');
SELECT pg_temp.must_not_tell('stage names', 'INSERT INTO stages (workspace_id, pipeline_id, name, position) VALUES (1, 3, ''New'', 9)',
                                            'INSERT INTO stages (workspace_id, pipeline_id, name, position) VALUES (1, 3, ''Other'', 9)');
SELECT pg_temp.must_not_tell('stage positions', 'INSERT INTO stages (workspace_id, pipeline_id, name, position) VALUES (1, 3, ''Other'', 1)',
                                                'INSERT INTO stages (workspace_id, pipeline_id, name, position) VALUES (1, 3, ''Other'', 9)');
SELECT pg_temp.must_not_tell('people on a deal', 'INSERT INTO deal_people (workspace_id, deal_id, person_id) VALUES (1, 50, 3)',
                                                 'INSERT INTO deal_people (workspace_id, deal_id, person_id) VALUES (1, 50, 999)');
SELECT pg_temp.must_not_tell('permissions', 'INSERT INTO role_permissions (workspace_id, role_id, resource, action, scope) VALUES (1, 2, ''deals'', ''view'', ''all'')',
                                            'INSERT INTO role_permissions (workspace_id, role_id, resource, action, scope) VALUES (1, 2, ''deals'', ''edit'', ''all'')');
SELECT pg_temp.must_not_tell('who works where', 'INSERT INTO company_people (workspace_id, company_id, person_id) VALUES (1, 2, 3)',
                                                'INSERT INTO company_people (workspace_id, company_id, person_id) VALUES (1, 2, 999)');
SELECT pg_temp.must_not_tell('the timeline', 'INSERT INTO activity_links (workspace_id, activity_id, deal_id) VALUES (1, 50, 50)',
                                             'INSERT INTO activity_links (workspace_id, activity_id, deal_id) VALUES (1, 50, 999)');
SELECT pg_temp.must_not_tell('notes', 'INSERT INTO notes (workspace_id, activity_id, body) VALUES (1, 50, ''x'')',
                                      'INSERT INTO notes (workspace_id, activity_id, body) VALUES (1, 999, ''x'')');
SELECT pg_temp.must_not_tell('team members', 'INSERT INTO team_members (workspace_id, team_id, user_id) VALUES (1, 2, 2)',
                                             'INSERT INTO team_members (workspace_id, team_id, user_id) VALUES (1, 2, 999)');
SELECT pg_temp.must_not_tell('import rows', 'INSERT INTO import_rows (workspace_id, import_id, row_number, raw) VALUES (1, 2, 1, ''{}'')',
                                            'INSERT INTO import_rows (workspace_id, import_id, row_number, raw) VALUES (1, 2, 2, ''{}'')');

SELECT pg_temp.must_fail('adding another workspace''s user as a member, to read their email', 'INSERT INTO memberships (workspace_id, user_id, role_id) VALUES (1, 2, 1)', 'permission denied');
SELECT pg_temp.must_fail('turning a membership into another user''s', 'UPDATE memberships SET user_id = 2', 'permission denied');
SELECT pg_temp.must_fail('deleting a membership', 'DELETE FROM memberships', 'permission denied');
SELECT pg_temp.must_work('the app can still change a role and deactivate a member', 'UPDATE memberships SET role_id = 1, deactivated_at = now() WHERE user_id = 1');

SELECT pg_temp.must_fail('a forged audit log row', 'INSERT INTO audit_log (workspace_id, user_id, table_name, record_id, action) VALUES (1, 1, ''deals'', 1, ''delete'')', 'permission denied');
SELECT pg_temp.must_fail('forging one with the audit function on a table of its own',
  'CREATE TEMP TABLE forged (id bigint, workspace_id bigint); CREATE TRIGGER t AFTER INSERT ON forged FOR EACH ROW EXECUTE FUNCTION public.write_audit_log()', 'permission denied for function');
SELECT pg_temp.must_fail('adding stage history by hand', 'INSERT INTO deal_stage_history (workspace_id, deal_id, stage_id, entered_at) VALUES (1, 2, 1, now())', 'permission denied');
SELECT pg_temp.must_fail('rewriting stage history', 'UPDATE deal_stage_history SET entered_at = entered_at - interval ''1 day''', 'permission denied');
SELECT pg_temp.must_fail('deleting stage history', 'DELETE FROM deal_stage_history', 'permission denied');
SELECT pg_temp.must_fail('forging it with the history function on a table of its own',
  'CREATE TEMP TABLE forged (LIKE public.deals); CREATE TRIGGER t AFTER INSERT ON forged FOR EACH ROW EXECUTE FUNCTION public.track_deal_stage()', 'permission denied for function');

SELECT pg_temp.must_work('the app can still move its own deals', 'UPDATE deals SET stage_id = 1 WHERE id = 1');
SELECT pg_temp.must_be('and that move is in the stage history', pg_temp.history(1), '1 closed, 2 closed, 2 closed, 1 open');
SELECT pg_temp.must_be('and in the audit log',
  (SELECT count(*) FROM audit_log WHERE table_name = 'deals' AND record_id = 1 AND action = 'update' AND before ->> 'stage_id' = '2' AND after ->> 'stage_id' = '1'), 1::bigint);
UPDATE role_permissions SET scope = 'all' WHERE role_id = 1;
DELETE FROM person_emails WHERE person_id = 1;
SELECT pg_temp.must_be('a wider permission is in the audit log',
  (SELECT string_agg((before ->> 'scope') || ' to ' || (after ->> 'scope'), ', ') FROM audit_log WHERE table_name = 'role_permissions' AND action = 'update'), 'own to all');
SELECT pg_temp.must_be('a deleted email address is in the audit log',
  (SELECT string_agg(before ->> 'email', ', ') FROM audit_log WHERE table_name = 'person_emails' AND action = 'delete'), 'person1@example.com');
RESET ROLE;

-- Did every check run? Change this number when you add one.
\set expected_checks 82
DO $$ BEGIN RAISE NOTICE '% checks passed', current_setting('checks.passed'); END $$;
SELECT CASE WHEN current_setting('checks.passed')::int = :expected_checks THEN 'complete' ELSE 'skipped' END AS run \gset
SELECT :'run' = 'complete' AS complete \gset
\if :complete
  ROLLBACK;
  \echo All schema checks passed
\else
  \echo Some checks did not run. Expected :expected_checks
  ROLLBACK;
\endif
