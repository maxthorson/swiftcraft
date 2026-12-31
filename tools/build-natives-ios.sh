#!/bin/bash
# Build the third-party native libraries LWJGL loads by path, as iOS frameworks.
#   tools/build-natives-ios.sh [ios-device|ios-simulator] [lib ...]
#   libs: shaderc spirv-cross freetype openal   (default: all)
# Output: third_party/build/frameworks-<target>/<Name>.framework
# Versions match the macOS natives Mojang ships with Minecraft 26.3 (see notes/01-feasibility-log.md).
set -euo pipefail
ROOT=$(cd "$(dirname "$0")/.." && pwd)
export DEVELOPER_DIR=${DEVELOPER_DIR:-/Applications/Xcode-beta.app/Contents/Developer}
export PATH=/opt/homebrew/bin:$PATH
TARGET=${1:-ios-device}; shift || true
LIBS=${*:-shaderc spirv-cross freetype openal}
case $TARGET in
  ios-device) SYSROOT=iphoneos; PLATFORM=iPhoneOS ;;
  ios-simulator) SYSROOT=iphonesimulator; PLATFORM=iPhoneSimulator ;;
  *) echo "target: ios-device or ios-simulator" >&2; exit 1 ;;
esac
MIN_IOS=17.0
SRC=$ROOT/third_party/src/natives
BUILD=$ROOT/third_party/build/natives-$TARGET
OUT=$ROOT/third_party/build/frameworks-$TARGET
mkdir -p "$SRC" "$BUILD" "$OUT"

fetch() {  # <dir> <repo> <tag>
  local dir=$SRC/$1
  if [ ! -d "$dir" ]; then git clone -q --depth 1 --branch "$3" "$2" "$dir"; fi
  echo "$1: $(git -C "$dir" describe --tags --always) $(git -C "$dir" rev-parse --short=12 HEAD)"
}

cmake_ios() {  # <src> <build> [cmake args...]
  local src=$1 bld=$2; shift 2
  cmake -S "$src" -B "$bld" -G Ninja -DCMAKE_BUILD_TYPE=Release \
    -DCMAKE_SYSTEM_NAME=iOS -DCMAKE_OSX_SYSROOT=$SYSROOT -DCMAKE_OSX_ARCHITECTURES=arm64 \
    -DCMAKE_OSX_DEPLOYMENT_TARGET=$MIN_IOS -DCMAKE_POSITION_INDEPENDENT_CODE=ON \
    -DCMAKE_XCODE_ATTRIBUTE_CODE_SIGNING_ALLOWED=NO -DCMAKE_INSTALL_NAME_DIR=@rpath \
    "$@" > "$bld.configure.log" 2>&1 || { tail -30 "$bld.configure.log"; return 1; }
}

# Wrap a dylib as <Name>.framework (binary <Name>, install name @rpath/<Name>.framework/<Name>).
frameworkize() {  # <dylib> <Name> <version>
  local dylib=$1 name=$2 version=$3 fw=$OUT/$2.framework
  rm -rf "$fw"; mkdir -p "$fw"
  cp "$dylib" "$fw/$name"
  install_name_tool -id "@rpath/$name.framework/$name" "$fw/$name"
  xcrun strip -x "$fw/$name"
  cat > "$fw/Info.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
  <key>CFBundleIdentifier</key><string>dev.swiftcraft.native.$(echo $name | tr '_' '-')</string>
  <key>CFBundleExecutable</key><string>$name</string>
  <key>CFBundleName</key><string>$name</string>
  <key>CFBundlePackageType</key><string>FMWK</string>
  <key>CFBundleShortVersionString</key><string>$version</string>
  <key>CFBundleVersion</key><string>$version</string>
  <key>CFBundleInfoDictionaryVersion</key><string>6.0</string>
  <key>CFBundleSupportedPlatforms</key><array><string>$PLATFORM</string></array>
  <key>MinimumOSVersion</key><string>$MIN_IOS</string>
</dict></plist>
PLIST
  echo "  -> $fw ($(du -h "$fw/$name" | cut -f1))"
}

build_shaderc() {
  fetch shaderc https://github.com/google/shaderc.git v2026.3
  (cd "$SRC/shaderc" && [ -d third_party/glslang ] || python3 utils/git-sync-deps > /dev/null)
  local b=$BUILD/shaderc
  cmake_ios "$SRC/shaderc" "$b" -DSHADERC_SKIP_TESTS=ON -DSHADERC_SKIP_EXAMPLES=ON -DSHADERC_SKIP_COPYRIGHT_CHECK=ON \
    -DSPIRV_SKIP_EXECUTABLES=ON -DSPIRV_SKIP_TESTS=ON -DENABLE_GLSLANG_BINARIES=OFF \
    -DSPIRV_TOOLS_BUILD_STATIC=ON -DENABLE_OPT=ON -DSHADERC_ENABLE_WERROR_COMPILE=OFF
  ninja -C "$b" shaderc_shared > "$b.build.log" 2>&1 || { tail -30 "$b.build.log"; return 1; }
  frameworkize "$(find "$b" -name 'libshaderc_shared*.dylib' -type f | head -1)" shaderc 2026.3
}

build_spirv_cross() {
  fetch spirv-cross https://github.com/KhronosGroup/SPIRV-Cross.git vulkan-sdk-1.4.357.0
  local b=$BUILD/spirv-cross
  cmake_ios "$SRC/spirv-cross" "$b" -DSPIRV_CROSS_SHARED=ON -DSPIRV_CROSS_STATIC=OFF -DSPIRV_CROSS_CLI=OFF \
    -DSPIRV_CROSS_ENABLE_TESTS=OFF -DSPIRV_CROSS_SKIP_INSTALL=ON
  ninja -C "$b" spirv-cross-c-shared > "$b.build.log" 2>&1 || { tail -30 "$b.build.log"; return 1; }
  frameworkize "$(find "$b" -name 'libspirv-cross-c-shared*.dylib' -type f | head -1)" spirv_cross 1.4.357.0
}

build_freetype() {
  fetch freetype https://github.com/freetype/freetype.git VER-2-15-0
  local b=$BUILD/freetype
  cmake_ios "$SRC/freetype" "$b" -DBUILD_SHARED_LIBS=ON -DFT_DISABLE_HARFBUZZ=ON -DFT_DISABLE_BROTLI=ON \
    -DFT_DISABLE_BZIP2=ON -DFT_DISABLE_PNG=ON -DFT_REQUIRE_ZLIB=ON
  ninja -C "$b" freetype > "$b.build.log" 2>&1 || { tail -30 "$b.build.log"; return 1; }
  frameworkize "$(find "$b" -name 'libfreetype*.dylib' -type f | head -1)" freetype 2.15.0
}

build_openal() {
  # LGPL-2.1: built for testing; distribution needs a compliance decision (see notes).
  fetch openal-soft https://github.com/kcat/openal-soft.git 1.25.2
  local b=$BUILD/openal-soft
  cmake_ios "$SRC/openal-soft" "$b" -DLIBTYPE=SHARED -DALSOFT_UTILS=OFF -DALSOFT_EXAMPLES=OFF -DALSOFT_TESTS=OFF \
    -DALSOFT_INSTALL=OFF -DALSOFT_INSTALL_CONFIG=OFF -DALSOFT_INSTALL_HRTF_DATA=OFF -DALSOFT_INSTALL_AMBDEC_PRESETS=OFF \
    -DALSOFT_BACKEND_COREAUDIO=ON -DALSOFT_REQUIRE_COREAUDIO=ON -DALSOFT_EMBED_HRTF_DATA=ON \
    -DHAVE_WFUNCTION_EFFECTS=OFF  # Xcode 27 clang trips OpenAL's -Werror=function-effects in coreaudio.cpp
  ninja -C "$b" OpenAL > "$b.build.log" 2>&1 || { tail -30 "$b.build.log"; return 1; }
  frameworkize "$(find "$b" -name 'libopenal*.dylib' -type f | head -1)" openal 1.25.2
}

status=0
for lib in $LIBS; do
  echo "== $lib ($TARGET)"
  case $lib in
    shaderc) build_shaderc || status=1 ;;
    spirv-cross) build_spirv_cross || status=1 ;;
    freetype) build_freetype || status=1 ;;
    openal) build_openal || status=1 ;;
    *) echo "unknown lib $lib" >&2; status=1 ;;
  esac
done
exit $status
