#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
DIST_DIR="${SWIFTDATACTL_DIST_DIR:-$ROOT_DIR/dist}"
BINARY_NAME="swiftdatactl"

mkdir -p "$DIST_DIR"

echo "==> Building release binary"
(cd "$ROOT_DIR" && swift build -c release --product "$BINARY_NAME")

SOURCE_BINARY="$ROOT_DIR/.build/release/$BINARY_NAME"
if [[ ! -x "$SOURCE_BINARY" ]]; then
  echo "error: release binary not found at $SOURCE_BINARY" >&2
  exit 1
fi

DEST_BINARY="$DIST_DIR/$BINARY_NAME"
cp "$SOURCE_BINARY" "$DEST_BINARY"
chmod +x "$DEST_BINARY"

echo "==> Writing checksum"
(
  cd "$DIST_DIR"
  shasum -a 256 "$BINARY_NAME" > "$BINARY_NAME.sha256"
)

echo "✅ Release artifact ready: $DEST_BINARY"
