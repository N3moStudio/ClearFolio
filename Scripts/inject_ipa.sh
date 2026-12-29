#!/usr/bin/env bash
set -euo pipefail

if [[ $# -lt 2 ]]; then
  echo "Usage: $0 <input.ipa> <output.ipa>"
  echo "Optional env vars:"
  echo "  DYLIB_PATH=./build/ClearFolio.dylib"
  echo "  APP_DISPLAY_NAME=ClearFolio"
  echo "  NEW_BUNDLE_ID=com.example.clearfolio"
  echo "  ICON_PATH=/path/to/icon-1024.png"
  echo "  STRIP_PLUGINS=0|1"
  exit 1
fi

INPUT_IPA="$1"
OUTPUT_IPA="$2"
ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
DYLIB_PATH="${DYLIB_PATH:-$ROOT_DIR/build/ClearFolio.dylib}"
APP_DISPLAY_NAME="${APP_DISPLAY_NAME:-ClearFolio}"
NEW_BUNDLE_ID="${NEW_BUNDLE_ID:-}"
ICON_PATH="${ICON_PATH:-}"
STRIP_PLUGINS="${STRIP_PLUGINS:-0}"

if [[ ! -f "$INPUT_IPA" ]]; then
  echo "Error: Input IPA not found: $INPUT_IPA" >&2
  exit 1
fi

if [[ ! -f "$DYLIB_PATH" ]]; then
  echo "Error: Dylib not found: $DYLIB_PATH (run Scripts/build_dylib.sh first)" >&2
  exit 1
fi

WORK_DIR="$(mktemp -d)"
trap 'rm -rf "$WORK_DIR"' EXIT

# Locate or build insert_dylib.
INSERT_DYLIB_BIN="${INSERT_DYLIB:-}"
if [[ -z "$INSERT_DYLIB_BIN" ]]; then
  if command -v insert_dylib >/dev/null 2>&1; then
    INSERT_DYLIB_BIN="$(command -v insert_dylib)"
  else
    echo "Building insert_dylib from source..."
    git clone --depth 1 https://github.com/tyilo/insert_dylib.git "$WORK_DIR/insert_dylib_src"
    clang -O2 -o "$WORK_DIR/insert_dylib" "$WORK_DIR/insert_dylib_src/insert_dylib/main.c"
    INSERT_DYLIB_BIN="$WORK_DIR/insert_dylib"
  fi
fi

echo "Unpacking $INPUT_IPA..."
unzip -q "$INPUT_IPA" -d "$WORK_DIR/unpacked"

APP_DIR="$(find "$WORK_DIR/unpacked/Payload" -maxdepth 1 -name '*.app' -type d | head -n 1)"
if [[ -z "$APP_DIR" ]]; then
  echo "Error: No .app bundle found inside Payload/" >&2
  exit 1
fi

PLIST="$APP_DIR/Info.plist"
EXECUTABLE="$(/usr/libexec/PlistBuddy -c 'Print :CFBundleExecutable' "$PLIST")"
APP_BIN="$APP_DIR/$EXECUTABLE"
DYLIB_NAME="$(basename "$DYLIB_PATH")"

echo "Patching app bundle: $(basename "$APP_DIR") (executable: $EXECUTABLE)"

mkdir -p "$APP_DIR/Frameworks"
cp -f "$DYLIB_PATH" "$APP_DIR/Frameworks/$DYLIB_NAME"
chmod +x "$APP_DIR/Frameworks/$DYLIB_NAME"

# Ensure the executable runs properly with the newly loaded dylib.
"$INSERT_DYLIB_BIN" --all-yes --inplace --strip-codesig \
  "@executable_path/Frameworks/$DYLIB_NAME" "$APP_BIN"

set_plist_string() {
  local key="$1"
  local value="$2"
  plutil -replace "$key" -string "$value" "$PLIST"
}

ensure_plist_string() {
  local key="$1"
  local value="$2"
  if ! /usr/libexec/PlistBuddy -c "Print :$key" "$PLIST" >/dev/null 2>&1; then
    plutil -replace "$key" -string "$value" "$PLIST"
  fi
}

# Rebrand display name to match the ClearFolio decoy.
set_plist_string "CFBundleDisplayName" "$APP_DISPLAY_NAME"
set_plist_string "CFBundleName" "$APP_DISPLAY_NAME"

if [[ -n "$NEW_BUNDLE_ID" ]]; then
  echo "Setting CFBundleIdentifier -> $NEW_BUNDLE_ID"
  set_plist_string "CFBundleIdentifier" "$NEW_BUNDLE_ID"
fi

# Ensure scanner/export permission descriptions exist without clobbering host strings.
ensure_plist_string "NSCameraUsageDescription" "ClearFolio uses the camera to scan paper documents into PDFs."
ensure_plist_string "NSPhotoLibraryUsageDescription" "ClearFolio accesses your library to import images as PDFs."
ensure_plist_string "NSPhotoLibraryAddUsageDescription" "ClearFolio saves exported scans when requested."

# Optional app icon override from a 1024x1024 PNG.
if [[ -n "$ICON_PATH" && -f "$ICON_PATH" ]]; then
  echo "Replacing app icon from $ICON_PATH..."
  sips -z 120 120 "$ICON_PATH" --out "$APP_DIR/ClearFolioIcon60x60@2x.png" >/dev/null
  sips -z 180 180 "$ICON_PATH" --out "$APP_DIR/ClearFolioIcon60x60@3x.png" >/dev/null
  sips -z 152 152 "$ICON_PATH" --out "$APP_DIR/ClearFolioIcon76x76@2x~ipad.png" >/dev/null

  /usr/libexec/PlistBuddy -c "Delete :CFBundleIcons" "$PLIST" >/dev/null 2>&1 || true
  /usr/libexec/PlistBuddy -c "Add :CFBundleIcons dict" "$PLIST"
  /usr/libexec/PlistBuddy -c "Add :CFBundleIcons:CFBundlePrimaryIcon dict" "$PLIST"
  /usr/libexec/PlistBuddy -c "Add :CFBundleIcons:CFBundlePrimaryIcon:CFBundleIconFiles array" "$PLIST"
  /usr/libexec/PlistBuddy -c "Add :CFBundleIcons:CFBundlePrimaryIcon:CFBundleIconFiles:0 string ClearFolioIcon60x60" "$PLIST"
  /usr/libexec/PlistBuddy -c "Add :CFBundleIcons:CFBundlePrimaryIcon:UIPrerenderedIcon bool false" "$PLIST"

  /usr/libexec/PlistBuddy -c "Delete :CFBundleIcons~ipad" "$PLIST" >/dev/null 2>&1 || true
  /usr/libexec/PlistBuddy -c "Add :CFBundleIcons~ipad dict" "$PLIST"
  /usr/libexec/PlistBuddy -c "Add :CFBundleIcons~ipad:CFBundlePrimaryIcon dict" "$PLIST"
  /usr/libexec/PlistBuddy -c "Add :CFBundleIcons~ipad:CFBundlePrimaryIcon:CFBundleIconFiles array" "$PLIST"
  /usr/libexec/PlistBuddy -c "Add :CFBundleIcons~ipad:CFBundlePrimaryIcon:CFBundleIconFiles:0 string ClearFolioIcon60x60" "$PLIST"
  /usr/libexec/PlistBuddy -c "Add :CFBundleIcons~ipad:CFBundlePrimaryIcon:CFBundleIconFiles:1 string ClearFolioIcon76x76" "$PLIST"
fi

if [[ "$STRIP_PLUGINS" == "1" && -d "$APP_DIR/PlugIns" ]]; then
  echo "Stripping PlugIns/ for cleaner single-cert re-signing..."
  rm -rf "$APP_DIR/PlugIns"
fi

# Strip old signatures so FlareStore can re-sign cleanly with your developer certificate.
find "$APP_DIR" -name '_CodeSignature' -type d -exec rm -rf {} + 2>/dev/null || true
rm -f "$APP_DIR/embedded.mobileprovision"

# Re-pack IPA cleanly.
OUT_ABS="$(mkdir -p "$(dirname "$OUTPUT_IPA")" && cd "$(dirname "$OUTPUT_IPA")" && pwd)/$(basename "$OUTPUT_IPA")"
rm -f "$OUT_ABS"
(
  cd "$WORK_DIR/unpacked"
  zip -qry "$OUT_ABS" Payload
)

echo "Done! Unsigned patched IPA ready for FlareStore:"
echo "  $OUT_ABS"
