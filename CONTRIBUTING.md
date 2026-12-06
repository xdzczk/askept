# Contributing to AsKept

Use Xcode with the iOS 26 and macOS 26 SDKs and a Swift 6.2 toolchain for `Packages/AsKeptKit`.

`docs/IMPLEMENTATION_PLAN.md` is the source of decisions. A change that contradicts it should change the plan in the same work.

SwiftLint and SwiftFormat configs are at the repository root. The macOS CI job runs `swiftlint lint --strict` and `swiftformat --lint`. Install both with Homebrew when changing Swift.

The app deployment targets are iOS 26.0 and macOS 26.0. `Packages/AsKeptKit` declares macOS 15 and iOS 18. CI builds and tests the package on `macos-26` and in the `swift:6.2` container, and runs app builds, unit tests, and first-launch UI smoke tests on macOS and iOS Simulator.

```bash
swift test --package-path Packages/AsKeptKit
Scripts/check-core-purity.sh
Scripts/check-no-network.sh
Scripts/check-copy.sh
python3 spec/tools/validate_askept.py spec/examples/demo-townhouse.askept
PYTHONDONTWRITEBYTECODE=1 python3 -m unittest discover -s spec/tools
```

Date behaviour comes from the vectors in `spec/test-vectors/`. Change a vector only when the specification changes, and say why. Tests must not read the clock, the time zone, the locale, or a random source.

For a change to the app:

```bash
xcodebuild test \
  -project App/AsKept.xcodeproj \
  -scheme AsKept \
  -destination 'platform=macOS' \
  -parallel-testing-enabled NO \
  -only-testing:AsKeptTests \
  -only-testing:AsKeptUITests
```

## Pull requests

- Branch from `main` and keep the change focused.
- Use a semantic PR title (`feat`, `fix`, `docs`, `refactor`, `test`, `chore`).
- Run the package tests and the three `Scripts/check-*.sh` checks before opening the pull request.
- Update the README or `docs/` when behavior or project setup changes.
- Keep Core free of the clock, the device time zone, the locale, `UUID()`, GRDB, and SwiftUI.
- Do not add a network client, an account, or a claim that two devices share one record.

Require these CI checks on the proposed merge commit before merging to `main`:

- `macos` package
- `linux` package
- `App (macOS)`
- `App (iOS Simulator)`

Apply the same merge checks during review when GitHub branch protection is disabled. Use the [real-device validation checklist](docs/REAL_DEVICE_VALIDATION.md) for release checks that require physical hardware.

## Licence of contributions

The code is under the Unlicense (the root `LICENSE`). By submitting a contribution to the code, you dedicate that contribution to the public domain under the same terms, to the extent you can. If you cannot do that, or you do not want to, do not submit it.

The specification under `spec/` is under CC0 1.0 (`spec/LICENSE`). A contribution to the specification is made under CC0. `spec/tools/` is code, and stays under the Unlicense.

Brand assets under `Branding/` are not open. Do not add names, logos, or artwork there unless you hold the rights.

## Code of conduct

This project follows the [Code of Conduct](CODE_OF_CONDUCT.md). Report unacceptable behavior on Nostr at `npub1ckqlguq0htvs3smwy8pl5uwmfas0h208p7p8hs92ghaurgkmzzrsw3vlh0`.
