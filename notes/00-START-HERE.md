# Start here (when the phone is back)

1. Plug in / unlock the iPhone (keep it unlocked during runs; it's the free personal team, profiles last 7 days).
2. Run: `tools/device-session.sh`
   1. graphics suite on the A19 Pro — **the key result is the line `caps VERDICT`** (does the GPU have everything
      Minecraft's Vulkan backend requires?) and `vulkan clear-loop` (tap the screen while it runs ~5 s);
   2. regression suite (modules, benchmark, stack);
   3. stages ~600 MB of game files onto the phone (a few minutes);
   4. launches the real 26.3 client in demo mode with Vulkan (allow ~10 min; watchdog lines show progress).
   Resume from a step: `tools/device-session.sh 3`.
3. Logs: `notes/device-runs/<timestamp>-device-*/` (probe-result.txt, java-stderr.log, native-stderr.log (MoltenVK),
   minecraft-latest.log, crash-reports/, *.ips + summary).

Fallbacks ready
- SDL video fails → step 1 retries automatically with `host=uikit-main`.
- Caps verdict shows something missing → diagnostic only: `SWIFTCRAFT_VK_SHIM=1 tools/probe.sh device host=sdl suite=game --no-build`
  (forces drawIndirectFirstInstance; never a real fix).
- Out of memory → `SWIFTCRAFT_XMX=3g tools/probe.sh device ...`.
- Extra JVM flags → `SWIFTCRAFT_JVM_EXTRA='-Xlog:gc;-Dfoo=bar'`.
- Archived device builds: `backups/*.zip` (unzip, then `xcrun devicectl device install app --device <id> JVMProbe.app`).
  Newest: `JVMProbe-device-20261231-0247-fresh-profile.zip`, profile expires **2027-01-07 02:46:48 EST**. The November zips
  expired 2026-12-02 and won't install or launch. `tools/device-session.sh` rebuilds first, so it can renew an expired profile.
- Build/sign only, no phone contact: `tools/probe.sh device --build-only`. "No Accounts" error → add the Apple ID in
  Xcode-beta > Settings > Accounts.

Decisions/actions waiting on the user: see `notes/03-policy-and-review.md` (App Review inquiry draft, Azure app + Mojang
API review form, OpenAL LGPL, fork licence, EULA read-through) and the paid developer program for TestFlight.
