#!/bin/zsh
set -euo pipefail

# Usage:
#   1. Ensure you have installed a "Developer ID Application" (and optionally "Developer ID Installer")
#      certificate from developer.apple.com in your login Keychain.
#   2. Store notarization credentials once:
#      xcrun notarytool store-credentials "LeadFlowNotary" \
#        --apple-id "you@example.com" --team-id "YOURTEAMID" --password "app-specific-password"
#   3. Run:
#      DEV_ID_APP="Developer ID Application: Your Name (TEAMID)" \
#      DEV_ID_INSTALLER="Developer ID Installer: Your Name (TEAMID)" \
#      NOTARY_PROFILE="LeadFlowNotary" \
#      ./scripts/build_notarized_installer.sh

ROOT_DIR="$(cd "$(dirname "$0")/.." && pwd)"
PROJECT_PATH="$ROOT_DIR/LeadFlowCRM.xcodeproj"
DIST_DIR="$ROOT_DIR/dist"
ARCHIVE_PATH="$DIST_DIR/LeadFlowCRM.xcarchive"
EXPORT_DIR="$DIST_DIR/export"
STAGING_DIR="$DIST_DIR/dmg-staging"
DMG_PATH="$DIST_DIR/LeadFlowCRM-1.0-Notarized.dmg"
PKG_PATH="$DIST_DIR/LeadFlowCRM-1.0-Notarized.pkg"

if [[ -z "${DEV_ID_APP:-}" ]]; then
  echo "Available signing identities in Keychain:"
  security find-identity -v -p codesigning
  echo ""
  echo "Error: Set DEV_ID_APP=\"Developer ID Application: ...\" before running."
  exit 1
fi

rm -rf "$ARCHIVE_PATH" "$EXPORT_DIR" "$STAGING_DIR"
mkdir -p "$DIST_DIR" "$EXPORT_DIR" "$STAGING_DIR"

echo "==> Archiving Release build with Hardened Runtime..."
xcodebuild archive \
  -project "$PROJECT_PATH" \
  -scheme LeadFlowCRM \
  -configuration Release \
  -archivePath "$ARCHIVE_PATH" \
  ENABLE_HARDENED_RUNTIME=YES \
  CODE_SIGN_STYLE=Manual \
  CODE_SIGN_IDENTITY="$DEV_ID_APP" \
  OTHER_CODE_SIGN_FLAGS="--timestamp"

APP_IN_ARCHIVE="$ARCHIVE_PATH/Products/Applications/LeadFlowCRM.app"
ditto "$APP_IN_ARCHIVE" "$EXPORT_DIR/LeadFlowCRM.app"

echo "==> Re-signing app bundle with Developer ID Application + Hardened Runtime..."
codesign --force --deep --options runtime --timestamp \
  --entitlements "$ROOT_DIR/LeadFlowCRM/App/LeadFlowCRM.entitlements" \
  --sign "$DEV_ID_APP" \
  "$EXPORT_DIR/LeadFlowCRM.app"

codesign --verify --deep --strict --verbose=2 "$EXPORT_DIR/LeadFlowCRM.app"

echo "==> Creating DMG..."
ditto "$EXPORT_DIR/LeadFlowCRM.app" "$STAGING_DIR/LeadFlowCRM.app"
ln -sfn /Applications "$STAGING_DIR/Applications"
hdiutil create -volname "LeadFlow CRM" -srcfolder "$STAGING_DIR" -ov -format UDZO "$DMG_PATH"
codesign --force --timestamp --sign "$DEV_ID_APP" "$DMG_PATH"

if [[ -n "${DEV_ID_INSTALLER:-}" ]]; then
  echo "==> Creating signed PKG..."
  pkgbuild --component "$EXPORT_DIR/LeadFlowCRM.app" \
    --install-location /Applications \
    --sign "$DEV_ID_INSTALLER" \
    "$PKG_PATH"
fi

if [[ -n "${NOTARY_PROFILE:-}" ]]; then
  echo "==> Submitting DMG to Apple Notary Service..."
  xcrun notarytool submit "$DMG_PATH" --keychain-profile "$NOTARY_PROFILE" --wait
  xcrun stapler staple "$DMG_PATH"
  spctl -a -vv -t open --context context:primary-signature "$DMG_PATH" || true

  if [[ -f "$PKG_PATH" ]]; then
    echo "==> Submitting PKG to Apple Notary Service..."
    xcrun notarytool submit "$PKG_PATH" --keychain-profile "$NOTARY_PROFILE" --wait
    xcrun stapler staple "$PKG_PATH"
    spctl -a -vv -t install "$PKG_PATH" || true
  fi
else
  echo "Note: NOTARY_PROFILE not set; skipping Apple notarization."
fi

rm -rf "$STAGING_DIR" "$ARCHIVE_PATH"
echo "Done! Outputs in $DIST_DIR"
