# AsKept

AsKept is a local record of a physical property. It keeps the house, its spaces and systems, the components in them, the work done on them, and the documents that belong with that history. The record is meant to stay readable for decades, including by tools other than AsKept.

The record lives on the device where it was created. AsKept has no account and does not send the record anywhere. Carrying a copy to another device is a separate record: editing one does not change the other.

## Status

The record can be created, maintained, searched, and copied. History keeps the precision of a date, including a year with no month. Maintenance can be logged or skipped, and reminders on this device follow the planner. Documents are stored by their SHA-256. An `.askept` file is a ZIP of `record.json` and those documents. A file this version does not fully understand is held and is not edited. Search is an FTS5 index. A copy can be wrapped with an age passphrase; an unencrypted copy says so, and a forgotten passphrase cannot be recovered. Two weeks of use on a real house, and a TestFlight build, are still to be done by hand.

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
