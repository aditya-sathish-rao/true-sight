#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cd "$ROOT_DIR"

DEFAULT_VERSION="$(
  grep -E '^MARKETING_VERSION[[:space:]]*=' Config/Base.xcconfig 2>/dev/null \
    | head -n 1 \
    | sed -E 's/^MARKETING_VERSION[[:space:]]*=[[:space:]]*//' \
    | tr -d '[:space:]' \
    || true
)"
if [[ -z "$DEFAULT_VERSION" ]]; then
  DEFAULT_VERSION="0.1.0"
fi

VERSION="${1:-${VERSION:-$DEFAULT_VERSION}}"
if [[ ! "$VERSION" =~ ^[0-9A-Za-z._-]+$ ]]; then
  echo "error: version '$VERSION' contains unsupported characters" >&2
  exit 1
fi

ALLOW_UNSIGNED="${ALLOW_UNSIGNED_RELEASE:-0}"
ADHOC="${ADHOC_RELEASE:-0}"
SIGN=0
NOTARIZE=0
PUBLISHABLE=0

if [[ "$ADHOC" == "1" ]]; then
  if [[ -n "${DEVELOPER_ID_APP:-}" || -n "${NOTARY_PROFILE:-}" ]]; then
    echo "error: ADHOC_RELEASE=1 cannot be combined with DEVELOPER_ID_APP or NOTARY_PROFILE." >&2
    exit 1
  fi
  echo "warning: ADHOC_RELEASE=1 builds an ad-hoc signed DMG; it is not notarized and direct downloads will trigger Gatekeeper warnings." >&2
  PUBLISHABLE=1
elif [[ "$ALLOW_UNSIGNED" == "1" ]]; then
  echo "warning: ALLOW_UNSIGNED_RELEASE=1 builds a local DMG only; it is not distributable." >&2
  if [[ -n "${DEVELOPER_ID_APP:-}" ]]; then
    SIGN=1
  fi
  if [[ -n "${NOTARY_PROFILE:-}" ]]; then
    NOTARIZE=1
  fi
  if [[ "$SIGN" == "1" && "$NOTARIZE" == "1" ]]; then
    PUBLISHABLE=1
  fi
else
  if [[ -z "${DEVELOPER_ID_APP:-}" ]]; then
    echo "error: DEVELOPER_ID_APP is not set." >&2
    echo "Set it to the full Developer ID Application identity, for example:" >&2
    echo "  export DEVELOPER_ID_APP=\"Developer ID Application: Your Name (TEAMID)\"" >&2
    echo "List installed identities with: security find-identity -v -p codesigning" >&2
    echo "For a local unsigned test DMG only, set ALLOW_UNSIGNED_RELEASE=1." >&2
    exit 1
  fi
  if [[ -z "${NOTARY_PROFILE:-}" ]]; then
    echo "error: NOTARY_PROFILE is not set." >&2
    echo "Store notarization credentials in the Keychain first, for example:" >&2
    echo "  xcrun notarytool store-credentials \"truesight-notary\" --apple-id you@example.com --team-id TEAMID --password APP_SPECIFIC_PASSWORD" >&2
    echo "Then set NOTARY_PROFILE to that Keychain profile name." >&2
    exit 1
  fi
  SIGN=1
  NOTARIZE=1
  PUBLISHABLE=1
fi

if [[ "$SIGN" == "1" ]]; then
  if ! security find-identity -v -p codesigning | grep -Fq "$DEVELOPER_ID_APP"; then
    echo "error: no code-signing identity matches DEVELOPER_ID_APP='$DEVELOPER_ID_APP'." >&2
    echo "List installed identities with: security find-identity -v -p codesigning" >&2
    exit 1
  fi
fi

BUILD_DIR="$ROOT_DIR/build/release"
APP_PATH="$BUILD_DIR/Build/Products/Release/True Sight.app"
WIDGET_APPEX="$APP_PATH/Contents/PlugIns/TrueSightWidget.appex"
DMG_PATH="$ROOT_DIR/build/TrueSight-${VERSION}.dmg"
APP_ENTITLEMENTS="$ROOT_DIR/Config/Release-App.entitlements"
WIDGET_ENTITLEMENTS="$ROOT_DIR/Config/Release-Widget.entitlements"

echo "==> Generating Xcode project"
xcodegen generate

echo "==> Building True Sight (${VERSION}) as a universal Release build"
xcodebuild \
  -project TrueSight.xcodeproj \
  -scheme TrueSight \
  -configuration Release \
  -destination 'generic/platform=macOS' \
  -derivedDataPath "$BUILD_DIR" \
  ARCHS="arm64 x86_64" \
  ONLY_ACTIVE_ARCH=NO \
  MARKETING_VERSION="$VERSION" \
  CODE_SIGN_INJECT_BASE_ENTITLEMENTS=NO \
  build

if [[ ! -d "$APP_PATH" || ! -d "$WIDGET_APPEX" ]]; then
  echo "error: expected built app at $APP_PATH with embedded $WIDGET_APPEX" >&2
  exit 1
fi

verify_architectures() {
  local binary="$1"
  local arches
  arches="$(lipo -archs "$binary")"
  if [[ "$arches" != *arm64* || "$arches" != *x86_64* ]]; then
    echo "error: $binary is not a universal binary (architectures: $arches)" >&2
    exit 1
  fi
}

verify_architectures "$APP_PATH/Contents/MacOS/True Sight"
verify_architectures "$WIDGET_APPEX/Contents/MacOS/TrueSightWidget"

if [[ "$SIGN" == "1" ]]; then
  echo "==> Signing TrueSightWidget.appex with $DEVELOPER_ID_APP"
  codesign \
    --force \
    --sign "$DEVELOPER_ID_APP" \
    --options runtime \
    --timestamp \
    --entitlements "$WIDGET_ENTITLEMENTS" \
    "$WIDGET_APPEX"

  echo "==> Signing True Sight.app with $DEVELOPER_ID_APP"
  codesign \
    --force \
    --sign "$DEVELOPER_ID_APP" \
    --options runtime \
    --timestamp \
    --entitlements "$APP_ENTITLEMENTS" \
    "$APP_PATH"

  echo "==> Verifying code signatures"
  codesign --verify --strict --verbose=2 "$WIDGET_APPEX"
  codesign --verify --deep --strict --verbose=2 "$APP_PATH"
elif [[ "$ADHOC" == "1" ]]; then
  echo "==> Verifying ad-hoc signatures"
  codesign --verify --strict --verbose=2 "$WIDGET_APPEX"
  codesign --verify --deep --strict --verbose=2 "$APP_PATH"
  SIGNATURE_INFO="$(codesign -dv --verbose=4 "$APP_PATH" 2>&1)"
  if ! grep -q "Signature=adhoc" <<< "$SIGNATURE_INFO"; then
    echo "error: expected an ad-hoc signature on $APP_PATH" >&2
    exit 1
  fi
else
  echo "==> Skipping signing (ALLOW_UNSIGNED_RELEASE=1)"
fi

STAGING_DIR="$(mktemp -d)"
cleanup() {
  rm -rf "$STAGING_DIR"
}
trap cleanup EXIT

cp -R "$APP_PATH" "$STAGING_DIR/True Sight.app"
ln -s /Applications "$STAGING_DIR/Applications"

mkdir -p "$ROOT_DIR/build"
rm -f "$DMG_PATH"
echo "==> Creating DMG at $DMG_PATH"
hdiutil create \
  -volname "True Sight" \
  -srcfolder "$STAGING_DIR" \
  -ov \
  -format UDZO \
  "$DMG_PATH"

if [[ "$SIGN" == "1" ]]; then
  echo "==> Signing $DMG_PATH with $DEVELOPER_ID_APP"
  codesign --force --sign "$DEVELOPER_ID_APP" --timestamp "$DMG_PATH"
  codesign --verify --verbose=2 "$DMG_PATH"
fi

if [[ "$NOTARIZE" == "1" ]]; then
  echo "==> Submitting DMG for notarization (profile: $NOTARY_PROFILE)"
  xcrun notarytool submit "$DMG_PATH" --keychain-profile "$NOTARY_PROFILE" --wait
  echo "==> Stapling notarization ticket"
  xcrun stapler staple "$DMG_PATH"
  xcrun stapler validate "$DMG_PATH"
  if [[ "$SIGN" == "1" ]]; then
    echo "==> Verifying Gatekeeper accepts the DMG"
    spctl --assess --type open --context context:primary-signature --verbose=4 "$DMG_PATH"
  fi
elif [[ "$ADHOC" == "1" ]]; then
  echo "warning: ad-hoc build is not notarized; direct downloads may need approval in System Settings > Privacy & Security." >&2
else
  echo "warning: notarization skipped; this DMG will trigger Gatekeeper warnings." >&2
fi

SHA256="$(shasum -a 256 "$DMG_PATH" | awk '{print $1}')"

if [[ "$PUBLISHABLE" == "1" ]]; then
  CASK_PATH="$ROOT_DIR/Casks/true-sight.rb"
  if [[ -f "$CASK_PATH" ]]; then
    sed -E -i '' \
      -e "s/^  version \".*\"/  version \"${VERSION}\"/" \
      -e "s/^  sha256 .*/  sha256 \"${SHA256}\"/" \
      "$CASK_PATH"
    echo "==> Updated Casks/true-sight.rb for ${VERSION}"
  fi
  INSTALLER_PATH="$ROOT_DIR/scripts/install.sh"
  if [[ -f "$INSTALLER_PATH" ]]; then
    sed -E -i '' \
      -e "s/^VERSION=\".*\"/VERSION=\"${VERSION}\"/" \
      -e "s/^SHA256=\".*\"/SHA256=\"${SHA256}\"/" \
      "$INSTALLER_PATH"
    echo "==> Updated scripts/install.sh for ${VERSION}"
  fi
fi

echo ""
echo "Release DMG: $DMG_PATH"
echo "SHA-256:     $SHA256"
if [[ "$NOTARIZE" == "1" ]]; then
  echo "Next: create tag v${VERSION}, upload TrueSight-${VERSION}.dmg to the GitHub release, and commit Casks/true-sight.rb."
elif [[ "$ADHOC" == "1" ]]; then
  echo "Ad-hoc signed, not notarized. Next: create tag v${VERSION}, upload TrueSight-${VERSION}.dmg to the GitHub release, and commit Casks/true-sight.rb."
  echo "Direct DMG downloads may require approval in System Settings > Privacy & Security."
else
  echo "This DMG is unsigned and not notarized. Do not publish it."
fi
