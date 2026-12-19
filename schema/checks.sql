-- Tries to break the rules in this schema, and stops with an error if one lets it through.
-- Run it with schema/check.sh. It leaves nothing behind: everything is rolled back.
\set ON_ERROR_STOP on
\set QUIET on
SET client_min_messages = notice;
BEGIN;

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
  RAISE NOTICE 'ok  blocked: %', what;
END $$;

CREATE FUNCTION pg_temp.must_be(what text, got anyelement, wanted anyelement) RETURNS void LANGUAGE plpgsql AS $$
BEGIN
  IF got IS DISTINCT FROM wanted THEN RAISE EXCEPTION 'WRONG: %, got % but wanted %', what, got, wanted; END IF;
  RAISE NOTICE 'ok  %', what;
END $$;

-- Two workspaces with the same shape. IDs are fixed so the checks are easy to read.
INSERT INTO workspaces (id, name) OVERRIDING SYSTEM VALUE VALUES (1, 'DEMO workspace A'), (2, 'DEMO workspace B');
INSERT INTO users (id, email, full_name) OVERRIDING SYSTEM VALUE VALUES (1, 'a@example.com', 'Demo User A'), (2, 'b@example.com', 'Demo User B');
INSERT INTO roles (id, workspace_id, name) OVERRIDING SYSTEM VALUE VALUES (1, 1, 'Admin'), (2, 2, 'Admin');
INSERT INTO memberships (workspace_id, user_id, role_id) VALUES (1, 1, 1), (2, 2, 2);
INSERT INTO companies (id, workspace_id, name, domain) OVERRIDING SYSTEM VALUE VALUES (1, 1, 'Demo Company 1', 'one.example.com'), (2, 2, 'Demo Company 2', 'one.example.com');
INSERT INTO people (id, workspace_id, full_name) OVERRIDING SYSTEM VALUE VALUES (1, 1, 'Demo Person 1'), (2, 1, 'Demo Person 2'), (3, 2, 'Demo Person 3');
INSERT INTO person_emails (workspace_id, person_id, email) VALUES (1, 1, 'person1@example.com'), (2, 3, 'person1@example.com');
INSERT INTO pipelines (id, workspace_id, name) OVERRIDING SYSTEM VALUE VALUES (1, 1, 'New business'), (2, 1, 'Renewals'), (3, 2, 'New business');
INSERT INTO stages (id, workspace_id, pipeline_id, name, position) OVERRIDING SYSTEM VALUE VALUES
  (1, 1, 1, 'New', 1), (2, 1, 1, 'Proposal', 2), (3, 1, 2, 'Due', 1), (4, 2, 3, 'New', 1);
ALTER TABLE companies  ALTER COLUMN id RESTART WITH 1000;  -- new rows start after the fixed IDs
ALTER TABLE deals      ALTER COLUMN id RESTART WITH 1000;
ALTER TABLE activities ALTER COLUMN id RESTART WITH 1000;
SELECT set_config('app.user_id', '1', true);

-- Keeping workspaces apart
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
SELECT pg_temp.must_be('changing the amount adds no stage history', count(*), 1::bigint) FROM deal_stage_history WHERE deal_id = 1;
UPDATE deals SET stage_id = 2 WHERE id = 1;
SELECT pg_temp.must_be('moving a deal closes one row and opens another',
  array_agg(stage_id || CASE WHEN left_at IS NULL THEN ' open' ELSE ' closed' END ORDER BY id), ARRAY['1 closed', '2 open']) FROM deal_stage_history WHERE deal_id = 1;
SELECT pg_temp.must_be('the first stage lasted 10 days', round(extract(epoch FROM left_at - entered_at) / 86400), 10::numeric)
  FROM deal_stage_history WHERE deal_id = 1 AND stage_id = 1;
SELECT pg_temp.must_be('there is no gap between the two stages', a.left_at, b.entered_at)
  FROM deal_stage_history a, deal_stage_history b WHERE a.deal_id = 1 AND a.stage_id = 1 AND b.deal_id = 1 AND b.stage_id = 2;
SELECT pg_temp.must_fail('a deal in two stages at once',
  'INSERT INTO deal_stage_history (workspace_id, deal_id, stage_id, entered_at) VALUES (1, 1, 1, now() - interval ''3 days'')', 'no_overlap');
UPDATE deals SET status = 'won' WHERE id = 1;
SELECT pg_temp.must_be('winning a deal ends its last stage', count(*), 0::bigint) FROM deal_stage_history WHERE deal_id = 1 AND left_at IS NULL;
SELECT pg_temp.must_be('the closing time matches the history', d.closed_at, h.left_at) FROM deals d JOIN deal_stage_history h ON h.deal_id = d.id AND h.stage_id = 2 WHERE d.id = 1;
SELECT pg_temp.must_fail('moving a closed deal to another stage', 'UPDATE deals SET stage_id = 1 WHERE id = 1', 'Reopen deal');
UPDATE deals SET status = 'open' WHERE id = 1;
SELECT pg_temp.must_be('reopening a deal starts a new visit', count(*), 1::bigint) FROM deal_stage_history WHERE deal_id = 1 AND left_at IS NULL;
INSERT INTO deals (id, workspace_id, name, pipeline_id, stage_id, status, created_at, closed_at) OVERRIDING SYSTEM VALUE
  VALUES (2, 1, 'DEMO-D2', 1, 2, 'lost', '2025-01-01', '2025-02-01');
SELECT pg_temp.must_be('an imported closed deal keeps its real dates', (left_at - entered_at)::text, '31 days') FROM deal_stage_history WHERE deal_id = 2;
UPDATE deals SET closed_at = '2025-01-31' WHERE id = 2;
SELECT pg_temp.must_be('correcting a closing date corrects the history', (left_at - entered_at)::text, '30 days') FROM deal_stage_history WHERE deal_id = 2;

-- Custom fields
INSERT INTO custom_field_definitions (workspace_id, entity, key, label, field_type, choices) VALUES
  (1, 'deals', 'plan', 'Plan', 'choice', ARRAY['Basic', 'Plus']), (1, 'deals', 'seats', 'Seats', 'number', NULL), (1, 'deals', 'go_live', 'Go live', 'date', NULL);
UPDATE deals SET custom_fields = '{"plan": "Plus", "seats": 12, "go_live": "2026-03-31"}' WHERE id = 1;
SELECT pg_temp.must_be('good custom fields are saved', custom_fields ->> 'seats', '12') FROM deals WHERE id = 1;
SELECT pg_temp.must_fail('a custom field nobody defined', 'UPDATE deals SET custom_fields = ''{"Plan": "Plus"}'' WHERE id = 1', 'Unknown custom field');
SELECT pg_temp.must_fail('text in a number field', 'UPDATE deals SET custom_fields = ''{"seats": "twelve"}'' WHERE id = 1', 'must be a number');
SELECT pg_temp.must_fail('a choice that isn''t on the list', 'UPDATE deals SET custom_fields = ''{"plan": "Gold"}'' WHERE id = 1', 'is not a choice');
SELECT pg_temp.must_fail('February 30', 'UPDATE deals SET custom_fields = ''{"go_live": "2026-02-30"}'' WHERE id = 1', 'out of range');

-- Timeline
INSERT INTO activities (id, workspace_id, kind, occurred_at, source_system, external_id) OVERRIDING SYSTEM VALUE VALUES (1, 1, 'email', now(), 'mailbox', 'msg-1');
INSERT INTO activity_links (workspace_id, activity_id, deal_id) VALUES (1, 1, 1);
INSERT INTO activity_links (workspace_id, activity_id, person_id) VALUES (1, 1, 1), (1, 1, 2);
SELECT pg_temp.must_fail('the same email synced twice',
  'INSERT INTO activities (workspace_id, kind, occurred_at, source_system, external_id) VALUES (1, ''email'', now(), ''mailbox'', ''msg-1'')', 'external_id');
SELECT pg_temp.must_fail('the same link twice', 'INSERT INTO activity_links (workspace_id, activity_id, deal_id) VALUES (1, 1, 1)', 'activity_links_activity_id');

-- Imports
INSERT INTO external_refs (workspace_id, source_system, entity, external_id, company_id) VALUES (1, 'old_crm', 'companies', '77', 1);
SELECT pg_temp.must_fail('importing the same old record twice',
  'INSERT INTO external_refs (workspace_id, source_system, entity, external_id, company_id) VALUES (1, ''old_crm'', ''companies'', ''77'', 1)', 'external_id');

-- Audit log
SELECT pg_temp.must_be('the audit log has who, before and after', user_id || ' ' || (before ->> 'amount') || ' ' || (after ->> 'amount'), '1 1000.00 1200.00')
  FROM audit_log WHERE table_name = 'deals' AND record_id = 1 AND before ? 'amount' AND action = 'update';
SELECT pg_temp.must_fail('editing the audit log', 'UPDATE audit_log SET user_id = 2', 'only be added to');

-- Row security, as the app's own role
SET LOCAL ROLE crm_app;
SELECT pg_temp.must_be('with no workspace set, the app sees nothing', count(*), 0::bigint) FROM companies;
SELECT set_config('app.workspace_id', '1', true);
SELECT pg_temp.must_be('the app sees only its own workspace', array_agg(id), ARRAY[1::bigint]) FROM companies;
SELECT pg_temp.must_be('the app sees only its own users', array_agg(id), ARRAY[1::bigint]) FROM users;
SELECT pg_temp.must_fail('writing into another workspace', 'INSERT INTO companies (workspace_id, name) VALUES (2, ''x'')', 'row-level security');
SELECT pg_temp.must_fail('deleting a deal for good', 'DELETE FROM deals WHERE id = 1', 'permission denied');
UPDATE deals SET stage_id = 1 WHERE id = 1;
SELECT pg_temp.must_be('the app can still move its own deals', stage_id, 1::bigint) FROM deal_stage_history WHERE deal_id = 1 AND left_at IS NULL;
RESET ROLE;

ROLLBACK;
\echo All schema checks passed
