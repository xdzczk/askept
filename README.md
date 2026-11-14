# AsKept

AsKept is a local record of a physical property. It keeps the house, its spaces and systems, the components in them, the work done on them, and the documents that belong with that history. The record is meant to stay readable for decades, including by tools other than AsKept.

The record lives on the device where it was created. AsKept has no account and does not send the record anywhere. Carrying a copy to another device is a separate record: editing one does not change the other.

## Status

The repository foundation, the civil-date primitives, the in-memory record model, the maintenance engine, and the SQLite record store are implemented and tested. The demo property loads, and its Now summary on 1 November 2026 is covered by a test. The app shell can create a property, edit its spaces, systems, and components, and find them again after a relaunch. There is no archive reader yet.

The bundle identifier `provisional.askept.app` and the document type `provisional.askept.record` in `App/Config/Base.xcconfig` are provisional. They are not a domain chosen for the project. Replace them in `App/Config/Local.xcconfig` before a file leaves this machine. The implementation plan is `docs/IMPLEMENTATION_PLAN.md`. Schedule results are specified in `spec/maintenance-schedules.md`. The database schema is `docs/schema/schema.sql`.

## Tests

From the repository root:

```sh
swift test --package-path Packages/AsKeptKit
Scripts/check-core-purity.sh
xcodebuild -project App/AsKept.xcodeproj -scheme AsKept -destination 'platform=macOS' test
```

The date tests read `spec/test-vectors/` and do not use the machine's clock, time zone, or locale.

## Licence

Three different terms apply, and they are not interchangeable.

- **Code** in this repository, including `spec/tools/` when it exists, is under the Unlicense. See the root `LICENSE`.
- **The As-Kept Record Specification** — the text, schemas, test vectors, and example archives under `spec/` — is published under CC0 1.0. See `spec/LICENSE`.
- **The AsKept name, logo, application icon, and other brand assets** are covered by neither. They are all rights reserved. See `Branding/LICENSE` and `TRADEMARKS.md`.
