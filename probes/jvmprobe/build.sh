#!/bin/bash
# Build JVMProbe.app without an Xcode project.
#   ./build.sh sim                      -> build/sim/JVMProbe.app (ad-hoc signed)
#   ./build.sh device <identity> <profile.mobileprovision> <bundle-id>
set -euo pipefail
export DEVELOPER_DIR=${DEVELOPER_DIR:-/Applications/Xcode-beta.app/Contents/Developer}
HERE=$(cd "$(dirname "$0")" && pwd)
ROOT=$(cd "$HERE/../.." && pwd)
JDK_TAG=jdk-mobile-27b35.3
MODE=${1:?sim or device}

case $MODE in
  sim)    SDK=iphonesimulator; TARGET=arm64-apple-ios17.0-simulator; JDK=$ROOT/third_party/src/$JDK_TAG/sim ;;
  device) SDK=iphoneos;        TARGET=arm64-apple-ios17.0;           JDK=$ROOT/third_party/src/$JDK_TAG/x ;;
  *) echo "unknown mode $MODE" >&2; exit 1 ;;
esac
BUNDLE_ID=${4:-dev.swiftcraft.jvmprobe}
OUT=$HERE/build/$MODE; APP=$OUT/JVMProbe.app
rm -rf "$OUT"; mkdir -p "$APP/classes"

# 1. Java probe, compiled for the game's required feature release (class major 69 = Java 25).
javac --release 25 -d "$APP/classes" "$HERE"/java/*.java
MAJOR=$(javap -v -cp "$APP/classes" Probe | awk '/major version/{print $3}')
echo "Probe.class major version: $MAJOR"; [ "$MAJOR" = 69 ]

# 2. Native host, statically linked with the Zero VM. -export_dynamic lets the VM dlsym its own natives.
S=$JDK/static
xcrun -sdk $SDK clang -target $TARGET -fobjc-arc -O2 -I"$JDK/include" \
  "$HERE/app/main.m" -o "$APP/JVMProbe" \
  -force_load $S/libjvm.a \
  $(for l in java nio net zip jimage verify extnet fallbackLinker syslookup; do echo -force_load $S/lib$l.a; done) \
  $S/libffi.a -Wl,-export_dynamic -lz -lc++ \
  -framework UIKit -framework Metal -framework MetalKit -framework QuartzCore -framework CoreGraphics \
  -framework Foundation -framework CoreFoundation -framework Security -framework SystemConfiguration

# 3. Runtime image: the VM uses <executable dir>/lib as java.home.
cp -R "$JDK/lib" "$APP/lib"
find "$APP" -name .DS_Store -delete
sed "s/\$(PRODUCT_BUNDLE_IDENTIFIER)/$BUNDLE_ID/" "$HERE/app/Info.plist" > "$APP/Info.plist"
plutil -lint "$APP/Info.plist" >/dev/null

# 4. Sign. No entitlements beyond what the profile grants: specifically no
#    dynamic-codesigning, allow-jit, get-task-allow in release, or private keys.
if [ "$MODE" = sim ]; then
  codesign --force --sign - "$APP"
else
  IDENTITY=${2:?signing identity}; PROFILE=${3:?provisioning profile}
  cp "$PROFILE" "$APP/embedded.mobileprovision"
  security cms -D -i "$PROFILE" > "$OUT/profile.plist"
  /usr/libexec/PlistBuddy -x -c 'Print :Entitlements' "$OUT/profile.plist" > "$OUT/entitlements.plist"
  codesign --force --timestamp=none --sign "$IDENTITY" --entitlements "$OUT/entitlements.plist" "$APP"
fi
codesign --verify --deep --strict "$APP"
echo "== entitlements in signed app"; codesign -d --entitlements - --xml "$APP" 2>/dev/null | plutil -p - 2>/dev/null || echo "(none)"
du -sh "$APP"
