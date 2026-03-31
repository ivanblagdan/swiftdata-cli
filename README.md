# swiftdata-cli

`swiftdata-cli` is a Swift package and CLI for inspecting SwiftData-backed SQLite stores exposed by a running app.

An app embeds `SwiftDataCtlHost` and registers one or more stores. A client connects with `SwiftDataCtlClient` or the `swiftdatactl` executable to discover hosts, list registered databases, inspect schema, and run read-only SQL queries.

Fork and adapt to your liking.

## What it includes

- `SwiftDataCtlProtocol` — the wire protocol types shared by host and client
- `SwiftDataCtlHost` — host-side API for exposing registered stores from a running app
- `SwiftDataCtlClient` — client-side API for connecting to a host
- `swiftdatactl` — command-line client for discovery and inspection

## How it works

1. Your app creates a `SwiftDataCtlHost` with an auth token.
2. The app registers one or more stores.
3. The host starts a Bonjour-advertised TCP listener.
4. A client discovers the service or connects by host and port.
5. The client authenticates with a token and sends typed requests.
6. The host returns database inventory, schema information, or read-only query results.

### Important storage detail

`swiftdata-cli` inspects the underlying SQLite store file, not your in-memory SwiftData object graph.

That means:

- results reflect persisted store state
- unsaved in-memory changes may not be visible
- schema and queries are SQLite-oriented

## Security model

This package is intended for trusted development and debugging workflows.

Current security properties:

- token-based authentication
- read-only query execution
- bounded frame, SQL, and row limits
- no TLS
- Bonjour-based discovery by default

Do **not** expose a host on an untrusted network or treat this as a hardened production admin interface.

## Requirements

- Swift 6 toolchain
- macOS 14+ for the CLI and package development flow
- iOS 17+ or macOS 14+ for apps embedding the host

## Installation

Add the package in `Package.swift`:

```swift
.dependencies([
    .package(url: "https://github.com/ivanblagdan/swiftdata-cli.git", from: "0.1.0")
])
```

Then depend on the product you need:

```swift
.product(name: "SwiftDataCtlHost", package: "swiftdata-cli")
.product(name: "SwiftDataCtlClient", package: "swiftdata-cli")
.product(name: "SwiftDataCtlProtocol", package: "swiftdata-cli")
```

You can also run the CLI directly from source:

```bash
swift run swiftdatactl --help
```

## Embedding the host in an app

Minimal example:

```swift
import SwiftData
import SwiftDataCtlHost

let host = SwiftDataCtlHost(
    options: SwiftDataCtlHostOptions(
        serviceName: "my-app-swiftdata",
        authToken: "dev-token"
    )
)

try host.register(
    container: modelContainer,
    id: "main",
    displayName: "Main Store",
    readOnly: true,
    autoLocate: SwiftDataCtlAutoLocateOptions(
        filenameHints: ["MyStore.sqlite"]
    )
)

try await host.start()
```

You can also register a store directly when you already know the SQLite file URL:

```swift
let store = SwiftDataCtlStore(
    id: "main",
    displayName: "Main Store",
    container: modelContainer,
    sqliteURL: sqliteURL,
    readOnly: true
)

try host.register(store)
try await host.start()
```

## CLI usage

Discover hosts over Bonjour:

```bash
swift run swiftdatactl discover
```

Ping a host:

```bash
swift run swiftdatactl ping \
  --service my-app-swiftdata \
  --token dev-token
```

List databases:

```bash
swift run swiftdatactl databases \
  --service my-app-swiftdata \
  --token dev-token
```

Describe schema:

```bash
swift run swiftdatactl schema \
  --service my-app-swiftdata \
  --token dev-token \
  --db main \
  --json
```

Run a read-only query:

```bash
swift run swiftdatactl query \
  --service my-app-swiftdata \
  --token dev-token \
  --db main \
  --sql "SELECT COUNT(*) FROM Z_PRIMARYKEY" \
  --json
```

Connect directly by host and port instead of Bonjour:

```bash
swift run swiftdatactl ping \
  --host 127.0.0.1 \
  --port 49321 \
  --token dev-token
```

## Development

Build the package:

```bash
swift build
```

Build a release CLI artifact into `dist/`:

```bash
./scripts/release-build.sh
```

Install the built CLI into your local bin directory:

```bash
./scripts/install.sh
```

Run the integration smoke test against the fixture app:

```bash
./scripts/integration-smoke.sh
```

The fixture app lives in:

- `Fixtures/SwiftDataCtlFixtureApp`

See:

- `Fixtures/SwiftDataCtlFixtureApp/README.md`

## Limitations

- the app must be running for the host to answer requests
- store auto-location is heuristic-based when using `SwiftDataCtlAutoLocateOptions`
- authenticated clients can see registered database metadata, including SQLite file paths
- queries are limited to a single read-only SQLite statement
- this project currently validates behavior primarily through builds and the fixture smoke test

## License

MIT
