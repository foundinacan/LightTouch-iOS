# LightTouch-iOS

LightTouch-iOS is a SwiftUI iOS application (iOS 16.0+, `arm64`) that provides a touch-friendly frontend for running and managing emulated iOS environments and `.ipa` apps on-device using an Objective-C QEMU bridge (`QemuBridge`) with JIT support.

## Features

- **Real qemu-ios Engine (`Bridge/QemuBridge.m`)**: `dlopen`s the embedded arm64 `Frameworks/libqemu-arm-interp.dylib` (TCI interpreter) or `libqemu-arm-jit.dylib` (TCG JIT, when JIT is available) and drives qemu-ios through its `qemu_ios_*` C ABI: 60 Hz raw framebuffer pump, multi-touch, home/power/volume buttons, pause/resume, reset, and foreground/background lifecycle handling.
- **Prepared Device Packs (`PreparedDevice.swift`)**: qemu-ios boots a prepared device (NOR + NAND + iBoot + bootrom), not a raw IPSW. The app bundles `Resources/Devices/m68ap-1A543a.itbase` (iPhone 2G, iOS 1.0) and `Resources/Devices/n72ap-7E18.itbase` (iPod touch 2G, iOS 3.1.3), unpacks them into `Documents/Devices` on first launch, and clones writable NOR/NAND state per boot.
- **Firmware Auto-Download (`FirmwareManager.swift`)**: All 27 device/iOS catalog entries have download URLs; the default iPhone 2G / iOS 1.0 firmware auto-downloads on first launch.
- **IPA Library & Parser (`AppLibraryView` & `IPAParser`)**: Import `.ipa` packages, inspect bundle metadata, and organize installed apps.
- **App Catalog (`AppCatalogView`)**: Browse and manage available apps within the emulator environment.
- **JIT-Ready Entitlements**: Configured with `get-task-allow`, `com.apple.security.cs.allow-jit`, and `dynamic-codesigning` in `entitlements.plist`. Without JIT, the app falls back to the interpreter backend.

> **Device coverage:** Only the two bundled packs above boot today (iPhone 2G iOS 1.0 and iPod touch 2G iOS 3.1.3). Other device/iOS catalog entries download firmware, but qemu-ios will report that no prepared device pack is bundled until a matching `.itbase` is added under `Resources/Devices`.

## Bundled Engine Binaries

`Frameworks/libqemu-arm-interp.dylib` and `Frameworks/libqemu-arm-jit.dylib` are built from qemu-ios commit `b22569450548417f6ce11ddf0fad6328df0cc95f` for `arm64-apple-ios16.0` using the upstream `scripts/ios/build-deps.sh`, `scripts/ios/build-qemu.sh`, and `scripts/ios/make-dylib.sh` scripts. `project.yml` has a post-build script that copies them into `LightTouchiOS.app/Frameworks/` and ad-hoc signs them.

## Project Structure

- `LightTouchiOS/` — SwiftUI app sources (`LightTouchApp.swift`, `ContentView.swift`, `EmulatorView.swift`, `AppLibraryView.swift`, `AppCatalogView.swift`, `IPAParser.swift`, `Models.swift`)
- `Bridge/` — Objective-C QEMU bridge (`QemuBridge.h`, `QemuBridge.m`, `LightTouch-Bridging-Header.h`)
- `project.yml` — XcodeGen project specification (`com.lighttouch.ios`, iOS 16.0+, Swift 5.9, `arm64`)
- `Info.plist` & `entitlements.plist` — App configuration and JIT entitlements
- `.github/workflows/build-ipa.yml` — GitHub Actions workflow to build and package `LightTouch-iOS.ipa`

## Building `LightTouch-iOS.ipa`

### Option 1: GitHub Actions (Recommended)

The repository includes `.github/workflows/build-ipa.yml`, which runs on `macos-latest` on every push/PR to `main`/`master` or via manual `workflow_dispatch`:

1. Open the **Actions** tab in your GitHub repository.
2. Select **Build LightTouch-iOS IPA** and click **Run workflow** (or push a commit to `main`/`master`).
3. Once the workflow completes, download the `LightTouch-iOS-<branch>-<run_number>` artifact containing `LightTouch-iOS.ipa`.

### Option 2: Local Build with XcodeGen (macOS)

Requires macOS with Xcode 15.0+ and [XcodeGen](https://github.com/yonaskolb/XcodeGen) installed:

```bash
# 1. Install XcodeGen if needed
brew install xcodegen

# 2. Generate LightTouch-iOS.xcodeproj from project.yml
xcodegen generate

# 3. Build unsigned .app for iOS (arm64)
xcodebuild \
  -project LightTouch-iOS.xcodeproj \
  -scheme LightTouchiOS \
  -configuration Release \
  -sdk iphoneos \
  -destination "generic/platform=iOS" \
  -arch arm64 \
  -derivedDataPath build/DerivedData \
  CODE_SIGNING_ALLOWED=NO \
  CODE_SIGNING_REQUIRED=NO \
  CODE_SIGN_IDENTITY="" \
  build

# 4. Package into LightTouch-iOS.ipa
#    This rebuilds, ad-hoc signs with entitlements, and writes Unix modes
#    (0755 for directories/Mach-O executables/dylibs, 0644 for other files)
#    so LiveContainer's libarchive extraction preserves executable bits.
./scripts/package-ipa.sh
```

> **Important for LiveContainer:** do not place a top-level `Resources/` folder
> reference in the app bundle. CFBundle treats a bundle containing `Resources/`
> as an old-style layout and then `NSBundle.executablePath` can resolve to `nil`,
> which crashes LiveContainer in `overwriteExecPath` before any UI appears.
> `project.yml` copies `Resources/Devices` and the bootrom files to the bundle
> root instead; `scripts/make_ipa.py` verifies the zip entry permissions.

## Sideloading with SideStore & Enabling JIT (StikJIT)

1. **Sideload with SideStore**:
   - Transfer `LightTouch-iOS.ipa` to your iOS device (via AirDrop, Files, or iCloud Drive).
   - Open **SideStore**, tap **+** (or **My Apps** → **+**), and select `LightTouch-iOS.ipa` to install and sign it with your Apple ID.
2. **Enable JIT with StikJIT**:
   - Ensure your device is paired with StikJIT (and SideStore's VPN/tunnel is active if required).
   - Open **StikJIT**, select **LightTouch-iOS** (`com.lighttouch.ios`), and enable JIT before or while launching the app.

## Importing IPSWs and `.ipa` Files

- **Importing an IPSW**:
  - Save the `.ipsw` firmware file to the **Files** app on your iOS device.
  - In LightTouch-iOS, use the import action to pick the `.ipsw` file from the document picker.
- **Importing a `.ipa`**:
  - Save the `.ipa` file to the **Files** app (or share it directly to LightTouch-iOS).
  - Open **App Library** (`AppLibraryView`) and import the `.ipa`; `IPAParser` will extract its metadata and add it to your library.
