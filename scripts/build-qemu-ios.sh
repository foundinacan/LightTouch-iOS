#!/usr/bin/env bash
#
# build-qemu-ios.sh
#
# Documents and automates cross-compiling QEMU for iOS (aarch64-apple-ios)
# into a static library (libqemu-ios.a) suitable for linking with LightTouch-iOS.
#
# Requirements (macOS host):
#   - Xcode with iPhoneOS SDK installed
#   - Homebrew packages: meson, ninja, pkg-config, glib, pixman, libffi, gettext
#   - iOS-built static dependencies (glib, pixman, libffi, etc.) or a
#     cross-compilation sysroot/prefix (e.g., via UTM's sysroot or custom build).
#
# Usage:
#   ./scripts/build-qemu-ios.sh [options]
#
# Environment variables (optional):
#   QEMU_SRC_DIR      Path to qemu source tree (default: ./build/qemu-src)
#   QEMU_REPO_URL     Git URL to clone if QEMU_SRC_DIR does not exist
#                     (default: https://github.com/utmapp/qemu.git)
#   QEMU_BRANCH       Git branch/tag to checkout (default: utm-v9.1.2 or main)
#   BUILD_DIR         Meson/Ninja build directory (default: ./build/qemu-ios)
#   OUTPUT_DIR        Directory where libqemu-ios.a is placed (default: ./Vendor/qemu-ios)
#   IOS_MIN_VERSION   Minimum iOS deployment target (default: 15.0)
#   IOS_PREFIX        Path to cross-compiled iOS dependencies (glib, pixman, etc.)
#

set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="$(cd "${SCRIPT_DIR}/.." && pwd)"

QEMU_SRC_DIR="${QEMU_SRC_DIR:-${REPO_ROOT}/build/qemu-src}"
QEMU_REPO_URL="${QEMU_REPO_URL:-https://github.com/utmapp/qemu.git}"
QEMU_BRANCH="${QEMU_BRANCH:-main}"
BUILD_DIR="${BUILD_DIR:-${REPO_ROOT}/build/qemu-ios}"
OUTPUT_DIR="${OUTPUT_DIR:-${REPO_ROOT}/Vendor/qemu-ios}"
IOS_MIN_VERSION="${IOS_MIN_VERSION:-15.0}"
IOS_PREFIX="${IOS_PREFIX:-${REPO_ROOT}/build/ios-deps}"

if [[ "$(uname -s)" != "Darwin" ]]; then
    echo "Error: Cross-compiling for aarch64-apple-ios requires macOS with Xcode." >&2
    exit 1
fi

SDK_PATH="$(xcrun --sdk iphoneos --show-sdk-path)"
CC="$(xcrun --sdk iphoneos --find clang)"
CXX="$(xcrun --sdk iphoneos --find clang++)"
AR="$(xcrun --sdk iphoneos --find ar)"
RANLIB="$(xcrun --sdk iphoneos --find ranlib)"
STRIP="$(xcrun --sdk iphoneos --find strip)"

ARCH_FLAGS="-arch arm64 -isysroot ${SDK_PATH} -miphoneos-version-min=${IOS_MIN_VERSION}"

echo "==> iPhoneOS SDK: ${SDK_PATH}"
echo "==> Output dir:   ${OUTPUT_DIR}"

if [[ ! -d "${QEMU_SRC_DIR}" ]]; then
    echo "==> Cloning QEMU from ${QEMU_REPO_URL} (${QEMU_BRANCH})..."
    mkdir -p "$(dirname "${QEMU_SRC_DIR}")"
    git clone --depth 1 --branch "${QEMU_BRANCH}" "${QEMU_REPO_URL}" "${QEMU_SRC_DIR}"
fi

mkdir -p "${BUILD_DIR}" "${OUTPUT_DIR}/lib" "${OUTPUT_DIR}/include"

CROSS_FILE="${BUILD_DIR}/aarch64-apple-ios.meson"
cat > "${CROSS_FILE}" <<EOF
[binaries]
c = ['${CC}']
cpp = ['${CXX}']
ar = ['${AR}']
ranlib = ['${RANLIB}']
strip = ['${STRIP}']
pkg-config = 'pkg-config'

[built-in options]
c_args = ['-arch', 'arm64', '-isysroot', '${SDK_PATH}', '-miphoneos-version-min=${IOS_MIN_VERSION}', '-I${IOS_PREFIX}/include']
cpp_args = ['-arch', 'arm64', '-isysroot', '${SDK_PATH}', '-miphoneos-version-min=${IOS_MIN_VERSION}', '-I${IOS_PREFIX}/include']
c_link_args = ['-arch', 'arm64', '-isysroot', '${SDK_PATH}', '-miphoneos-version-min=${IOS_MIN_VERSION}', '-L${IOS_PREFIX}/lib']
cpp_link_args = ['-arch', 'arm64', '-isysroot', '${SDK_PATH}', '-miphoneos-version-min=${IOS_MIN_VERSION}', '-L${IOS_PREFIX}/lib']

[host_machine]
system = 'darwin'
subsystem = 'ios'
cpu_family = 'aarch64'
cpu = 'arm64'
endian = 'little'
EOF

export PKG_CONFIG_PATH="${IOS_PREFIX}/lib/pkgconfig:${PKG_CONFIG_PATH:-}"
export PKG_CONFIG_LIBDIR="${IOS_PREFIX}/lib/pkgconfig"

echo "==> Configuring QEMU for aarch64-apple-ios..."
pushd "${BUILD_DIR}" >/dev/null

"${QEMU_SRC_DIR}/configure" \
    --cross-prefix="" \
    --meson=meson \
    --cross-file="${CROSS_FILE}" \
    --target-list=x86_64-softmmu,aarch64-softmmu \
    --enable-tcg \
    --disable-kvm \
    --disable-hvf \
    --disable-xen \
    --disable-gtk \
    --disable-sdl \
    --disable-vnc \
    --disable-cocoa \
    --disable-curses \
    --disable-tools \
    --disable-docs \
    --disable-guest-agent \
    --enable-slirp \
    --extra-cflags="${ARCH_FLAGS} -fPIC -DCONFIG_IOS=1" \
    --extra-ldflags="${ARCH_FLAGS}"

echo "==> Building QEMU objects..."
ninja -j"$(sysctl -n hw.ncpu)"

echo "==> Archiving static library libqemu-ios.a..."
# Collect object files from the softmmu/common archives into a single static library.
# Note: Depending on the QEMU version, libqemu-system-*.a or libcommon.fa/libqemuutil.a
# may be produced; combine all static archives/objects into libqemu-ios.a.
STATIC_LIBS=()
while IFS= read -r -d '' lib; do
    STATIC_LIBS+=("${lib}")
done < <(find . -maxdepth 2 -name "*.a" -print0)

if [[ ${#STATIC_LIBS[@]} -eq 0 ]]; then
    echo "Error: No static archives (*.a) found in ${BUILD_DIR}." >&2
    exit 1
fi

libtool -static -o "${OUTPUT_DIR}/lib/libqemu-ios.a" "${STATIC_LIBS[@]}"

popd >/dev/null

echo "==> Built ${OUTPUT_DIR}/lib/libqemu-ios.a successfully."
