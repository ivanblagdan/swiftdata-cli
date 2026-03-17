# SwiftDataCtlFixtureApp

A minimal iOS SwiftUI app used as an integration fixture for `swiftdatactl`.

## What it includes

- A deterministic SwiftData schema:
  - `FixtureUser`
  - `FixtureTask`
- Deterministic seeded records (on first launch)
- Optional reset flag to recreate the store
- `SwiftDataCtlHost` startup for network connectivity tests

## Build

```bash
cd Fixtures/SwiftDataCtlFixtureApp
xcodebuild -project SwiftDataCtlFixtureApp.xcodeproj \
  -scheme SwiftDataCtlFixtureApp \
  -destination 'generic/platform=iOS Simulator' \
  build CODE_SIGNING_ALLOWED=NO
```

## Runtime launch requirements

The app fails fast if no token is provided.

Provide either:

- launch argument: `--swiftdatactl-token <token>`
- or environment variable: `SWIFTDATACTL_TOKEN=<token>`

Optional launch arguments:

- `--reset-fixture-store` (deletes `.sqlite`, `-wal`, `-shm` before startup)
- `--swiftdatactl-service <bonjour-name>` (default: `swiftdatactl-fixture`)

## CLI smoke test

After launching the app in simulator/device:

```bash
swift run swiftdatactl discover
swift run swiftdatactl ping --service swiftdatactl-fixture --token <same-token>
```

## Automated integration smoke script

From repository root:

```bash
./scripts/integration-smoke.sh
```

Useful environment overrides:

- `SWIFTDATACTL_TEST_TOKEN`
- `SWIFTDATACTL_TEST_SERVICE`
- `SWIFTDATACTL_SIMULATOR_NAME`
- `SWIFTDATACTL_DISCOVERY_ATTEMPTS`
- `SWIFTDATACTL_DISCOVERY_TIMEOUT`

## Regenerate project

If you change project wiring, regenerate the `.xcodeproj`:

```bash
cd Fixtures/SwiftDataCtlFixtureApp
ruby scripts/generate_xcodeproj.rb
```
