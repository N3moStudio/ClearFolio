#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
BUILD_DIR="${BUILD_DIR:-$ROOT_DIR/build}"
MIN_IOS="${MIN_IOS:-15.0}"
HOST_ARCH="$(uname -m)"
if [[ "$HOST_ARCH" != "arm64" && "$HOST_ARCH" != "x86_64" ]]; then
  HOST_ARCH="arm64"
fi
TARGET_TRIPLE="${HOST_ARCH}-apple-ios${MIN_IOS}-simulator"
SIM_BUNDLE_ID="com.clearfolio.simtest"

mkdir -p "$BUILD_DIR"

echo "Building ClearFolio.dylib for iOS Simulator ($TARGET_TRIPLE)..."
SDK_NAME=iphonesimulator \
ARCH="$HOST_ARCH" \
MIN_IOS="$MIN_IOS" \
DYLIB_NAME="ClearFolioSim.dylib" \
BUILD_DIR="$BUILD_DIR" \
"$ROOT_DIR/Scripts/build_dylib.sh"

SDK_PATH="$(xcrun --sdk iphonesimulator --show-sdk-path)"
SIM_APP="$BUILD_DIR/ClearFolioSim.app"
rm -rf "$SIM_APP"
mkdir -p "$SIM_APP/Frameworks"

cp -f "$BUILD_DIR/ClearFolioSim.dylib" "$SIM_APP/Frameworks/ClearFolioSim.dylib"

echo "Compiling simulator test host app..."
xcrun --sdk iphonesimulator clang \
  -target "$TARGET_TRIPLE" \
  -isysroot "$SDK_PATH" \
  -fobjc-arc \
  -O2 \
  -Wl,-headerpad_max_install_names \
  -framework UIKit \
  -framework Foundation \
  "$ROOT_DIR/TestHost/main.m" \
  -o "$SIM_APP/ClearFolioSim"

# Build insert_dylib to verify real LC_LOAD_DYLIB injection on simulator too.
WORK_DIR="$(mktemp -d)"
trap 'rm -rf "$WORK_DIR"' EXIT
if command -v insert_dylib >/dev/null 2>&1; then
  INSERT_DYLIB_BIN="$(command -v insert_dylib)"
else
  git clone --depth 1 https://github.com/tyilo/insert_dylib.git "$WORK_DIR/insert_dylib_src"
  clang -O2 -o "$WORK_DIR/insert_dylib" "$WORK_DIR/insert_dylib_src/insert_dylib/main.c"
  INSERT_DYLIB_BIN="$WORK_DIR/insert_dylib"
fi

"$INSERT_DYLIB_BIN" --all-yes --inplace --strip-codesig \
  "@executable_path/Frameworks/ClearFolioSim.dylib" "$SIM_APP/ClearFolioSim"

cat > "$SIM_APP/Info.plist" <<EOF
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
    <key>CFBundleDevelopmentRegion</key>
    <string>en</string>
    <key>CFBundleDisplayName</key>
    <string>ClearFolio</string>
    <key>CFBundleExecutable</key>
    <string>ClearFolioSim</string>
    <key>CFBundleIdentifier</key>
    <string>${SIM_BUNDLE_ID}</string>
    <key>CFBundleInfoDictionaryVersion</key>
    <string>6.0</string>
    <key>CFBundleName</key>
    <string>ClearFolio</string>
    <key>CFBundlePackageType</key>
    <string>APPL</string>
    <key>CFBundleShortVersionString</key>
    <string>1.0.0</string>
    <key>CFBundleVersion</key>
    <string>1</string>
    <key>CFBundleSupportedPlatforms</key>
    <array>
        <string>iPhoneSimulator</string>
    </array>
    <key>MinimumOSVersion</key>
    <string>${MIN_IOS}</string>
    <key>UILaunchScreen</key>
    <dict/>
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
</dict>
</plist>
EOF

codesign --force --sign - "$SIM_APP/Frameworks/ClearFolioSim.dylib"
codesign --force --sign - "$SIM_APP"

dump_diagnostics() {
  local udid="$1"
  echo "=== DiagnosticReports (newest ClearFolioSim reports) ==="
  find "$HOME/Library/Logs/DiagnosticReports" -maxdepth 2 -name '*ClearFolio*' -print 2>/dev/null | sort | tail -n 5 | while IFS= read -r rep; do
    echo "--- $rep ---"
    head -n 120 "$rep" || true
  done
  echo "=== Simulator unified log (last 2m) ==="
  xcrun simctl spawn "$udid" log show --last 2m --style compact \
    --predicate 'process == "ClearFolioSim" OR eventMessage CONTAINS "ClearFolioSim" OR eventMessage CONTAINS "ClearFolio"' \
    2>/dev/null | tail -n 120 || true
  xcrun simctl io "$udid" screenshot "$BUILD_DIR/simulator-failure.png" 2>/dev/null || true
}

# Pick an available iPhone Simulator.
SIM_UDID="$(xcrun simctl list devices available -j | python3 -c '
import json, sys
data = json.load(sys.stdin)
for runtime, devices in sorted(data.get("devices", {}).items(), reverse=True):
    if "iOS" not in runtime:
        continue
    for d in devices:
        if d.get("isAvailable") and "iPhone" in d.get("name", ""):
            print(d["udid"])
            sys.exit(0)
sys.exit(1)
')"

echo "Booting simulator UDID: $SIM_UDID"
xcrun simctl boot "$SIM_UDID" || true
xcrun simctl bootstatus "$SIM_UDID" -b

echo "Installing and launching $SIM_APP..."
xcrun simctl install "$SIM_UDID" "$SIM_APP"
LAUNCH_OUT="$(xcrun simctl launch "$SIM_UDID" "$SIM_BUNDLE_ID")"
echo "$LAUNCH_OUT"
APP_PID="$(echo "$LAUNCH_OUT" | awk -F': ' '{print $2}' | tr -d '[:space:]')"

sleep 4

if ! kill -0 "$APP_PID" >/dev/null 2>&1; then
  echo "ERROR: Simulator app PID $APP_PID exited prematurely!" >&2
  dump_diagnostics "$SIM_UDID"
  xcrun simctl shutdown "$SIM_UDID" || true
  exit 1
fi

echo "App PID $APP_PID is running cleanly. Capturing screenshot..."
xcrun simctl io "$SIM_UDID" screenshot "$BUILD_DIR/simulator-clearfolio.png"

# Verify the app survives backgrounding/re-activation without crashing.
xcrun simctl launch "$SIM_UDID" com.apple.Preferences || true
sleep 1
xcrun simctl launch "$SIM_UDID" "$SIM_BUNDLE_ID" >/dev/null
sleep 2

if ! kill -0 "$APP_PID" >/dev/null 2>&1; then
  echo "ERROR: Simulator app PID $APP_PID crashed after background/resume!" >&2
  dump_diagnostics "$SIM_UDID"
  xcrun simctl shutdown "$SIM_UDID" || true
  exit 1
fi

xcrun simctl io "$SIM_UDID" screenshot "$BUILD_DIR/simulator-resumed.png"
xcrun simctl shutdown "$SIM_UDID" || true

echo "iOS Simulator launch & lifecycle smoke test PASSED!"
