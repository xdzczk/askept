# AsKept V1 completion and validation

This branch started at `42b9c3e1ba8cfcbca56518ad0ace76dc9bc724ce`, the merge of PR #1. The implementation was checked against section L, the critical tests in section J, the attachment lifecycle in section F, the draft exchange specification, and the real-device checklist. [Implementation plan](IMPLEMENTATION_PLAN.md) · [Exchange specification](../spec/askept-format.md) · [Device checks](REAL_DEVICE_VALIDATION.md)

## Milestones

| Milestone | At the PR #1 merge | On this branch |
| --- | --- | --- |
| M0 Foundation | Project layout, decisions, Swift package, guard scripts, and CI jobs in place. The post-merge run stopped before runner assignment. | App and test source groups now track the filesystem. Existing CI jobs and guards are retained. Hosted status depends on the Actions account. |
| M1 Domain primitives | Civil and partial dates, instants, money, identifiers, open vocabularies, snapshots, and reference validation implemented. | Complete in code and package tests. Money entry stays in the app and converts directly to exact integer amounts. |
| M2 Maintenance engine | Pure engine, worked examples, invariants, Now summary, and reminder planner implemented. | Complete in code and vector tests. Schedule semantics remain the same. The app previews all three schedules using the engine. |
| M3 Store | One database per property, writes, migrations, observation, hold rules, and demo in place. Rule creation with an initial work event used two transactions. | All existing record operations remain available. Rule and initial event now commit together. The v3 migration backfills the derived search index. Frozen v1 still migrates with history intact. |
| M4 App and Property | First-run actions, navigation, basic structure editing, and component detail existed. | Product-first launch, property dossier, space and system hierarchy, detail and edit forms, multi-membership, component identity, optional installation events, and replacement lineage with optional rule carry-forward. The physical iPhone and Mac relaunch check is pending. |
| M5 History | Precision, chronology, event edits, and deletion in place. Entry exposed integer minor units and held events lacked detail navigation. | Browse event details including in held records, enter human amounts, backfill at the recorded precision, filter and page the Timeline, attach from event entry, and confirm destructive deletion. |
| M6 Maintenance | Core and local-reminder adapter existed. Entry exposed schedule internals, warranty workflow was absent, and Now showed raw phases. | Create, preview, edit, pause, and delete known rules. Log and Skip show the resulting schedule and keep the evidence distinction. Now shows dates, warranty expiries, and copy freshness. Real notification delivery is a device check. |
| M7 Attachments | File ingestion, blob verification, and store relationships existed. | Files, Photos, iPhone camera, Mac drop, and paste feed owned storage. Document detail supports metadata, links, unlinking, Quick Look, and rebuildable thumbnails. Shared-invoice integration tests cover source removal, link and component deletion, rebuilding thumbnails, and named corruption. Physical input and preview checks remain on the checklist. |
| M8 Copies | ZIP64, validation, staged replacement, Keep Both, held behavior, and fixture coverage existed. | Copy wording, verification, dates and restore tests cover independent local libraries. The validator provides verified snapshot and blob fingerprints. The phone export to physical Mac restore gate remains pending. |
| M9 Search | FTS5 and safe prefix queries existed. Rows had no destinations, and contractor website and address were missing. | All seven result types have destinations. Search is grouped, debounced, and keyboard accessible on Mac. Tests cover every indexed demo field, filenames without titles, diacritics, prefixes, and hostile syntax. |
| M10 Release hardening | Privacy and sandbox guards, sample in release, and early performance check existed. Error presentation and catalogue coverage were partial. | Copy and integrity feedback, form error handling, accessibility labels and shortcuts, English catalogues, product UI tests, and all five synthetic-record operations are in place. Hosted UI checks, physical accessibility, two weeks of real use, and a signed TestFlight build remain release gates. |
| M11 Encrypted copies | Streamed age v1, passphrase UI, resource limits, and CLI interoperability existed. | App coverage includes a wrong-passphrase retry and complete restore. Reference age interoperability passes in both directions. Low-memory physical iPhone validation at work factor 18 remains pending. |

## Actions scheduling

GitHub reports that the [post-merge workflow](https://github.com/xdzczk/askept/actions/runs/45898918302) failed because recent account payments failed or the Actions spending limit needs to be increased. All four jobs exposed zero steps. The macOS capacity notice separately warns about possible queue delays. The [preceding pull request run](https://github.com/xdzczk/askept/actions/runs/45897145769) and the [preceding push run](https://github.com/xdzczk/askept/actions/runs/45897137715) passed on the identical tree `1a2db44ebd9bba5d525a4c5ccbc55fe037ee696a`. An Actions billing owner needs to restore access to hosted runners.

## Performance regression bounds

The package performance test builds a deterministic fixture with 5,000 events and 2,000 attachments, then measures opening a fresh store and reading its snapshot, reading Now, preparing 100 Timeline entries, a prefix search, and document metadata grouping and filtering. Fixture generation is outside the measured operations. The attachment rows share a small blob. Document list preparation reads metadata, and the live UI only requests thumbnails for mounted rows.

| Operation | Maximum per test on CI | Example on a Mac with Swift 6.4 |
| --- | ---: | ---: |
| Open and read | 10 s | 175 ms |
| Read Now | 10 s | 172 ms |
| First Timeline page | 3 s | 24 ms |
| Prefix search | 3 s | Under 1 ms |
| Prepare Documents | 3 s | Under 1 ms |

The bounds allow for shared runner contention. SQLite writes still use the established snapshot transaction and index rebuild. Search resolves titles in SQL for matched rows, and maintenance groups linked resolutions by rule once per snapshot.

## Product limits to validate in use

- One event has one subject and one optional cost. A shared invoice can link to several events or components. The amount can stay on the event where the full bill belongs.
- A replacement can carry active understood rules forward. The original rules are paused and keep their linked events. The replacement starts with independent rules and no inherited evidence.
- A warranty document links to its component and is marked Warranty. Multiple warranty entries for the same component share that document context.
- Edited copies stay in their separate device libraries. Restore is an explicit copy operation with collision handling. A held record retains its source format and gives no maintenance guidance.
- Verify record checks the database and attachment bytes. Release readiness also requires a copy restored on a second device and the time in use specified by the plan.
- Post-V1 scope remains deferred under the implementation plan, including automatic exports, jobs, observations with open state, weather, sharing, sync, and extraction.

## Release identifiers and TestFlight

Choose the permanent bundle identifier and document type identifier before distribution. Copy `App/Config/Local.xcconfig.example` to `App/Config/Local.xcconfig`, set `ASKEPT_BUNDLE_IDENTIFIER`, `ASKEPT_DOCUMENT_TYPE`, and `DEVELOPMENT_TEAM`, then inspect the built `Info.plist` for the selected bundle and registered document type. Changing the bundle identifier gives the build a separate app container. Carry any test property into it using a verified copy.

With the owner’s Apple Developer team and an App Store Connect record, archive the shared AsKept scheme for a generic iOS device using Release, then validate and distribute the signed build in Xcode Organizer. Confirm the build appears in TestFlight and install it on the devices in the checklist. The unsigned Release archive checks the build path. The app includes a neutral build icon. The owner can replace it with approved artwork before distribution. Signing, upload, and use of a signed build require the owner’s access.
