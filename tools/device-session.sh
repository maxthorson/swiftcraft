#!/bin/bash
# The phone test session, in order of value. Run when the iPhone is connected and unlocked:
#   tools/device-session.sh            # all steps
#   tools/device-session.sh 3          # from step 3
# Each step's logs land in notes/device-runs/<timestamp>-device-*/ ; a summary prints at the end.
set -uo pipefail
ROOT=$(cd "$(dirname "$0")/.." && pwd); cd "$ROOT"
FROM=${1:-1}
step() { [ "$1" -ge "$FROM" ]; }
summary=()
grab() { local d; d=$(ls -td notes/device-runs/*-device-* 2>/dev/null | head -1); summary+=("$1 -> $d"); grep -hE "$2" "$d/probe-result.txt" 2>/dev/null | cut -c1-240 | sed 's/^/    /'; }

if step 1; then
  echo "== 1. Graphics path on the A19 Pro: SDL on main thread, Vulkan caps verdict, 5 s clear loop (tap the screen during it)"
  tools/probe.sh device host=sdl suite=graphics
  grab "1 graphics/sdl" 'caps VERDICT|clear-loop|sdl-init-video|sdl-window'
  if ! grep -q 'sdl-init-video: OK' "$(ls -td notes/device-runs/*-device-* | head -1)/probe-result.txt" 2>/dev/null; then
    echo "== 1b. fallback host: our scene app, JVM on main thread"
    tools/probe.sh device host=uikit-main suite=graphics --no-build
    grab "1b graphics/uikit-main" 'caps VERDICT|clear-loop|sdl-init-video'
  fi
fi
if step 2; then
  echo "== 2. Regression on device: modules, framework load, stack, benchmark (background-thread host)"
  tools/probe.sh device host=uikit suite=full --no-build
  grab "2 full/uikit" 'module .*FAIL|framework add|stack 16 MB|bench TOTAL|call-cost'
fi
if step 3; then
  echo "== 3. Install the app for the game run and stage ~600 MB of game files (takes a few minutes)"
  tools/probe.sh device host=sdl suite=game --no-build > /dev/null 2>&1   # installs (keeps data); first launch just reports missing files
  tools/stage-game.sh device
fi
if step 4; then
  echo "== 4. Real 26.3 client, demo mode, Vulkan, Java on the main thread (allow ~10 min)"
  SWIFTCRAFT_WAIT=${SWIFTCRAFT_WAIT:-300} tools/probe.sh device host=sdl suite=game --no-build
  grab "4 game" 'game:|watchdog|PROBE'
fi
echo; echo "== session summary"; printf '%s\n' "${summary[@]}"
