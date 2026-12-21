#!/usr/bin/env bash
set -euo pipefail

# Updated by scripts/release.sh on each publishable release.
VERSION="0.1.0"
SHA256="0df45933c5976ebe92897bd1f3bef54163b81ab7dcbaa8a02c8289c1d34aefc9"

APP_DIR="${TRUESIGHT_APP_DIR:-/Applications}"
URL="https://github.com/aditya-sathish-rao/true-sight/releases/download/v${VERSION}/TrueSight-${VERSION}.dmg"
TMP_DIR="$(mktemp -d)"
MOUNT_DIR="$TMP_DIR/mnt"

cleanup() {
  if [[ -d "$MOUNT_DIR" ]]; then
    hdiutil detach "$MOUNT_DIR" -quiet 2>/dev/null || true
  fi
  rm -rf "$TMP_DIR"
}
trap cleanup EXIT

mkdir -p "$MOUNT_DIR"
echo "Downloading True Sight ${VERSION}..."
curl -fL --proto '=https' --tlsv1.2 -sS "$URL" -o "$TMP_DIR/TrueSight.dmg"

ACTUAL="$(shasum -a 256 "$TMP_DIR/TrueSight.dmg" | awk '{print $1}')"
if [[ "$ACTUAL" != "$SHA256" ]]; then
  echo "error: checksum mismatch (expected $SHA256, got $ACTUAL)" >&2
  exit 1
fi

hdiutil attach "$TMP_DIR/TrueSight.dmg" -mountpoint "$MOUNT_DIR" -nobrowse -readonly -quiet

if [[ ! -w "$APP_DIR" ]]; then
  echo "error: $APP_DIR is not writable by this user." >&2
  exit 1
fi

DEST="$APP_DIR/True Sight.app"
rm -rf "$DEST"
ditto "$MOUNT_DIR/True Sight.app" "$DEST"
xattr -dr com.apple.quarantine "$DEST" 2>/dev/null || true

echo "Installed True Sight to $DEST"
echo "Open True Sight from Applications, or run: open \"$DEST\""
