#!/bin/bash
# Release the macOS app: archive → export (Developer ID) → notarize → staple → verify.
# Single command up to the notarization auth step (Apple ID 2FA or App Store Connect API key).
# Requires: paid Apple Developer membership, the Developer ID identity on this machine.
set -euo pipefail

PROJECT="MyNotebook.xcodeproj"
SCHEME="MyNotebook-macOS"
TEAM_ID="75EN938B6L"
CONFIG="Release"
BUILD_DIR="$(cd "$(dirname "$0")/.." && pwd)/.release"
ARCHIVE="$BUILD_DIR/MyNotebook.xcarchive"
EXPORT_DIR="$BUILD_DIR/export"
APP_NAME="MyNotebook-macOS.app"

mkdir -p "$BUILD_DIR"
cd "$(dirname "$0")/.."

echo "==> Regenerating project"
xcodegen generate >/dev/null

echo "==> Archiving (Developer ID)"
xcodebuild -project "$PROJECT" -scheme "$SCHEME" -configuration "$CONFIG" \
  -archivePath "$ARCHIVE" \
  -skipPackagePluginValidation -skipMacroValidation \
  CODE_SIGN_STYLE=Automatic DEVELOPMENT_TEAM="$TEAM_ID" \
  archive

echo "==> Exporting"
cat > "$BUILD_DIR/ExportOptions.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
  <key>method</key><string>developer-id</string>
  <key>teamID</key><string>$TEAM_ID</string>
  <key>signingStyle</key><string>automatic</string>
</dict></plist>
PLIST
xcodebuild -exportArchive -archivePath "$ARCHIVE" \
  -exportOptionsPlist "$BUILD_DIR/ExportOptions.plist" -exportPath "$EXPORT_DIR"

APP_PATH="$EXPORT_DIR/$APP_NAME"
echo "==> codesign verify"
codesign --verify --deep --strict --verbose=2 "$APP_PATH"

echo "==> Creating .dmg"
DMG="$BUILD_DIR/MyNotebook.dmg"
rm -f "$DMG"
hdiutil create -volname "MyNotebook" -srcfolder "$APP_PATH" -ov -format UDZO "$DMG"

echo "==> Notarizing (needs Apple ID 2FA or ASC API key — HUMAN STEP)"
echo "    Run: xcrun notarytool submit '$DMG' --keychain-profile MyNotebookNotary --wait"
echo "    Then: xcrun stapler staple '$DMG'"
echo "    Verify: spctl -a -t open --context context:primary-signature '$DMG'"
echo "==> Archive + signed .dmg ready at: $DMG"
