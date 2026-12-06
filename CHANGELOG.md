# Changelog

All notable changes to this project will be documented in this file.

The format is based on [Keep a Changelog](https://keepachangelog.com/en/1.0.0/),
and this project adheres to [Semantic Versioning](https://semver.org/spec/v2.0.0.html).

The marketing version in the Xcode project is 0.1.0. This file starts with the repository layout used by the other projects. Earlier history is in git. No version has been tagged.

## [Unreleased]

### Added

- Native document intake from Files, Photos, camera, drag and drop on Mac, and paste. Documents can link to multiple objects and events and open in Quick Look.
- Editable warranties, contractor details and relationships, component replacement lineage, and a property dossier.
- Verified snapshot and blob fingerprints in the independent archive validator.
- Floor Plan identity and wordmark, Architectural Neutral palette, native Icon Composer app icon, and registered `.askept` document artwork.

- A local property record: structure, history, maintenance, documents, search, and a portable `.askept` copy.
- An optional age v1 passphrase wrapper for a copy. The passphrase is not stored.
- Repository guides: README, documentation index, contributing guide, code of conduct, changelog, and issue and pull request templates.

### Changed

- The adaptive property dossier and Now lead with property identity and maintenance context. Timeline and Documents use toolbar filters. Mac Search uses the native field editor, and the iPad dossier adapts to compact and regular windows.
- First launch introduces the home record before the local storage promise.
- Timeline and event entry preserve date precision and present costs as human amounts. Maintenance editors preview dates before saving.
- Search opens the matched item, and the v3 SQLite migration fills in the updated search index for existing records.
- Settings separates local reminders, copy and restore, verification, and destructive deletion.

- Archive and age payloads stream through files. Stored ZIP64 entries support large copies, with independent manifest, blob, and schema verification.
- Passphrase copies use Swift Crypto with the standard age work factor (256 MiB main allocation) and a 257 MiB KDF limit.
- The Xcode application builds and runs unit tests in CI for macOS and iOS Simulator.
- Ordinary edits write the affected rows and search entries after normal validation. Archive import continues to write a complete verified snapshot.
- Failure reports in the system log use an operation name and an error code. Record contents stay out of the log.
- SwiftLint and SwiftFormat configuration match the repository, and the macOS CI job runs both.
- Hosted CI runs once per pull request. Pushes run only on `main`. The app jobs keep the test result bundle when tests fail. On 6 December 2026 every job passed, including the Mac and iOS Simulator UI tests.

### Fixed

- Names in the property dossier sort in the reader's locale, so "Room 2" stays before "Room 10" and "Ā" is not filed after "Z".
- Retiring a component stores the event title supplied by the app instead of a fixed English sentence.
- The property switcher is a menu, so its options stay reachable through accessibility on iOS 26.
- Mac UI tests launch with defaults pairs before flags and from clean window state, so the library window opens on a machine with no saved windows. Taps by title stay out of the Touch Bar.
- The maintenance rule sheet stays within a short Mac window, so Save remains on screen. UI tests type a field again when a keyboard interruption cuts the first entry short.
- Restore now asks before replacing a record and publishes a verified replacement atomically. A failed import preserves the existing record.
- Held records stay read-only, stop maintenance reminders immediately, and rebuild on launch when the reader understands the retained document.
- Skip previews use the actual action date and match the saved schedule outcome.
- A missing, damaged, or mismatched property database remains separately listed with retry and recovery guidance. Other properties and their reminders remain available.
- Restore uses a transactionally updated local revision to detect intervening edits and replacements. The user reviews the refreshed collision before any replacement.
- Retirement and replacement pause every old maintenance rule. Carried rules begin separately and preserve the original work history.
- Reference archive readers cap ZIP entry counts and JSON structure before parsing. File-backed staging checks available capacity and publishes only completed outputs.
- Archive readers reject duplicate decoded JSON members and unpaired Unicode surrogate escapes. When Swift cannot represent scalar-distinct member names faithfully, the held record keeps the original documents for re-export.
- Physical iPhone builds inherit the optional local signing team and signing settings.
