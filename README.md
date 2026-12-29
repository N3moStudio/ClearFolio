# ClearFolio

A lightweight, native-Apple PDF scanner decoy (`VisionKit` + `PDFKit`) compiled as a single injectable iOS `.dylib` for sideloaded apps signed with your own developer certificate (e.g. via **FlareStore**).

On launch it opens straight into **ClearFolio**, a real working PDF scanner with no visible hints of the host app underneath.

## Unlock Flow
1. Open the app → lands directly on **ClearFolio** (native `VNDocumentCameraViewController` scanner, PDF import, `PDFView` viewer, rename, delete, share/export).
2. Tap the **Settings** gear (top-left) → **About ClearFolio**.
3. Tap the subtle **lock icon** at the bottom:
   - **First run:** prompts you to create and confirm a passcode (stored as a salted SHA-256 hash in the iOS Keychain).
   - **After setup:** enter your passcode to fade away ClearFolio and reveal the **native host app** running underneath.
4. **Long-press the lock icon** (and verify your passcode) to access hidden options:
   - Auto-lock grace period (`Immediately`, `15 seconds`, `1 minute`, `5 minutes`)
   - Quick-Lock Dot toggle (subtle draggable dot while unlocked; double-tap to snap back to ClearFolio)
   - Shake to Lock toggle
   - Lock on Screenshot toggle
   - Change Passcode

## Privacy Guards Included
- **App Switcher masking:** Immediately brings ClearFolio back on top during `willResignActive` / `didEnterBackground`, so the multitasking card never previews the host app.
- **Audio & media silence:** Deactivates the audio session and clears `MPNowPlayingInfoCenter` when locking.
- **Badge clearing:** Clears the app icon badge count while locked.
- **No host-class hooks:** Only hooks standard UIKit/Scene lifecycle (plus a tiny `UIWindow.motionEnded:` shake swizzle), so host app updates won't break it.
- **Isolated local storage:** Saved PDFs live in `Documents/ClearFolioScans/`.

## Project Structure
```text
ClearFolio/
├── .github/workflows/build-and-inject.yml  # Runs swift test, builds .dylib, optional IPA patch
├── Package.swift                           # SwiftPM package for CoverCore + unit tests
├── Scripts/
│   ├── build_dylib.sh                      # Builds arm64 iOS ClearFolio.dylib (iOS 15+)
│   └── inject_ipa.sh                       # Injects dylib & patches Info.plist/name/icon
├── Sources/
│   ├── CoverCore/                          # Pure Swift lock state, passcode store, PDF metadata
│   ├── CoverUI/                            # Native VisionKit/PDFKit scanner, Settings, About, overlay shell
│   └── CoverLoader/                        # Obj-C constructor + shake gesture swizzle
└── Tests/CoverCoreTests/                   # XCTest suite for core logic
```

## Build & Test on GitHub Actions
1. Push this folder to a **private** GitHub repository.
2. Every push automatically runs:
   - `swift test` (tests `CoverLockState`, `PasscodeStore`, and `ScanDocumentStore`)
   - `./Scripts/build_dylib.sh` (compiles `arm64-apple-ios15.0` `ClearFolio.dylib` and uploads it as an artifact)
3. **Optional — patch your own decrypted IPA in GitHub Actions:**
   - Go to **Actions → Build & Test ClearFolio → Run workflow**.
   - Supply:
     - `ipa_url`: temporary HTTPS link to your own decrypted host `.ipa` (never commit decrypted IPAs to git).
     - `app_display_name`: `ClearFolio` (default).
     - `bundle_id`: your custom bundle ID (optional, recommended if installing under your dev cert).
     - `strip_plugins`: `true` (default — removes `PlugIns/` extensions for smoother single-cert signing in FlareStore).
   - *(Optional icon)* Place a 1024×1024 PNG at `Assets/icon-1024.png` in your repo to replace the app icon automatically.
   - Download `ClearFolio-Patched-IPA` from the workflow artifacts, sign it with your developer certificate, and install via **FlareStore**.

## Build Locally on macOS
```bash
swift test
chmod +x Scripts/build_dylib.sh Scripts/inject_ipa.sh
./Scripts/build_dylib.sh

# Inject into your own decrypted IPA:
APP_DISPLAY_NAME="ClearFolio" \
NEW_BUNDLE_ID="com.yourname.clearfolio" \
STRIP_PLUGINS=1 \
./Scripts/inject_ipa.sh /path/to/decrypted-host.ipa ./dist/ClearFolio-Patched.ipa
```

## Notes
- This project contains **no** third-party app binaries or copyrighted code; you supply your own decrypted `.ipa`.
- `inject_ipa.sh` compiles [`insert_dylib`](https://github.com/tyilo/insert_dylib) on the fly if it isn't already installed on `PATH`.
- Modifying third-party client IPAs may violate the host app's terms of service; keep that in mind before using it with your main account.
