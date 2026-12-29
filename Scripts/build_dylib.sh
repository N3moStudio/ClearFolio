#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
BUILD_DIR="${BUILD_DIR:-$ROOT_DIR/build}"
MIN_IOS="${MIN_IOS:-15.0}"
SDK_NAME="${SDK_NAME:-iphoneos}"
ARCH="${ARCH:-arm64}"
DYLIB_NAME="${DYLIB_NAME:-PageFineCover.dylib}"
OUT_DYLIB="$BUILD_DIR/$DYLIB_NAME"

if [[ "$SDK_NAME" == "iphonesimulator" ]]; then
  TARGET_TRIPLE="${ARCH}-apple-ios${MIN_IOS}-simulator"
else
  TARGET_TRIPLE="${ARCH}-apple-ios${MIN_IOS}"
fi

mkdir -p "$BUILD_DIR"

SDK_PATH="$(xcrun --sdk "$SDK_NAME" --show-sdk-path)"
echo "Using SDK: $SDK_NAME ($SDK_PATH)"
echo "Target: $TARGET_TRIPLE"

OBJ_FILE="$BUILD_DIR/CoverLoader-${SDK_NAME}.o"

xcrun --sdk "$SDK_NAME" clang \
  -target "$TARGET_TRIPLE" \
  -isysroot "$SDK_PATH" \
  -fobjc-arc \
  -O2 \
  -c "$ROOT_DIR/Sources/CoverLoader/CoverLoader.m" \
  -o "$OBJ_FILE"

CORE_SOURCES=()
while IFS= read -r file; do
  CORE_SOURCES+=("$file")
done < <(find "$ROOT_DIR/Sources/CoverCore" -name '*.swift' | sort)

UI_SOURCES=()
while IFS= read -r file; do
  UI_SOURCES+=("$file")
done < <(find "$ROOT_DIR/Sources/CoverUI" -name '*.swift' | sort)

xcrun --sdk "$SDK_NAME" swiftc \
  -target "$TARGET_TRIPLE" \
  -sdk "$SDK_PATH" \
  -emit-library \
  -module-name PageFineCover \
  -O \
  -parse-as-library \
  -o "$OUT_DYLIB" \
  -Xlinker -install_name -Xlinker "@executable_path/Frameworks/$DYLIB_NAME" \
  -Xlinker -ObjC \
  -framework UIKit \
  -framework Foundation \
  -framework VisionKit \
  -framework PDFKit \
  -framework Security \
  -framework CryptoKit \
  -framework AVFoundation \
  -framework MediaPlayer \
  -framework UserNotifications \
  -framework UniformTypeIdentifiers \
  "$OBJ_FILE" \
  "${CORE_SOURCES[@]}" \
  "${UI_SOURCES[@]}"

# Ad-hoc sign locally so the binary is structurally valid before FlareStore re-signs it.
codesign --force --sign - "$OUT_DYLIB"

echo "Built $OUT_DYLIB"
file "$OUT_DYLIB"
otool -L "$OUT_DYLIB"
