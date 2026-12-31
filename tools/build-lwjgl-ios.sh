#!/bin/bash
# Build LWJGL's JNI code (core + stb + vma) for iOS arm64 as one static library linked into the app.
#   tools/build-lwjgl-ios.sh [ios-device|ios-simulator]
#     -> third_party/build/lwjgl-ios/liblwjgl-ios.a  (simulator: lwjgl-ios-sim/)
# Mirrors LWJGL's config/macos/build.xml (flags, source sets), retargeted to iOS. Function-pointer
# bindings (SDL, Vulkan/MoltenVK, shaderc, spvc, freetype, openal) need no LWJGL C code here.
set -euo pipefail
TARGET=${1:-ios-device}
case $TARGET in
  ios-device) SDKNAME=iphoneos; TRIPLE=arm64-apple-ios17.0; JDKDIR=x; OUTNAME=lwjgl-ios ;;
  ios-simulator) SDKNAME=iphonesimulator; TRIPLE=arm64-apple-ios17.0-simulator; JDKDIR=sim; OUTNAME=lwjgl-ios-sim ;;
  *) echo "target: ios-device or ios-simulator" >&2; exit 1 ;;
esac
ROOT=$(cd "$(dirname "$0")/.." && pwd)
export DEVELOPER_DIR=${DEVELOPER_DIR:-/Applications/Xcode-beta.app/Contents/Developer}
LWJGL_TAG=3.4.3; LWJGL_COMMIT=30fac9b95f99cda97312232be25ba55297bf9951
SRC=$ROOT/third_party/src/lwjgl3
[ -d "$SRC" ] || git clone -q --depth 1 --branch $LWJGL_TAG https://github.com/LWJGL/lwjgl3.git "$SRC"
[ "$(git -C "$SRC" rev-parse HEAD)" = $LWJGL_COMMIT ] || { echo "lwjgl3 is not $LWJGL_COMMIT" >&2; exit 1; }

JDK=$ROOT/third_party/src/jdk-swiftcraft-27/$JDKDIR                       # jni.h + the libffi we link
FFI_INC=$ROOT/third_party/src/build/jdk/build/mobile-runtime/libffi-$TARGET/include
OUT=$ROOT/third_party/build/$OUTNAME; OBJ=$OUT/obj
rm -rf "$OUT"; mkdir -p "$OBJ"
M=$SRC/modules/lwjgl
SDK=$(xcrun --sdk $SDKNAME --show-sdk-path)
CC="xcrun --sdk $SDKNAME clang"
COMMON="-target $TRIPLE -isysroot $SDK -O3 -fPIC -DNDEBUG -DLWJGL_MACOS -DLWJGL_arm64
  -I$ROOT/native/lwjgl-ios/include -I$JDK/include -I$M/core/src/main/c -I$M/core/src/main/c/macos -I$FFI_INC"

compile() {  # <lang c|c++> <extra flags> <files...>
  local lang=$1 extra=$2; shift 2
  for f in "$@"; do
    local o=$OBJ/$(basename "${f%.*}").o
    if [ $lang = c ]; then $CC -c -ObjC $COMMON $extra "$f" -o "$o"
    else xcrun --sdk $SDKNAME clang++ -c -std=c++20 $COMMON $extra "$f" -o "$o"; fi
  done
}

# core (common_tools.c's JNI_OnLoad is renamed; native/lwjgl-ios/static_onload.c wraps it)
compile c "-Wall -DJNI_OnLoad=lwjgl_core_JNI_OnLoad" \
  $M/core/src/main/c/*.c $M/core/src/generated/c/*.c $M/core/src/generated/c/macos/*.c
# stb (build_simple: generated C with src/main/c on the include path)
compile c "-I$M/stb/src/main/c" $M/stb/src/generated/c/*.c
# vma (C++, needs Vulkan headers)
compile c++ "-I$M/vma/src/main/c -I$M/vulkan/src/main/c" $M/vma/src/generated/c/*.cpp
# opengl JNI (Minecraft's NativeLibrariesBootstrap loads it even with the Vulkan backend); macOS build excludes WGL
compile c "-I$M/opengl/src/main/c" $(ls $M/opengl/src/generated/c/*.c | grep -vE 'WGL|GLX')
compile c "" "$ROOT/native/lwjgl-ios/static_onload.c"

xcrun --sdk $SDKNAME libtool -static -o "$OUT/liblwjgl-ios.a" "$OBJ"/*.o
echo "built $OUT/liblwjgl-ios.a ($(ls "$OBJ" | wc -l | tr -d ' ') objects)"
