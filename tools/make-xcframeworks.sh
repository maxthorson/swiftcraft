#!/bin/bash
# Combine device + simulator builds of our native frameworks into xcframeworks the Xcode projects reference.
#   tools/make-xcframeworks.sh  ->  third_party/build/xcframeworks/<Name>.xcframework
set -euo pipefail
ROOT=$(cd "$(dirname "$0")/.." && pwd)
export DEVELOPER_DIR=${DEVELOPER_DIR:-/Applications/Xcode-beta.app/Contents/Developer}
D=$ROOT/third_party/build/frameworks-ios-device; S=$ROOT/third_party/build/frameworks-ios-simulator
OUT=$ROOT/third_party/build/xcframeworks; mkdir -p "$OUT"
for fw in "$D"/*.framework; do
  name=$(basename "$fw" .framework)
  args=(-framework "$fw"); [ -d "$S/$name.framework" ] && args+=(-framework "$S/$name.framework")
  rm -rf "$OUT/$name.xcframework"
  xcodebuild -create-xcframework "${args[@]}" -output "$OUT/$name.xcframework" > /dev/null
  echo "$name.xcframework: $(ls "$OUT/$name.xcframework" | grep -v Info.plist | tr '\n' ' ')"
done
