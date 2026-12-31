#!/bin/bash
# One-command probe run: build, install, launch, wait, collect logs.
#   tools/probe.sh <sim|device> [host=sdl|uikit-main|uikit] [suite=graphics|full] [lwjgl=jni|ffm] [--no-build|--build-only]
#   --build-only: build and sign, then stop (never contacts a simulator or phone).
# Logs land in notes/device-runs/<timestamp>-<target>-<host>-<suite>/ (probe-result.txt, java-*.log, crash reports).
set -uo pipefail
ROOT=$(cd "$(dirname "$0")/.." && pwd)
export DEVELOPER_DIR=${DEVELOPER_DIR:-/Applications/Xcode-beta.app/Contents/Developer}
export PATH=/opt/homebrew/bin:$PATH
TARGET=${1:?sim or device}; shift
HOST=sdl; SUITE=""; LWJGL=jni; BUILD=1; RUN=1
for a in "$@"; do case $a in
  host=*) HOST=${a#host=} ;; suite=*) SUITE=${a#suite=} ;; lwjgl=*) LWJGL=${a#lwjgl=} ;; --no-build) BUILD=0 ;; --build-only) RUN=0 ;;
  *) echo "unknown arg $a" >&2; exit 2 ;; esac; done
[ -n "$SUITE" ] || { [ $HOST = uikit ] && SUITE=full || SUITE=graphics; }
DEVICE_ID=${SWIFTCRAFT_DEVICE:-}   # xcrun devicectl list devices
SIM_ID=${SWIFTCRAFT_SIM:-}         # xcrun simctl list devices
[ $TARGET != sim ] || [ -n "$SIM_ID" ] || { echo "set SWIFTCRAFT_SIM to a simulator UDID" >&2; exit 2; }
[ $TARGET != device ] || [ $RUN = 0 ] || [ -n "$DEVICE_ID" ] || { echo "set SWIFTCRAFT_DEVICE to your device ID" >&2; exit 2; }
BUNDLE=dev.swiftcraft.jvmprobe
P=$ROOT/probes/jvmprobe
OUT=$ROOT/notes/device-runs/$(date +%Y%m%d-%H%M%S)-$TARGET-$HOST-$SUITE; mkdir -p "$OUT"
log() { echo "[probe.sh] $*" | tee -a "$OUT/runner.log"; }

if [ $TARGET = sim ]; then DEST="id=$SIM_ID"; CONF_DIR=Release-iphonesimulator; else DEST="generic/platform=iOS"; CONF_DIR=Release-iphoneos; fi   # builds even while the phone is locked
APP=$P/build/dd/Build/Products/$CONF_DIR/JVMProbe.app
if [ $BUILD = 1 ]; then
  (cd "$P" && xcodegen generate -q) || exit 1
  log "building ($TARGET)"
  xcodebuild -project "$P/JVMProbe.xcodeproj" -scheme JVMProbe -configuration Release -destination "$DEST" \
    -derivedDataPath "$P/build/dd" -allowProvisioningUpdates build > "$OUT/xcodebuild.log" 2>&1 \
    || { grep -E 'error:|Undefined|duplicate' "$OUT/xcodebuild.log" | head -20; log "BUILD FAILED"; exit 1; }
fi
[ $RUN = 1 ] || { log "built $APP (not installed)"; exit 0; }
VKSHIM=${SWIFTCRAFT_VK_SHIM:-0}
ENV_JSON="{\"SWIFTCRAFT_HOST\":\"$HOST\",\"SWIFTCRAFT_SUITE\":\"$SUITE\",\"SWIFTCRAFT_LWJGL_MODE\":\"$LWJGL\",\"SWIFTCRAFT_VK_SHIM\":\"$VKSHIM\",\"SWIFTCRAFT_XMX\":\"${SWIFTCRAFT_XMX:-}\"}"
log "run host=$HOST suite=$SUITE lwjgl=$LWJGL"

if [ $TARGET = sim ]; then
  xcrun simctl boot $SIM_ID 2>/dev/null; xcrun simctl bootstatus $SIM_ID -b > /dev/null 2>&1
  # Uninstall first: UIKit persists scene sessions (incl. their delegate class) across launches, and stale
  # Documents would race the completion check.
  [ $SUITE = game ] || xcrun simctl uninstall $SIM_ID $BUNDLE > /dev/null 2>&1   # game suite keeps staged data
  DATA=$(xcrun simctl get_app_container $SIM_ID $BUNDLE data 2>/dev/null) && rm -f "$DATA"/Documents/*.txt "$DATA"/Documents/*.log
  xcrun simctl install $SIM_ID "$APP" || exit 1
  SIMCTL_CHILD_SWIFTCRAFT_HOST=$HOST SIMCTL_CHILD_SWIFTCRAFT_SUITE=$SUITE SIMCTL_CHILD_SWIFTCRAFT_LWJGL_MODE=$LWJGL \
    SIMCTL_CHILD_SWIFTCRAFT_VK_SHIM=$VKSHIM ${SWIFTCRAFT_XMX:+SIMCTL_CHILD_SWIFTCRAFT_XMX=$SWIFTCRAFT_XMX} \
    xcrun simctl launch --terminate-running-process $SIM_ID $BUNDLE >> "$OUT/runner.log" 2>&1
  DATA=$(xcrun simctl get_app_container $SIM_ID $BUNDLE data)
  WAIT=${SWIFTCRAFT_WAIT:-$([ $SUITE = game ] && echo 300 || echo 100)}   # x2 s
  for i in $(seq 1 $WAIT); do grep -q 'PROBE COMPLETE' "$DATA/Documents/probe-result.txt" 2>/dev/null && break
    pgrep -f "JVMProbe.app/JVMProbe" > /dev/null || { [ $i -gt 5 ] && break; }; perl -e 'select(undef,undef,undef,2)'; done
  cp "$DATA"/Documents/*.txt "$DATA"/Documents/*.log "$OUT/" 2>/dev/null
  cp "$DATA"/Documents/game/instance/logs/latest.log "$OUT/minecraft-latest.log" 2>/dev/null
  cp "$DATA"/Documents/game/instance/crash-reports/*.txt "$OUT/" 2>/dev/null
  ls -t ~/Library/Logs/DiagnosticReports/JVMProbe-*.ips 2>/dev/null | head -1 | while read f; do
    [ "$f" -nt "$OUT/runner.log" ] || [ "$(stat -f %m "$f")" -ge "$(stat -f %B "$OUT")" ] && cp "$f" "$OUT/"; done
  xcrun simctl io $SIM_ID screenshot "$OUT/screenshot.png" > /dev/null 2>&1
else
  [ $SUITE = game ] || xcrun devicectl device uninstall app --device $DEVICE_ID $BUNDLE > /dev/null 2>&1   # fresh scene sessions + Documents (game suite keeps staged data)
  xcrun devicectl device install app --device $DEVICE_ID "$APP" > "$OUT/install.log" 2>&1 || { cat "$OUT/install.log"; exit 1; }
  for attempt in 1 2 3; do   # devicectl launches are occasionally flaky; retry
    xcrun devicectl device process launch --device $DEVICE_ID --terminate-existing --environment-variables "$ENV_JSON" $BUNDLE \
      > "$OUT/launch.log" 2>&1 && break
    log "launch attempt $attempt failed: $(grep -i error "$OUT/launch.log" | tail -1)"; perl -e 'select(undef,undef,undef,3)'
  done
  for i in $(seq 1 100); do
    perl -e 'select(undef,undef,undef,3)'
    xcrun devicectl device copy from --device $DEVICE_ID --domain-type appDataContainer --domain-identifier $BUNDLE \
      --source Documents/probe-result.txt --destination "$OUT/probe-result.txt" > /dev/null 2>&1
    grep -q 'PROBE COMPLETE' "$OUT/probe-result.txt" 2>/dev/null && break
    # stop waiting if the app died (crash) after it started
    [ $i -gt 4 ] && ! xcrun devicectl device info processes --device $DEVICE_ID 2>/dev/null | grep -q JVMProbe.app && break
  done
  for f in java-stdout.log java-stderr.log jvm-library.log native-stderr.log native-stdout.log jvm-options.txt game-threads.txt; do
    xcrun devicectl device copy from --device $DEVICE_ID --domain-type appDataContainer --domain-identifier $BUNDLE \
      --source Documents/$f --destination "$OUT/$f" > /dev/null 2>&1; done
  if [ $SUITE = game ]; then
    xcrun devicectl device copy from --device $DEVICE_ID --domain-type appDataContainer --domain-identifier $BUNDLE \
      --source Documents/game/instance/logs/latest.log --destination "$OUT/minecraft-latest.log" > /dev/null 2>&1
    xcrun devicectl device copy from --device $DEVICE_ID --domain-type appDataContainer --domain-identifier $BUNDLE \
      --source Documents/game/instance/crash-reports --destination "$OUT/crash-reports" > /dev/null 2>&1
  fi
  NEWEST=$(xcrun devicectl device info files --device $DEVICE_ID --domain-type systemCrashLogs 2>/dev/null | grep -oE 'JVMProbe-[0-9-]+\.ips' | sort | tail -1)
  [ -n "$NEWEST" ] && xcrun devicectl device copy from --device $DEVICE_ID --domain-type systemCrashLogs --source "$NEWEST" \
      --destination "$OUT/$NEWEST" > /dev/null 2>&1
fi

echo "---- $OUT"
grep -vE '^\s*$' "$OUT/probe-result.txt" 2>/dev/null | cut -c1-260 || echo "(no probe-result.txt)"
for c in "$OUT"/*.ips; do [ -f "$c" ] && python3 -I "$ROOT/tools/crash-summary.py" "$c"; done
