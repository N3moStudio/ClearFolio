#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
DIST_DIR="${DIST_DIR:-$ROOT_DIR/dist}"
BUILD_DIR="${BUILD_DIR:-$ROOT_DIR/build}"
MIN_IOS="${MIN_IOS:-15.0}"
BUNDLE_ID="${BUNDLE_ID:-com.clearfolio.preview}"
APP_NAME="${APP_NAME:-ClearFolio}"
RAW_IPA="$BUILD_DIR/ClearFolio-RawHost.ipa"
OUT_IPA="$DIST_DIR/ClearFolio-Standalone.ipa"

mkdir -p "$BUILD_DIR" "$DIST_DIR"

# Build the arm64 device dylib first.
SDK_NAME=iphoneos MIN_IOS="$MIN_IOS" BUILD_DIR="$BUILD_DIR" "$ROOT_DIR/Scripts/build_dylib.sh"

SDK_PATH="$(xcrun --sdk iphoneos --show-sdk-path)"
WORK_DIR="$(mktemp -d)"
trap 'rm -rf "$WORK_DIR"' EXIT

APP_DIR="$WORK_DIR/Payload/ClearFolio.app"
mkdir -p "$APP_DIR"

echo "Compiling standalone host app binary..."
xcrun --sdk iphoneos clang \
  -target "arm64-apple-ios${MIN_IOS}" \
  -isysroot "$SDK_PATH" \
  -fobjc-arc \
  -O2 \
  -Wl,-headerpad_max_install_names \
  -framework UIKit \
  -framework Foundation \
  "$ROOT_DIR/TestHost/main.m" \
  -o "$APP_DIR/ClearFolio"

cat > "$APP_DIR/Info.plist" <<EOF
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
    <key>CFBundleDevelopmentRegion</key>
    <string>en</string>
    <key>CFBundleDisplayName</key>
    <string>${APP_NAME}</string>
    <key>CFBundleExecutable</key>
    <string>ClearFolio</string>
    <key>CFBundleIdentifier</key>
    <string>${BUNDLE_ID}</string>
    <key>CFBundleInfoDictionaryVersion</key>
    <string>6.0</string>
    <key>CFBundleName</key>
    <string>${APP_NAME}</string>
    <key>CFBundlePackageType</key>
    <string>APPL</string>
    <key>CFBundleShortVersionString</key>
    <string>1.0.0</string>
    <key>CFBundleVersion</key>
    <string>1</string>
    <key>CFBundleSupportedPlatforms</key>
    <array>
        <string>iPhoneOS</string>
    </array>
    <key>LSRequiresIPhoneOS</key>
    <true/>
    <key>MinimumOSVersion</key>
    <string>${MIN_IOS}</string>
    <key>UIDeviceFamily</key>
    <array>
        <integer>1</integer>
        <integer>2</integer>
    </array>
    <key>UILaunchScreen</key>
    <dict/>
    <key>UIRequiredDeviceCapabilities</key>
    <array>
        <string>arm64</string>
    </array>
    <key>UIApplicationSceneManifest</key>
    <dict>
        <key>UIApplicationSupportsMultipleScenes</key>
        <false/>
        <key>UISceneConfigurations</key>
        <dict>
            <key>UIWindowSceneSessionRoleApplication</key>
            <array>
                <dict>
                    <key>UISceneConfigurationName</key>
                    <string>Default Configuration</string>
                    <key>UISceneDelegateClassName</key>
                    <string>HostSceneDelegate</string>
                </dict>
            </array>
        </dict>
    </dict>
    <key>NSCameraUsageDescription</key>
    <string>ClearFolio uses the camera to scan paper documents into PDFs.</string>
    <key>NSPhotoLibraryUsageDescription</key>
    <string>ClearFolio accesses your library to import images as PDFs.</string>
    <key>NSPhotoLibraryAddUsageDescription</key>
    <string>ClearFolio saves exported scans when requested.</string>
</dict>
</plist>
EOF

(
  cd "$WORK_DIR"
  zip -qry "$RAW_IPA" Payload
)

# Run the real injection pipeline against our clean standalone host IPA.
DYLIB_PATH="$BUILD_DIR/ClearFolio.dylib" \
APP_DISPLAY_NAME="$APP_NAME" \
NEW_BUNDLE_ID="$BUNDLE_ID" \
"$ROOT_DIR/Scripts/inject_ipa.sh" "$RAW_IPA" "$OUT_IPA"

rm -f "$RAW_IPA"
echo "Built standalone unsigned preview IPA: $OUT_IPA"
