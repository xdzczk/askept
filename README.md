<h1>
  <picture>
    <source media="(prefers-color-scheme: dark)" srcset="Branding/logo/askept-lockup-dark.svg">
    <img alt="AsKept" width="244" src="Branding/logo/askept-lockup-light.svg">
  </picture>
</h1>

[![CI](https://github.com/xdzczk/askept/actions/workflows/ci.yml/badge.svg)](https://github.com/xdzczk/askept/actions/workflows/ci.yml)
[![Swift 6.2](https://img.shields.io/badge/swift-6.2-F05138?logo=swift&logoColor=white)](https://swift.org)
[![iOS 26](https://img.shields.io/badge/iOS-26-000000?logo=apple&logoColor=white)](https://developer.apple.com/ios/)
[![macOS 26](https://img.shields.io/badge/macOS-26-000000?logo=apple&logoColor=white)](https://developer.apple.com/macos/)

**AsKept is the living record of your home.** It keeps the house, its spaces and systems, the components in them, the work done on them, and the documents that belong with that history. The record is meant to stay readable for decades, including by tools other than AsKept.

The record lives on the device where it was created. AsKept has no account and does not send the record anywhere. A copy carried to another device is a separate record. Later edits stay on the device where you make them.

## Table of contents

- [At a glance](#at-a-glance)
- [Features](#features)
- [Status](#status)
- [Architecture](#architecture)
- [Tech stack](#tech-stack)
- [Quick start](#quick-start)
- [Project structure](#project-structure)
- [Testing](#testing)
- [CI](#ci)
- [Documentation](#documentation)
- [Contributing](#contributing)
- [Licence](#licence)

## At a glance

| Area | Value |
| --- | --- |
| App | iPhone, iPad, and Mac using SwiftUI |
| App deployment | iOS 26.0 and macOS 26.0 |
| Package | `Packages/AsKeptKit`, Swift tools 6.2, language mode Swift 6 |
| Package platforms | macOS 15 and iOS 18 |
| Store | One SQLite database per property, through GRDB |
| Copy | `.askept` ZIP, optionally wrapped in an age passphrase file |
| Marketing version | 0.1.0, untagged |
| Identifiers | `provisional.askept.app` and `provisional.askept.record`, until replaced locally |

## Features

On iPhone and in compact iPad windows, the sections are tabs. Mac and regular-width iPad windows use a sidebar.

| Surface | What it holds |
| --- | --- |
| Now | Due work, upcoming dates, expiring warranties, and a reminder to make a fresh copy |
| Property | A house dossier with browsable spaces, systems, components, contractors, and warranties |
| Timeline | Dated work and changes, including historical entries entered with only a year or month |
| Documents | Invoices, photos, and manuals with previews and links to the property, objects, and events |
| Search | Find a record by the names, serial numbers, model prefixes, notes, or filenames you remember |

Attach with Files, Photos, the iPhone camera, Mac drag and drop, or paste. The record owns the attached bytes. One invoice can be linked in several places.

Settings holds reminders for this device, verification, a sample property, and export and restore. Encrypted copies use an age v1 passphrase. A forgotten passphrase cannot be recovered.

A copy with unfamiliar structure opens read-only and retains the original documents and blobs for re-export. A held record gives no maintenance guidance or reminders. When an updated reader understands the copy, it rebuilds the editable record on launch.

If a local database is missing or unreadable, its property is listed under Unavailable. Other properties still open. AsKept can retry the affected property after it is recovered, and a verified copy can be restored as a separate property. If the local record changes during a restore decision, AsKept asks you to review it again before replacing it.

## Status

The V1 candidate combines the completed engineering workflows with the approved Floor Plan identity, native app and document icons, and refined Light and Dark layouts. The exchange format remains a draft until the V1 release gates are met. [Brand guidelines](Branding/guidelines.md) · [Visual review](Branding/review/README.md)

- **M7 Documents** includes original file intake, shared links, editable metadata, Quick Look, and disposable thumbnails. Physical camera, file-provider, and preview checks remain on the release checklist.
- **M8 and M11 copies** have automated coverage for staged restore, held recovery, ZIP64, and age interoperability. The physical iPhone-to-Mac restore and age memory-pressure checks are pending.
- **M10 release hardening** includes realistic Store write benchmarks and regression tests for unavailable properties and stale restore attempts. Hosted CI and the physical-device checklist remain separate from local test results. Release requires a signed TestFlight build and two weeks of real-house use without a data fix.

The bundle identifier and document type in `App/Config/Base.xcconfig` are provisional. The owner can set both in the git-ignored `App/Config/Local.xcconfig`. [V1 status and release setup](docs/V1_STATUS.md) · [Real-device checklist](docs/REAL_DEVICE_VALIDATION.md)

## Architecture

The app is a SwiftUI shell over `Packages/AsKeptKit`.

```
AsKeptCore
    ├── AsKeptStore
    ├── AsKeptArchive
    └── AsKeptFixtures
askept-age → AsKeptArchive
AsKept (app) → Core + Store + Archive
```

- **Core** owns the record model, dates, schedules, and validation. It does not read the clock, the device time zone, the locale, or a random source, and it does not import the database or SwiftUI.
- **Store** owns one SQLite database per property, the write path, blobs, and search.
- **Archive** owns the `.askept` ZIP and the age passphrase wrapper.
- **Fixtures** owns the demo property.
- **askept-age** is a small command-line tool used to check that a file written here opens in the `age` program, and the other way around.
- **App** wires the clock, the library on disk, and the screens. Database work stays off the main actor.

Decisions are in [docs/IMPLEMENTATION_PLAN.md](docs/IMPLEMENTATION_PLAN.md) and [docs/adr/](docs/adr/).

## Tech stack

| Layer | Technology |
| --- | --- |
| UI | SwiftUI |
| Language | Swift 6 |
| Persistence | SQLite through GRDB 7.12.0 |
| Copy | Stored ZIP64 through miniz, optional age v1 passphrase wrapper through Swift Crypto |
| Modules | Swift Package Manager |
| Tests | Swift Testing for the package; XCTest for the app |

## Quick start

```bash
git clone https://github.com/xdzczk/askept.git
cd askept
open App/AsKept.xcodeproj
```

Select the **AsKept** scheme and a simulator, device, or My Mac, then run.

The package tests do not need the Xcode app:

```bash
swift test --package-path Packages/AsKeptKit
```

## Project structure

| Path | Purpose |
| --- | --- |
| `App/AsKept.xcodeproj` | App, unit-test, and UI-test targets. Links `Packages/AsKeptKit`. |
| `App/AsKept/` | SwiftUI shell, screens, and the local library. |
| `App/Config/` | Bundle identifier and document type. `Local.xcconfig` is git-ignored. |
| `Packages/AsKeptKit/` | Core, store, archive, fixtures, and the `askept-age` tool. |
| `spec/` | The record format, schedule specification, test vectors, and example archives. |
| `docs/` | Implementation plan, architecture decisions, and the schema. |
| `Scripts/` | Purity, network, copy, and age checks used by CI. |
| `Branding/` | Name, logo, and icon. These are not under the code licence. |

## Testing

From the repository root:

```bash
swift test --package-path Packages/AsKeptKit
Scripts/check-core-purity.sh
Scripts/check-no-network.sh
Scripts/check-copy.sh
python3 spec/tools/validate_askept.py spec/examples/demo-townhouse.askept
```

Date tests read `spec/test-vectors/` and do not use the machine's clock, time zone, or locale.

The app tests:

```bash
xcodebuild test \
  -project App/AsKept.xcodeproj \
  -scheme AsKept \
  -destination 'platform=macOS' \
  -only-testing:AsKeptTests \
  -skip-testing:AsKeptUITests
```

## CI

The CI workflow runs on GitHub-hosted runners for pull requests and for pushes to `main`. On 6 December 2026 the package jobs and the iOS Simulator app job passed, and 7 of the 8 macOS UI cases passed on the hosted macOS 26 runner. The fix for the eighth passes locally, and its hosted run is pending. [CI workflow](.github/workflows/ci.yml) · [V1 validation status](docs/V1_STATUS.md#actions-scheduling)

| Job | What it does |
| --- | --- |
| `macos` | Builds and tests the package, then tests again with `TZ=Pacific/Kiritimati` and a non-Gregorian locale. Runs SwiftLint, SwiftFormat, the purity, network, and copy checks, validates `spec/examples/demo-townhouse.askept`, and checks an age round trip. |
| `linux` | Package build and tests inside `swift:6.2`, with `TZ=Pacific/Kiritimati`, plus the guard scripts, archive validator, and age round trip. |
| `app` | Builds the shared AsKept scheme and runs app unit and product integration tests for macOS and iOS Simulator. Keeps the test result bundle when tests fail. |

The macOS package job checks both JSON Schemas against golden and Swift-written archives and checks that the independent validator rejects the corruption corpus.

## Documentation

| Document | Description |
| --- | --- |
| [docs/V1_STATUS.md](docs/V1_STATUS.md) | Milestone audit, performance bounds, and release gates. |
| [docs/README.md](docs/README.md) | Index of the plan, decisions, schema, and specification. |
| [docs/IMPLEMENTATION_PLAN.md](docs/IMPLEMENTATION_PLAN.md) | The decisions the code follows. |
| [spec/askept-format.md](spec/askept-format.md) | The `.askept` archive. Draft until version 1.0. |
| [spec/maintenance-schedules.md](spec/maintenance-schedules.md) | How a schedule becomes a date. |
| [CONTRIBUTING.md](CONTRIBUTING.md) | Licence of contributions, and the checks to run. |
| [SECURITY.md](SECURITY.md) | What this version protects, and how to report a vulnerability. |
| [TRADEMARKS.md](TRADEMARKS.md) | What a fork may call itself. |
| [CHANGELOG.md](CHANGELOG.md) | Notable changes. |

## Contributing

See [CONTRIBUTING.md](CONTRIBUTING.md).

## Licence

Three different terms apply, and they are not interchangeable.

- **AsKept code**, including `spec/tools/`, is under the Unlicense. Vendored miniz source retains its own licence. See [LICENSE](LICENSE) and [miniz LICENSE](Packages/AsKeptKit/Sources/Miniz/LICENSE).
- **The As-Kept Record Specification** — the text, schemas, test vectors, and example archives under `spec/` — is published under CC0 1.0. See [spec/LICENSE](spec/LICENSE).
- **The AsKept name, logo, application icon, and other brand assets** are covered by neither. They are all rights reserved. See [Branding/LICENSE](Branding/LICENSE) and [TRADEMARKS.md](TRADEMARKS.md).

This project follows the [Code of Conduct](CODE_OF_CONDUCT.md). Report security issues through [SECURITY.md](SECURITY.md).
