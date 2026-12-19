-- The reporting part of schema/01_tables.sql, in SQLite. Same table and column names.
-- Left out: workspaces, roles, custom fields, imports and the audit log, which these reports don't need.
-- Times are UTC text, such as 2026-03-31 14:05:00.

CREATE TABLE users     (id INTEGER PRIMARY KEY, full_name TEXT NOT NULL);
CREATE TABLE sources   (id INTEGER PRIMARY KEY, name TEXT NOT NULL UNIQUE);
CREATE TABLE pipelines (id INTEGER PRIMARY KEY, name TEXT NOT NULL UNIQUE);

CREATE TABLE stages (
  id           INTEGER PRIMARY KEY,
  pipeline_id  INTEGER NOT NULL REFERENCES pipelines,
  name         TEXT NOT NULL,
  position     INTEGER NOT NULL CHECK (position > 0),
  UNIQUE (pipeline_id, position),
  UNIQUE (pipeline_id, id)
);

CREATE TABLE companies (id INTEGER PRIMARY KEY, name TEXT NOT NULL, deleted_at TEXT);
CREATE TABLE people    (id INTEGER PRIMARY KEY, full_name TEXT NOT NULL, deleted_at TEXT);

CREATE TABLE deals (
  id           INTEGER PRIMARY KEY,
  name         TEXT NOT NULL,
  company_id   INTEGER REFERENCES companies,
  pipeline_id  INTEGER NOT NULL,
  stage_id     INTEGER NOT NULL,
  owner_id     INTEGER REFERENCES users,
  source_id    INTEGER REFERENCES sources,
  amount       NUMERIC CHECK (amount IS NULL OR (typeof(amount) IN ('integer', 'real') AND amount >= 0)),
  currency     TEXT NOT NULL CHECK (currency GLOB '[A-Z][A-Z][A-Z]'),
  status       TEXT NOT NULL CHECK (status IN ('open', 'won', 'lost')),
  created_at   TEXT NOT NULL,
  closed_at    TEXT,
  deleted_at   TEXT,
  CHECK ((status = 'open') = (closed_at IS NULL)),
  CHECK (closed_at >= created_at),
  FOREIGN KEY (pipeline_id, stage_id) REFERENCES stages (pipeline_id, id)
);

CREATE TABLE deal_people (
  deal_id    INTEGER NOT NULL REFERENCES deals,
  person_id  INTEGER NOT NULL REFERENCES people,
  PRIMARY KEY (deal_id, person_id)
);

CREATE TABLE deal_stage_history (
  id          INTEGER PRIMARY KEY,
  deal_id     INTEGER NOT NULL REFERENCES deals,
  stage_id    INTEGER NOT NULL REFERENCES stages,
  entered_at  TEXT NOT NULL,
  left_at     TEXT,
  CHECK (left_at >= entered_at)
);
CREATE INDEX deal_stage_history_deal ON deal_stage_history (deal_id);

CREATE TABLE activities (
  id           INTEGER PRIMARY KEY,
  kind         TEXT NOT NULL CHECK (kind IN ('call', 'email', 'meeting', 'sms', 'note', 'other')),
  occurred_at  TEXT NOT NULL,
  deleted_at   TEXT
);

CREATE TABLE activity_links (
  activity_id  INTEGER NOT NULL REFERENCES activities,
  person_id    INTEGER REFERENCES people,
  deal_id      INTEGER REFERENCES deals,
  CHECK ((person_id IS NULL) <> (deal_id IS NULL))
);

CREATE TABLE tasks (
  id            INTEGER PRIMARY KEY,
  title         TEXT NOT NULL,
  deal_id       INTEGER REFERENCES deals,
  due_on        TEXT,
  completed_at  TEXT
);
