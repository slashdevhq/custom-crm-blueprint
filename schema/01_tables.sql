-- A generic CRM data model for PostgreSQL 15 or newer.
-- Load in order: 01_tables.sql, 02_triggers.sql, 03_row_security.sql
--
-- Two words that are easy to mix up:
--   workspace = one business that uses the CRM (you)
--   company   = a business you sell to (your customer)
--
-- Every table carries workspace_id, and every link between tables includes it.
-- That way a deal in one workspace can never point at a company in another.
--
-- Every unique key starts with workspace_id too, apart from plain IDs. Otherwise a "duplicate" error could
-- tell one workspace what another one has, even though it can't see the row.

CREATE EXTENSION IF NOT EXISTS btree_gist;  -- needed for the "no overlap" rule on stage history

-- ---------------------------------------------------------------- who uses it

CREATE TABLE workspaces (
  id          bigint GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
  name        text NOT NULL,
  created_at  timestamptz NOT NULL DEFAULT now()
);

-- A login. One person can belong to several workspaces, so no workspace_id here.
CREATE TABLE users (
  id          bigint GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
  email       text NOT NULL,
  full_name   text NOT NULL,
  created_at  timestamptz NOT NULL DEFAULT now()
);
CREATE UNIQUE INDEX users_email_key ON users (lower(email));

CREATE TABLE roles (
  id            bigint GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
  workspace_id  bigint NOT NULL REFERENCES workspaces,
  name          text NOT NULL,
  UNIQUE (workspace_id, id),
  UNIQUE (workspace_id, name)
);

-- What a role may do, and on whose records. No row means not allowed.
CREATE TABLE role_permissions (
  id            bigint GENERATED ALWAYS AS IDENTITY UNIQUE,  -- the audit log points here
  workspace_id  bigint NOT NULL,
  role_id       bigint NOT NULL,
  resource      text NOT NULL CHECK (resource IN
                  ('companies','people','deals','activities','tasks','reports','imports','settings')),
  action        text NOT NULL CHECK (action IN ('view','create','edit','delete','export')),
  scope         text NOT NULL CHECK (scope IN ('own','team','all')),
  PRIMARY KEY (workspace_id, role_id, resource, action),
  FOREIGN KEY (workspace_id, role_id) REFERENCES roles (workspace_id, id) ON DELETE CASCADE
);

-- A user inside a workspace. When someone leaves, set deactivated_at.
-- Don't delete the row: their deals and calls still need an owner name.
-- Adding a member reveals that user's name and email, so the app's own role can't
-- do it. Send invites through a separate, trusted role (see schema/README.md).
CREATE TABLE memberships (
  id              bigint GENERATED ALWAYS AS IDENTITY UNIQUE,  -- the audit log points here
  workspace_id    bigint NOT NULL REFERENCES workspaces,
  user_id         bigint NOT NULL REFERENCES users,
  role_id         bigint NOT NULL,
  deactivated_at  timestamptz,
  PRIMARY KEY (workspace_id, user_id),
  FOREIGN KEY (workspace_id, role_id) REFERENCES roles (workspace_id, id)
);

CREATE TABLE teams (
  id            bigint GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
  workspace_id  bigint NOT NULL REFERENCES workspaces,
  name          text NOT NULL,
  UNIQUE (workspace_id, id),
  UNIQUE (workspace_id, name)
);

CREATE TABLE team_members (
  workspace_id  bigint NOT NULL,
  team_id       bigint NOT NULL,
  user_id       bigint NOT NULL,
  is_lead       boolean NOT NULL DEFAULT false,
  PRIMARY KEY (workspace_id, team_id, user_id),
  FOREIGN KEY (workspace_id, team_id) REFERENCES teams (workspace_id, id) ON DELETE CASCADE,
  FOREIGN KEY (workspace_id, user_id) REFERENCES memberships (workspace_id, user_id)
);

-- ------------------------------------------------------------- who you sell to

CREATE TABLE companies (
  id              bigint GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
  workspace_id    bigint NOT NULL REFERENCES workspaces,
  name            text NOT NULL CHECK (btrim(name) <> ''),
  domain          text CHECK (domain = lower(domain)),  -- example.com, no https:// or www.
  owner_id        bigint,
  custom_fields   jsonb NOT NULL DEFAULT '{}' CHECK (jsonb_typeof(custom_fields) = 'object'),
  merged_into_id  bigint,
  created_at      timestamptz NOT NULL DEFAULT now(),
  updated_at      timestamptz NOT NULL DEFAULT now(),
  deleted_at      timestamptz,
  UNIQUE (workspace_id, id),
  FOREIGN KEY (workspace_id, owner_id) REFERENCES memberships (workspace_id, user_id),
  FOREIGN KEY (workspace_id, merged_into_id) REFERENCES companies (workspace_id, id),
  CHECK (merged_into_id IS NULL OR (merged_into_id <> id AND deleted_at IS NOT NULL))
);
-- One live company per domain. Merged and deleted ones don't count.
CREATE UNIQUE INDEX companies_domain_key ON companies (workspace_id, domain) WHERE deleted_at IS NULL;

CREATE TABLE people (
  id              bigint GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
  workspace_id    bigint NOT NULL REFERENCES workspaces,
  full_name       text NOT NULL CHECK (btrim(full_name) <> ''),
  owner_id        bigint,
  custom_fields   jsonb NOT NULL DEFAULT '{}' CHECK (jsonb_typeof(custom_fields) = 'object'),
  merged_into_id  bigint,
  created_at      timestamptz NOT NULL DEFAULT now(),
  updated_at      timestamptz NOT NULL DEFAULT now(),
  deleted_at      timestamptz,
  UNIQUE (workspace_id, id),
  FOREIGN KEY (workspace_id, owner_id) REFERENCES memberships (workspace_id, user_id),
  FOREIGN KEY (workspace_id, merged_into_id) REFERENCES people (workspace_id, id),
  CHECK (merged_into_id IS NULL OR (merged_into_id <> id AND deleted_at IS NOT NULL))
);

-- People have more than one address. An address belongs to one person, which is
-- what stops most duplicates. When you merge two people, move their addresses.
CREATE TABLE person_emails (
  id            bigint GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
  workspace_id  bigint NOT NULL,
  person_id     bigint NOT NULL,
  email         text NOT NULL CHECK (email LIKE '%_@_%' AND email = btrim(email)),
  is_primary    boolean NOT NULL DEFAULT false,
  opted_out_at  timestamptz,
  FOREIGN KEY (workspace_id, person_id) REFERENCES people (workspace_id, id)
);
CREATE UNIQUE INDEX person_emails_email_key ON person_emails (workspace_id, lower(email));
CREATE UNIQUE INDEX person_emails_one_primary ON person_emails (workspace_id, person_id) WHERE is_primary;

-- Phones are not unique on purpose: a front desk number is shared.
CREATE TABLE person_phones (
  id            bigint GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
  workspace_id  bigint NOT NULL,
  person_id     bigint NOT NULL,
  phone_e164    text NOT NULL CHECK (phone_e164 ~ '^\+[1-9][0-9]{6,14}$'),
  is_primary    boolean NOT NULL DEFAULT false,
  sms_consent_at timestamptz,
  opted_out_at  timestamptz,
  UNIQUE (workspace_id, person_id, phone_e164),
  FOREIGN KEY (workspace_id, person_id) REFERENCES people (workspace_id, id)
);
CREATE INDEX person_phones_lookup ON person_phones (workspace_id, phone_e164);

-- People change jobs. End the old row and add a new one.
CREATE TABLE company_people (
  id            bigint GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
  workspace_id  bigint NOT NULL,
  company_id    bigint NOT NULL,
  person_id     bigint NOT NULL,
  job_title     text,
  started_on    date,
  ended_on      date,
  CHECK (ended_on >= started_on),
  FOREIGN KEY (workspace_id, company_id) REFERENCES companies (workspace_id, id),
  FOREIGN KEY (workspace_id, person_id) REFERENCES people (workspace_id, id)
);
CREATE UNIQUE INDEX company_people_current ON company_people (workspace_id, company_id, person_id) WHERE ended_on IS NULL;
CREATE INDEX company_people_person ON company_people (person_id);

-- ---------------------------------------------------------------------- deals

CREATE TABLE pipelines (
  id            bigint GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
  workspace_id  bigint NOT NULL REFERENCES workspaces,
  name          text NOT NULL,
  archived_at   timestamptz,
  UNIQUE (workspace_id, id),
  UNIQUE (workspace_id, name)
);

-- Only the steps of an open deal. Won and lost are a status on the deal, not
-- stages, so you can still see which stage a lost deal was in.
CREATE TABLE stages (
  id            bigint GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
  workspace_id  bigint NOT NULL,
  pipeline_id   bigint NOT NULL,
  name          text NOT NULL,
  position      integer NOT NULL CHECK (position > 0),
  archived_at   timestamptz,
  UNIQUE (workspace_id, pipeline_id, id),
  UNIQUE (workspace_id, id),
  UNIQUE (workspace_id, pipeline_id, name),
  UNIQUE (workspace_id, pipeline_id, position) DEFERRABLE INITIALLY DEFERRED,  -- lets you reorder in one go
  FOREIGN KEY (workspace_id, pipeline_id) REFERENCES pipelines (workspace_id, id)
);

CREATE TABLE sources (
  id            bigint GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
  workspace_id  bigint NOT NULL REFERENCES workspaces,
  name          text NOT NULL,
  UNIQUE (workspace_id, id),
  UNIQUE (workspace_id, name)
);

CREATE TABLE lost_reasons (
  id            bigint GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
  workspace_id  bigint NOT NULL REFERENCES workspaces,
  name          text NOT NULL,
  UNIQUE (workspace_id, id),
  UNIQUE (workspace_id, name)
);

CREATE TABLE deals (
  id                 bigint GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
  workspace_id       bigint NOT NULL REFERENCES workspaces,
  name               text NOT NULL CHECK (btrim(name) <> ''),
  company_id         bigint,
  pipeline_id        bigint NOT NULL,
  stage_id           bigint NOT NULL,          -- where it is now, or where it was when it closed
  owner_id           bigint,
  source_id          bigint,
  amount             numeric(14,2) CHECK (amount >= 0),  -- empty means not known yet, which is not 0
  currency           char(3) NOT NULL DEFAULT 'USD' CHECK (currency ~ '^[A-Z]{3}$'),
  status             text NOT NULL DEFAULT 'open' CHECK (status IN ('open','won','lost')),
  expected_close_on  date,
  closed_at          timestamptz,
  lost_reason_id     bigint,
  custom_fields      jsonb NOT NULL DEFAULT '{}' CHECK (jsonb_typeof(custom_fields) = 'object'),
  created_at         timestamptz NOT NULL DEFAULT now(),
  updated_at         timestamptz NOT NULL DEFAULT now(),
  deleted_at         timestamptz,
  UNIQUE (workspace_id, id),
  CHECK ((status = 'open') = (closed_at IS NULL)),
  CHECK (lost_reason_id IS NULL OR status = 'lost'),
  FOREIGN KEY (workspace_id, company_id) REFERENCES companies (workspace_id, id),
  -- the stage must belong to the deal's own pipeline
  FOREIGN KEY (workspace_id, pipeline_id, stage_id) REFERENCES stages (workspace_id, pipeline_id, id),
  FOREIGN KEY (workspace_id, owner_id) REFERENCES memberships (workspace_id, user_id),
  FOREIGN KEY (workspace_id, source_id) REFERENCES sources (workspace_id, id),
  FOREIGN KEY (workspace_id, lost_reason_id) REFERENCES lost_reasons (workspace_id, id)
);
CREATE INDEX deals_board ON deals (workspace_id, pipeline_id, stage_id) WHERE status = 'open' AND deleted_at IS NULL;
CREATE INDEX deals_company ON deals (company_id);
CREATE INDEX deals_owner ON deals (workspace_id, owner_id);

CREATE TABLE deal_people (
  workspace_id  bigint NOT NULL,
  deal_id       bigint NOT NULL,
  person_id     bigint NOT NULL,
  part          text,  -- decision maker, billing, user
  PRIMARY KEY (workspace_id, deal_id, person_id),
  FOREIGN KEY (workspace_id, deal_id) REFERENCES deals (workspace_id, id) ON DELETE CASCADE,
  FOREIGN KEY (workspace_id, person_id) REFERENCES people (workspace_id, id)
);
CREATE INDEX deal_people_person ON deal_people (person_id);

-- One row per visit to a stage. Filled in by a trigger (02_triggers.sql). The app's
-- own role can read it, but can't add, change or delete rows.
CREATE TABLE deal_stage_history (
  id            bigint GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
  workspace_id  bigint NOT NULL,
  deal_id       bigint NOT NULL,
  stage_id      bigint NOT NULL,
  entered_at    timestamptz NOT NULL,
  left_at       timestamptz,  -- empty while the deal is still there
  moved_by      bigint,
  CHECK (left_at >= entered_at),
  FOREIGN KEY (workspace_id, deal_id) REFERENCES deals (workspace_id, id) ON DELETE CASCADE,
  FOREIGN KEY (workspace_id, stage_id) REFERENCES stages (workspace_id, id),
  FOREIGN KEY (workspace_id, moved_by) REFERENCES memberships (workspace_id, user_id),
  -- a deal can't be in two stages at the same moment
  CONSTRAINT deal_stage_history_no_overlap
    EXCLUDE USING gist (workspace_id WITH =, deal_id WITH =, tstzrange(entered_at, left_at) WITH &&)
);
CREATE INDEX deal_stage_history_stage ON deal_stage_history (stage_id);

-- ---------------------------------------------------- what happened, what's next

-- The one timeline. Calls, emails, meetings, texts and notes all land here.
CREATE TABLE activities (
  id            bigint GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
  workspace_id  bigint NOT NULL REFERENCES workspaces,
  kind          text NOT NULL CHECK (kind IN ('call','email','meeting','sms','note','other')),
  direction     text CHECK (direction IN ('in','out')),
  subject       text,
  occurred_at   timestamptz NOT NULL,  -- when it happened, not when it was typed in
  user_id       bigint,
  -- the ID in the email or phone system. Stops a sync from adding the same email twice.
  source_system text,
  external_id   text,
  created_at    timestamptz NOT NULL DEFAULT now(),
  deleted_at    timestamptz,
  UNIQUE (workspace_id, id),
  UNIQUE (workspace_id, source_system, external_id),
  CHECK ((source_system IS NULL) = (external_id IS NULL)),
  FOREIGN KEY (workspace_id, user_id) REFERENCES memberships (workspace_id, user_id)
);
CREATE INDEX activities_recent ON activities (workspace_id, occurred_at DESC);

-- One email can involve three people, their company and a deal. Each gets a link
-- to the same activity, instead of a copy of it.
CREATE TABLE activity_links (
  id            bigint GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
  workspace_id  bigint NOT NULL,
  activity_id   bigint NOT NULL,
  company_id    bigint,
  person_id     bigint,
  deal_id       bigint,
  CHECK (num_nonnulls(company_id, person_id, deal_id) = 1),
  UNIQUE NULLS NOT DISTINCT (workspace_id, activity_id, company_id, person_id, deal_id),
  FOREIGN KEY (workspace_id, activity_id) REFERENCES activities (workspace_id, id) ON DELETE CASCADE,
  FOREIGN KEY (workspace_id, company_id) REFERENCES companies (workspace_id, id),
  FOREIGN KEY (workspace_id, person_id) REFERENCES people (workspace_id, id),
  FOREIGN KEY (workspace_id, deal_id) REFERENCES deals (workspace_id, id)
);
CREATE INDEX activity_links_company ON activity_links (company_id) WHERE company_id IS NOT NULL;
CREATE INDEX activity_links_person ON activity_links (person_id) WHERE person_id IS NOT NULL;
CREATE INDEX activity_links_deal ON activity_links (deal_id) WHERE deal_id IS NOT NULL;

-- The text of a note. Notes get edited, so the text lives apart from the
-- timeline entry (an activity with kind = 'note') that says when it was written.
CREATE TABLE notes (
  workspace_id  bigint NOT NULL,
  activity_id   bigint NOT NULL,
  body          text NOT NULL,
  is_pinned     boolean NOT NULL DEFAULT false,
  updated_at    timestamptz NOT NULL DEFAULT now(),
  PRIMARY KEY (workspace_id, activity_id),
  FOREIGN KEY (workspace_id, activity_id) REFERENCES activities (workspace_id, id) ON DELETE CASCADE
);

-- Something to do in the future. An open deal with no open task has no next step.
CREATE TABLE tasks (
  id            bigint GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
  workspace_id  bigint NOT NULL REFERENCES workspaces,
  title         text NOT NULL,
  deal_id       bigint,
  person_id     bigint,
  company_id    bigint,
  assignee_id   bigint,
  due_on        date,
  completed_at  timestamptz,
  created_at    timestamptz NOT NULL DEFAULT now(),
  CHECK (num_nonnulls(deal_id, person_id, company_id) >= 1),
  FOREIGN KEY (workspace_id, deal_id) REFERENCES deals (workspace_id, id),
  FOREIGN KEY (workspace_id, person_id) REFERENCES people (workspace_id, id),
  FOREIGN KEY (workspace_id, company_id) REFERENCES companies (workspace_id, id),
  FOREIGN KEY (workspace_id, assignee_id) REFERENCES memberships (workspace_id, user_id)
);
CREATE INDEX tasks_open_deal ON tasks (deal_id, due_on) WHERE completed_at IS NULL;
CREATE INDEX tasks_open_assignee ON tasks (workspace_id, assignee_id, due_on) WHERE completed_at IS NULL;

-- -------------------------------------------------------------- custom fields

-- The list of allowed fields. The values sit in custom_fields on each record,
-- and a trigger rejects any key or type that isn't on this list.
CREATE TABLE custom_field_definitions (
  id            bigint GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
  workspace_id  bigint NOT NULL REFERENCES workspaces,
  entity        text NOT NULL CHECK (entity IN ('companies','people','deals')),
  key           text NOT NULL CHECK (key ~ '^[a-z][a-z0-9_]{0,62}$'),  -- never changes once used
  label         text NOT NULL,                                          -- safe to rename
  field_type    text NOT NULL CHECK (field_type IN ('text','number','boolean','date','choice')),
  choices       text[],
  archived_at   timestamptz,
  UNIQUE (workspace_id, entity, key),
  CHECK ((field_type = 'choice') = (coalesce(cardinality(choices), 0) > 0))
);

-- -------------------------------------------------------- imports and audit log

CREATE TABLE imports (
  id             bigint GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
  workspace_id   bigint NOT NULL REFERENCES workspaces,
  source_system  text NOT NULL,   -- old_crm, spreadsheet
  file_name      text,
  started_by     bigint,
  started_at     timestamptz NOT NULL DEFAULT now(),
  finished_at    timestamptz,
  UNIQUE (workspace_id, id),
  FOREIGN KEY (workspace_id, started_by) REFERENCES memberships (workspace_id, user_id)
);

-- Keep every row exactly as it arrived, with what happened to it.
CREATE TABLE import_rows (
  workspace_id  bigint NOT NULL,
  import_id     bigint NOT NULL,
  row_number    integer NOT NULL,
  raw           jsonb NOT NULL,
  result        text NOT NULL DEFAULT 'pending' CHECK (result IN ('pending','created','updated','skipped','failed')),
  message       text,
  PRIMARY KEY (workspace_id, import_id, row_number),
  FOREIGN KEY (workspace_id, import_id) REFERENCES imports (workspace_id, id) ON DELETE CASCADE,
  CHECK (result <> 'failed' OR message IS NOT NULL)
);

-- Which record in the old system became which record here. Lets you run an
-- import twice without creating everything twice.
CREATE TABLE external_refs (
  id             bigint GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
  workspace_id   bigint NOT NULL REFERENCES workspaces,
  source_system  text NOT NULL,
  entity         text NOT NULL CHECK (entity IN ('companies','people','deals')),
  external_id    text NOT NULL,
  company_id     bigint,
  person_id      bigint,
  deal_id        bigint,
  UNIQUE (workspace_id, source_system, entity, external_id),
  CHECK (num_nonnulls(company_id, person_id, deal_id) = 1),
  CHECK (CASE entity WHEN 'companies' THEN company_id WHEN 'people' THEN person_id ELSE deal_id END IS NOT NULL),
  FOREIGN KEY (workspace_id, company_id) REFERENCES companies (workspace_id, id),
  FOREIGN KEY (workspace_id, person_id) REFERENCES people (workspace_id, id),
  FOREIGN KEY (workspace_id, deal_id) REFERENCES deals (workspace_id, id)
);

-- Who changed what, and from what. Written by a trigger on companies, people, their
-- emails and phones, deals, roles, permissions and memberships. Other tables aren't covered.
-- The app's own role can read it, but can't write to it.
CREATE TABLE audit_log (
  id            bigint GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
  workspace_id  bigint NOT NULL REFERENCES workspaces,
  happened_at   timestamptz NOT NULL DEFAULT clock_timestamp(),
  user_id       bigint,          -- empty means the system did it
  table_name    text NOT NULL,
  record_id     bigint NOT NULL,
  action        text NOT NULL CHECK (action IN ('insert','update','delete')),
  before        jsonb,           -- only the columns that changed
  after         jsonb
);
CREATE INDEX audit_log_record ON audit_log (workspace_id, table_name, record_id, happened_at);
