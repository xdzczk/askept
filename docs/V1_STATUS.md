# AsKept V1 completion and validation

V1 engineering and the approved Floor Plan branding and visual refinement are integrated in the release candidate. The engineering branch started at `42b9c3e1ba8cfcbca56518ad0ace76dc9bc724ce`, the merge of PR #1. The implementation was checked against section L, the critical tests in section J, the attachment lifecycle in section F, the draft exchange specification, and the real-device checklist. [Implementation plan](IMPLEMENTATION_PLAN.md) · [Exchange specification](../spec/askept-format.md) · [Device checks](REAL_DEVICE_VALIDATION.md)

## Milestones

| Milestone | At the PR #1 merge | Release candidate |
| --- | --- | --- |
| M0 Foundation | Project layout, decisions, Swift package, guard scripts, and CI jobs in place. The post-merge run stopped before runner assignment. | App and test source groups now track the filesystem. Existing CI jobs and guards are retained. Hosted status depends on the Actions account. |
| M1 Domain primitives | Civil and partial dates, instants, money, identifiers, open vocabularies, snapshots, and reference validation implemented. | Complete in code and package tests. Money entry stays in the app and converts directly to exact integer amounts. |
| M2 Maintenance engine | Pure engine, worked examples, invariants, Now summary, and reminder planner implemented. | Complete in code and vector tests. Schedule semantics remain the same. The app previews all three schedules using the engine. |
| M3 Store | One database per property, writes, migrations, observation, hold rules, and demo in place. Rule creation with an initial work event used two transactions. | Rule and initial event commit together. Schema v5 records logical modification time alongside the revision token. Ordinary writes preserve property identity. Frozen v1 still migrates with history intact. Library enumeration isolates missing, unreadable, and mismatched records. |
| M4 App and Property | First-run actions, navigation, basic structure editing, and component detail existed. | Product-first launch, property dossier, space and system hierarchy, detail and edit forms, multi-membership, component identity, optional installation events, and replacement lineage with optional rule carry-forward. The physical iPhone and Mac relaunch check is pending. |
| M5 History | Precision, chronology, event edits, and deletion in place. Entry exposed integer minor units and held events lacked detail navigation. | Browse event details including in held records, enter human amounts, backfill at the recorded precision, filter and page the Timeline, attach from event entry, and confirm destructive deletion. |
| M6 Maintenance | Core and local-reminder adapter existed. Entry exposed schedule internals, warranty workflow was absent, and Now showed raw phases. | Create, preview, edit, pause, and delete known rules. Log and Skip show the resulting schedule and keep the evidence distinction. Now shows dates, warranty expiries, and copy freshness. Real notification delivery is a device check. |
| M7 Attachments | File ingestion, blob verification, and store relationships existed. | Files, Photos, iPhone camera, Mac drop, and paste feed owned storage. Document detail supports metadata, links, unlinking, Quick Look, and rebuildable thumbnails. Shared-invoice integration tests cover source removal, link and component deletion, rebuilding thumbnails, and named corruption. Physical input and preview checks remain on the checklist. |
| M8 Copies | ZIP64, validation, staged replacement, Keep Both, held behavior, and fixture coverage existed. | Restore uses a transactional revision check at publication. Swift and Python reject duplicate JSON members, including escaped names that decode identically. The independent validator provides verified snapshot and blob fingerprints. The format remains draft. The physical iPhone and Mac restore gate remains pending. |
| M9 Search | FTS5 and safe prefix queries existed. Rows had no destinations, and contractor website and address were missing. | All seven result types have destinations. Search is grouped, debounced, and keyboard accessible on Mac. Tests cover every indexed demo field, filenames without titles, diacritics, prefixes, and hostile syntax. |
| M10 Release hardening | Privacy and sandbox guards, sample in release, and early performance check existed. Error presentation and catalogue coverage were partial. | Copy and integrity feedback, form error handling, accessibility labels and shortcuts, English catalogues, product UI tests, and read and write regression bounds are in place. Hosted CI passed on 6 December 2026. Physical accessibility, two weeks of real use, and a signed TestFlight build remain release gates. |
| M11 Encrypted copies | Streamed age v1, passphrase UI, resource limits, and CLI interoperability existed. | App coverage includes a wrong-passphrase retry and complete restore. Reference age interoperability passes in both directions. Low-memory physical iPhone validation at work factor 18 remains pending. |

## Actions scheduling

Runs on 26 and 27 November 2026 stopped before any step because of a GitHub Actions spending limit: the [PR #1 merge workflow](https://github.com/xdzczk/askept/actions/runs/45898918302), the [development baseline](https://github.com/xdzczk/askept/actions/runs/45965609403), and the first attempts on PR #2 and PR #3. The [PR #1 workflow](https://github.com/xdzczk/askept/actions/runs/45897145769) was green before the merge.

Hosted runners did execute on 2 December 2026. On [PR #4](https://github.com/xdzczk/askept/actions/runs/46888263762) the macOS and Linux package jobs passed. The app jobs failed: every macOS UI test stopped at launch with "The library window did not appear", and one iOS UI test could not find the sample property in the toolbar picker. The [merge to main](https://github.com/xdzczk/askept/actions/runs/46014004359) shows the same macOS UI failure. Those runs used Xcode 26.6 on macOS 26, while the local record below used Xcode 27.2.

On 6 December 2026 the [run for `a466e4c`](https://github.com/xdzczk/askept/actions/runs/47648738473) passed the Linux and macOS package jobs, including SwiftLint and SwiftFormat, and the iOS Simulator app job with 28 app tests and all 8 iPhone UI cases. The property switcher is now a menu with one identifier per property, which cleared the iOS failure. The macOS app job passed its 28 app tests and failed all 8 UI cases at the same launch check.

The cause was the UI test's launch arguments. AppKit pairs each dashed argument with the one after it and opens a leftover argument as a file, and a launch that opens a file skips the default window. `--temporary-library` took `-remindersEnabled` as its value and left `NO` over, so the hosted app showed a menu bar and no window. Local runs showed a window because macOS restored one from saved state; a clean runner has none. The tests now pass defaults pairs before flags and launch the Mac app with saved state and unknown-argument opening turned off. The launch check reports the accessibility hierarchy when it fails, and the app jobs keep the test result bundle when tests fail.

On the [run for `fa0ab1b`](https://github.com/xdzczk/askept/actions/runs/47654085874) the package jobs and the iOS Simulator app job passed, and 7 of the 8 macOS UI cases passed. The eighth clicked the Touch Bar copy of an alert's Cancel button, which the hosted Mac exposes. Lookups by title now search outside the Touch Bar. The next two runs stopped before any step because of the GitHub Actions billing limit. Making the repository public removed that limit.

The [run for `91984b8`](https://github.com/xdzczk/askept/actions/runs/47683325766) passed every job. Two further fixes were in that revision. The schedule form is taller than a short window, so Save sat below the hosted Mac's window; the sheet now keeps its buttons on screen, and the Mac UI test opens that short window. On iOS, a keyboard interruption cut "Oak House" to "Oak Hou"; text entry types the field again when the first attempt is short. The [merge to main](https://github.com/xdzczk/askept/actions/runs/47685421087) passed the same four jobs. The iPad orientation change then passed on [PR #4](https://github.com/xdzczk/askept/actions/runs/47685459440) and merged. Pull requests run the workflow once; pushes run it only on `main`.

## Local verification

The integrated app and package sources at `a0f97cfc1c0d1315ab8908e1c98ee229b44fbfc8` passed local validation on Xcode 27.2 and Swift 6.4.2. Linux used arm64 Swift 6.2.4. The existing unavailable-record UI case also ran on iPad with the iPad-aware destination helper.

| Check | Integrated candidate |
| --- | --- |
| Swift package | macOS build and 105 tests passed in the standard environment and with `TZ=Pacific/Kiritimati` and `LC_ALL=fa_IR.UTF-8`. Linux build and 105 tests passed with `TZ=Pacific/Kiritimati`. |
| Archive and guards | Core purity, no-network, copy-language, JSON Schemas, ZIP64 and 12 independent Python tests passed. Swift and Python agreed on 7 accepted and 28 rejected archives. The reference age CLI round trips passed in both directions on macOS and Linux. |
| Performance | Both Debug and Release regression tests passed. The verified 12.1 MB copy took about 0.24 s to export, 0.92 s to restore, and 0.11 s to cold open in Release. |
| macOS | Debug build, 27 app tests, all 8 UI cases in a single desktop run, and arm64 Release build passed. |
| iPhone | Simulator build, 27 app tests, and all 8 iPhone UI cases passed on iOS 27.0. |
| iPad | The iPadOS 27.0 simulator passed the regular portrait, landscape, and resized compact layout tests, Light and Dark visual navigation, and unavailable-property switching and retry. |
| Release configuration | Unsigned generic iOS archive and macOS build with linker ad hoc signing. Both contain the 0.1.0 (1) metadata, provisional identifiers, deployment target 26.0, privacy manifest, and approved native icons. The documented signing overrides resolved on the device SDK in Debug and Release. |

The fictional sample screens were compared with the approved gallery on Mac, iPhone, and iPad. The simulator emitted a forward-looking iPad orientation warning for the existing configuration. Portrait and landscape tests passed. [Visual review](../Branding/review/README.md) · [CI workflow](../.github/workflows/ci.yml)

To reproduce the archive:

```sh
xcodebuild -project App/AsKept.xcodeproj -scheme AsKept -configuration Release \
  -destination 'generic/platform=iOS' -archivePath /tmp/AsKept-RC.xcarchive \
  CODE_SIGNING_ALLOWED=NO -disableAutomaticPackageResolution archive
```

Simulator tests exercise lifecycle, edits, maintenance, documents, and damaged-record handling. The [physical-device checklist](REAL_DEVICE_VALIDATION.md) records separate gates for notifications, accessibility, Files and camera, large originals, low storage, iPhone and Mac restore, and work-factor-18 memory pressure.

## Data-integrity decisions

- The library checks an existing database read-only for identity, integrity, and logical validity before opening it for normal use. A missing or unreadable database keeps its directory UUID as its safe identity. Other properties remain available. A newer database takes a read-only path, and a held database retains its original copy documents.
- SQLite commits a new revision token and the injected clock's instant together for each logical mutation. A rejected or no-op write, reopen, checkpoint, or index rebuild leaves both values alone. Before publishing a replacement the Store compares the token under the record lock, retires existing handles, and exchanges the directory atomically. Two writes in the same clock tick get separate tokens.
- An initialized Store accepts snapshots for its existing property only. A staged database receives its initial identity once. New copies, replacements, clones, held installations, and the v5 migration start with the latest known `updated_at` among surviving entities. Creation starts with the new property's own timestamp. These dates estimate the last known content edit and may omit changes that left no surviving entity, such as deletions. Archived entity dates stay intact. A hold lifted on the same device preserves its local logical date. Legacy held databases stay read-only and derive the same fallback without migration. Schema v5 preserves existing v4 tokens. Held databases from before v4 still use file identity and a content digest for the revision check.
- The logical modification time and the revision token stay in SQLite. The collision dialog labels the archive export time separately, since a recent export can contain older information. The copy's export date and the device's installation time never become its logical edit date.
- Mac windows share the library and open-store cache. A window observing a replaced or deleted store stops displaying its snapshot and offers a retry. The library starts when its window appears.
- Automatic reminders are removed per property when its record cannot be evaluated. Retiring a component pauses its rules and preserves linked work. A carried rule starts with a distinct identity, while older records containing active rules for retired components are filtered at evaluation time.
- Blob garbage collection considers only unreferenced, aged files at canonical hash paths and ignores linked directories. Intake verifies existing content before reusing it. Local data can still be lost through device failure, so the release checklist includes a verified restore on a second device.

## Performance regression bounds

The package performance test builds a deterministic fixture with 5,000 events and 2,000 attachments, then measures opening a fresh store and reading its snapshot, reading Now, preparing 100 Timeline entries, a prefix search, and document metadata grouping and filtering. Fixture generation is outside the measured operations. The attachment rows share a small blob. Document list preparation reads metadata, and the live UI only requests thumbnails for mounted rows.

| Operation | Maximum per test on CI | Example on a Mac with Swift 6.4 |
| --- | ---: | ---: |
| Open and read | 10 s | 175 ms |
| Read Now | 10 s | 172 ms |
| First Timeline page | 3 s | 24 ms |
| Prefix search | 3 s | Under 1 ms |
| Prepare Documents | 3 s | Under 1 ms |

The bounds allow for shared runner contention. Search resolves titles in SQL for matched rows, and maintenance groups linked resolutions by rule once per snapshot.

The write benchmark adds 300 components and maintenance rules to a similar fixture with 5,000 events, 2,000 attachments, rooms, circuits, and representative document names and links. It prepares the fixture before the measurements and truncates WAL before each operation. Both runs used a Mac16,7 with 24 GiB, macOS 27.0.1, Swift 6.4, and a Debug build. Candidate elapsed times include concurrent local build activity. WAL is shown in KiB and measures bytes generated by the operation.

| Operation | Before, ms | Candidate, ms | Before WAL, KiB | Candidate WAL, KiB |
| --- | ---: | ---: | ---: | ---: |
| Add event | 706 | 232 | 4,522 | 56 |
| Edit event | 668 | 239 | 4,728 | 64 |
| Log maintenance | 657 | 241 | 4,527 | 56 |
| Skip occurrence | 666 | 248 | 4,752 | 68 |
| Update component | 658 | 871 | 4,611 | 4,434 |
| Add attachment | 664 | 298 | 4,752 | 48 |
| Link attachment | 654 | 347 | 4,635 | 44 |
| Update rule | 656 | 1,170 | 4,836 | 4,744 |
| Delete event | 661 | 1,486 | 4,535 | 4,631 |
| Rebuild search | 303 | 422 | 1,267 | 1,267 |
| Import snapshot | 447 | 691 | 4,567 | 4,635 |

The candidate's SQLite main file grew by 496 KiB on the rule update and stayed the same size on the other measured operations. The candidate command reported a peak resident set of about 339 MiB for the run that included rebuilding the test product. This is a whole-command measurement. That table is from before ordinary edits wrote only the changed rows, which is why a component update, a rule update, and an event deletion still produced about 4 MiB of WAL.

Every ordinary edit still validates the complete logical snapshot, then writes the rows and search entries that differ. Import and first installation still replace the database. The write benchmark now treats component updates, rule updates, and event deletion as incremental, and caps WAL at 512 KiB for those operations together with event addition, edits, Log, Skip, attachment intake, and linking. A later Debug run of the same benchmark stayed inside that cap: a component update wrote 49,472 bytes of WAL, a rule update 24,752 bytes, and an event deletion 70,072 bytes. Import still rewrote the database, about 4.6 MiB of WAL. Those incremental writes took about 0.21–0.26 seconds in that Debug run.

### Final correction measurements

The same Mac and fixture were used to measure the reviewed Store and the corrected Store. Times are in seconds. The corrected transfer run adds an 8 MiB file to the fixture and verifies a complete file-backed copy, restore, and cold library open.

| Operation | Reviewed Debug | Corrected Debug | Corrected Release |
| --- | ---: | ---: | ---: |
| Six incremental writes | 0.219–0.263 | 0.216–0.222 | 0.048–0.059 |
| Update a component | 0.817 | 0.767 | 0.311 |
| Update a maintenance rule | 0.785 | 0.776 | 0.313 |
| Delete an event | 0.785 | 0.776 | 0.316 |
| Import a complete snapshot into the same Store | 0.574 | 0.764 | 0.317 |
| Export the 12.1 MB copy | | 0.836 | 0.268 |
| Verify and restore the copy | | 1.965 | 0.790 |
| Cold open and read the restored copy | | 0.435 | 0.105 |

These figures are from before ordinary edits wrote only the changed rows. Each measured write generated the same WAL bytes as the reviewed Store. The six incremental writes generated 45,352–70,072 bytes each. Same-Store snapshot import now compares with the stored snapshot to preserve the revision and date on a no-op. The current write benchmark caps WAL at 512 KiB for every ordinary edit, including component updates, rule updates, and event deletion. Physical iPhone performance remains a device check.

## Dependency and platform audit

| Dependency | Pinned version | Role and license |
| --- | --- | --- |
| GRDB.swift | 7.12.0 | MIT. The Store uses GRDB and system SQLite. [Upstream](https://github.com/groue/GRDB.swift/releases/tag/v7.12.0) |
| Swift Crypto | 5.1.2 | Apache-2.0. CryptoExtras supplies scrypt. The pin includes the upstream maximum-memory handling fix. [Advisory](https://github.com/apple/swift-crypto/security/advisories/GHSA-c24m-vphm-p22w) |
| Swift ASN.1 | 1.7.5 | Apache-2.0. Resolved transitively through Swift Crypto. The pin is newer than the upstream BER and DER parser fix. [Advisory](https://github.com/apple/swift-asn1/security/advisories/GHSA-w8xv-rwgf-4fwh) |
| miniz | 3.1.1 | MIT. Vendored ZIP and ZIP64 implementation. [License](../Packages/AsKeptKit/Sources/Miniz/LICENSE) |

The package remains in Swift 6 language mode and builds without Apple frameworks on Linux. The app uses native frameworks, with user-selected file access and no outgoing network entitlement on macOS.

## Product limits to validate in use

- One event has one subject and one optional cost. A shared invoice can link to several events or components. The amount can stay on the event where the full bill belongs.
- A replacement can carry active understood rules forward. The original rules are paused and keep their linked events. The replacement starts with independent rules and no inherited evidence.
- A warranty document links to its component and is marked Warranty. Multiple warranty entries for the same component share that document context.
- Edited copies stay in their separate device libraries. Restore is an explicit copy operation with collision handling. A held record retains its source format and gives no maintenance guidance.
- Verify record checks the database and attachment bytes. Release readiness also requires a copy restored on a second device and the time in use specified by the plan.
- Post-V1 scope remains deferred under the implementation plan, including automatic exports, jobs, observations with open state, weather, sharing, sync, and extraction.

## Remaining release gates

- Permanent owner-approved bundle and document identifiers, Apple Developer signing, App Store Connect configuration, and TestFlight distribution.
- Physical iPhone and Mac validation, manual VoiceOver checks, real notification delivery, large-file and low-storage behavior, and scrypt memory-pressure testing.
- Two weeks of real-property use with verified independent copies. Keep the exchange specification in draft until the V1 gates are met.

## Release identifiers and TestFlight

Choose the permanent bundle identifier and document type identifier before distribution. The [physical-device checklist](REAL_DEVICE_VALIDATION.md) covers setting the identifiers and the Apple Developer team in the ignored `App/Config/Local.xcconfig`, enabling automatic signing for physical iPhone builds, and moving verified test copies between app containers.

With the owner’s Apple Developer team and an App Store Connect record, archive the shared AsKept scheme for a generic iOS device using Release, then validate and distribute the signed build in Xcode Organizer. Confirm the build appears in TestFlight and install it on the devices in the checklist. The unsigned Release archive checks the build path. The approved Icon Composer app icon and `.askept` document assets ship in the project. Verify the registered artwork in Finder and Files during physical-device testing. Signing, upload, and use of a signed build require the owner’s access.
