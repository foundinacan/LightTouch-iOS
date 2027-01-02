#!/bin/bash
# Build, ad-hoc sign with entitlements, and package LightTouch-iOS.ipa with
# Unix modes preserved (main executable and dylibs 0755, see make_ipa.py).
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
CONFIG="${CONFIG:-Release}"
OUT="${1:-$ROOT/LightTouch-iOS.ipa}"
DERIVED="${DERIVED_DATA:-$ROOT/build/DerivedData}"
WORK="$(mktemp -d "${TMPDIR:-/tmp}/lighttouch-pkg.XXXXXX")"
trap 'rm -rf "$WORK"' EXIT

cd "$ROOT"
if [ ! -f LightTouch-iOS.xcodeproj/project.pbxproj ] || [ project.yml -nt LightTouch-iOS.xcodeproj/project.pbxproj ]; then
  xcodegen generate
fi

xcodebuild -project LightTouch-iOS.xcodeproj -scheme LightTouchiOS \
  -configuration "$CONFIG" -sdk iphoneos -derivedDataPath "$DERIVED" \
  CODE_SIGNING_ALLOWED=NO CODE_SIGNING_REQUIRED=NO CODE_SIGN_IDENTITY="" \
  build >/dev/null

APP="$DERIVED/Build/Products/$CONFIG-iphoneos/LightTouchiOS.app"
[ -d "$APP" ] || { echo "error: built app not found at $APP" >&2; exit 1; }

mkdir -p "$WORK/Payload"
cp -Rp "$APP" "$WORK/Payload/LightTouchiOS.app"
APP="$WORK/Payload/LightTouchiOS.app"

# Sign nested Mach-O files first, then the bundle itself.
for f in "$APP"/Frameworks/*.dylib; do
  [ -e "$f" ] && xcrun codesign --force --sign - --timestamp=none "$f"
done
xcrun codesign --force --sign - --timestamp=none \
  --entitlements "$ROOT/entitlements.plist" "$APP"
xcrun codesign --verify --deep --strict "$APP"

python3 "$ROOT/scripts/make_ipa.py" "$APP" "$OUT"
echo "packaged $OUT"
