#!/bin/bash
# Copy a launch spec and the game files it needs into the probe app's Documents/game.
#   tools/stage-game.sh <sim|device> [launch-dir=launch/26.3-demo-vulkan]
# Sources: third_party/mc-cache (sha1-verified by tools/mcfetch.py). Dev/test staging of the user's own game files
# onto their own device; the app will import/fetch these itself (handoff section 2).
# Note: the app must already be installed (it owns the data container). tools/probe.sh keeps data for suite=game.
set -euo pipefail
ROOT=$(cd "$(dirname "$0")/.." && pwd)
export DEVELOPER_DIR=${DEVELOPER_DIR:-/Applications/Xcode-beta.app/Contents/Developer}
TARGET=${1:?sim or device}; SPEC=${2:-$ROOT/launch/26.3-demo-vulkan}
CACHE=$ROOT/third_party/mc-cache
DEVICE_ID=${SWIFTCRAFT_DEVICE:-}
SIM_ID=${SWIFTCRAFT_SIM:-}
if [ "$TARGET" = sim ]; then : "${SIM_ID:?set SWIFTCRAFT_SIM to a simulator UDID}"; else : "${DEVICE_ID:?set SWIFTCRAFT_DEVICE to your device ID}"; fi
BUNDLE=dev.swiftcraft.jvmprobe

# Build the staging tree once (hard links into the cache: no extra disk use).
STAGE=$ROOT/third_party/build/game-stage.$$   # fresh dir per run (Spotlight can hold an old tree open)
rm -rf "$ROOT"/third_party/build/game-stage.* 2>/dev/null || true
mkdir -p "$STAGE/launch" "$STAGE/instance"
trap 'rm -rf "$STAGE" 2>/dev/null || true' EXIT
cp "$SPEC"/*.txt "$STAGE/launch/"
while read -r rel; do
  [ -n "$rel" ] || continue
  mkdir -p "$STAGE/$(dirname "$rel")"; ln "$CACHE/$rel" "$STAGE/$rel"
done < "$SPEC/files.txt"
mkdir -p "$STAGE/assets"; cp -Rl "$CACHE/assets/objects" "$STAGE/assets/objects"
# Default options: Vulkan backend, modest render distance for the first runs.
printf 'preferredGraphicsBackend:"vulkan"\nrenderDistance:6\nsimulationDistance:5\nmaxFps:60\nonboardAccessibility:false\ntutorialStep:none\n' > "$STAGE/instance/options.txt"
echo "staged $(find "$STAGE" -type f | wc -l | tr -d ' ') files, $(du -sh "$STAGE" | cut -f1)"

if [ "$TARGET" = sim ]; then
  DATA=$(xcrun simctl get_app_container $SIM_ID $BUNDLE data) || { echo "install the probe app on the simulator first" >&2; exit 1; }
  rsync -a --delete --exclude instance/saves "$STAGE/" "$DATA/Documents/game/"
  echo "-> $DATA/Documents/game"
else
  # devicectl copies one item per call; copy the top-level directories.
  for item in launch versions libraries assets instance; do
    echo "copying $item ..."
    xcrun devicectl device copy to --device $DEVICE_ID --domain-type appDataContainer --domain-identifier $BUNDLE \
      --source "$STAGE/$item" --destination "Documents/game/$item" > /dev/null
  done
  echo "-> device:$BUNDLE Documents/game"
fi
