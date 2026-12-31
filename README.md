# LightTouch-iOS

LightTouch-iOS is a SwiftUI iOS application (iOS 16.0+, `arm64`) that provides a touch-friendly frontend for running and managing emulated iOS environments and `.ipa` apps on-device using an Objective-C QEMU bridge (`QemuBridge`) with JIT support.

## Features

- **Emulator Frontend (`EmulatorView` & `QemuBridge`)**: Interactive touch-capable emulator view backed by `Bridge/QemuBridge.h` and `Bridge/QemuBridge.m`.
- **IPSW Firmware Import**: Import `.ipsw` firmware images into the app to boot and manage emulated iOS environments.
- **IPA Library & Parser (`AppLibraryView` & `IPAParser`)**: Import `.ipa` packages, inspect bundle metadata, and organize installed apps.
- **App Catalog (`AppCatalogView`)**: Browse and manage available apps within the emulator environment.
- **JIT-Ready Entitlements**: Configured with `get-task-allow`, `com.apple.security.cs.allow-jit`, and `dynamic-codesigning` in `entitlements.plist`.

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
rm -rf build/Payload
mkdir -p build/Payload
ditto build/DerivedData/Build/Products/Release-iphoneos/LightTouchiOS.app build/Payload/LightTouchiOS.app
codesign --force --sign - --entitlements entitlements.plist build/Payload/LightTouchiOS.app
cd build && zip -r -y LightTouch-iOS.ipa Payload
```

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
