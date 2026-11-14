-- Per connection:  PRAGMA foreign_keys = ON;
-- Per database:    PRAGMA application_id = 1098074992; -- 0x41734B70, "AsKp"
--                  PRAGMA user_version   = 1;
--                  journal_mode = WAL
-- Journal mode is set when the database is opened. It cannot be changed
-- inside the migration transaction. application_id and user_version are set
-- by the migrator after these statements.

CREATE TABLE property (
  id            TEXT PRIMARY KEY NOT NULL,
  name          TEXT NOT NULL,
  kind          TEXT,
  address       TEXT,
  country_code  TEXT,
  time_zone     TEXT NOT NULL,
  currency_code TEXT NOT NULL,
  built_year    INTEGER,
  notes         TEXT,
  created_at    TEXT NOT NULL,
  updated_at    TEXT NOT NULL
) STRICT;

CREATE TABLE space (
  id         TEXT PRIMARY KEY NOT NULL,
  parent_id  TEXT REFERENCES space(id) ON DELETE RESTRICT,
  name       TEXT NOT NULL,
  kind       TEXT,
  sort_order INTEGER NOT NULL DEFAULT 0,
  notes      TEXT,
  created_at TEXT NOT NULL,
  updated_at TEXT NOT NULL
) STRICT;

CREATE TABLE system (
  id         TEXT PRIMARY KEY NOT NULL,
  parent_id  TEXT REFERENCES system(id) ON DELETE RESTRICT,
  name       TEXT NOT NULL,
  kind       TEXT,
  sort_order INTEGER NOT NULL DEFAULT 0,
  notes      TEXT,
  created_at TEXT NOT NULL,
  updated_at TEXT NOT NULL
) STRICT;

CREATE TABLE contact (
  id           TEXT PRIMARY KEY NOT NULL,
  name         TEXT NOT NULL,
  organization TEXT,
  role         TEXT,
  phone        TEXT,
  email        TEXT,
  website      TEXT,
  address      TEXT,
  notes        TEXT,
  created_at   TEXT NOT NULL,
  updated_at   TEXT NOT NULL
) STRICT;

CREATE TABLE component (
  id             TEXT PRIMARY KEY NOT NULL,
  parent_id      TEXT REFERENCES component(id) ON DELETE RESTRICT,
  name           TEXT NOT NULL,
  kind           TEXT NOT NULL DEFAULT 'equipment',
  manufacturer   TEXT,
  model          TEXT,
  serial_number  TEXT,
  status         TEXT NOT NULL DEFAULT 'active',
  replaced_by_id TEXT REFERENCES component(id) ON DELETE SET NULL,
  notes          TEXT,
  created_at     TEXT NOT NULL,
  updated_at     TEXT NOT NULL
) STRICT;

CREATE TABLE component_space (
  component_id TEXT NOT NULL REFERENCES component(id) ON DELETE CASCADE,
  space_id     TEXT NOT NULL REFERENCES space(id)     ON DELETE CASCADE,
  PRIMARY KEY (component_id, space_id)
) STRICT, WITHOUT ROWID;

CREATE TABLE component_system (
  component_id TEXT NOT NULL REFERENCES component(id) ON DELETE CASCADE,
  system_id    TEXT NOT NULL REFERENCES system(id)    ON DELETE CASCADE,
  PRIMARY KEY (component_id, system_id)
) STRICT, WITHOUT ROWID;

CREATE TABLE component_spec (
  id           TEXT PRIMARY KEY NOT NULL,
  component_id TEXT NOT NULL REFERENCES component(id) ON DELETE CASCADE,
  label        TEXT NOT NULL,
  value        TEXT NOT NULL,
  sort_order   INTEGER NOT NULL DEFAULT 0
) STRICT;

CREATE TABLE maintenance_rule (
  id           TEXT PRIMARY KEY NOT NULL,
  component_id TEXT REFERENCES component(id) ON DELETE CASCADE,
  system_id    TEXT REFERENCES system(id)    ON DELETE CASCADE,
  space_id     TEXT REFERENCES space(id)     ON DELETE CASCADE,
  title        TEXT NOT NULL,
  event_kind   TEXT NOT NULL DEFAULT 'serviced',
  schedule     TEXT NOT NULL,
  lead_days    INTEGER NOT NULL DEFAULT 14,
  instructions TEXT,
  contact_id   TEXT REFERENCES contact(id) ON DELETE SET NULL,
  is_active    INTEGER NOT NULL DEFAULT 1 CHECK (is_active IN (0, 1)),
  created_at   TEXT NOT NULL,
  updated_at   TEXT NOT NULL,
  CHECK ((component_id IS NOT NULL) + (system_id IS NOT NULL) + (space_id IS NOT NULL) <= 1)
) STRICT;

CREATE TABLE event (
  id            TEXT PRIMARY KEY NOT NULL,
  kind          TEXT NOT NULL,
  title         TEXT NOT NULL,
  occurred_on   TEXT NOT NULL,
  component_id  TEXT REFERENCES component(id) ON DELETE RESTRICT,
  system_id     TEXT REFERENCES system(id)    ON DELETE RESTRICT,
  space_id      TEXT REFERENCES space(id)     ON DELETE RESTRICT,
  rule_id       TEXT REFERENCES maintenance_rule(id) ON DELETE SET NULL,
  contact_id    TEXT REFERENCES contact(id)   ON DELETE RESTRICT,
  cost_minor    INTEGER,
  cost_currency TEXT,
  notes         TEXT,
  origin        TEXT NOT NULL DEFAULT 'manual',
  created_at    TEXT NOT NULL,
  updated_at    TEXT NOT NULL,
  CHECK ((component_id IS NOT NULL) + (system_id IS NOT NULL) + (space_id IS NOT NULL) <= 1),
  CHECK ((cost_minor IS NULL) = (cost_currency IS NULL))
) STRICT;

CREATE TABLE warranty (
  id           TEXT PRIMARY KEY NOT NULL,
  component_id TEXT NOT NULL REFERENCES component(id) ON DELETE CASCADE,
  provider     TEXT,
  starts_on    TEXT,
  ends_on      TEXT,
  terms        TEXT,
  contact_id   TEXT REFERENCES contact(id) ON DELETE SET NULL,
  created_at   TEXT NOT NULL,
  updated_at   TEXT NOT NULL
) STRICT;

CREATE TABLE attachment (
  id            TEXT PRIMARY KEY NOT NULL,
  sha256        TEXT NOT NULL,
  byte_size     INTEGER NOT NULL,
  media_type    TEXT NOT NULL,
  filename      TEXT NOT NULL,
  title         TEXT,
  kind          TEXT NOT NULL DEFAULT 'other',
  document_date TEXT,
  notes         TEXT,
  origin        TEXT NOT NULL DEFAULT 'manual',
  created_at    TEXT NOT NULL,
  updated_at    TEXT NOT NULL
) STRICT;

CREATE TABLE attachment_link (
  id            TEXT PRIMARY KEY NOT NULL,
  attachment_id TEXT NOT NULL REFERENCES attachment(id) ON DELETE CASCADE,
  component_id  TEXT REFERENCES component(id) ON DELETE CASCADE,
  system_id     TEXT REFERENCES system(id)    ON DELETE CASCADE,
  space_id      TEXT REFERENCES space(id)     ON DELETE CASCADE,
  event_id      TEXT REFERENCES event(id)     ON DELETE CASCADE,
  CHECK ((component_id IS NOT NULL) + (system_id IS NOT NULL)
       + (space_id IS NOT NULL) + (event_id IS NOT NULL) = 1)
) STRICT;

CREATE INDEX space_parent ON space(parent_id);
CREATE INDEX system_parent ON system(parent_id);
CREATE INDEX component_parent ON component(parent_id);
CREATE INDEX component_replaced_by ON component(replaced_by_id);
CREATE INDEX component_space_space ON component_space(space_id);
CREATE INDEX component_system_system ON component_system(system_id);
CREATE INDEX component_spec_component ON component_spec(component_id);
CREATE INDEX maintenance_rule_component ON maintenance_rule(component_id);
CREATE INDEX maintenance_rule_system ON maintenance_rule(system_id);
CREATE INDEX maintenance_rule_space ON maintenance_rule(space_id);
CREATE INDEX maintenance_rule_contact ON maintenance_rule(contact_id);
CREATE INDEX event_component ON event(component_id);
CREATE INDEX event_system ON event(system_id);
CREATE INDEX event_space ON event(space_id);
CREATE INDEX event_rule ON event(rule_id);
CREATE INDEX event_contact ON event(contact_id);
CREATE INDEX event_occurred_on ON event(occurred_on);
CREATE INDEX warranty_component ON warranty(component_id);
CREATE INDEX warranty_contact ON warranty(contact_id);
CREATE INDEX attachment_sha256 ON attachment(sha256);
CREATE INDEX attachment_link_attachment ON attachment_link(attachment_id);

CREATE UNIQUE INDEX attachment_link_component
  ON attachment_link(attachment_id, component_id) WHERE component_id IS NOT NULL;
CREATE UNIQUE INDEX attachment_link_system
  ON attachment_link(attachment_id, system_id) WHERE system_id IS NOT NULL;
CREATE UNIQUE INDEX attachment_link_space
  ON attachment_link(attachment_id, space_id) WHERE space_id IS NOT NULL;
CREATE UNIQUE INDEX attachment_link_event
  ON attachment_link(attachment_id, event_id) WHERE event_id IS NOT NULL;
