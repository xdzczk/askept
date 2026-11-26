# Changelog

All notable changes to this project will be documented in this file.

The format is based on [Keep a Changelog](https://keepachangelog.com/en/1.0.0/),
and this project adheres to [Semantic Versioning](https://semver.org/spec/v2.0.0.html).

The marketing version in the Xcode project is 0.1.0. This file starts with the repository layout used by the other projects. Earlier history is in git. No version has been tagged.

## [Unreleased]

### Added

- A local property record: structure, history, maintenance, documents, search, and a portable `.askept` copy.
- An optional age v1 passphrase wrapper for a copy. The passphrase is not stored.
- Repository guides: README, documentation index, contributing guide, code of conduct, changelog, and issue and pull request templates.

### Changed

- Archive and age payloads stream through files. Stored ZIP64 entries support large copies, with independent manifest, blob, and schema verification.
- Passphrase copies use Swift Crypto with the standard age work factor (256 MiB main allocation) and a 257 MiB KDF limit.
- The Xcode application builds and runs unit tests in CI for macOS and iOS Simulator.

### Fixed

- Restore now asks before replacing a record and publishes a verified replacement atomically. A failed import preserves the existing record.
- Held records stay read-only, stop maintenance reminders immediately, and rebuild on launch when the reader understands the retained document.
- Skip previews use the actual action date and match the saved schedule outcome.
