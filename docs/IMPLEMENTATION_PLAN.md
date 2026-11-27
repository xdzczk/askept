# AsKept — Implementation Plan

Status: approved architecture with implementation updates. See [V1 completion and validation](V1_STATUS.md) for the milestone audit and remaining release gates.
Date: 14 November 2026.

Repository at the time of writing: an Unlicense `LICENSE`, a one-line `README.md`, one commit on `main`, remote `github.com/xdzczk/askept`. Everything below is greenfield.

Facts checked while writing (so the executing agent does not need to re-verify them):

- Local toolchain: Xcode 27.2, Swift 6.4.2, system SQLite 3.54.
- GRDB 7.12.0 (released 1 November 2026, MIT) requires Swift 6.1+, enables FTS5 by default, and uses the system SQLite. Its Linux support is contributor-maintained and untested upstream. Using SQLCipher with Swift Package Manager requires forking GRDB.
- V1 uses miniz 3.1.1 (MIT) for streaming ZIP64 reads and writes. The released C source is vendored so the same ZIP implementation builds on iOS, macOS, and Linux. It exposes physical entry offsets, local header validation, and streaming CRC verification required by section G.
- Swift Crypto 5.1.2 (Apache-2.0) provides ChaChaPoly, SHA-256, HMAC and HKDF through `Crypto`, and scrypt through `CryptoExtras`. Version 5.1.2 fixes upstream enforcement of the scrypt memory limit. This dependency raises the package toolchain minimum to Swift 6.2.
- The age v1 file format specifies a passphrase mode: scrypt key wrapping, then ChaCha20-Poly1305 over 64 KiB chunks.
- Open-Meteo's free API is for non-commercial use only, and its server logs may hold coordinates for 90 days.
- On the system SQLite, `STRICT` tables, the exclusive-subject `CHECK` used below, and FTS5 with `unicode61 remove_diacritics 2` (a search for `pinki` finds `Piņķi`) behave as this plan assumes. The byte order of stored partial-date text equals the timeline sort key defined in section D.
- Both occurrence rules in section E, completion-anchored and calendar-anchored, were run against every worked example in that section and against randomised histories for the invariants listed in section J. The dates in those examples are computed, not derived by hand.
- GOV.UK states that an annual vehicle inspection (MOT) can be taken up to a month, minus a day, before it runs out and keep the same renewal date. Section E cites this as a precedent for the early window.
- The grouped-work tables sketched in section C can be added to a populated version 1 database with `CREATE TABLE` and `ALTER TABLE … ADD COLUMN` alone; no existing table has to be rebuilt.

---

## A. Executive architectural recommendation

### Verdict on the proposed stack

| Proposal | Verdict | Condition |
| --- | --- | --- |
| Swift 6 + SwiftUI | Agree | SwiftUI stays in the app target only. |
| Native Apple-first | Agree | Portability is carried by the data and its specification, not by shared code (see change 4). |
| SQLite as canonical local store | Agree | One database per property (see change 1). |
| GRDB | Agree | Confined to one module; system SQLite; migrations written as plain SQL. |
| No backend in V1 | Agree | V1 contains no networking code at all, and the macOS build ships without the network entitlement. |
| Portable architecture from day one | Agree | Made concrete as: a format spec, language-neutral test vectors, and a second independent reader. |
| No Kotlin Multiplatform, Flutter, React Native, Electron, Tauri | Agree | The logic that would be shared is small. A shared core would tax every V1 change to avoid rewriting roughly two thousand lines later. |

"Native Apple client now, portable architecture from day one, other clients later" is still the right decision.

### Where I would change or sharpen your assumptions

1. **One SQLite database per property, not one app-wide database.** A property record is the unit of export, restore, transfer, deletion, and future sync and sharing. Making it a directory (`record.sqlite` plus `blobs/`) makes each of those a whole-directory operation and removes `property_id` from every table. The cost is that cross-property search has to query several databases, which is acceptable for the one to three properties most people have. This is hard to reverse once real data exists, so confirm it before M3.

2. **`.askept` is an exchange archive, not the live document.** A document-based app that keeps a live SQLite package in iCloud Drive or Dropbox will eventually corrupt it, and document-based apps on iOS fit poorly with a "Now" tab and notifications. The app owns a library in Application Support; `.askept` files are produced by export and consumed by import.

3. **The portable format is logically independent of the database schema.** Your suspicion is right. The reasons are in section G; the two that settle it are that a raw SQLite file leaks deleted data from free pages (unacceptable for property transfer) and that it turns every internal migration into a format change.

4. **Portability is paid for with a spec and test vectors, not with a shared core.** Three artefacts make a second client cheap:
   - the `.askept` format specification with JSON Schemas;
   - language-neutral JSON test vectors for date arithmetic and maintenance schedules, which the Swift tests load directly;
   - a small standard-library-only Python validator for archives, run in CI against archives the Swift code produces.

   The validator matters most. A format with a single implementation is defined by that implementation's bugs.

5. **The timeline is a table of facts; next-due dates are computed, never stored.** This is neither event sourcing nor a derived audit log. Details are in sections D and E.

6. **Design two layouts in V1, not three.** iPhone and Mac get designed layouts. iPad uses the Mac's split-view layout and gets no bespoke work. Build iPhone and Mac together from the first UI milestone, because they are good at different things: the phone for photos, quick logging, and use while standing at the property; the Mac for bulk entry, manuals, invoices, historical backfilling, and large-screen browsing. Until sync exists they are two separate local libraries, not one multi-device product. Item 11 states the consequences.

7. **No weather in V1.** The frost use case is served in V1 by a seasonal rule ("Winterize outdoor water, 1 October to 15 November"), which is fully local and reliable. Forecast-driven alerts are V1.1 and are best-effort on a device; section I says exactly how reliable.

8. **No application-level database encryption and no app lock in V1. Encrypted exports use the age format rather than a format we invent.** Section H explains each. Encrypted export is the last V1 milestone and the designated cut line.

9. **No CRDT, change log, tombstones, or soft-delete columns in V1.** None of them is needed before a second replica exists, and all can be added by migration when sync is built. Section K lists what V1 does have to get right for sync.

10. **The code stays under the Unlicense; the choice is confirmed once, at the first public push.** You have said you intend to keep the Unlicense, and the plan proceeds on it. 0BSD is recorded as the one alternative worth knowing about, with the trade-off, in section M. The specification is published under CC0, and the name, logo, icon, and artwork stay outside the code licence. Nothing else in the plan depends on which of the two code licences is used.

### Decisions settled in review

These five were added or corrected when the plan was reviewed. Together with the ten above they are the fifteen decisions that get an architecture decision record in M0.

11. **No multi-device claim before sync.** In V1 each device has its own record library. Editing on the Mac does not change the iPhone, logging on one does not cancel reminders on the other, and `.askept` export and import is manual portability, not a substitute for sync. Before AsKept is presented publicly as a multi-device application, either end-to-end encrypted sync ships or the description names one platform as the home of the record and the other as a client that exchanges files with it by hand. Sync is not moved into V1 to resolve this. Section I has the detail.

12. **Calendar occurrences are resolved through an explicit early window, not by proximity.** Late work resolves the overdue occurrence, however late it is. Work counts toward the next occurrence only inside that occurrence's early window, which is a stated number of days in the schedule. Section E.

13. **Resolving a schedule and proving that work was done are separate.** "Done" and "skipped" both stop an occurrence from asking for attention. Only "done" is evidence about the physical property, and only "done" sets the date from which a completion-anchored schedule counts; a skip moves to the next scheduled date and never becomes that date. Section E.

14. **An older client never overwrites or exports a newer record with loss.** A record that contains anything the reading client does not understand is held read-only and re-exported exactly as received, until the client is updated. While it is held it can be read, but it produces no maintenance status, no "All clear", and no reminders, because advice computed from a partial reading is not trustworthy. Section G.

15. **Events keep one subject; grouped work is a reserved, additive concept.** A visit or invoice that covers several components will later be a job that groups events. It is documented in section C and deliberately not built in V1.

---

## B. Architecture

### Modules

One local Swift package, `Packages/AsKeptKit`, with four library targets, plus a thin app target. Package targets make the dependency direction a compile error rather than a convention.

| Module | Responsibility | May import |
| --- | --- | --- |
| `AsKeptCore` | Domain types, civil-date arithmetic, identifiers, validation, the maintenance engine, the notification planner, the in-memory `RecordSnapshot`. Pure functions and value types. | Foundation, Swift Crypto for content hashes |
| `AsKeptStore` | SQLite schema and migrations, record library (one directory per property), read queries, the write API, search index, blob store. | `AsKeptCore`, GRDB |
| `AsKeptArchive` | `.askept` reading and writing: manifest, `record.json` codec and version upgrades, ZIP container, verification, import hardening. Binary age encryption. | `AsKeptCore`, miniz, Swift Crypto |
| `AsKeptFixtures` | The demo property, built from Core types with fixed identifiers and dates. | `AsKeptCore` |
| `AsKept` (app target) | SwiftUI views, navigation, view models, file and photo pickers, Quick Look, notifications adapter, phrasing and localisation. | all of the above; never GRDB |

### Rules

- `AsKeptCore` never reads the wall clock, the device time zone, the device locale, or a random source directly. "Now", "today", and new identifiers arrive as parameters or through injected `Clock` and `IDGenerator` values. CI runs a script that fails on `Date()`, `Date.now`, `.current`, `UUID()`, `import GRDB`, or `import SwiftUI` in Core sources.
- `AsKeptCore` builds and its tests pass on Linux in CI. That is the cheapest available proof that the logic has no Apple dependency.
- `AsKeptArchive` does not depend on `AsKeptStore`. The store converts a database to and from a `RecordSnapshot`; the archive converts a `RecordSnapshot` to and from a file. Blobs cross that boundary through a small `BlobSource` / `BlobSink` protocol pair defined in Core.
- All database writes go through the write API of `AsKeptStore` (`RecordStore`). Views and view models never see SQL or GRDB types; the store returns Core types and exposes observation as `AsyncSequence`s of Core read models. A future change log for sync then has exactly one place to hook in.
- Multi-step domain operations ("add component", "retire component", "log maintenance") are single methods on `RecordStore`, each one transaction. Their validation rules are pure functions in Core.
- View models are `@Observable @MainActor` classes, one per screen, constructed with a `RecordStore`. No architecture framework.

### Portable versus platform-specific

| Portable (Core, spec, vectors) | Apple-specific (app target) |
| --- | --- |
| Entities, validation, identifiers | SwiftUI views and navigation |
| Civil-date and partial-date arithmetic | PhotosPicker, document picker, camera, drag and drop |
| Schedule semantics and status computation | `UNUserNotificationCenter` adapter |
| Notification planning (which sentence, on which date) | Quick Look preview, thumbnails |
| `.askept` format, hashing, verification | Share sheet, document-type registration |
| Now-view aggregation | Localisation and phrasing of statements |

`AsKeptStore` sits between the two: the SQL is portable, the Swift around it is not, and the internal schema is not a public contract. The public contract is the `.askept` format.

### Repository structure

```
askept/
├── README.md
├── LICENSE                      code licence: the Unlicense (section M, decision 1)
├── TRADEMARKS.md                name and logo policy
├── CONTRIBUTING.md              includes the contributor dedication statement
├── SECURITY.md                  how to report; what the app does and does not protect
├── .github/workflows/ci.yml
├── Scripts/check-core-purity.sh
├── Branding/                    NOT under the code licence
│   ├── LICENSE                  all rights reserved
│   ├── logo/                    official mark and lockups
│   └── icons/                   official app and document artwork
├── App/
│   ├── AsKept.xcodeproj         file-system-synchronised groups, so the project file stays small
│   ├── Config/                  Base.xcconfig, Local.xcconfig.example (bundle id, team, display name)
│   ├── AsKept/
│   │   ├── AsKeptApp.swift
│   │   ├── AppEnvironment.swift composition root
│   │   ├── Navigation/          routes; phone tab container; split-view container
│   │   ├── Features/            Now, Property, Components, Maintenance, Timeline,
│   │   │                        Documents, Search, Contacts, Backup, Settings
│   │   ├── Platform/            notifications, importers, Quick Look, thumbnails
│   │   ├── Design/              typography, phrasing of statements
│   │   ├── Localizable.xcstrings
│   │   └── AppIcon.icon, Assets.xcassets, BrandResources/   official app and document resources
│   ├── AsKeptTests/             view-model and phrasing tests
│   └── AsKeptUITests/           one smoke test per platform
├── Packages/AsKeptKit/
│   ├── Package.swift
│   ├── Sources/{AsKeptCore,AsKeptStore,AsKeptArchive,AsKeptFixtures}/
│   └── Tests/{AsKeptCoreTests,AsKeptStoreTests,AsKeptArchiveTests}/
├── spec/
│   ├── LICENSE                  CC0 1.0: specification text, schemas, test vectors, examples
│   ├── askept-format.md         As-Kept Record Specification (draft until 1.0 ships)
│   ├── maintenance-schedules.md normative schedule semantics
│   ├── schemas/                 manifest.schema.json, record.schema.json
│   ├── test-vectors/            civil-date/*.json, schedules/*.json
│   ├── examples/                demo-townhouse.askept, forward-compat/*.askept
│   └── tools/validate_askept.py standard library only; code, under the root licence
└── docs/
    ├── IMPLEMENTATION_PLAN.md   this document
    ├── schema/schema.sql        generated snapshot, checked by a drift test
    └── adr/                     one short record per numbered decision in section A
```

Licensing split, in three parts:

| What | Licence | Where it is stated |
| --- | --- | --- |
| AsKept source code, including `spec/tools/` | The Unlicense | Root `LICENSE` |
| The As-Kept Record Specification: text, JSON Schemas, test vectors, example archives | CC0 1.0 | `spec/LICENSE` |
| The AsKept name, logo, application icon, official artwork, and other brand assets | Not licensed; all rights reserved | `Branding/LICENSE` and `TRADEMARKS.md` |

The README describes all three terms. The app target includes the official Icon Composer icon at `App/AsKept/AppIcon.icon` and the registered document artwork in `Assets.xcassets` and `BrandResources/`. The master artwork and usage guidelines live under `Branding/`. Forks must follow the trademark policy for the name and the resource copies in the app target. [Brand guidelines](../Branding/guidelines.md) · [Trademark policy](../TRADEMARKS.md) Trademark protection comes from use and registration rather than from a file in the repository, so treat that file as a statement of policy and get legal advice before relying on it.

---

## C. Domain model

### Conventions

| Concern | Decision |
| --- | --- |
| Identifiers | UUIDv7, lowercase canonical text, generated on the device. Never reused, never auto-incremented. An identifier names one logical entity globally, not one entity within a record, and is never deliberately duplicated into an independent record: a copy kept beside its original is a clone in which every identifier is new (section G). The record's identifier, `record_id` in an archive, is the identifier of its `property`. |
| Instants (`created_at`, `updated_at`) | ISO 8601 UTC with milliseconds, fixed width: `2026-11-14T13:51:09.123Z`. Text order equals time order. |
| Civil dates | `YYYY-MM-DD`, proleptic Gregorian, no time zone. Things happen to a house on a calendar day. |
| Partial dates | `YYYY`, `YYYY-MM`, or `YYYY-MM-DD`, because backfilled history is often known only to the month or year. `2023` means an unknown day in 2023, not 1 January; `2023-05` means an unknown day in May. The domain type carries the precision explicitly (`year`, `month`, or `day`). It is stored as that text in one column; the precision is recoverable from the text, so there is no second column. The UI always shows the date as recorded. The two derived readings, timeline position (section D) and the conservative date used in maintenance arithmetic (section E), are separate and each is defined once. |
| "Today" | The current instant converted to the property's IANA time zone, not the device's. A house does not travel. |
| Calendar | Always Gregorian in storage and arithmetic, whatever the device calendar is. |
| Money | Integer minor units plus ISO 4217 code. |
| Vocabularies (`kind` fields) | Lowercase text. Known values are listed in the spec; unknown values are preserved and displayed as-is. No `CHECK` constraints on vocabularies. |
| Structural invariants | Enforced in SQL: foreign keys, `STRICT` tables, `CHECK` for exclusive subjects and paired columns. |
| Swift `Date` | Not used in domain types or serialisation. `Instant`, `CivilDate`, and `PartialDate` are our own types and encode as strings. |
| Provenance | Events and attachments carry `origin`: `manual`, `import`, or `extracted`. A value proposed by any future OCR or AI import is never saved until the user confirms it, and stays marked `extracted` afterwards. |

### Entities

```mermaid
erDiagram
    PROPERTY ||--o{ SPACE : contains
    PROPERTY ||--o{ SYSTEM : contains
    SPACE ||--o{ SPACE : parent
    SYSTEM ||--o{ SYSTEM : parent
    COMPONENT ||--o{ COMPONENT : parent
    COMPONENT }o--o{ SPACE : located_in
    COMPONENT }o--o{ SYSTEM : part_of
    COMPONENT ||--o{ COMPONENT_SPEC : has
    COMPONENT ||--o{ WARRANTY : has
    COMPONENT ||--o{ MAINTENANCE_RULE : subject
    COMPONENT ||--o{ EVENT : subject
    MAINTENANCE_RULE ||--o{ EVENT : resolved_by
    CONTACT ||--o{ EVENT : performed
    ATTACHMENT ||--o{ ATTACHMENT_LINK : linked
    EVENT ||--o{ ATTACHMENT_LINK : target
    COMPONENT ||--o{ ATTACHMENT_LINK : target
```

The diagram is conceptual. Nothing holds a foreign key to the property, because the database is the property. Rules and events can also have a system, a space, or the whole property as their subject; the diagram shows only the component case.

- **Property.** Exactly one row per database. Name, kind, free-text address, country, time zone, default currency, year built, notes. No coordinates in V1: nothing uses them yet, and the app should not hold data it has no use for.
- **Space** and **System.** Two independent hierarchies, each with an optional parent (floor and room; "Water" and "Outdoor water").
- **Component.** The physical thing. Name, kind (`equipment`, `fixture`, `finish`, `structure`, `other`), manufacturer, model, serial number, status (`active` or `retired`), optional parent component, optional `replaced_by`. A component belongs to any number of spaces and any number of systems through link tables, because a heat pump is both heating and hot water and a run of decking spans two terraces. This is the graph you asked for, without making everything a generic node.
- **Component spec.** Ordered label and value rows for technical metadata ("Filter class: F7", "Finish: Osmo 007"). Rows rather than a JSON blob so they are searchable and individually mergeable later.
- **Contact.** Contractor, supplier, or installer.
- **Maintenance rule.** What should happen and on what schedule, for one subject. Section E.
- **Event.** Something that happened to the property. Section D.
- **Warranty.** Belongs to a component: provider, start, end, terms.
- **Attachment** and **attachment link.** A document or photo, and its relationships. Section F.

Concepts from your list that deliberately have no table in V1:

| Concept | V1 representation | Later |
| --- | --- | --- |
| Material / Finish | A component of kind `finish` with specs | A dedicated table only if real use shows the need |
| Observation | An event of kind `observation` | An open/resolved state, shown in Now |
| Cost | Amount and currency on the event | Line items; a total on the job that groups the events (below) |
| Grouped work: one visit or invoice covering several components | One event per component, sharing the invoice attachment | A `job` that groups events (below) |
| Current state such as "winterized" | Derived from evidence only: the rule's current occurrence was resolved by an event with outcome `done` (section E). A skipped occurrence never produces it. | Explicit state values set by events |
| Automation rule, sensor, meter | Absent | New tables plus new schedule types (section E) |
| Transfer metadata | Absent | Manifest fields plus per-row privacy flags (section G) |

### Subjects

Events and rules name their subject with three nullable foreign keys (`component_id`, `system_id`, `space_id`) and a `CHECK` that at most one is set; none set means the whole property. In Swift this is `enum SubjectRef { case property, component(ID), system(ID), space(ID) }`, and in the archive it is `{"type": "component", "id": "…"}`. This keeps real foreign keys. The alternative, a single `item` table with typed edges, is more uniform but is the "everything is a generic node" model you ruled out, and it gives spaces a serial-number column.

An event has exactly one subject. Work that touches three components is three events that can share one invoice attachment. This keeps the timeline and per-component history simple. What it cannot express in V1, that those three events were one piece of work with one cost, is reserved for the concept below.

### Grouped work (reserved, not in V1)

One contractor visit or one invoice often covers several components. Example: an HVAC service visit on 14 May 2028 by one contractor, invoiced at €340 in total, during which the HRV was serviced, two air-conditioning units were cleaned, and a filter was replaced. Per-component history wants four events. The record also needs to say that they were one piece of work with one cost, without copying €340 four times or splitting it by guesswork.

The reserved concept is a **job** (working name; "service visit" and "work order" are narrower than what it has to cover, which includes a do-it-yourself weekend and a renovation). A job groups events. It does not give an event a second subject.

| Aspect | Design |
| --- | --- |
| Relationship | One job has many events. An event belongs to at most one job, through a nullable `event.job_id` with `ON DELETE SET NULL`. Deleting a job ungroups its events and never deletes history. |
| On the job | Title ("HVAC service visit"), date, contractor, total cost and currency, shared notes, and the invoice and other shared documents. |
| On each event | Subject, kind, title, its own date, `rule_id`, notes and photos about that component. A member event has no cost unless the invoice itemises it, and an itemised amount is a share of the job's total, not an addition to it. |
| Documents | A `job_attachment` link table. `attachment_link` and its `CHECK` are left alone, so no table is rebuilt. |
| Maintenance | Unchanged. Each member event resolves its own rule exactly as in V1. |
| Timeline | A job is shown once with its member events beneath it. A component's history shows its own event and names the job. |
| Totals | The sum of job totals plus the costs of events that belong to no job. |
| Format | A `jobs` collection and an optional `job_id` on events, added in a minor format version. A client that predates it holds such a record read-only (section G) and cannot damage the grouping. |

Why it is not in the V1 schema, not even as a nullable `job_id`: a column with no table to reference and no screen to set it stays empty, and the later change is purely additive in any case: `CREATE TABLE job`, `CREATE TABLE job_attachment`, and `ALTER TABLE event ADD COLUMN job_id`. Nothing in V1 has to change shape for it. Event identifiers are stable, one attachment can already be linked to several events, and no V1 query assumes that event costs add up to the cost of the property.

Until jobs exist, the V1 practice for a shared invoice is one event per component, the invoice linked to each, and the whole amount on one of them with a note. Do not split the amount by estimate. Grouping those events into a job later then loses nothing, because the job's total is the one amount that was actually recorded.

### Preliminary schema (version 1)

```sql
-- Per connection:  PRAGMA foreign_keys = ON;
-- Per database:    PRAGMA application_id = 0x41734B70;   -- "AsKp", identifies the file type
--                  PRAGMA user_version   = 1;            -- schema version, readable without GRDB
--                  journal_mode = WAL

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

CREATE TABLE system (            -- same shape as space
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
  title        TEXT NOT NULL,                      -- "Replace filters"
  event_kind   TEXT NOT NULL DEFAULT 'serviced',   -- work kind given to events logged as done (section E)
  schedule     TEXT NOT NULL,                      -- JSON document, section E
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
  title         TEXT NOT NULL,                     -- self-contained: "HRV filters replaced"
  occurred_on   TEXT NOT NULL,                     -- partial civil date: YYYY, YYYY-MM, or YYYY-MM-DD
  component_id  TEXT REFERENCES component(id) ON DELETE RESTRICT,
  system_id     TEXT REFERENCES system(id)    ON DELETE RESTRICT,
  space_id      TEXT REFERENCES space(id)     ON DELETE RESTRICT,
  rule_id       TEXT REFERENCES maintenance_rule(id) ON DELETE SET NULL,  -- set: this event resolves an occurrence
  contact_id    TEXT REFERENCES contact(id)   ON DELETE RESTRICT,
  cost_minor    INTEGER,
  cost_currency TEXT,
  notes         TEXT,
  origin        TEXT NOT NULL DEFAULT 'manual',    -- manual | import | extracted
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
  sha256        TEXT NOT NULL,                     -- 64 lowercase hex; names the blob
  byte_size     INTEGER NOT NULL,
  media_type    TEXT NOT NULL,                     -- IANA media type
  filename      TEXT NOT NULL,                     -- display and export only; never a storage path
  title         TEXT,
  kind          TEXT NOT NULL DEFAULT 'other',     -- photo | manual | invoice | warranty | specification | ...
  document_date TEXT,                              -- partial civil date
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

-- Plus: an index on every foreign-key column, on event(occurred_on), on attachment(sha256),
-- and one partial unique index per link target, for example
--   CREATE UNIQUE INDEX attachment_link_component
--     ON attachment_link(attachment_id, component_id) WHERE component_id IS NOT NULL;
```

An attachment with no links belongs to the property as a whole.

### Deletion behaviour

The database refuses to drop history silently. Ordinary lifecycle is "retire", which keeps everything.

| Deleting | Effect |
| --- | --- |
| Component, system, or space that has events | Blocked by `RESTRICT`. The store offers "Delete including N history entries", which removes the events explicitly in the same transaction after the UI has shown the counts. The primary button is always "Retire" for components. |
| Component | Its rules, warranties, specs, and links cascade. |
| Space or system with children | Blocked until the children are moved. |
| Maintenance rule | Events keep their data; `rule_id` becomes null. Each event's own `title` keeps the history readable. |
| Contact referenced by an event | Blocked. Unreferenced contacts delete freely. References from rules and warranties are cleared. |
| Event | Its attachment links cascade; the attachments remain. |
| Attachment link | Only the link. An attachment whose last link is removed becomes property-level; it is never deleted implicitly. |
| Attachment | Row and links are removed. The blob file is left for garbage collection (section F). |

### Versioning concerns

- Schema version lives in GRDB's migration table and is mirrored to `PRAGMA user_version` so that other tools can read it. Version 5 adds a local logical modification time to `record_revision`. A successful content edit commits the clock instant and a new revision in the same transaction. Reopening, checkpoints, index rebuilds and content-preserving migrations leave the logical modification time alone.
- Migrations are append-only, written as SQL strings, and never edited after release.
- The app takes a copy of the database (`VACUUM INTO`) before applying any migration and keeps the last few copies.
- GRDB's `eraseDatabaseOnSchemaChange` is never enabled, in any build configuration.
- A database whose schema version is newer than the app knows is never migrated, written to, or repaired. The app leaves it untouched and says that the record needs a newer version of AsKept. This happens after restoring a device backup into an older app, and it is the database-side counterpart of the archive rule in section G.
- From the day you enter real data (end of M4), every schema change ships as a migration, including during development.

---

## D. Event and history architecture

### The three options

| Option | What it means | Assessment |
| --- | --- | --- |
| Event sourcing | State is rebuilt by replaying an immutable event log | Rejected. Every schema change becomes an event-versioning problem for thirty years, users need to correct typos in old entries, and the replay machinery buys nothing for a single-user record. |
| Derived timeline | No event table; history is inferred from row changes or an audit log | Rejected. "The user renamed a field" and "the terrace was oiled" are different kinds of fact. An installation needs its own invoice, cost, and contractor, which a derived row cannot carry. |
| Dedicated event table next to ordinary state tables | Events are first-class rows; entities hold current state | Chosen. |

### How it works

1. **An event is a statement about the physical property**, entered by a person (or later proposed by an importer and confirmed by a person). It is not a record of database activity.

2. **One rule divides events from state:** anything of the form "when did it happen" lives on an event; anything of the form "what is true now" lives on the entity.
   - A component has no `installed_on` column. Its install date is the date of its `installed` event, which can also carry the installer, the cost, and the invoice. The store allows at most one `installed` event per component.
   - A component does have a `status` column, because "retired" is a present-tense fact.
   - The store methods that change both do so in one transaction. `addComponent` writes the component and an optional `installed` event. `retireComponent` changes the status, pauses its active rules, and writes a `removed` event. `replaceComponent` retires the old component, pauses its rules, and creates and links the replacement through `replaced_by_id`. Carried rules have independent identities and start with no work evidence.

3. **Events are editable.** People add the invoice a week later and fix wrong dates. `created_at` and `updated_at` show that an edit happened; V1 keeps no edit trail.

4. **Derived values are computed on read.** "Last serviced", "next due", and "winterized this season" are pure functions of the rules and events. Nothing is cached in the database, so editing or deleting a past event can never leave a stale due date behind. At the scale of a house (tens of rules, thousands of events) this is cheap. They do not all read the same events: "next due" uses every event that resolves an occurrence, while "last serviced" and any statement about the state of the property use only events that are evidence of work. Section E defines both.

5. **Known event kinds in V1:** `installed`, `replaced`, `removed`, `serviced`, `repaired`, `inspected`, `modified`, `refinished`, `warranty_claim`, `observation`, `skipped`, `other`. The list is open; unknown kinds are kept and shown by their title.

   `skipped` is the one kind that records something that did not happen: the owner decided not to carry out a scheduled occurrence. It belongs in the timeline because that decision is part of the property's history, and it is shown there as a skip. It is never evidence that work was done.

6. **Things that are not events:**
   - Adding a document. Attachments have their own dates and can be shown in the timeline through a filter later, without writing rows that say "document added".
   - A warranty expiring, or maintenance falling due. These are future facts computed for the Now view.
   - Edits to the record itself.

7. **Timeline query:** `ORDER BY occurred_on DESC, created_at DESC, id DESC`, grouped by year in the UI, filterable by kind and by subject. How entries of different date precision are placed and labelled is defined next.

### Partial dates in the timeline

A partial date states what is known. Two readings are derived from it, for two different purposes, and neither replaces the recorded value:

| Reading | Used for | Definition |
| --- | --- | --- |
| Timeline position | Where an entry is listed | The sort key `(year, month or 0, day or 0)`, then `created_at`, then `id`. |
| Computational date | Maintenance arithmetic only | The earliest day of the period, `PartialDate.earliest`. Section E. |

The timeline rules:

- **Labels show the recorded precision and nothing more:** "17 May 2023", "May 2023", "2023". No screen, notification, or export shows a day or a month that was not entered. Statements of elapsed time follow the same rule: "22 months ago" needs at least a month; from a year-only date the statement is "last recorded in 2023".
- **Position follows the sort key.** In a year section, newest first, entries with a month come first. Year-only entries form the last group of the section, under a sub-heading saying that the date within the year was not recorded. A month-only entry is listed with that month's entries, after the dated ones.
- **Position is a listing convention, not a claim.** A year-only entry has to be listed somewhere among the entries of its year. Its label and sub-heading carry the uncertainty; its place in the list says nothing about January.
- **The order is total and deterministic.** Two entries with the same partial date are ordered by `created_at`, then by `id`, so the list never reshuffles.
- **No extra column.** The sort key is the byte order of the stored text, which is why the SQL above implements it directly. That equality is asserted by the test vectors, not assumed.

A list shown oldest first is the exact reverse.

### Why history survives migrations

- Each event carries its own human-readable `title` and does not depend on a rule or on a vocabulary staying fixed.
- `kind` is open text, so no migration ever has to rewrite old rows to fit a changed enumeration.
- Foreign keys from events to their subjects are `RESTRICT`.
- A fixture database for every released schema version is kept in the test suite forever, and a test asserts that the events in it are identical, field for field, after migrating to the current schema.

---

## E. Maintenance engine

### Shape

The engine is one pure function in `AsKeptCore`:

```swift
ScheduleEngine.status(
    schedule: Schedule,
    leadDays: Int,
    resolutions: [Resolution],   // (date, outcome: .done | .skipped | .unrecognised), from events linked to the rule
    today: CivilDate
) -> RuleStatus                  // phase, pending occurrence, last resolved occurrence and its outcome, last done date
```

It has no clock, no database, and no time zone. The caller supplies `today`, computed from the property's time zone at the edge of the system. The result depends only on the schedule, the lead, the set of resolutions, and `today`. The order in which resolutions were entered does not matter, so history backfilled years later gives the same answer as history logged at the time.

### Terms

| Term | Meaning |
| --- | --- |
| Occurrence | One scheduled instance of a rule, described by two dates, `opens` and `closes`. |
| Resolution | An event linked to the rule. It resolves one occurrence, which then no longer asks for attention. It has a date and an outcome. |
| Outcome | `done`: the work was carried out. `skipped`: the owner chose not to carry it out. `unrecognised`: the event's kind is unknown to this client, so it cannot say which. |
| Evidence | A resolution with outcome `done`. Only evidence supports a statement about the physical property. |
| Pending occurrence | The first occurrence after the last resolved one. A rule has at most one. |
| Anchor | For a completion-anchored schedule only: the date of the latest resolution with outcome `done`. Its occurrences are counted from it. Nothing but a `done` moves it. |

The phase follows from the pending occurrence:

| Phase | Condition |
| --- | --- |
| `upcoming` | `today < opens − lead` |
| `dueSoon` | `opens − lead ≤ today < opens` |
| `due` | `opens ≤ today ≤ closes` |
| `overdue` | `today > closes` |
| `notScheduled` | No date can be computed yet ("No record yet") |
| `unsupported` | The schedule type is unknown to this version, or the schedule fails validation |

`lead` is `leadDays` for a completion-anchored schedule and `min(leadDays, early_days)` for the other two forms. The reason is given under "Resolving occurrences".

A rule that has been ignored for three years shows one overdue occurrence, not three. That is the mechanism behind "not a guilt-inducing to-do list".

### V1 schedules

The `schedule` column holds a small JSON document. Three forms exist in V1.

```json
{"type": "interval", "every": {"count": 24, "unit": "month"}, "anchor": "completion", "start": "2027-03-01"}
{"type": "interval", "every": {"count": 12, "unit": "month"}, "anchor": "calendar",   "start": "2026-01-15", "early_days": 36}
{"type": "seasonal", "window": {"from": "10-01", "to": "11-15"}, "start": "2026-09-01", "early_days": 36}
```

| Form | Covers | Occurrences |
| --- | --- | --- |
| Interval, completion-anchored | "24 months after the last service" | A grid counted from the anchor, the latest `done`: anchor + interval, anchor + 2 × interval, and so on. Work done late moves the anchor, and every later date with it. A skip moves along the grid and never moves the anchor. |
| Interval, calendar-anchored | "Every 15 January" on a fixed grid | Grid dates `start + k × interval`, each computed from `start` so that month-end clamping never drifts. Work never moves the grid. |
| Seasonal | "Every autumn" | One window per year between two month-days; the window may wrap the year end. The first occurrence is the first window that closes on or after `start`. |

Units are `day`, `week`, `month`, and `year`. Adding months clamps to the last day of the target month. Named seasons are UI presets that write explicit month-days, because "autumn" is not the same dates in Riga and Sydney.

### Resolving occurrences

Resolutions are read from history on every evaluation; nothing about them is stored on the rule or on the event. Each one is used at its computational date (for a partial date, the earliest day of the period; see "Partial dates" below).

**Completion-anchored interval.** Two things are kept apart: when the work was last actually done, and which occurrences no longer ask for attention. Only the first decides where the dates fall. The rule:

> 1. The **anchor** is the date of the latest resolution with outcome `done`. With no `done`, there is no anchor.
> 2. The **grid** is `anchor + k × interval` for k = 1, 2, 3, …, each date computed from the anchor so that month-end clamping never drifts. With no anchor, the grid is `start + (k − 1) × interval`, so its first date is `start`. With neither an anchor nor a `start`, the rule is `notScheduled`, and no resolution changes that.
> 3. Resolutions of any other outcome that are dated after the anchor (all of them, if there is no anchor) are taken in date order, starting with the first grid date pending. Each one resolves a single grid date: the latest grid date on or before its own date, or the pending grid date if that is later. The grid date after the resolved one then becomes pending.
> 4. A resolution of any other outcome dated on or before the anchor is ignored. The completion that followed it superseded it.
> 5. The pending occurrence is the grid date left pending after step 3, with `opens = closes`.

Resolutions that share a computational date are taken in outcome order `skipped`, then `unrecognised`, and then by timeline key. The pending date does not depend on that order. The order fixes which outcome is recorded on each resolved grid date, so the result is a function of the set of resolutions.

`skipped` and `unrecognised` are the "other outcomes"; neither is evidence, so neither can be an anchor.

What follows from the rule:

- **Done resets the anchor to the actual date.** Due 15 January 2027, done 1 July 2027, twelve-month interval: next due 1 July 2028.
- **A skip never moves the anchor.** Due 15 January 2027, skipped on 1 July 2027: next due 15 January 2028, one interval after the skipped occurrence's scheduled date, not after the day Skip was pressed. A skip cannot stretch the real interval by being entered late.
- **Consecutive skips walk along the same grid.** If 15 January 2028 is skipped too, the next is 15 January 2029. Every one of those dates is still counted from the last real completion.
- **The next `done` re-anchors, whatever was skipped before it.** The skips before it are then ignored under step 4.
- **A skip entered before the due date**, while the item is due soon, resolves that occurrence. That is the "pending grid date if that is later" clause.
- **One skip after long neglect is enough.** It resolves the occurrence current on its date and passes over the older ones, exactly as the calendar-anchored rule below does. The rule never asks for one skip per missed year.
- **A skip before any completion** is possible only when the rule has a `start`, because only then is there an occurrence to skip. `lastDone` stays empty.
- **`lastDone` is the anchor**, at its recorded precision. No skip ever changes it.

Worked example: "replace the filter twelve months after the last replacement", last done on 15 January 2026. The grid is 15 January 2027, 2028, 2029, and so on.

| Case | Resolutions after 15 Jan 2026 | Occurrences skipped | Pending afterwards | `lastDone` |
| --- | --- | --- | --- | --- |
| Nothing since | none | none | 15 Jan 2027 | 15 Jan 2026 |
| Done late | done 1 Jul 2027 | none | 1 Jul 2028 | 1 Jul 2027 |
| Skip late | skipped 1 Jul 2027 | 15 Jan 2027 | 15 Jan 2028 | 15 Jan 2026 |
| Two consecutive skips | skipped 1 Jul 2027 and 1 Feb 2028 | 15 Jan 2027, 15 Jan 2028 | 15 Jan 2029 | 15 Jan 2026 |
| Done after several skips | the two skips, then done 10 Mar 2029 | none count any longer | 10 Mar 2030 | 10 Mar 2029 |
| Skip while due soon | skipped 5 Jan 2027 | 15 Jan 2027 | 15 Jan 2028 | 15 Jan 2026 |
| Two skips on the same day | skipped 1 Jul 2027, twice | 15 Jan 2027, 15 Jan 2028 | 15 Jan 2029 | 15 Jan 2026 |
| One skip after long neglect | skipped 1 Jul 2029 | 15 Jan 2029; 2027 and 2028 are passed over | 15 Jan 2030 | 15 Jan 2026 |
| Skip dated on or before the last done | skipped 10 Jan 2026 or 15 Jan 2026 | none; ignored | 15 Jan 2027 | 15 Jan 2026 |
| Year-only skip | skipped `2027`, used as 1 Jan 2027 | 15 Jan 2027 | 15 Jan 2028 | 15 Jan 2026 |
| Month-only skip | skipped `2027-07`, used as 1 Jul 2027 | 15 Jan 2027 | 15 Jan 2028 | 15 Jan 2026 |
| Year-only skip in the anchor's year | skipped `2026`, used as 1 Jan 2026 | none; not after the anchor | 15 Jan 2027 | 15 Jan 2026 |
| Unknown kind from a newer client | unrecognised 1 Jul 2027 | 15 Jan 2027 | 15 Jan 2028 | 15 Jan 2026 |
| Skips entered out of order | the two skips above, backfilled in reverse | 15 Jan 2027, 15 Jan 2028 | 15 Jan 2029 | 15 Jan 2026 |
| A completion backfilled before an existing skip | skipped 1 Jul 2027, then done 1 Mar 2027 entered later | 1 Mar 2028 | 1 Mar 2029 | 1 Mar 2027 |

And with no completion at all, for a rule with `start` 1 March 2027 and a 24-month interval:

| Case | Resolutions | Pending afterwards | `lastDone` |
| --- | --- | --- | --- |
| Nothing yet | none | 1 Mar 2027 | none |
| Skip before the first completion | skipped 10 Mar 2027 | 1 Mar 2029 | none |
| Then done | skipped 10 Mar 2027, done 5 May 2029 | 5 May 2031 | 5 May 2029 |
| No `start` either | skipped 10 Mar 2027 | `notScheduled` | none |

The last row of the first table is the one consequence worth knowing about. A skip dated after the latest completion always applies to that completion's grid, so backfilling a completion in front of an existing skip makes the skip count against the new grid. It is deterministic and it is visible: the Log Maintenance screen shows the resulting next date before saving, and deleting the stale skip corrects it. Storing on each skip which occurrence it meant would avoid it, at the cost rejected in the table of alternatives below.

**Calendar-anchored interval and seasonal.** The occurrences are fixed, so the only question is which occurrence a resolution resolves. The rule:

> Each occurrence accepts resolutions from `opens − early_days` until the day before the next occurrence starts accepting. A resolution resolves the occurrence whose acceptance period contains its date. A resolution dated before the first acceptance period resolves nothing.

The acceptance periods are consecutive and do not overlap, so every date belongs to exactly one occurrence and there are no ties to break. The pending occurrence is the one after the latest resolved occurrence, or the first occurrence if none is resolved. An occurrence that receives several resolutions has outcome `done` if any of them is `done`; failing that, `skipped` if any is `skipped`.

What follows from the rule:

- Late work resolves the overdue occurrence, however late it is, until the next occurrence's early window opens.
- Work inside the early window resolves the upcoming occurrence.
- Extra work in the middle of a cycle falls in an occurrence that is already resolved and changes nothing. The next grid date stands.
- Work done on or after an occurrence's date and before the next early window can never resolve the following occurrence. Late work cannot skip a cycle.
- A neglected rule shows one overdue occurrence: the one after the last resolved, or the first if none ever was. When the work is finally done it resolves the occurrence whose acceptance period contains that date, and the rule is up to date again.

Worked example: an annual service on 15 January (`start` 2026-01-15, `early_days` 36). Each early window opens on 10 December.

| Case | Resolutions | Occurrence resolved | Pending afterwards |
| --- | --- | --- | --- |
| On time | done 15 Jan 2027 | 2027 | 15 Jan 2028 |
| Late | done 2 Mar 2027 | 2027 | 15 Jan 2028 |
| Very late | done 1 Oct 2027 | 2027 | 15 Jan 2028 |
| Last day before the early window | done 9 Dec 2027 | 2027 | 15 Jan 2028 |
| First day of the early window | done 10 Dec 2027 | 2028 | 15 Jan 2029 |
| Slightly early | done 3 Jan 2028 | 2028 | 15 Jan 2029 |
| Extra service mid-cycle | done 15 Jan 2027 and 1 Jul 2027 | 2027, twice | 15 Jan 2028 |
| Never resolved, today 1 Jun 2029 | none | none | 15 Jan 2026, overdue, shown once |
| Long neglect, then done | done 1 Jun 2029 | 2029 | 15 Jan 2030 |
| Before the first occurrence | done June 2025 | none | 15 Jan 2026 |
| Skipped | skipped 1 Feb 2027 | 2027, outcome `skipped` | 15 Jan 2028; last done: none |
| Skipped, then done after all | skipped 1 Feb 2027, done 10 Mar 2027 | 2027, outcome `done` | 15 Jan 2028 |
| Year-only date | done `2027`, used as 1 Jan 2027 | 2027 | 15 Jan 2028 |
| Month-only date | done `2027-12`, used as 1 Dec 2027 | 2027 | 15 Jan 2028 |

The seasonal form behaves the same way. For the winterizing window above, work on 5 December 2026 resolves 2026. Work on 25 August 2027 still belongs to 2026 and leaves 2027 pending. Work on 26 August 2027, the first day of the early window, resolves 2027.

**The early window, `early_days`.**

- It is part of the schedule, required for calendar-anchored and seasonal schedules and absent from completion-anchored ones. There is no implied default in the format, so two clients cannot disagree about a record.
- It is a whole number of days, zero or more, and smaller than the shortest possible gap between one occurrence and the next: `count`, `7 × count`, `28 × count`, or `365 × count` days for an interval, by unit; for a seasonal schedule, the days from `to` to the next `from` in a year without 29 February (320 in the example). A schedule that breaks this is treated like an unknown type: kept as written, shown as unsupported, never evaluated.
- The rule editor proposes one tenth of the cycle in days, rounded down, and shows it as an editable value ("Counts if done up to 36 days early"). The cycle is the interval, or one year for a seasonal schedule, counting a week as 7 days, a month as 30, and a year as 365. That gives 36 days for a yearly rule of either form, 18 for six-monthly, 9 for quarterly, 3 for monthly, and 0 for weekly. The preset is a convenience of the editor and not part of the format; only the stored value has meaning.
- Why a tenth and not a fixed number such as 30: the window has to scale with the cycle, since thirty days is the whole of a monthly cycle and almost nothing in a five-yearly one. It also has to stay well under half the cycle, because at half it becomes the nearest-occurrence rule, in which work done on 1 October for a 15 January service would count toward the following January. A tenth is close to a convention people already know: an annual vehicle inspection in the UK may be done up to a month early and keep its date.
- The preset is deliberately on the tight side. A window that is too tight leaves an item visibly due, which the user sees and can fix by widening the window or skipping. A window that is too wide silently moves the next date a full cycle out.
- `lead` is capped at `early_days` for these two forms. Without the cap, Now could show an item as due soon while logging it would not yet count toward that occurrence. With it, anything shown as due soon can be resolved by logging it. The rule editor limits the lead picker to match.
- The Log Maintenance screen shows the next date that will result before the user saves, computed by the same function. A surprising result is visible while it can still be corrected.

Alternatives considered and rejected:

| Alternative | Why not |
| --- | --- |
| Nearest occurrence | Flips at half a cycle. Very late work silently becomes very early work and a cycle is skipped. |
| Storing on each event which occurrence it resolves | The stored dates dangle as soon as the schedule is edited, and every client has to write them correctly. Deriving them keeps the engine stateless. |
| Using `lead_days` as the window | A reminder preference would then decide what history means, and changing it would reinterpret past events. |

### Schedule resolution versus evidence

A linked event answers two different questions, and they are answered from different sets of events:

| Question | Name | Which resolutions count |
| --- | --- | --- |
| Does this occurrence still need attention? | Schedule resolution | Every outcome |
| Was the work actually carried out? | Evidence | `done` only |

How an event becomes a resolution:

- An event resolves an occurrence if and only if it is linked to the rule through `rule_id`.
- Its outcome is `done` if its kind is a work kind: `serviced`, `inspected`, `replaced`, `repaired`, `refinished`, `modified`, or `other`.
- Its outcome is `skipped` if its kind is `skipped`.
- Its outcome is `unrecognised` if this client does not know its kind, which can only happen with a record written by a newer client. It resolves the occurrence and is not evidence. The older client then neither nags about something another client considers resolved nor claims work it cannot identify, and it shows the event by its own title instead of calling it done or skipped.
- The store links only work kinds and `skipped` to a rule, and a rule's `event_kind` must be a work kind.

What each one feeds:

| Derived value | Reads |
| --- | --- |
| Phase, pending occurrence, the Now view, reminders | Every resolution |
| `lastDone`, "Last serviced 18 June 2026", "Terrace treatment was last recorded 22 months ago" | Evidence |
| The anchor of a completion-anchored schedule, and so the dates of all its later occurrences | Evidence |
| A statement about the property, such as "Outdoor water is winterized for this season" | Evidence: true only if the occurrence whose acceptance period contains today was resolved with outcome `done` |

Skipping "Winterize outdoor water" therefore removes the item from Now and produces no reminder for that season, and that is all it does. The rule reads "Skipped 1 November 2026", `lastDone` still shows the last time the work was actually done, and nothing in the app states or implies that the line is winterized. Marking it done is the only action that does.

`RuleStatus` carries the two separately: `lastResolved` (the occurrence and its outcome) for display, and `lastDone` for evidence. For a completion-anchored schedule, `lastResolved` is the last grid date resolved after the anchor, with its outcome (`skipped` or `unrecognised`), if there is one, and otherwise the anchoring completion itself. No state machine is added, and nothing about a schedule is stored between evaluations. If explicit component state is introduced later (section C), it is set by events with outcome `done` and by nothing else.

### Partial dates

A resolution known only to the month or year is used at the first day of that period, whatever its outcome.

- A partial-date `done` on a completion-anchored schedule anchors at that first day, so the next date comes sooner.
- A partial-date skip on a completion-anchored schedule resolves the same grid date as a precise one would, or an earlier one. If its first day is on or before the anchor, it is ignored.
- On the other two forms, a partial-date resolution lands in the same acceptance period or an earlier one.

All three err toward reminding sooner, never later. This is arithmetic only: `lastDone` keeps the recorded precision and is displayed as recorded (section D).

### Logging maintenance

`RecordStore.logMaintenance(ruleID:draft:)` writes one event with `rule_id` set, `kind` taken from the rule, and the subject copied from the rule. That is the whole operation: the permanent history entry is the event, and the state update and recalculation happen on the next read, because both are derived.

`RecordStore.skipOccurrence(ruleID:on:note:)` writes one event of kind `skipped` with the same link and subject. Its date is the day Skip is pressed, or a past date when history is being backfilled. Without it, a missed annual service would stay overdue forever. It is shown in the timeline as a skip. Which occurrence it resolves is derived by the rules above on every evaluation and is not stored on the event. The Skip confirmation shows the next date that will result, as the Log Maintenance screen does.

### Later extensions, and why V1 does not block them

Two different ideas are bundled in your list, and they should stay separate:

- **Schedules** say when work is due. They are deterministic and depend only on dates and history. New schedule types are added as new `type` values: `usage` (needs `meter` and `meter_reading` tables) and `condition` (needs a sensor reference and stored samples).
- **Signals** are external and unreliable: forecasts, humidity, temperatures. They do not change when work is due; they produce advice ("good window this weekend") or alerts ("frost within 48 hours and the line is not winterized"). Later the engine gains a `signals` parameter and rules gain an optional `conditions` document evaluated against it.

Your compound terrace example is a seasonal or interval schedule plus a condition on a precipitation signal. It needs no change to how V1 schedules are stored.

Conditions about the state of the property read evidence, not schedule resolution. In the frost alert, "not winterized" means that the current occurrence has no resolution with outcome `done`. A season that was skipped is therefore still not winterized, and a frost alert, a sensor rule, or an inspection finding can never mistake a skip for the work. Whether an explicit skip should also mute that alert is a product decision for the weather release; the record keeps both facts, so either answer is available.

What V1 does to keep this open:

- The schedule is a typed JSON document, not a set of columns, so new types need no migration.
- An unknown `type` decodes to `.unsupported(rawJSON)`, is displayed as "This rule uses a schedule this version does not understand", and is never edited or dropped. A record synced or restored from a newer client stays intact.
- The semantics live in `spec/maintenance-schedules.md` with test vectors, so a later client computes the same dates. The normative content of that file is the "Terms", "Resolving occurrences", "Schedule resolution versus evidence", and "Partial dates" subsections above; M2 transcribes them and turns every row of the worked examples, for both the completion-anchored and the calendar-anchored rule, into a vector.

---

## F. Attachment architecture

### Decision

Files live on the filesystem in a content-addressed store inside the property's record directory. The database holds metadata and relationships only.

```
Application Support/AsKept/
├── Records/<property-id>/
│   ├── record.sqlite            (+ -wal, -shm)
│   ├── blobs/sha256/ab/abcdef…  file name is the full SHA-256; two-character fan-out
│   ├── backups/                 pre-migration database copies
│   └── held/                    present only while a record from a newer format is held read-only (section G)
└── staging/                     in-flight imports; cleared at launch
Caches/AsKept/thumbnails/        derived, never exported, safe to delete
```

Why not inside SQLite: manuals and photos are megabytes each. They would bloat the database and every backup of it, make incremental sync of files impossible, and have to be extracted again for every export and preview.

Why content-addressed:

- The same manual attached to two components, or imported twice, is stored once.
- A blob is verifiable at any time by rehashing it.
- The archive and any future sync provider can store blobs by the same name without knowing anything about the record.
- No user-supplied file name ever becomes a path, which removes a class of bugs with Unicode, separators, and collisions.

Three levels keep relationships explicit: a **blob** is bytes; an **attachment** is a logical document (title, kind, original file name, date) pointing at a blob; an **attachment link** ties a document to a component, system, space, or event. One invoice can be linked to three components.

### Lifecycle rules

1. **Ingest.** Copy the source into `staging/` on the same volume while hashing, move it atomically into `blobs/` if no file of that name exists, then insert the `attachment` row in a transaction. A crash between the steps leaves an unreferenced blob, never a row pointing at nothing.
2. **The record owns its bytes.** Files from the document picker or Photos are always copied in. The database never stores bookmarks, external paths, or Photos library identifiers.
3. **Originals are preserved byte for byte.** No re-encoding, including HEIC. Image metadata is kept; stripping location data is a transfer-time option later.
4. **Deleting never touches files.** Removing an attachment or a link changes rows only.
5. **Garbage collection is a separate, conservative sweep:** a blob is removed only if no attachment references its hash and it is older than a grace period (30 days). It runs on demand from Settings and occasionally at launch. It never runs on a held record, which is not modified in any way.
6. **Verification.** "Verify record" in Settings rehashes every blob, runs `PRAGMA integrity_check` and `foreign_key_check`, and reports missing or damaged files by attachment title.

---

## G. The `.askept` format

### Live database or logical format?

| | Copy of the live SQLite file | Logical format |
| --- | --- | --- |
| Effort to write | Trivial | Moderate |
| Coupling | The format is the internal schema, including the search index and GRDB's bookkeeping | Independent; the internal schema can change freely |
| Third-party readers | Must track every internal migration | Read a documented JSON document |
| Sanitised transfer | Deleted rows remain recoverable from free pages; filtering means rewriting the file anyway | Export is a filter over a serialisation |
| Importing untrusted files | Opening a hostile SQLite file is a known attack surface | Parsing JSON and verifying hashes |
| Web client | Needs SQLite compiled to WebAssembly | ZIP, JSON, and SHA-256 are available everywhere |

The logical format is the right choice. Raw database copies remain useful for one thing only: local pre-migration backups, which never leave the device.

### Container

A `.askept` file is a ZIP archive. ZIP is the most widely readable container there is, supports random access, and can be opened by renaming the file.

```
My-Home.askept
├── mimetype                 first entry, uncompressed: application/vnd.askept.record+zip
├── README.txt               plain-language description of the format, for whoever finds this file in 2050
├── manifest.json
├── record.json              the whole record except file bytes
└── blobs/sha256/ab/abcdef…  original bytes, stored uncompressed
```

Rules: ZIP64 when needed; stored entries throughout; no ZIP-level encryption, data descriptors, symbolic links, or entries other than those above. Writers populate local headers and readers verify them against the central directory. See the format specification for the reader’s metadata limits.

### Manifest

```json
{
  "format": "askept-record",
  "format_version": "1.0",
  "record_id": "01932f6e-7c1a-7b3e-9d2f-5a1c0e4b8f21",
  "purpose": "backup",
  "exported_at": "2026-11-14T13:51:09.123Z",
  "generator": {"name": "AsKept for Apple platforms", "version": "1.0.0"},
  "record": {"path": "record.json", "sha256": "…", "bytes": 48213},
  "blobs": [{"sha256": "…", "bytes": 1048576}]
}
```

### Record document

`record.json` is one UTF-8 JSON object: `property`, then arrays `spaces`, `systems`, `components`, `contacts`, `maintenance_rules`, `events`, `warranties`, `attachments`. Relationships are by identifier. Component memberships are arrays of identifiers on the component; specs are an ordered array on the component; attachment links are an array on the attachment; subjects are `{"type", "id"}` objects; schedules are embedded objects. Keys are sorted, arrays are sorted by identifier, optional members with no value are omitted and never written as `null`, and the output is indented, so the same record always produces the same bytes and a person can read it.

A single file is deliberate. Thirty years of a house is a few megabytes of JSON, which every platform can parse in memory.

### Integrity

- The manifest carries the SHA-256 of `record.json`.
- Every blob's path is its own SHA-256, and the manifest lists every blob with its size.
- The blobs in an archive are exactly those its attachments refer to. This holds in every 1.x version: a file enters a record only as an attachment. An archive with a blob that no attachment refers to is rejected.
- Verification recomputes all of them. It detects corruption, not tampering; authenticity comes with encryption.
- The manifest describes the archive, not the property. Anything that has to survive a re-export lives in `record.json`.

### Importer rules

1. Refuse entries outside the fixed layout, including any path containing `..` or an absolute path.
2. Enforce the sizes declared in the manifest while extracting, so a small file cannot expand without bound.
3. Extract to `staging/`, verify every hash, validate every reference inside `record.json`, build the new database in one transaction, then publish the finished directory with an exclusive rename for a new record or an atomic directory exchange for a replacement. With an exchange the previous directory stays at the staging path until cleanup. A failed rename or exchange leaves the original location intact. The installer holds a shared advisory lock on the library directory until staging cleanup completes. Startup cleanup takes an exclusive lock without waiting and removes only physical directories with reserved names (`.import-<UUID>` and `.deleted-<UUID>`) that are at least 24 hours old. Before an exchange, the staged path holds the incoming copy. After an exchange, it holds the superseded copy. The UUID-named path holds the live record at every point.
4. If a record with the same `record_id` already exists, ask the owner to replace it, keep both, or cancel, according to the safety of each choice. "Keep both" imports the file as a clone, an independent record in which every identifier is new ("Keeping both: the clone" below). Show the copy's export time and the last known local edit as separate facts. Replacement verifies the same local revision again just before publication. If another write has advanced it, the current record stays in place and the app asks for a fresh decision. The local revision and modification time stay in SQLite. A portable copy starts with the latest known edit among its surviving entities. A hold lifted on the same device retains its local modification time. Import never merges two copies, and no two records in a library ever share an identifier.
5. Decide whether the record is fully understood ("Versioning and forward compatibility" below) before building anything. A record that is not fully understood is held read-only; it is never trimmed to fit.

### Keeping both: the clone

"Keep both" does not import the same record twice. It makes a second, independent record that happens to start with the same content. After it, the two share nothing but their blobs' hashes.

The clone is an identity remap, not a rewrite of the content:

| | In the clone |
| --- | --- |
| The record identifier (the property's identifier, and `record_id` in every later export) | New |
| The identifier of every space, system, component, component spec, contact, maintenance rule, event, warranty, attachment, and attachment link, and of every entity in any collection a later format version adds | New |
| Every reference to one of those: `parent_id` on spaces, systems, and components; `replaced_by_id`; a component's space and system memberships; a spec's component; the subject of a rule, an event, and an attachment link; `rule_id` and `contact_id` on events; `contact_id` on rules and warranties; a warranty's component; a link's attachment | Rewritten to the new identifier of the same entity |
| Blob hashes, sizes, and bytes | Unchanged. A hash names content, not an entity. |
| Everything else: names, notes, dates, partial dates and their precision, costs, schedules, vocabulary values including unknown ones, `origin`, `created_at`, `updated_at` | Unchanged |

How it is done:

1. The importer verifies and validates the incoming record as for any import (rule 3). Only a valid record is cloned.
2. A pure function in Core takes the `RecordSnapshot` and an identifier generator. It collects every identifier in the snapshot, generates the same number of new ones, sorts both lists, and pairs them in order. That is the complete old-to-new mapping.
3. It returns a new snapshot in which every identifier and every reference has been replaced through the mapping. A reference with no entry in the mapping is an error, not something to pass through; after rule 3 it cannot happen, and the function fails loudly if it does.
4. The new snapshot is validated again and imported as a new record, with the blobs from the archive placed in the new record's own blob store.

Pairing in sorted order keeps every ordering that falls back on the identifier the same in the clone as in the source: the last tie-break of the timeline (section D) and the order of arrays in `record.json`. The timestamp inside a UUIDv7 carries no meaning anywhere in AsKept, so a clone's identifiers being newer than its `created_at` values is of no consequence.

The mapping exists for the length of one clone operation and is then discarded. Cloning the same file twice gives two clones with unrelated identifiers; nothing needs them to be predictable.

Three limits:

- **A record that would be held cannot be cloned.** Its unknown members may contain identifiers this client cannot see, so a remap could not be complete, and the retained document has to stay byte for byte as received. For such a file the question offers "replace" and "cancel" only, and says that keeping both becomes available once AsKept is updated. The copy already on the device can be exported first.
- **Blobs are not shared between the two records on disk.** Each record directory is self-contained (section F), so the clone has its own copy of each file under the same hash. Deduplication is within a record. This keeps deleting, exporting, and garbage-collecting a record a matter of one directory.
- **Text is not searched for identifiers.** If a note happens to quote an identifier, it stays as typed.

The alternative, considered and rejected, is to leave the nested identifiers alone and treat identity as the pair (`record_id`, entity identifier):

| | New identifiers for everything (chosen) | Record-scoped identity (rejected) |
| --- | --- | --- |
| What an identifier means | One logical entity, anywhere | Nothing without its record |
| Cost now | One pure function and its tests | None |
| Cost later | None | Every place that handles an identifier across records has to carry the pair: sync change sets, merge, deletion markers, links between records, the search index, notification identifiers, anything exported for another tool |
| Failure if someone forgets | Not applicable | Two different entities are taken for the same one. In sync that is a silent merge of unrelated rows. |
| Moving an entity between records later | Possible | Collides |

The remap is cheap, runs once, and is easy to test exhaustively. The composite key would be a rule every future feature and every other client has to remember.

### Versioning and forward compatibility

The principle: **an older client never overwrites or exports a newer record in a way that discards information it does not understand.** There is no warning to click through, because there is no lossy path.

- `format_version` is `major.minor`.
- A minor version only adds: optional members, new collections, new vocabulary values, or new schedule types. It never changes the meaning of something that already exists. Any other change is a major version.
- Writers always write the current version. Readers upgrade older documents through explicit, tested functions (`upgrade_1_to_2`) before building the database.
- A reader that meets a newer major version refuses and says why.
- A reader that meets a newer minor version decides by what the record contains, not by its number:

| The record contains | What the reader does |
| --- | --- |
| Only members this reader defines. Vocabulary values and schedule types it does not know are allowed; both are open in every version, are stored as written, and are shown as-is (sections C and E). | Imports it as an ordinary editable record. A later export reproduces all of it. |
| Any member or collection this reader does not define | Holds the record read-only. |

The test is mechanical: decode `record.json`, encode it again, and compare the two as JSON values. If they are equal, nothing would be dropped and the record is fully understood. The same test applies to a document at the reader's own version that carries members outside the schema, such as another client's extension: it is held, not trimmed. The JSON Schemas permit additional members so that a newer document still validates structurally; the hold decision belongs to the reader.

**A held record** behaves as follows.

- `held/record.json` and `held/manifest.json` keep the two documents byte for byte as received. Blobs go into the blob store as usual. The database is built from the part this version understands and is opened read-only.
- Reading works from the understood part: the property's identity, its systems, spaces, and components, documents and attachments, the timeline, search over the stored fields, and direct inspection of any of them. A standing line says: "This record was written by a newer version of AsKept. It can be viewed and exported here, but not changed until this app is updated."
- Maintenance guidance is withheld, as set out under "Maintenance guidance for a held record" below. The record produces no reminders and no maintenance status.
- Every write method of the store refuses, and the UI offers no editing. Blob garbage collection does not run. The owner can explicitly delete the entire local directory in any record mode, including a newer database schema. Deletion renames the directory out of the library before reclaiming its files, without opening unopened databases, and cancels that record’s reminders.
- Export writes the retained `record.json` and manifest unchanged, with the blobs. What leaves the device is what arrived.
- Updating the app lifts the hold. At launch, a version that fully understands the retained document rebuilds the database from it through the ordinary import path, verifies the result, and removes `held/`. The record is then editable.

**Maintenance guidance for a held record.** Holding protects the bytes. It does not make this client's reading of them trustworthy for advice. An unknown member on a rule, on an event, or inside a schedule can change what is due and what was done, and this client cannot tell whether it does. A reminder or an "All clear" computed from the understood part would be a confident statement resting on a partial reading. So, for a held record:

| | Behaviour |
| --- | --- |
| The maintenance engine | Not run. The store answers a status request for a held record with "not evaluated", so no view can compute or cache a phase by another route. |
| Notifications | None are scheduled. The record contributes nothing to the notification plan, on import and on every later re-plan. |
| Notifications already pending | Removed at the moment the record becomes held, which happens when an import replaces an editable record with one that has to be held. Request identifiers begin with the record identifier, so exactly that record's requests are removed and other records keep theirs. |
| Now | Shows one notice in place of its sections: "This record was written by a newer version of AsKept. Some maintenance information may not be understood by this version. Update AsKept to restore maintenance guidance." It shows no "Needs attention", no "Coming up", and no "All clear". |
| Rules | Listed with their stored definition (title, schedule as written, instructions, contact). No phase, no next date, no "last done", no "skipped". |
| Components, systems, spaces | Shown as stored. The next-due and last-done lines are absent. |
| Warranties | Shown on their components with their stored dates. Now does not list expiring warranties for a held record, for the same reason. The line about the date of the last export (section H) is unaffected; it concerns the backup, not the property. |
| Statements about the property's condition | None. Nothing derived from maintenance history is asserted, in either direction: not "winterized", not "overdue", not "up to date". |
| The timeline | Shown. An entry is a stored fact with its own title and date and is displayed as recorded. Listing "HRV filters replaced, 18 June 2026" is reading the record; concluding from it that the filters are not due is the advice that is withheld. |
| The import result | Says that the record is held and that this device will give no maintenance guidance or reminders for it until AsKept is updated. |

When the hold is lifted, evaluation resumes from the rebuilt database with no further step. The same launch re-plans notifications, and the record is included again. The result is the one that importing the same archive directly into the updated app would give, because nothing was computed or stored while the record was held.

This changes nothing else about a held record: what is retained, what is refused, what is exported, and how the hold is lifted are as described above.

Why hold, when carrying unknown data through edits was the preferred option:

| | Carry unknown members opaquely and allow editing | Hold read-only |
| --- | --- | --- |
| Nothing is dropped on re-export | Yes | Yes |
| The record stays correct | Not guaranteed. Preserving bytes is not preserving meaning: unknown structures refer to things the older client can change. The job in section C is the example. An older client that deletes a member event, or edits its cost, would carry the job through untouched and export a record that is wrong, with nothing to show it. | Yes. Nothing changes. |
| Cost in the code | An opaque side channel on every table, every nested object, and the snapshot type | One directory and one read-only state |
| Cost to the format | Every future minor version has to be designed so that blind carrying is safe, for decades | None |
| Cost to the user | None | A record that uses newer features cannot be edited on an outdated client, and gets no maintenance guidance or reminders there, until it is updated |

Lossless carrying is still used where it is safe, which keeps the cost of holding small. Vocabulary values and schedule types, the two places the format is most likely to grow, are carried and never cause a hold. A record that uses nothing new stays editable on every client, whatever version wrote it. And updating the app lifts a hold without any step by the user.

The same principle is applied in two other places, so that a record cannot go backwards by accident: the replace question shows both dates (importer rule 4), and a database with a newer schema than the app knows is refused untouched (section C).

Compatibility is kept honest by committed archives under `spec/examples/` that every later release must handle:

- one golden archive for each released format version, which must import;
- `forward-compat/newer-minor-understood.askept`: a synthetic version 1.99 that uses only known members plus one unknown event kind and one unknown schedule type. It must import as editable, and after an edit elsewhere in the record a re-export must still contain both unknown values exactly as written.
- `forward-compat/newer-minor-held.askept`: a synthetic version 1.99 with an unknown member on an entity, in a nested object, and in a known schedule type, plus an unknown collection. It contains at least one rule that would be overdue and one that would be due soon if evaluated. It must be held, refuse every write, produce no maintenance status and no notifications, and re-export with a byte-identical `record.json` and the same blobs.
- `forward-compat/newer-major.askept`: a synthetic version 99.0, which must be refused.

The spec is marked "draft" until 1.0 ships. The compatibility promise starts there, after the format has been exercised on your real house.

### Encryption

An encrypted `.askept` is the plain ZIP wrapped in an [age](https://age-encryption.org/v1) v1 file with a passphrase recipient. The extension stays the same; the importer tells the two apart by their first bytes. The reason for age instead of our own envelope is the product principle itself: the format is public and already has independent Go, Rust, and TypeScript implementations, so a user can decrypt a backup with the standard `age` command and no AsKept software.

### Property transfer

Transfer is an export with a filter, and the format already has the hooks: `purpose` becomes `"transfer"`, and the exporter omits rows and blobs marked private. What is added later, all by additive migration: a privacy flag on events, attachments, contacts, and notes; a review screen before export; optional stripping of photo location data; a `transfers` list in the record noting the hand-over dates. Nothing in V1 has to be redesigned for it.

### Rejected alternatives

- **SQLite file with a published interchange schema.** Durable, but harder for a web client, and it brings back the free-page and untrusted-file problems.
- **Tar.** No random access and poor support on Windows and iOS.
- **CBOR or Protocol Buffers.** Smaller, but unreadable without tools, which is the wrong trade for a file meant to outlive its software.
- **Apple Archive.** Proprietary.
- **Record-scoped identity for kept duplicates.** Rejected in favour of cloning with new identifiers; the comparison is under "Keeping both: the clone".

---

## H. Security

### What each layer does

| Layer | V1 | What it protects against | What it does not |
| --- | --- | --- | --- |
| Operating-system encryption | Relied upon. iOS Data Protection at the default class (protected until first unlock after boot); FileVault on the Mac if the user has it on. | A lost or stolen locked device. | Anyone holding the unlocked device; a Mac without FileVault. |
| Application-level database encryption | Not in V1. | — | — |
| App lock (Face ID / Touch ID) | Not in V1; a V1.1 option. | Casual access by someone handed the unlocked phone. It is a privacy screen, not encryption. | Anything involving filesystem access. |
| Encrypted export | M11, last V1 milestone. age passphrase mode. | A cloud drive, mail provider, or anyone who obtains the backup file. | A weak passphrase. A forgotten passphrase cannot be recovered, and the UI says so. |
| End-to-end encrypted sync | Later. | The relay or storage provider reading the record. | Metadata: file sizes, timing, the number of blobs. |

### Decisions and reasons

- **File protection class.** Use the iOS default, `completeUntilFirstUserAuthentication`. The stricter `complete` class makes the database unreadable whenever the device is locked, which breaks background notification refresh and produces SQLite I/O errors if the screen locks mid-write.
- **No SQLCipher in V1.** It would mean maintaining a fork of GRDB, managing a key whose loss destroys the record, and making the database unreadable by standard SQLite tools. Against the realistic threats to a home-maintenance record it adds little beyond device encryption. Revisit only if a concrete threat appears that device encryption does not cover.
- **Keychain.** V1 has no secrets, so it stores nothing in the Keychain. Export passphrases are never stored. The Keychain's first use will be sync keys.
- **No network.** V1 contains no networking code. On macOS the sandboxed build ships without the outgoing-network entitlement, so the operating system enforces the claim. CI fails if `URLSession` or `Network` is imported anywhere.
- **Backups and lost devices.** The record directory is included in the device's own backup. If that is iCloud Backup without Advanced Data Protection, Apple can technically read it; `SECURITY.md` says this plainly instead of implying otherwise. Recovery from a lost device in V1 is a device backup or an `.askept` export. The app shows the date of the last export in Settings, and a single calm line in Now if there has been none for 90 days.
- **System search.** Records are not indexed in Spotlight in V1, because that copies titles into a system-wide index.
- **Logging.** Record content is never written to logs.
- **Untrusted input.** An `.askept` file from someone else is untrusted; the importer rules in section G are the defence.

### Sync security later (sketch, not a design)

Each property record gets a random symmetric key. A second device receives it by scanning a code or entering a passphrase; it is stored in the Keychain. Changes and blobs are encrypted on the device before upload, and the relay or storage provider stores opaque files. Losing every device and the key means losing the synced copy, which is why plain `.askept` export remains available and independent of sync.

---

## I. Apple app architecture

### Targets and sharing

- One multiplatform SwiftUI app target for iOS, iPadOS, and macOS. No Mac Catalyst.
- Proposed minimum: the previous major release (iOS 26, macOS 26). A new app gains nothing from older systems and saves a great deal of availability branching.
- Shared across platforms: every feature's detail screens, forms, rows, and view models.
- Per platform: only the navigation container, the importers, and menu commands.
- Swift 6 language mode with strict concurrency. Store types are `Sendable`; database work runs off the main actor; view models are `@MainActor`.
- Bundle identifier, team, and display name come from `Config/*.xcconfig`, with a git-ignored `Local.xcconfig`, so a fork builds without editing the project file.

### Two devices before sync

V1 runs on iPhone, iPad, and Mac. Until sync ships, each installation is on its own:

- Each device has its own record library. Nothing is shared between them.
- Editing a property on the Mac does not change the copy on the iPhone, and the reverse.
- Logging maintenance on one device does not cancel reminders already scheduled on another.
- An `.askept` file moves a whole record from one device to another. Importing replaces a record or adds a copy. It never merges two copies that were edited separately. It is manual portability, not a substitute for sync.

Building both platforms is still right for V1, because each does something the other does badly:

| Device | Good for |
| --- | --- |
| iPhone | Photos, quick maintenance logging, and use while physically at the property |
| Mac | Bulk entry, manuals, invoices, historical backfilling, and large-screen browsing |

A routine that works before sync is to keep the record on one device at a time. Backfill on the Mac, export, and import on the phone; from then on the phone's copy is the record. For another long session at the desk, move it back the same way. Reminders can be switched off per device in Settings, so a device holding an out-of-date copy stays quiet. If the two devices run different app versions, a record exported by the newer one may arrive held read-only on the older one until that app is updated. While it is held, that device shows the record but gives no maintenance guidance or reminders for it (section G).

What the app and its description do not do before sync:

- describe AsKept as keeping devices in step, or as available "on all your devices" in a way that suggests one shared record;
- show any list of devices, or any other hint that a second installation can see the first;
- leave the nature of export and import to be discovered. Both screens say it: "This creates a copy. Later changes on either device are not carried across."

For a public release, one of two things has to be true first (decision 9 in section M):

1. end-to-end encrypted sync has shipped; or
2. the public description names one platform as the place the record lives and the other as a client that exchanges `.askept` files with it by hand.

Sync is not moved into V1 to settle this. It is a matter of describing the product accurately.

### Navigation and information architecture

Your five destinations are right. Recommended adjustments:

1. **"Log" is a global action, not a destination.** On iPhone it is a toolbar button on Now, on every component, and on every rule; on the Mac it is also a menu command with a keyboard shortcut. Logging maintenance should never be more than two steps away.
2. **Contacts live inside the property view** and in search results, not in the tab bar.
3. **Search is the fifth tab on iPhone and a toolbar field on the Mac.**
4. **Consider "Property" instead of "Home" as the label.** In most apps a "Home" tab is the landing dashboard, which here is Now, and some records will be cabins or rentals. This is product copy and your decision.
5. **Now also lists warranties about to expire.** Needs attention lists rules in phase `due` or `overdue`. Coming up lists rules in phase `dueSoon`, and rules in phase `upcoming` whose pending occurrence opens within 90 days. A warranty is listed when its end date is today or within the next 60 days. "All clear" is the designed normal state, not an empty state. It is a statement that the engine evaluated every rule and found nothing in those three lists, so it is shown only for a record that was evaluated. A rule this version cannot evaluate blocks it. For a held record Now shows the held notice in place of its sections (section G); an empty list there must never read as "All clear".
6. **Timeline needs "Add past event" as a first-class action.** The first thing you will do with a real house is enter years of history, often known only to the year. That is why partial dates are in the model from the start.
7. **Documents in V1 is a flat list** filterable by kind and by subject, not a folder tree.
8. **First launch has no account step:** "Create a property", "Restore from an `.askept` file", or "Explore the sample property".

Layouts:

- **iPhone:** `TabView` with Now, Property, Timeline, Documents, Search; a `NavigationStack` in each.
- **Mac and iPad:** `NavigationSplitView`. The sidebar holds Now, Timeline, Documents, and Contacts, then the systems and the spaces as expandable sections. The middle column lists components; the detail column shows one. A property switcher sits at the top of the sidebar.
- **Mac additions:** menu commands, drag files onto a component to attach them, multiple selection in lists.

### Notifications

Because due dates are deterministic, V1 notifications need no background execution:

1. A pure planner in Core turns the current rule statuses into a list of (date, sentence) pairs: one when a rule enters `dueSoon`, one when it becomes `due`.
2. After any write that affects rules or events, and whenever the app comes to the foreground, the app cancels its pending requests and schedules the soonest ones as local notifications at a user-chosen time of day.
3. iOS keeps at most 64 pending local notifications per app, so the planner caps the list at 48. For a house with 20 to 40 rules that covers many months, and it is refreshed every time the app is opened.

A resolved occurrence produces no reminders, whether it was done or skipped.

A held record produces no reminders at all (section G):

- The planner is given the statuses of editable records only. A held record has no statuses to give.
- Each request identifier begins with the identifier of the record it belongs to.
- When an import leaves a record held, the app removes that record's pending maintenance requests before the import is reported as finished. It matches the record identifier within the maintenance request format.
- The refresh in step 2 excludes held records, so a missed removal cannot outlast the next time the app is opened.
- When a hold is lifted at launch, the same launch's refresh includes the record again. No setting has to be restored.

Refresh evaluates each property independently. If a record is unreadable or its evaluation fails, its pending maintenance requests are removed because their advice can no longer be verified. Healthy properties still receive their reminders. A newer database schema is also excluded, and removal only matches AsKept maintenance request identifiers.

The limitations to state honestly:

- A notification scheduled months ahead describes the record as it was when the app was last opened on that device.
- Each device schedules from its own copy. Logging something on the Mac does not cancel the reminder on the phone, and a device holding an out-of-date copy will remind about work already recorded elsewhere. The per-device reminders switch in Settings is the V1 answer; sync is the real one.
- A device on an older version of the app gives no reminders for a record it holds read-only. The notice in Now says so and says what restores them.

### Background work and weather

| Capability | Release | Mechanism | Reliability |
| --- | --- | --- | --- |
| Due and seasonal reminders | V1 | Local notifications scheduled in advance | Reliable. Delivered even if the app is never opened again, until the scheduled set runs out. |
| Forecast check when the app is opened | V1.1 | Fetch on foreground | Reliable, but only when the app is opened. |
| Forecast check in the background on iOS | V1.1 | `BGAppRefreshTask` | Best effort. The system decides when and whether to run it. It may not run for days for a rarely used app, pauses in Low Power Mode, and stops if the user force-quits the app. |
| Forecast check on the Mac | V1.1 | Timer while the app is running | Only while the app is open. |
| A frost alert guaranteed within hours | Later | Something that is always on | Needs either a Home Assistant integration (private, self-hosted, and it already has forecasts and sensors) or a small trigger service that knows only a coarse location, a threshold, and a push token, and never the record. |

V1 covers the frost scenario with the seasonal rule: the reminder arrives when the winterizing window opens, and Now lists the rule until that season's occurrence is resolved. Logging it as done is what records that the line was winterized. Skipping it also clears it from Now, but the rule then reads as skipped for that season and nothing says the line is winterized (section E). The forecast makes the alert better timed; it is not what makes it exist.

When weather arrives, put it behind a `ForecastProvider` protocol and make it opt-in, since it is the first feature that sends anything (a coarse location) off the device. Provider choice is a real decision for then: WeatherKit needs a paid Apple developer account, which forks will not have, and Open-Meteo's free tier is for non-commercial use.

---

## J. Testing strategy

### Boundaries

| Layer | What is tested | How |
| --- | --- | --- |
| `AsKeptCore` | Date arithmetic, schedules, validation, notification planning, Now aggregation | Pure unit tests driven by the JSON vectors in `spec/test-vectors/`. Run on macOS and Linux. |
| `AsKeptStore` | Schema constraints, migrations, write-API transactions, deletion matrix, search, blob lifecycle | Real SQLite in a temporary directory or in memory. No mocks of the database. |
| `AsKeptArchive` | Round trip, golden archives, forward-compatibility archives, corruption matrix, importer hardening, the clone made by "keep both" | Real files in a temporary directory, plus the Python validator in CI. |
| App | View models, phrasing, notification scheduling and removal | Unit tests against an in-memory store and a recording notification centre. |
| UI | Launch, create a property, add a component, log maintenance | One smoke test per platform. No broader UI automation in V1. |

Tests use Swift Testing. All of the package tests run with `swift test`, without a simulator.

### Determinism

- No test reads the wall clock, the device time zone, the locale, or a random source. Tests inject a fixed clock and a sequential identifier generator.
- Every date test states its time zone explicitly. The suite is also run once in CI with the process time zone set to `Pacific/Kiritimati` and a non-Gregorian locale to prove independence.
- Exporting the demo fixture with a fixed clock produces a byte-identical `record.json` on every run.

### Critical tests

1. **Civil dates.** Leap years including 1900, 2000, and 2100; month-end clamping (31 January plus one month, plus thirteen months); round trips between day numbers and dates from 1800 to 2300; "today" at 23:30 UTC on 31 October being 1 November in Riga; the two daylight-saving transitions.
2. **Partial dates.** Parsing and rejection of malformed input. Precision survives encoding and decoding. The timeline sort key across mixed precisions, including equal dates ordered by `created_at` and then `id`, and its equality with the byte order of the stored text. `earliest` and `latest` for each precision. In the app tests: the label for each precision never shows a day or month that was not recorded, and elapsed-time statements fall back to "in 2023" for a year-only date.
3. **Schedules.** Vectors in `spec/test-vectors/schedules/`, each giving a schedule, a lead, a list of resolutions with outcomes, a `today`, and the expected phase, pending occurrence, last resolved occurrence with its outcome, and last done date.
   - Each V1 form with zero, one, and many resolutions.
   - Every row of the calendar-anchored worked example in section E: on time, late, very late, the last day before the early window, the first day of the early window, slightly early, extra work mid-cycle, never resolved, long neglect, and work before the first occurrence.
   - The same boundaries for a seasonal window, a window that wraps the year end, and a `start` that falls inside a window.
   - Every row of the completion-anchored worked examples in section E:
     - done late, which re-anchors to the actual date;
     - skip late, which leaves the next date one interval after the skipped occurrence's scheduled date;
     - several consecutive skips, and two skips on the same day;
     - done after several skips, which re-anchors and discards them;
     - a skip entered while the item is due soon, before its due date;
     - one skip after long neglect;
     - a skip dated on or before the latest `done`, which is ignored;
     - skips backfilled out of chronological order, and a completion backfilled before an existing skip;
     - a skip before the first real completion, with a `start` and without one;
     - a partial-date skip at year and month precision, including one in the anchor's own year;
     - a linked event of an unknown kind, which behaves as a skip;
     - a month-end anchor, with grid dates computed from the anchor.

     Every one of these vectors states the expected `lastDone`, and in every one a skip leaves it unchanged.
   - Outcomes on the other two forms: skipped; skipped and then done in the same occurrence; a linked event of an unknown kind, which has outcome `unrecognised`, resolves the occurrence, and is not evidence.
   - Partial-date resolutions at year and month precision.
   - The lead capped at `early_days`; `early_days` of zero; `early_days` at and beyond its bound; month-end grids.
   - Unknown schedule types and invalid schedules preserved byte for byte and reported as unsupported.

   Invariants, checked on generated histories:
   - All forms: the result does not depend on the order of the resolutions, so backfilled history equals live logging.
   - All forms: adding a `skipped` or `unrecognised` resolution never changes `lastDone` and never moves the pending occurrence earlier. Only `done` is ever evidence.
   - Calendar-anchored and seasonal: adding a resolution of any outcome never moves the pending occurrence earlier.
   - Calendar-anchored and seasonal: a resolution dated on or after an occurrence's `opens` and before the next early window never resolves the next occurrence.
   - Calendar-anchored and seasonal: replacing every `done` with `skipped` or `unrecognised` leaves the phase and the pending occurrence unchanged and leaves `lastDone` empty.
   - Completion-anchored: the pending date is always the latest `done` plus a whole number of intervals (or `start` plus a whole number, when nothing has been done). No skip, on any date, produces a date off that grid.
   - Completion-anchored: with no skip after the latest `done`, the pending date is exactly that `done` plus one interval; and a `done` later than every existing resolution sets it to exactly that.
   - Completion-anchored: removing every skip never moves the pending date later. Skips only postpone.

   The third invariant deliberately does not extend to completion-anchored schedules. There, a `done` re-anchors, so real work entered after a run of skips can bring the next date forward. That is the intended behaviour.
4. **Schema and migrations.** A fresh database matches `docs/schema/schema.sql`. Every frozen fixture database migrates to the current version with its events unchanged. A migration that fails leaves the database untouched, with the pre-migration copy present. A database with a newer schema version than the app knows is refused and left byte-identical.
5. **Write API.** Each multi-step operation is atomic under injected failure. Each row of the deletion table in section C behaves as written. An event can be linked to a rule only if its kind is a work kind or `skipped`, and a rule's `event_kind` must be a work kind.
6. **Attachments.** Deduplication; a failure between any two ingest steps leaves no dangling row; garbage collection never removes a referenced blob or one inside the grace period; a flipped byte in a blob is detected by verification.
7. **Archive.** Fixture to archive to new record gives equal snapshots and identical blobs. The golden archive imports. Each of these is rejected with a specific error: truncated file, wrong record hash, missing blob, altered blob, unreferenced blob, unexpected entry, path traversal entry, duplicate identifier, dangling reference, newer major version.

   Forward compatibility, using the archives in `spec/examples/forward-compat/`:
   - A newer minor version that is fully understood imports as editable. Its unknown event kind and unknown schedule type survive an edit elsewhere in the record and a re-export, unchanged.
   - A newer minor version with unknown members is held. Every write method of the store refuses. Blob garbage collection does nothing. Re-export yields a byte-identical `record.json` and the same set of blobs.
   - A held record whose retained document the reader fully understands becomes editable at the next launch, with a snapshot equal to importing the same archive directly. This is the path an app update takes.
   - Decoding and re-encoding the demo archive reproduces `record.json` exactly, which is the property the hold decision relies on.
   - Replacing an existing record reports both dates and flags an incoming file that is older than the local copy.

   Maintenance guidance for a held record, using the held archive, which contains an overdue rule and a due-soon rule, and a recording notification centre:
   - Importing it schedules no notification. The notification plan built from a library containing it and the demo record equals the plan built from the demo record alone.
   - An editable record with pending notifications is replaced by a version of itself that must be held, built in the test by adding an unknown member to its own export. Afterwards none of that record's requests are pending, and another record's requests are untouched.
   - The Now view model for the held record is in its held state: the notice text, no "Needs attention", no "Coming up", and no "All clear". The same is asserted for a held record whose understood part has no rules at all, where an empty list would otherwise read as all clear.
   - No status is available for it. The store answers "not evaluated" for every rule, and the view models for a rule, a component, a system, and a space expose no phase, next date, last-done date, or statement about condition. The phrasing file has no route from a held record to a maintenance sentence.
   - Lifting the hold restores ordinary evaluation. With a reader that understands the retained document, the rule statuses, the Now summary, and the notification plan after the lift equal those from importing the same archive directly, under the same fixed clock.

   Keeping both, using the demo archive imported into a library that already contains the demo record:
   - The clone's `record_id` differs from the source's, and a later export of the clone carries the new one.
   - Every entity identifier differs: the set of identifiers in the clone and the set in the source have the same size and no member in common, and no identifier of the source appears anywhere in the clone's `record.json`.
   - Every relationship points to the remapped identifier: applying the mapping to each reference in the source gives exactly the corresponding reference in the clone, for every kind of reference listed in section G.
   - The clone has no dangling reference: it passes `validate()`, and the database built from it passes `foreign_key_check`.
   - Blob hashes are identical: the two records have the same set of hashes and sizes, and the clone's blobs verify.
   - The clone is semantically equal to the source: applying the inverse mapping to the clone's snapshot gives a snapshot equal to the source's, and the timeline order of the two is the same, including entries that tie on date and `created_at`.
   - No collision afterwards: the clone is exported and imported into a library that holds the original. It arrives as a new record with no question asked, and the original's snapshot and blobs are unchanged.
   - The remap fails with a specific error on a snapshot containing a reference that has no mapping, and produces nothing.
   - For an incoming file that would be held, "keep both" is not offered, and the import either replaces or leaves the library unchanged.
8. **History integrity.** No store operation other than explicit event deletion reduces the number of events; a test runs every other write method against the fixture and checks this.
9. **Sync primitives** (when they exist): merge is commutative and idempotent on generated change sets. Not V1.

CI: `swift test` on macOS; Core build and tests in a Linux container; the purity and no-network scripts; `xcodebuild` for both platforms from M4; the Python validator from M8.

### Demo property

One fixture serves tests, SwiftUI previews, the sample property in the app, and the golden archive. It is built in `AsKeptFixtures` from Core types with fixed identifiers, and all its dates are fixed relative to a reference "today" of 1 November 2026.

- **Identity:** a fictional three-storey townhouse completed in 2023, time zone `Europe/Riga`, currency EUR, with a name containing Latvian diacritics so that Unicode handling is exercised everywhere. Fictional address, contacts at `example.com`, invented serial numbers. Realistic make and model strings, because search has to cope with real model-number shapes.
- **Structure:** about eight spaces (kitchen, two bathrooms, technical room, terrace, garden), seven systems (HVAC, water, electrical, exterior, drainage, garden, safety), and about eighteen components: HRV unit, air-conditioning indoor and outdoor units, water softener, carbon filter, outdoor water line, terrace decking, windows, induction hob with extractor, oven, dishwasher, and smoke detectors. At least one component belongs to two systems and one to two spaces.
- **Rules:** about twelve, covering all three schedule forms.
- **History:** about forty events from 2023 onwards, including year-only and month-only entries, two entries with the same date, one replacement, one warranty claim, one observation, and one contractor visit recorded as three events that share an invoice, with the whole amount on one of them. One seasonal rule was skipped in one year and done in the next, so the difference between resolution and evidence is visible in the fixture.
- **Documents:** about ten tiny generated PDFs and images (a few kilobytes each), one of them linked to three objects.
- **State on the reference date:** one overdue item (smoke detector test), one due soon (HRV filters in 8 days), one in season (winterize outdoor water), one coming up (AC service before the cooling season), one warranty expiring within 60 days, and everything else clear. Now therefore shows every section at once.

---

## K. Long-term portability

### What each future path needs, and where V1 provides it

| Path | What a new client must do | V1 decision that makes it cheap |
| --- | --- | --- |
| Android | Implement the format and the schedule semantics in Kotlin; store locally in SQLite | Spec, JSON Schemas, and test vectors; `schema.sql` is reusable as a starting point; no Apple types in any stored value. A client that lags behind the format holds newer records read-only, cannot damage them, and gives no maintenance advice from a reading it knows to be partial (section G). |
| GrapheneOS | The same, without Google Play Services | Nothing in the design needs push messaging; reminders are local alarms; every dependency is permissively licensed, so F-Droid distribution is possible |
| PWA | Read and write ZIP, JSON, SHA-256, and age in the browser | All four are available on the web. A read-only archive viewer in a single HTML file is a good first web deliverable and a second proof of the spec |
| Windows and Linux | Most plausibly the web client in a desktop shell | Same as the PWA. Core also compiles on Linux, which keeps a Swift command-line tool possible |
| Non-iCloud sync | Exchange encrypted changes through any store that can list, get, put, and delete files | Records are self-contained directories; blobs are immutable and named by hash, so they sync as plain files; rows have stable identifiers |

### What would have been expensive, and is therefore avoided

- SwiftData or Core Data with CloudKit as the canonical store.
- Anything serialised with `NSKeyedArchiver`, property lists, or Swift's default `Date` encoding (seconds since 2001).
- Attachments referenced by security-scoped bookmark, file path, or Photos identifier.
- Integer auto-increment keys.
- Dates interpreted in whatever time zone the device happens to be in.
- Custom SQLite collations or functions, which other platforms would have to reimplement exactly.
- Business rules in SwiftUI views.
- A live record stored in iCloud Drive.
- Alerts that depend on Apple's or Google's push service.
- A proprietary archive or encryption container.

### Sync: the simplest model that fits

Until sync is built, portability between devices means moving a whole record as an `.askept` file by hand. That is enough to change device or platform and never lose the record. It is not a multi-device product, and the plan does not describe it as one (section I).

The likely requirement is one household, a handful of devices, mostly offline edits, and almost no simultaneous editing of the same row. That calls for row-level last-writer-wins, ordered by a hybrid logical clock (a timestamp that stays monotonic when device clocks disagree), with deletion markers. It does not call for a CRDT library.

- Events are created far more often than edited, so real conflicts are rare.
- Blobs are immutable and content-addressed, so they never conflict.
- Link tables use natural composite keys, so the same link created on two devices merges into one.
- The transport can be a set of encrypted change files in dumb storage, which is why WebDAV, Nextcloud, iCloud Drive, and a purpose-built relay can all serve as providers.

What V1 leaves out, and why that is safe:

| Omitted | Why it can wait |
| --- | --- |
| Change log | When sync is first enabled, the whole current state is the first change set. No history of changes is needed. |
| Deletion markers | A deletion made before any other replica exists has nobody to inform. |
| Hybrid logical clock columns | Added by migration and initialised from `updated_at`. |
| Per-field merge | An upgrade of the change format, not of the schema. |

What V1 must not get wrong, and does not: stable client-generated identifiers that are unique across records and not only within one, `updated_at` on every row, a single write path, no stored values that depend on other rows, no counters.

The uniqueness across records is why "keep both" on import makes a clone with new identifiers throughout (section G). If a kept duplicate retained its nested identifiers, two independent records would contain rows with the same identifier, and a sync layer keyed by row identifier would have to be told which record each one belonged to, everywhere, or it would merge unrelated rows. With the clone, a row identifier is enough on its own, and the two records can later sync, be shared, or be transferred independently.

---

## L. Implementation phases

Each milestone ends with a working, tested state on `main`. M0 to M3 need no Xcode project and are verified with `swift test` alone.

### M0 — Repository foundation

- **Objective:** a public-ready repository in which the package builds and CI is green.
- **Functionality:** none user-visible.
- **Files:** `README.md`, `TRADEMARKS.md`, `Branding/LICENSE`, `spec/LICENSE` (CC0 1.0), `CONTRIBUTING.md`, `SECURITY.md`, `.gitignore`, `Packages/AsKeptKit/Package.swift` with the four targets and their test targets, `Scripts/check-core-purity.sh`, `.github/workflows/ci.yml`, `docs/adr/0001` to `0015` (one short record per numbered decision in section A). The existing root `LICENSE` is left as it is.
- **Tests:** one trivial test per target.
- **Done when:** a fresh clone passes `swift test`; CI passes on macOS and builds and tests Core on Linux; the purity script fails when a forbidden symbol is added to Core.

### M1 — Core primitives and domain types

- **Objective:** the vocabulary every later module uses.
- **Functionality:** `CivilDate` (day-number conversion, add days, months, years), `MonthDay`, `PartialDate` (explicit `year`, `month`, or `day` precision; text form; `earliest` and `latest`; the timeline sort key of section D; no formatting, which belongs to the app), `Instant` (fixed-width ISO 8601), `EntityID` with a UUIDv7 generator, `Money`, `Clock` and `IDGenerator` with deterministic test versions, conversion of an instant to a civil date in a named time zone, open vocabularies that preserve unknown values, entity structs, `SubjectRef`, `RecordSnapshot` with `validate()` for referential integrity and hierarchy cycles.
- **Files:** `Sources/AsKeptCore/{Time,Identity,Model,Validation}/…`, `spec/test-vectors/civil-date/*.json`.
- **Tests:** items 1 and 2 of the critical list; UUIDv7 ordering and format; snapshot validation rejecting each kind of broken reference.
- **Done when:** the Swift tests load the vectors from `spec/` and pass on macOS and Linux.

### M2 — Maintenance engine

- **Objective:** correct, specified due-date computation with no database.
- **Functionality:** `Schedule` and its JSON codec with validation of `early_days`; `Resolution` and `Outcome`, and the mapping from a linked event's kind to an outcome; `ScheduleEngine.status` with the two rules of section E: the anchor-and-grid rule for completion-anchored schedules, in which only `done` re-anchors and a skip advances along the grid, and the acceptance-period rule for the other two forms; `RuleStatus` carrying `lastResolved` and `lastDone` separately; the editor preset for `early_days`; `NowSummary` (sections "Needs attention", "Coming up", and the all-clear line, including expiring warranties); `NotificationPlan`.
- **Files:** `Sources/AsKeptCore/Maintenance/…`, `spec/maintenance-schedules.md`, `spec/test-vectors/schedules/*.json`.
- **Tests:** item 3 of the critical list, vectors and invariants; planner respects the cap and orders by date.
- **Done when:** every statement in `maintenance-schedules.md` has at least one vector, every row of the worked examples in section E, completion-anchored and calendar-anchored, is a vector that passes, and the vectors are the only source of expected values. No type in Core holds schedule state between evaluations. If implementing the rule exposes a case section E does not decide, the spec and this plan are amended before the code is.

### M3 — Store: schema, record library, write API

- **Objective:** durable storage with the full V1 schema.
- **Functionality:** migration `v1` (section C), database opening with pragmas, `RecordLibrary` (create, list, open, delete record directories), read queries returning Core types, observation streams, the write API (`createProperty`, structure editing, `addComponent`, `retireComponent`, `replaceComponent`, contacts, rules, `logEvent`, `logMaintenance`, `skipOccurrence`, warranties, and the deletion operations), the rule-link validation of section E (only work kinds and `skipped` may be linked to a rule), snapshot export and import between a database and a `RecordSnapshot`, pre-migration copy, refusal to open a database with a newer schema version, the demo property in `AsKeptFixtures`.
- **Files:** `Sources/AsKeptStore/{Schema,Library,Queries,Writes,Snapshot}/…`, `Sources/AsKeptFixtures/DemoProperty.swift`, `docs/schema/schema.sql`, `Tests/AsKeptStoreTests/Fixtures/db/v1.sqlite` (frozen at the end of this milestone).
- **Tests:** items 4, 5, and 8 of the critical list; fixture to database to snapshot equals the fixture.
- **Done when:** the demo property loads into a record, the Now summary computed from that record matches the expected one, and the schema drift test passes.

### M4 — App shell, property and structure

- **Objective:** the first runnable app; you can enter the structure of a real house.
- **Functionality:** Xcode project and configuration; composition root; first-launch choices; phone and split-view containers; Property view with systems, spaces, and components; component detail with identity, specs, memberships; create and edit forms; retire and delete flows with counts; property switcher; Settings shell; "Load sample property" in debug builds.
- **Files:** `App/…` as in section B.
- **Tests:** view-model tests for each screen; one UI smoke test per platform.
- **Done when:** on an iPhone and on a Mac you can create a property, build its systems and spaces, add components that belong to several of each, quit, and find everything on relaunch. The two devices hold separate libraries; nothing here or later in V1 makes one see the other (section I). From this point every schema change is a migration.

### M5 — History and timeline

- **Objective:** the permanent record.
- **Functionality:** log an event of any kind against a component, system, space, or the property; partial-date entry for past events, with the precision chosen by the user (year, month, or day); contacts with a picker; cost entry; Timeline with year sections and filters, ordered and labelled by the rules in section D (labels at recorded precision, year-only entries as the last group of their year under a sub-heading, month-only entries after that month's dated entries); history section on each component, system, and space; edit and delete events.
- **Tests:** view models; timeline ordering and grouping with mixed-precision dates and equal dates; date labels for each precision; cost validation.
- **Done when:** the demo property's timeline reads correctly from the build year to today, and you can backfill an event known only as "2023" and see it shown as 2023, never as January 2023.

### M6 — Maintenance, Now, notifications

- **Objective:** the core promise: know what comes next.
- **Functionality:** rule editor with the three schedule forms and presets, including the early window as an editable value and a lead picker limited to it; "When was this last done?" at creation, which writes a real past event; the Log Maintenance screen prefilled from the rule, showing the next date that will result before saving; skip, shown on the rule and in the timeline as a skip and never as done, with a confirmation that shows the next date that will result, and not offered on a rule that is `notScheduled`; Now tab; next-due and last-done display on components, the latter from evidence only; warranties with expiry in Now; notification permission, scheduling with request identifiers that begin with the record identifier, time-of-day setting, and a per-device reminders switch; phrasing of all statements in one file.
- **Tests:** phrasing for every phase in singular and plural, for a skipped occurrence, and for last-done dates at each precision; view models, including the next-date preview for logging and for skipping on each schedule form; the notification adapter schedules exactly what the planner returns.
- **Done when:** logging maintenance on the demo property moves the item from "Needs attention" to its next date without restarting, the timeline shows the new entry, and a notification fires at the expected time under a simulated clock. Skipping an occurrence clears it from Now and leaves the last-done date unchanged. Skipping a completion-anchored rule late shows a next date one interval after the skipped occurrence's scheduled date, not after the day it was skipped.

### M7 — Attachments and documents

- **Objective:** documents that belong to things.
- **Functionality:** blob store (ingest, open, verify, garbage-collect); attach from Files, Photos, camera, drag and drop, and paste; metadata editing; link an existing document to further objects; Quick Look preview; thumbnail cache; Documents tab; "Verify record" in Settings.
- **Files:** `Sources/AsKeptStore/Blobs/…`, `App/AsKept/Features/Documents/…`, `App/AsKept/Platform/{Importers,QuickLook,Thumbnails}/…`.
- **Tests:** item 6 of the critical list.
- **Done when:** an invoice PDF can be attached to an event and to two components, survives deletion of one of them, previews on both platforms, and verification reports a deliberately damaged blob.

### M8 — `.askept` export and import

- **Objective:** your data is no longer hostage to this app.
- **Functionality:** manifest, `record.json` codec, ZIP container, verification, importer rules; the fully-understood test; held records (retained documents, read-only store, unchanged re-export, adoption at launch once understood); maintenance guidance withheld for a held record (the store answers "not evaluated", Now shows the held notice and never "All clear", rule and component screens show no status, the record is left out of the notification plan, and its pending notifications are removed when it becomes held); export through the share sheet and save panel; restore as a new record or replacing an existing one, with both dates shown; "keep both" as a clone, through a pure identifier remap of the `RecordSnapshot` in Core that gives the record and every entity a new identifier and rewrites every reference, not offered for a file that would be held; registration of the document type so that opening an `.askept` file offers to import it; export and import screens that say a copy is being made and that later changes are not carried across; last-export date and the Now reminder; the written spec, JSON Schemas, Python validator, the golden demo archive, and the three forward-compatibility archives.
- **Files:** `Sources/AsKeptArchive/…`, the identifier remap in `Sources/AsKeptCore/Identity/…`, the read-only record state in `Sources/AsKeptStore/Library/…`, `App/AsKept/Features/Backup/…`, `spec/askept-format.md`, `spec/schemas/*`, `spec/tools/validate_askept.py`, `spec/examples/demo-townhouse.askept`, `spec/examples/forward-compat/*.askept`.
- **Tests:** item 7 of the critical list, including the forward-compatibility cases, the five cases for maintenance guidance on a held record, and the cases for keeping both; the Python validator accepts the Swift-written archive in CI, accepts an exported clone, and reports the unknown members of the held example.
- **Done when:** a record exported on the phone restores on the Mac with identical snapshot and blobs; the held example can be viewed, cannot be changed, exports unchanged, shows the held notice in Now in place of any status, and leaves no notification pending; importing the demo archive beside the demo record with "keep both" gives two records with no identifier in common and the same blob hashes; and the validator and the spec agree with the implementation.

### M9 — Search

- **Objective:** find anything by what you remember of it.
- **Functionality:** migration `v2` adding an FTS5 index over names, models, serial numbers, spec values, notes, event titles, contact fields, and attachment titles and file names, with diacritic folding and prefix matching; the index is updated in the write path and can be rebuilt; search UI with results grouped by type.
- **Tests:** the first real migration test (`v1.sqlite` to `v2`); a rebuild equals incremental maintenance; `pinki` finds `Piņķi`; a partial model number finds its component; user input containing FTS operators cannot produce a syntax error.
- **Done when:** every searchable field in the demo property can be found.

### M10 — Release hardening

- **Objective:** something you would trust with the real house and submit for review.
- **Functionality:** error presentation for every failing operation; empty states; Dynamic Type and VoiceOver; string catalogue with all user-facing text; privacy manifest; sandbox entitlements without network; sample property available in release builds; a performance pass on a synthetic record of 5,000 events and 2,000 attachments; a review of every in-app string and of the store description against the statements in section I, so that nothing presents AsKept as multi-device before sync exists.
- **Tests:** launch and Now render within a set time on the synthetic record; the no-network script.
- **Done when:** your own house has been entered and used for two weeks without a data fix, and a TestFlight build exists. The two weeks also answer three open questions from section M: whether the early-window preset fits your habits, how often a shared invoice makes you want jobs, and which device you actually treat as the home of the record.

### M11 — Encrypted export (cut line)

- **Objective:** backups that are safe to leave in a cloud drive.
- **Functionality:** age v1 passphrase encryption and decryption, streamed; passphrase entry with the no-recovery warning; detection of encrypted files on import.
- **Tests:** the published age test vectors; decryption by the real `age` command in CI; decryption of a file made by `age`; rejection of an out-of-range work factor before the key-derivation function is called.
- **Done when:** an encrypted export made by the app is decrypted by the `age` command line tool, and the reverse.

If V1 has to shrink, cut M11 first; nothing depends on it. Until it ships, the export screen states that the file is not encrypted.

### After V1, in rough order

Scheduled automatic export to a chosen folder; app lock; jobs that group the events of one visit or invoice (section C); open observations; forecast-based advice; a read-only web viewer for `.askept`; sanitised property transfer; sync; nameplate and invoice import with every extracted value marked `extracted` and confirmed by the user before it is saved.

Sync keeps its place in this order. What depends on it is not a V1 feature but a claim: AsKept is not presented as a multi-device application until sync has shipped, or until the public description names one platform as the home of the record (section I, and decision 9 in section M).

---

## M. Risks and unresolved decisions

### Decisions needed from you

| # | Decision | Needed by | My recommendation |
| --- | --- | --- | --- |
| 1 | Code licence: confirm the Unlicense (option A below) or change to 0BSD (option B) | First public push | None is made here. Your stated intention is the Unlicense and the plan proceeds on it. CC0 for the specification. |
| 2 | One database per property | M3 | Yes. |
| 3 | Components in several systems and several spaces | M3 | Yes. It costs a multi-select where a single picker would have been. |
| 4 | One subject per event | M3 | Yes. Shared work is handled later by jobs that group events (section C), not by giving an event several subjects. |
| 5 | Minimum OS versions | M4 | iOS 26 and macOS 26. |
| 6 | Identifier namespace: bundle identifier, document type identifier, and media type | M4, final by M8 | Choose a domain you control. The document type identifier is very hard to change once files exist. |
| 7 | Encrypted export in 1.0 or 1.1 | M10 | In 1.0 if the schedule allows. |
| 8 | Languages at launch | M10 | English only; the string catalogue makes Latvian a translation task, not an engineering one. |
| 9 | How AsKept is described publicly while it has no sync: wait for sync, or name one platform as the home of the record | First public release | Name one platform. Which one is yours to say after M10's real use. I expect the iPhone, because it carries the reminders and the camera, with the Mac as the client for long sessions at the desk. |
| 10 | The early-window preset of one tenth of the cycle (section E) | End of M10, before the spec leaves draft | Keep it unless two weeks of real use contradict it. |

On decision 1, the two options for the code:

| | Option A: the Unlicense | Option B: 0BSD |
| --- | --- | --- |
| What it says | Public-domain software; do whatever you want with it. It is the strongest symbolic statement, and it matches the promise that nothing about AsKept is held hostage. | Permission to use, copy, modify, and distribute for any purpose, with no conditions, not even attribution. |
| Legal mechanism | A dedication to the public domain, with a fallback permission for places where a dedication has no effect | A conventional copyright licence grant |
| Weak point | Not every jurisdiction lets an author give up copyright. There the fallback wording carries all the weight, and it is less explicit than a conventional licence. Some organisations decline public-domain dedications for that reason. | Less of a statement. No practical weakness. |
| Freedom for a fork | Unrestricted | Unrestricted |
| Choose it if | The public-domain statement itself matters to the project | Reuse by cautious organisations and contributors matters more than the statement |

The repository already carries the Unlicense and nothing in M0 changes it. The decision is tied to the first public push for one reason: while you are the only author the licence can be changed in a minute, and after outside contributions arrive it needs every contributor's agreement. Under either option, `CONTRIBUTING.md` asks contributors for their own statement placing their contribution under the same terms.

The other two parts are not open:

- **The As-Kept Record Specification** (text, schemas, test vectors, examples) is published under CC0 1.0. It exists to be implemented, quoted, and extended by others without asking, and CC0 is the established public-domain instrument for text and data, with a thorough fallback licence. I see no reason against it.
- **The AsKept name, logo, application icon, official artwork, and other brand assets** are not covered by the code licence. They stay under `Branding/LICENSE` and the policy in `TRADEMARKS.md`, with trademark registration where it is worth the cost (section B).

On decision 4: one subject per event stays. What it leaves unsolved is an ordinary case, not an exotic one: a contractor's single invoice for work on several components. Giving events several subjects would fix the cost and complicate every history query and the timeline, and it would still not say that the work was one visit. The designated answer is the job in section C, which groups events and holds the contractor, the total, the shared notes, and the invoice once. It is additive, it is the first schema addition planned after V1, and it stays out of V1 so that it is shaped by the two weeks of real use in M10 instead of a guess. Until then the practice in section C applies: the whole amount on one event, never an estimated split.

On decision 9: this is about wording, not scope. Before sync, the Mac and the iPhone are two libraries joined by a file you carry across. That is useful, and it is how the plan expects you to work during development. It is not what people understand by an application that runs on all their devices, and describing it that way would be exactly the kind of claim the product otherwise avoids.

### Risks

1. **Schedule semantics may surprise in practice.** The acceptance-period rule is deterministic and cannot skip a cycle, but the early-window preset is a judgement that has not met real habits. If it is wrong, it is wrong in the visible direction: an item stays due until the window is widened or the occurrence is skipped. The completion-anchored rule has one known surprise of its own: a completion backfilled in front of an existing skip makes that skip count against the new dates (section E). Mitigation: the value is stored on each rule, so changing the preset later affects only new rules; the Log Maintenance screen shows the resulting date before saving; and the spec stays in draft until after M10's real use.
2. **ZIP64 handling.** The miniz source is pinned and accessed through a small wrapper. Tests cover ordinary ZIP, the 16-bit entry count limit, and synthetic directory metadata above 4 GiB. The reader bounds the central directory before parsing untrusted metadata.
3. **scrypt resources.** Swift Crypto 5.1.2 provides the maintained implementation. AsKept produces work factor 18 and reads factors 1 through 18. With age’s fixed `r = 8` and `p = 1`, factor 18 needs 256 MiB for the main allocation and matches the reference CLI default. The importer validates the factor before deriving the key and sets a 257 MiB KDF budget. It runs one derivation at a time. A file using a higher factor must be decrypted on a machine with enough memory before it can be imported.
4. **SwiftUI on the Mac.** Dense lists and multi-column layouts sometimes need AppKit interop. Accept targeted bridging; do not let it change the architecture.
5. **Scope pressure.** The most likely way this project fails is by starting sync, weather, or import intelligence before M8 is done. Export and restore is the feature that makes it safe to depend on the rest.
6. **Notification horizon.** A user who opens the app less than once in several months may exhaust the scheduled set. Acceptable for V1; background refresh can top it up later.
7. **Two copies drift apart.** Before sync, someone will edit a record on both devices and then import one over the other, losing the changes made on the receiving side. Mitigation: the app never suggests that the copies are linked; the replace question shows both dates and flags an older file; "keep both" is offered whenever the incoming file can be cloned, which is every case except a file this version would have to hold, and there the copy on the device can be exported first; and the recommended routine keeps the record on one device at a time. The loss remains possible, which is why the public description is settled by decision 9 and not left to chance.
8. **The path that lifts a hold is rarely exercised.** It runs only when an app update meets a record that was held earlier. Mitigation: it is the ordinary import path applied to the retained document, it has its own test from M8, and a hold never deletes or rewrites what it retains. If lifting fails, the record stays as it was: readable and exportable.
9. **A held record is silent.** While a record is held, that device gives no reminders for it, and something that is due can pass unannounced. This is chosen over the alternative, which is reminders and an "All clear" computed from a reading the client knows to be partial. Mitigation: the import result and the notice in Now say that guidance is off and that updating AsKept restores it; the hold is lifted automatically at the first launch of a version that understands the record; and a record that uses nothing new is never held.
10. **A missed identifier in the clone remap.** A reference left pointing at an old identifier would either dangle or, worse, point into the original record. Mitigation: the remap fails on any reference without a mapping, the clone is validated before it is imported, and a test asserts that no identifier of the source appears anywhere in the clone's `record.json`. That test covers every collection the demo property uses, so a collection added later is covered as soon as the fixture uses it.

---

## N. Recommended first coding task

M0 plus the date primitives from M1. It is small and reviewable, and it establishes every convention the later work depends on: a pure Core, vectors in `spec/`, Linux CI, and the purity check.

```text
Read docs/IMPLEMENTATION_PLAN.md, sections A, B, C (Conventions), D (Partial dates in
the timeline), J, and L (M0 and M1).

Implement milestone M0 and the date primitives of M1. Do not create an Xcode project
and do not add GRDB or any other dependency yet. Do not start the maintenance engine;
that is M2.

1. Repository files
   - README.md: what AsKept is (two paragraphs), current status, how to run the tests,
     and the three-part licensing statement from section B: code under the root
     LICENSE, the specification under spec/LICENSE, brand assets under neither.
     Describe the app as local and single-device; make no multi-device claim.
   - Leave the existing root LICENSE (the Unlicense) unchanged.
   - spec/LICENSE: the unmodified CC0 1.0 Universal legal code.
   - TRADEMARKS.md, Branding/LICENSE (all rights reserved), CONTRIBUTING.md,
     SECURITY.md, .gitignore for Swift and Xcode.
   - docs/adr/0001 … 0015: one short record (context, decision, consequences) for
     each numbered decision in section A of the plan.

2. Swift package at Packages/AsKeptKit
   - swift-tools-version 6.1, Swift 6 language mode.
   - Library targets AsKeptCore, AsKeptStore, AsKeptArchive, AsKeptFixtures with the
     dependency direction from section B. Store, Archive and Fixtures contain only a
     placeholder for now. Test targets for Core, Store and Archive.

3. In AsKeptCore, implement with full tests:
   - CivilDate: year, month, day; validation; conversion to and from a day number
     using a documented integer algorithm, not Foundation's Calendar; adding days,
     months (clamping to month end) and years; Comparable; ISO "YYYY-MM-DD" text.
   - MonthDay: "MM-DD" text; rejects 02-29.
   - PartialDate: an enum with explicit precision (year, month, day); ISO text
     "YYYY", "YYYY-MM", "YYYY-MM-DD", with the precision preserved through encoding
     and decoding. Two separately named derived values, never conflated with the
     recorded date:
       * earliest and latest: the first and last CivilDate of the period, for
         arithmetic only;
       * timelineKey: (year, month or 0, day or 0), which must equal the byte order
         of the ISO text.
     Do not make PartialDate Comparable; callers sort by timelineKey explicitly.
     No display formatting in Core.
   - Instant: milliseconds since the Unix epoch; fixed-width UTC text
     "YYYY-MM-DDTHH:MM:SS.sssZ" produced without any locale-dependent formatter.
   - Clock protocol with FixedClock for tests; a function converting an Instant to a
     CivilDate in a named IANA time zone, taking the zone as a parameter.
   All Codable conformances encode as the strings above.

4. Test vectors
   - spec/test-vectors/civil-date/*.json covering leap years (1900, 2000, 2100),
     month-end clamping, day-number round trips, and instant-to-civil-date conversion
     for Europe/Riga around midnight and around both daylight-saving transitions.
   - Partial dates in the same directory: parsing and rejection of malformed text;
     earliest and latest for each precision (including February in a leap year);
     and a mixed-precision list such as 2022-12-30, 2023, 2023-01-09, 2023-05,
     2023-05-17 with its expected timeline order, asserted to equal the order of the
     texts as bytes.
   - The Swift tests load these files and take every expected value from them.

5. Guard rails
   - Scripts/check-core-purity.sh fails if Sources/AsKeptCore contains Date(),
     Date.now, Calendar.current, TimeZone.current, Locale.current, UUID(),
     import GRDB, or import SwiftUI.
   - .github/workflows/ci.yml: swift test on macOS; build and test AsKeptCore in a
     Linux Swift container; run the purity script.

Completion criteria
   - `swift test` passes locally from Packages/AsKeptKit.
   - The purity script passes, and fails when a forbidden symbol is introduced.
   - No file outside the paths above is created.
   - Report anything in the plan that proved wrong or ambiguous while implementing,
     rather than silently deviating from it.
```
