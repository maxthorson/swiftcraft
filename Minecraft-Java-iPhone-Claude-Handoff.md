# Build an App Store iPhone app for Minecraft Java Edition

Claude Code handoff · Target: U.S. iPhone App Store · Game target: the latest stable vanilla Java Edition release

## The experience to deliver

I find the app by searching the public App Store on a stock iPhone 17 Pro Max. I tap Get, sign in with the account that owns Java Edition, select my official client JAR in Files, and tap Play. The phone runs the Java client and singleplayer server locally. A player can reboot and reopen the world with the Mac turned off. Players should never need to sideload, pair with a computer, enable Developer Mode, install a helper, or refresh a signing certificate. The Mac is for app development. A public App Store listing is the distribution goal. Build evidence for that goal before investing in the launcher UI.

## How to select the version

At the start of each compatibility test cycle, read `latest.release` from Mojang’s version manifest and fetch the matching release metadata. Read `javaVersion.majorVersion` from that metadata. On November 25, 2026 the stable release was 26.3 and required Java 25. Use the live values in the build, import messages, and tests. Record the resolved release, metadata digest, and runtime with each result so the test is reproducible. When a new stable release appears, verify the runtime and renderer against it before offering an upgrade. Preserve the installed instance and its saves during testing.

## 1. Establish whether this can ship and play well

Work in `the project folder`. Inspect existing files and preserve work. Identify the actual Xcode and target iOS versions. Treat Amethyst as a reference for graphics, input, dependencies, and instance storage. Its documented JIT launch path depends on privileges outside an ordinary App Store install. Keep MCOpt out of this milestone. Pursue these two questions in parallel.

**Can Apple review this exact product?** Read the current U.S. App Review Guidelines, especially 2.5.2, 4.7, 4.7.2, and 5.2.2. Draft a short inquiry for App Review describing the product precisely: one user-imported official Java client, a bundled Java interpreter, fetched Java libraries and game assets, local execution, and ownership checks. Explain which native services the runtime exposes. Ask whether this specific design qualifies under 4.7 and what evidence or permissions review needs. State separately that a future version might execute third-party mod JARs. Treat that as a separate review question. Check Mojang’s EULA and licensing of any runtime, launcher, or native library selected for public distribution. Distribute only software we have rights to ship. Verify eligibility for Microsoft/Minecraft authentication with our own app identity. Leave any external correspondence or submission for my approval. Record open questions; feedback before submission is provisional.

**Can a stock phone run the game fast enough?** First build a minimal iOS app with a bundled, signed interpreter that supports the selected release’s class-file format and Java standard libraries. Audit an existing interpreter-only JVM port for iOS arm64 before trying to build one. Check that the chosen VM and its native bridges work without runtime-generated executable code, writable/executable memory, a debugger, downloaded native libraries, or private entitlements. A desktop JVM’s interpreter flag alone does not establish this. Compile a tiny probe compiled for the required Java major version, execute it on device, call one bundled native method, and render a frame using a public graphics API. Inspect the signed archive’s entitlements. Validate a release-configuration cold start directly from the Home Screen with the debugger detached. Where authorized and available, repeat with a distribution build through TestFlight and Developer Mode off. TestFlight is intermediate engineering evidence.

Next test the selected stable release’s title screen, world creation, and normal movement with a compatible bundled graphics bridge. Measure five minutes on my actual iPhone at a recorded resolution and render distance. Report startup and world-load times, typical FPS, frame-time spikes, and whether the integrated server keeps up. Use 30 FPS during ordinary movement as a provisional engineering target. If the probe passes but gameplay is too slow, identify whether Java execution, chunk generation, or rendering dominates. If modern Java or distribution is blocked, deliver the measured blocker and the smallest viable next experiment. Preserve local play as the goal.

## 2. Make one client JAR enough for the user

Add **Import Minecraft JAR** to the simplest existing launcher screen. Use the native document picker. Copy the selected file to a temporary location owned by the app while the picker permission is valid. Support a renamed client JAR and copies selected from iCloud Drive or On My iPhone. An example source on a Mac using the official launcher is `~/Library/Application Support/minecraft/versions/<release>/<release>.jar` after launching that release once. AirDrop it to the phone and save to Files.

Use the release ID and metadata selected for this build. Verify the version JSON against its manifest entry and match the imported bytes against `downloads.client.size` and `downloads.client.sha1`. Identify this release by contents, independent of filename. If the selection is a server JAR, a mod, another version, or corrupt, say “Choose the unmodified Minecraft Java <release> client JAR.” Keep the previous working import available. Reimporting identical bytes should reuse the installation and preserve worlds.

Install the validated file into the exact version location used by the upstream launcher. Trace the launch path to confirm that the imported file supplies the client on the classpath. Log its resolved path and digest. A successful import must not silently trigger a fresh client download. Adapt a license-compatible dependency resolver for the remaining version metadata, Java libraries, asset index and objects, and logging configuration. Package iOS native substitutions in the signed app and retain the version-specific argument handling. The desktop client JAR alone does not include those pieces. Cache verified dependencies, stage incomplete downloads separately, and retry only missing or invalid files after an interruption. During initial setup, show which step is running and give a useful error if network access is needed.

## 3. Use one playable instance and expose its files

Keep a single vanilla instance. Prefer a game directory visible in Files. Otherwise create `Documents/Instances/Vanilla-<release>/` and bind that directory to the actual game-directory argument. Expose its `saves/` and `mods/` folders under **Files → On My iPhone → [app name]**. Configure the applicable document-sharing settings and verify visibility on the phone. The folder where Minecraft writes a new world must be the same folder I can see in Files. Leave every file I put in `mods/` intact and outside the vanilla classpath. I can start organizing mods now and add a loader in a later project.

Keep authentication and runtime internals out of the shared Documents directory. Reuse the legitimate Microsoft account flow and verify the signed-in account has Minecraft Java Edition access. Store session secrets securely and redact access tokens from logs and launch arguments shown to users. Verify that the chosen build can use its configured login flow with this app identity. If registration or approval is required, explain exactly what I need to supply. An official demo may help diagnose a rendering issue while sign-in is pending. Mark full-game acceptance pending until the owned account launches.

Once setup finishes, show **Minecraft Java <release>** and **Play**. Remember the selected instance across launches. Reuse compatible existing basic touch mappings if available, or use a supported physical input device for the first world test. Mention the input method actually tested. No control editor work is necessary.

## 4. Test it like I will use it

| Check | Evidence required |
| --- | --- |
| Fresh setup | On the phone, sign in, import a renamed official client JAR from Files, tap Play, and reach the title screen. The launch log identifies the imported client. |
| Actual gameplay | Create a singleplayer world, move, look around, break and place a block, and play for five minutes. Record device, iOS, Java version, renderer, input method, and any visible stalls or crashes. |
| Persistence | Use Save and Quit. Confirm the world appears in Files. Relaunch the app, tap Play without reselecting the JAR, reopen that world, and find the block change. Verified dependencies should be reused. |
| Bad import and recovery | Try a server JAR or damaged client. The error explains what to select and the old world still opens. Interrupt one dependency download, retry, and confirm the installation completes. |
| Files workflow | Copy a file into the visible mods folder, launch vanilla, then confirm the file remains and the game did not load it. |
| Everyday launch | On the release build, fully quit, reboot the phone, and open the app from its icon with the Mac off. Verify the saved world opens with no pairing, JIT helper, or Developer Mode. |


## Delivery

Leave the source, pinned dependencies with licenses, build and archive commands, device measurements, and review notes. Mark each milestone separately: Java probe, real singleplayer world, unplugged reboot and relaunch, external distribution test, App Review decision, and public U.S. listing. Only mark a public release complete once the app can actually be found, installed, and played through the App Store. Keep uploads, outreach, and publication pending my authorization. Start with the local feasibility work now.

## Primary references and implementation leads

- [Apple App Review Guidelines](https://developer.apple.com/app-store/review/guidelines/)
- [Minecraft EULA](https://www.minecraft.net/en-us/eula) and [usage guidelines](https://www.minecraft.net/en-us/usage-guidelines)
- [Amethyst iOS project and JIT requirements](https://github.com/AngelAuraMC/Amethyst-iOS)
- [Mojang’s version manifest](https://piston-meta.mojang.com/mc/game/version_manifest_v2.json) and [launcher metadata field reference](https://minecraft.wiki/w/Client.json)
