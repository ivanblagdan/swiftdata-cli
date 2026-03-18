#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
FIXTURE_DIR="$ROOT_DIR/Fixtures/SwiftDataCtlFixtureApp"

SIM_NAME="${SWIFTDATACTL_SIMULATOR_NAME:-iPhone 16}"
TOKEN="${SWIFTDATACTL_TEST_TOKEN:-swiftdatactl-integration-token}"
SERVICE="${SWIFTDATACTL_TEST_SERVICE:-swiftdatactl-fixture}"
BUNDLE_ID="${SWIFTDATACTL_FIXTURE_BUNDLE_ID:-com.swiftdatactl.fixture}"
DERIVED_DATA="${SWIFTDATACTL_DERIVED_DATA:-$ROOT_DIR/.derived-data/SwiftDataCtlFixtureApp}"
DISCOVERY_ATTEMPTS="${SWIFTDATACTL_DISCOVERY_ATTEMPTS:-20}"
DISCOVERY_TIMEOUT="${SWIFTDATACTL_DISCOVERY_TIMEOUT:-1}"

require_command() {
  if ! command -v "$1" >/dev/null 2>&1; then
    echo "error: missing required command: $1" >&2
    exit 1
  fi
}

expect_failure() {
  local expected_exit="$1"
  local expected_pattern="$2"
  shift 2

  set +e
  local output
  output="$("$@" 2>&1)"
  local status=$?
  set -e

  echo "$output"

  if [[ "$status" -ne "$expected_exit" ]]; then
    echo "error: expected exit code $expected_exit, got $status" >&2
    exit 1
  fi

  if ! echo "$output" | grep -qiE "$expected_pattern"; then
    echo "error: expected output to match pattern '$expected_pattern'" >&2
    exit 1
  fi
}

require_command swift
require_command xcodebuild
require_command xcrun
require_command python3

if [[ ! -d "$FIXTURE_DIR" ]]; then
  echo "error: fixture app not found at $FIXTURE_DIR" >&2
  exit 1
fi

find_simulator_udid() {
  SIM_NAME="$SIM_NAME" python3 - <<'PY'
import json
import os
import subprocess
import sys

name = os.environ["SIM_NAME"]
raw = subprocess.check_output(
    ["xcrun", "simctl", "list", "devices", "available", "-j"],
    text=True,
)
payload = json.loads(raw)
candidate = None

for runtime_devices in payload.get("devices", {}).values():
    for device in runtime_devices:
        if not device.get("isAvailable"):
            continue
        if device.get("name") != name:
            continue

        if device.get("state") == "Booted":
            print(device["udid"], end="")
            sys.exit(0)

        if candidate is None:
            candidate = device["udid"]

if candidate is not None:
    print(candidate, end="")
PY
}

echo "==> Building swiftdatactl CLI"
(cd "$ROOT_DIR" && swift build)

SIM_UDID="$(find_simulator_udid)"
if [[ -z "$SIM_UDID" ]]; then
  echo "error: no available simulator named '$SIM_NAME'" >&2
  echo "hint: set SWIFTDATACTL_SIMULATOR_NAME to an installed simulator name" >&2
  exit 1
fi

echo "==> Booting simulator: $SIM_NAME ($SIM_UDID)"
xcrun simctl boot "$SIM_UDID" >/dev/null 2>&1 || true
xcrun simctl bootstatus "$SIM_UDID" -b >/dev/null

echo "==> Building fixture app"
mkdir -p "$DERIVED_DATA"
xcodebuild \
  -project "$FIXTURE_DIR/SwiftDataCtlFixtureApp.xcodeproj" \
  -scheme SwiftDataCtlFixtureApp \
  -destination "id=$SIM_UDID" \
  -derivedDataPath "$DERIVED_DATA" \
  build CODE_SIGNING_ALLOWED=NO >/dev/null

APP_PATH="$DERIVED_DATA/Build/Products/Debug-iphonesimulator/SwiftDataCtlFixtureApp.app"
if [[ ! -d "$APP_PATH" ]]; then
  echo "error: fixture app was not built at $APP_PATH" >&2
  exit 1
fi

echo "==> Installing and launching fixture app"
xcrun simctl install "$SIM_UDID" "$APP_PATH"
xcrun simctl launch --terminate-running-process "$SIM_UDID" "$BUNDLE_ID" \
  --swiftdatactl-token "$TOKEN" \
  --swiftdatactl-service "$SERVICE" \
  --reset-fixture-store >/dev/null

echo "==> Waiting for Bonjour service: $SERVICE"
FOUND_SERVICE=0
LAST_DISCOVER_OUTPUT=""

for ((i = 1; i <= DISCOVERY_ATTEMPTS; i++)); do
  LAST_DISCOVER_OUTPUT="$(cd "$ROOT_DIR" && .build/debug/swiftdatactl discover --timeout "$DISCOVERY_TIMEOUT" || true)"

  if echo "$LAST_DISCOVER_OUTPUT" | grep -q "^${SERVICE}[[:space:]]"; then
    FOUND_SERVICE=1
    break
  fi

  sleep 1
done

if [[ "$FOUND_SERVICE" -ne 1 ]]; then
  echo "error: service '$SERVICE' was not discovered" >&2
  echo "last discover output:" >&2
  echo "$LAST_DISCOVER_OUTPUT" >&2
  exit 1
fi

echo "==> Pinging fixture host"
(cd "$ROOT_DIR" && .build/debug/swiftdatactl ping --service "$SERVICE" --token "$TOKEN")

echo "==> Listing registered databases"
DATABASES_OUTPUT="$(cd "$ROOT_DIR" && .build/debug/swiftdatactl databases --service "$SERVICE" --token "$TOKEN")"
echo "$DATABASES_OUTPUT"

if ! echo "$DATABASES_OUTPUT" | grep -q '^main[[:space:]]'; then
  echo "error: expected registered database 'main' in databases output" >&2
  exit 1
fi

echo "==> Fetching schema"
SCHEMA_JSON="$(cd "$ROOT_DIR" && .build/debug/swiftdatactl schema --service "$SERVICE" --token "$TOKEN" --db main --json)"
echo "$SCHEMA_JSON"

SCHEMA_JSON="$SCHEMA_JSON" python3 - <<'PY'
import json
import os
import sys

raw = os.environ.get("SCHEMA_JSON", "")
try:
    payload = json.loads(raw)
except json.JSONDecodeError as exc:
    print(f"error: invalid schema json: {exc}", file=sys.stderr)
    sys.exit(1)

tables = payload.get("tables")
if not isinstance(tables, list) or len(tables) == 0:
    print("error: schema result has no tables", file=sys.stderr)
    sys.exit(1)
PY

echo "==> Running read-only query"
QUERY_JSON="$(cd "$ROOT_DIR" && .build/debug/swiftdatactl query --service "$SERVICE" --token "$TOKEN" --db main --sql "SELECT COUNT(*) AS c FROM ZFIXTUREUSER" --json)"
echo "$QUERY_JSON"

QUERY_JSON="$QUERY_JSON" python3 - <<'PY'
import json
import os
import sys

raw = os.environ.get("QUERY_JSON", "")
try:
    payload = json.loads(raw)
except json.JSONDecodeError as exc:
    print(f"error: invalid query json: {exc}", file=sys.stderr)
    sys.exit(1)

rows = payload.get("rows")
if not isinstance(rows, list) or len(rows) != 1:
    print("error: expected exactly one row in query result", file=sys.stderr)
    sys.exit(1)

first_row = rows[0]
if not isinstance(first_row, list) or len(first_row) != 1:
    print("error: expected one column in query result", file=sys.stderr)
    sys.exit(1)

value = first_row[0]
if not isinstance(value, dict):
    print("error: expected structured sql value", file=sys.stderr)
    sys.exit(1)

if value.get("type") != "integer" or value.get("integer") != 3:
    print(f"error: expected integer count 3, got {value}", file=sys.stderr)
    sys.exit(1)
PY

echo "==> Negative test: wrong token should fail with auth exit code"
expect_failure 71 "authentication failed" \
  bash -lc "cd '$ROOT_DIR' && .build/debug/swiftdatactl ping --service '$SERVICE' --token wrong-token"

echo "==> Negative test: write query should be rejected"
expect_failure 75 "sql not allowed" \
  bash -lc "cd '$ROOT_DIR' && .build/debug/swiftdatactl query --service '$SERVICE' --token '$TOKEN' --db main --sql \"DELETE FROM ZFIXTUREUSER\""

echo "==> Negative test: multi-statement query should be rejected"
expect_failure 75 "sql not allowed" \
  bash -lc "cd '$ROOT_DIR' && .build/debug/swiftdatactl query --service '$SERVICE' --token '$TOKEN' --db main --sql \"SELECT 1; SELECT 2\""

echo "==> Negative test: unknown database should fail"
expect_failure 73 "database not found" \
  bash -lc "cd '$ROOT_DIR' && .build/debug/swiftdatactl schema --service '$SERVICE' --token '$TOKEN' --db unknown"

echo "✅ Integration smoke test passed"
