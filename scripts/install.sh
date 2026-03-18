#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
BINARY_NAME="swiftdatactl"

SOURCE_BINARY="${SWIFTDATACTL_BINARY:-$ROOT_DIR/dist/$BINARY_NAME}"
PREFERRED_PREFIX="${PREFIX:-/usr/local}"
PREFERRED_BIN_DIR="$PREFERRED_PREFIX/bin"
FALLBACK_BIN_DIR="$HOME/.local/bin"

if [[ ! -x "$SOURCE_BINARY" ]]; then
  echo "error: binary not found at $SOURCE_BINARY" >&2
  echo "hint: run ./scripts/release-build.sh first or set SWIFTDATACTL_BINARY" >&2
  exit 1
fi

TARGET_BIN_DIR="$PREFERRED_BIN_DIR"
if [[ -d "$PREFERRED_BIN_DIR" && -w "$PREFERRED_BIN_DIR" ]]; then
  TARGET_BIN_DIR="$PREFERRED_BIN_DIR"
elif [[ ! -d "$PREFERRED_BIN_DIR" ]]; then
  mkdir -p "$PREFERRED_BIN_DIR" 2>/dev/null || true
  if [[ -d "$PREFERRED_BIN_DIR" && -w "$PREFERRED_BIN_DIR" ]]; then
    TARGET_BIN_DIR="$PREFERRED_BIN_DIR"
  else
    TARGET_BIN_DIR="$FALLBACK_BIN_DIR"
  fi
else
  TARGET_BIN_DIR="$FALLBACK_BIN_DIR"
fi

mkdir -p "$TARGET_BIN_DIR"
TARGET_BINARY="$TARGET_BIN_DIR/$BINARY_NAME"

cp "$SOURCE_BINARY" "$TARGET_BINARY"
chmod +x "$TARGET_BINARY"

echo "✅ Installed $BINARY_NAME to $TARGET_BINARY"
if [[ "$TARGET_BIN_DIR" == "$FALLBACK_BIN_DIR" ]]; then
  echo "note: add '$FALLBACK_BIN_DIR' to PATH if needed" >&2
fi
