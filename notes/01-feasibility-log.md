# Feasibility log

## 2026-11-25 — environment and version resolution

| Item | Value |
| --- | --- |
| Mac | macOS 27.3 (26C5047e), arm64 |
| Xcode | `/Applications/Xcode-beta.app`, Xcode 27.0 (27A5252f). Not the active dir (`xcode-select` points at CLT); use `DEVELOPER_DIR=/Applications/Xcode-beta.app/Contents/Developer` |
| iOS SDK | iphoneos27.0, iphonesimulator27.0 |
| Device | iPhone 17 Pro Max (iPhone18,2), paired |
| Code signing | **0 identities, 0 provisioning profiles** — blocks on-device builds |
| Host JDK | Oracle 26.0.1 (can compile `--release 25` probes) |

### Selected game version (live manifest, fetched 2026-11-25)
- `latest.release` = **26.3** (snapshot 26.4-pre-1)
- metadata URL `https://piston-meta.mojang.com/v1/packages/8696584e8d2da5726487597e6c5777480387ec22/26.3.json`, sha1 `8696584e8d2da5726487597e6c5777480387ec22` (verified locally; copy in `notes/version-26.3.json`)
- `javaVersion.majorVersion` = **25** (component `java-runtime-epsilon`) → class file major 69
- client: size 41483720, sha1 `e877b6a07acd633fb3bb475002175cec036e7b87`
- 114 libraries, mainClass `net.minecraft.client.main.Main`, asset index 34
- LWJGL 3.4.3 incl. `lwjgl-sdl`, `lwjgl-vulkan`, `lwjgl-vma`, `lwjgl-shaderc`, `lwjgl-spvc`, `lwjgl-opengl` → 26.x appears to have a Vulkan path in addition to OpenGL; renderer bridge choice (MoltenVK vs GL-on-Metal) is an open question.

## JVM audit — interpreter-only candidates

Why not Amethyst's JVM: HotSpot's template interpreter is itself generated at runtime, so even `-Xint` needs executable writable memory → JIT entitlement/debugger. Not App Store compatible.

### Candidate A: OpenJDK Zero (openjdk/mobile port) — **selected for probe**
- Zero = C++ interpreter, no generated code. Upstream openjdk/mobile defaults iOS to Zero (`make CONF=ios-aarch64-zero-release static-libs-image` → static `libjvm.a`).
- Prebuilt: NucleusFramework/openjdk-mobile `jdk-mobile-27b35.3` (2026-10-16), JDK 27 GA (jdk-27+35) + openjdk/mobile patch. JDK 27 runs class major 69.
  - `jdk-mobile-27-ios-device-aarch64-b35.3.tar.gz` sha256 `e38dc41f3a85b2f0263692030e03228b4d3127d1da07f52a77215b5ce7d962d6` (matches published .sha256)
  - Contents: `static/` libjvm, libjava, libnio, libnet, libzip, libjimage, libverify, libextnet, libfallbackLinker, libsyslookup, libffi (.a); `include/jni.h`; `lib/` exploded modules (java.base, java.logging, java.management, jdk.unsupported; 7908 classes).
  - Objects: LC_BUILD_VERSION platform 2 (iOS device), minos 17.0, sdk 18.5.
- Static audit (nm imports):
  - No `pthread_jit_write_protect_np`, `sys_icache_invalidate`, `mach_vm_protect`, `ptrace`, `csops`.
  - `mprotect` imported only by `os_bsd.o` (patch commits code cache RW; need runtime check that no PROT_EXEC is ever requested).
  - libffi: trampoline-table closures (`ffi_closure_trampoline_table_page` + `vm_remap`) — remaps a pre-signed code page, no new code. Standard iOS libffi design. Needs on-device confirmation.
  - `fork`/`posix_spawn`/`dlopen` present (Process API, System.loadLibrary). Must not be reached on iOS; natives must be statically linked and found via dlsym (`-force_load` + `-export_dynamic`).
  - Symbol `os::_jit_exec_enabled` — from the patch; inspect source to confirm default off.
- **Gaps**: module set too small for Minecraft (needs at least java.desktop pieces, java.net.http?, jdk.crypto.*, java.naming, java.sql?, jdk.zipfs…) → we must build our own JDK from source with a larger module set. Fork repo has **no license file**; OpenJDK is GPLv2+CPE but the fork's patches/build scripts need clearance or a clean re-derivation from upstream openjdk/mobile before public distribution.
- Performance unknown; Zero is typically 10–20x slower than C2-compiled code. This is the main risk for 30 FPS.

### Not pursued (yet)
- GraalVM native-image / AOT of the client: would require compiling Mojang's JAR ahead of time (on our Mac → we'd distribute Mojang code, or on device → no compiler). Not viable for "user imports JAR".
- Espresso (Java-on-Truffle) in native image interpreter mode: possible fallback, heavier, unclear iOS support.
- ylh440104/ios-jvm-aot: AOT, same problem as above.

## App Review (initial read, 2026-11-25)
- 2.5.2 (verbatim): apps may not "download, install, or execute code which introduces or changes features or functionality of the app". The user-imported client JAR is executed code not embedded in the binary — this is the core question.
- 4.7 (summary-quality quote; re-verify verbatim): permits mini apps/games (HTML5/JS), streaming games, chatbots, plug-ins, and retro console / PC emulators downloading games. A JVM running a user-supplied Java game is closest to the "PC emulator" category but is not literally listed.
- 4.7.2: may not expose native platform APIs to such software without Apple's prior permission — our LWJGL/JNI bridges expose GL/Metal/audio/input. Needs explicit ask.
- Reported risk: dev-forum thread (Apr 2026) of an RPG Maker emulator rejected 9+ times under 4.7 + 2.5.2.
- TODO: verbatim 4.7/5.2.2 text, Mojang EULA + usage guidelines, Microsoft auth app registration (Minecraft API access requires Mojang approval for new Azure app IDs), draft App Review inquiry (for user approval, not to be sent).

## 2026-11-25 — Java probe, SIMULATOR (not device evidence)

`probes/jvmprobe` (`./build.sh sim`), JDK artifact jdk-mobile-27b35.3 (sim sha256 `14043e85…2174`), iPhone 17 Pro Max simulator, iOS 27.0, Xcode 27.0 beta.

```
memaudit(before-jvm): exec_regions=12 writable+exec=0 tagged_anon_exec=0
JNI_CreateJavaVM rc=0 in 853 ms
java says: java.version=27-internal vm=OpenJDK 64-Bit Zero VM interpreted mode, static feature=27 len2=25 loop10M=49.8ms
native setClearColor(0.10, 0.60, 0.30) called from Java
Probe.main returned in 103 ms
memaudit(after-java): exec_regions=12 writable+exec=0 tagged_anon_exec=0
frames rendered (completed command buffers): 2
```
- Probe.class is major 69 (javac --release 25). Record patterns + switch work.
- No executable regions were added by the VM; signed app has no entitlements (ad-hoc).
- The simulator runs on Mac cores and does not enforce device code-signing; the loop timing is NOT a phone measurement. Device run is the real test.
- iOS 27 SDK: apps without UIScene lifecycle trap at launch (EXC_BREAKPOINT in `_UIApplicationEvaluateRuntimeIssueForNoSceneLifecycleAdoption`). Launcher must use scenes.

### Blocked: device run
No signing identity/profile on this Mac. Needs an Apple ID / team added in Xcode → Settings → Accounts.

## 2026-11-25 — device signing set up
- Personal team; Xcode auto-provisioning created "Apple Development" cert + "iOS Team Provisioning Profile: dev.swiftcraft.jvmprobe".
- Probe now has an XcodeGen spec (`probes/jvmprobe/project.yml`); device build:
  `DEVELOPER_DIR=/Applications/Xcode-beta.app/Contents/Developer xcodebuild -project probes/jvmprobe/JVMProbe.xcodeproj -scheme JVMProbe -configuration Release -destination 'id=<device-id>' -derivedDataPath probes/jvmprobe/build/dd -allowProvisioningUpdates build`
- Signed Release entitlements: `application-identifier`, `com.apple.developer.team-identifier`, `get-task-allow=true` (development profile only; absent in distribution signing). No JIT/dynamic-codesigning/private entitlements.
- First launch refused (FBSOpenApplicationErrorDomain 3) until the developer certificate is trusted on the phone.

## 2026-11-25 — Java probe ON DEVICE: PASS (milestone "Java probe", development signing)
iPhone 17 Pro Max (iPhone18,2), **iOS 27.3**, A19 Pro GPU. Release configuration, development-signed, launched by the user from the Home Screen icon (no debugger attached). Raw log: `notes/device-runs/probe-result-device-run1.txt`.
```
memaudit(before-jvm): exec_regions=96 writable+exec=0 tagged_anon_exec=0
JNI_CreateJavaVM rc=0 in 892 ms
java says: java.version=27-internal vm=OpenJDK 64-Bit Zero VM interpreted mode, static feature=27 len2=25 loop10M=55.9ms
native setClearColor(0.10, 0.60, 0.30) called from Java
Probe.main returned in 105 ms
memaudit(after-java): exec_regions=97 writable+exec=0 tagged_anon_exec=0
frames rendered (completed command buffers): 2
```
- Class major 69 code ran in the Zero interpreter on a stock phone under development signing; JNI native call + Metal frame worked.
- No writable+executable memory at any point. One additional (non-writable) executable region appeared after Java ran — likely libffi's trampoline-table remap of a pre-signed page or a lazily loaded system library. TODO: identify it (log region address + backing file).
- Loop timing (5.6 ns/iteration) is unexpectedly fast for a pure interpreter; treat as unvalidated until a proper benchmark exists (see next steps). Not a gameplay predictor.
- Still pending for this milestone: distribution-signed build via TestFlight with Developer Mode off (needs paid Apple Developer Program + user authorization to upload).

## 2026-11-25 — JDK modules needed by 26.3 (jdeps, --multi-release 25)
Fetched with `tools/mcfetch.py notes/version-26.3.json third_party/mc-cache --os osx` (81 files, all sha1-verified; rerun reused 81/81). Dev-time analysis only; nothing redistributed.

Direct non-base module deps per jar:
| Jar | Modules |
| --- | --- |
| client 26.3 | java.desktop, java.management, java.naming, java.net.http, java.xml, jdk.jfr |
| authlib, oshi-core, commons-lang3 | java.desktop |
| jna / jna-platform | java.desktop, java.logging (+ java.datatransfer) |
| netty-common | java.logging, jdk.unsupported |
| lz4-java | jdk.unsupported |
| msal4j | java.desktop, java.xml, jdk.httpserver (interactive browser login helper) |
| icu4j | java.compiler, jdk.compiler, jdk.javadoc (optional tooling classes only) |

Transitive `--print-module-deps` adds java.rmi, java.scripting, java.sql (via the above).
**Proposed iOS runtime MODULES**: java.base java.logging java.management jdk.unsupported java.desktop java.datatransfer java.naming java.net.http java.xml jdk.jfr java.sql java.scripting java.rmi jdk.httpserver jdk.zipfs jdk.charsets jdk.localedata
— excluding jdk.compiler/jdk.javadoc/java.compiler unless runtime proves otherwise. java.desktop must be a headless build (no AWT windowing on iOS); whether jdk.jfr builds/works under Zero is an open question.

## 2026-11-25 — Interpreter benchmark on device (run 2)
`probes/jvmprobe/java/Bench.java`: 7 game-like workloads, warm-up then timed; checksums identical on all three runtimes. Raw device log: `notes/device-runs/probe-result-device-run2-bench.txt` (Release, dev-signed, launched via `devicectl` without debugger; JNI_CreateJavaVM 1262 ms this run).

| Workload | Mac HotSpot JIT ms | Mac HotSpot -Xint ms | iPhone Zero ms | Zero ÷ Mac JIT | Zero ÷ Mac -Xint |
| --- | ---: | ---: | ---: | ---: | ---: |
| alloc | 33.2 | 154.3 | 239.4 | 7.2× | 1.55× |
| hashmap | 153.7 | 1585.0 | 1226.1 | 8.0× | 0.77× |
| matrix | 15.0 | 228.6 | 123.7 | 8.2× | 0.54× |
| virtualCalls | 21.1 | 125.2 | 141.4 | 6.7× | 1.13× |
| chunkScan | 3.6 | 13.2 | 11.9 | 3.3× | 0.90× |
| strings | 9.7 | 671.4 | 595.4 | 61.4× | 0.89× |
| sorting | 53.9 | 610.0 | 695.4 | 12.9× | 1.14× |
| TOTAL | 290.2 | 3387.7 | 3033.3 | 10.5× | 0.90× |

**Caveat:** the Mac columns were measured while the JDK build was saturating the Mac's cores (e.g. JIT `alloc` 33 ms here vs 9.6 ms on an idle run), so ratios are approximate. TODO: rerun Mac baselines idle.

Reading:
- Zero on the A19 Pro is roughly as fast as HotSpot's template interpreter on the Mac (0.9× overall), so the phone's per-thread speed is not the problem; the interpreter is.
- Versus JIT-compiled Java, Zero is ~7–13× slower on most workloads and up to ~60× on string-heavy code (JIT intrinsics). Array scans are least affected (~3×).
- Implication (unmeasured projection): if 26.3's client+integrated-server Java work takes a few ms per frame/tick under a desktop JIT, Zero would push it to tens of ms, so 30 FPS during normal movement and keeping the server at 20 TPS are both at risk, with chunk generation the most likely bottleneck. Only the real game measurement decides this.

## 2026-11-25 — Building our own JDK 27 (Zero, iOS device)
- Source: `openjdk/jdk27u` tag `jdk-27-ga` (checkout 815ff4dc327f) + NucleusFramework/openjdk-mobile `3419b7a39841` patches (57 files). Build script copied to `third_party/src/build/build-swiftcraft.sh`; only change: `EXTRA_TARGETS` overridable.
- Fetched by the script: Gluon `mobile-support-20250106.zip` (cups headers only; no checksum in script — pin one), libffi 3.5.2 release tarball.
- Attempt 1 failed: aggregate `java copy gendata` targets compiled tool modules (jdk.jlink…), which forced an interim host "buildjdk" whose link used Linux `-soname` (`ld: unknown options: -soname=libjvm.so`). Fix: per-module targets only (`<module>-java/-copy/-gendata` for the 20 chosen modules, 28 targets).
- Attempt 2 succeeded (per-module targets). Attempt 3 added `jdk.naming.dns`. Now reproducible via **`tools/build-jdk-ios.sh`** (pins jdk27u `815ff4dc327f` and fork `3419b7a39841`, applies only the EXTRA_TARGETS override, stages extra natives). Output: `third_party/src/jdk-swiftcraft-27/x`. Tarball hash varies per build (tar mtimes): contents-reproducible, not byte-reproducible.
- Contents: 21 modules (lib/ 145 MB exploded, ~19.4k classes), static libs: jvm java nio net zip jimage verify extnet fallbackLinker syslookup ffi + management prefs rmi. No AWT/font/sound natives are built for iOS.

## 2026-11-25 — Own JDK on device: module smoke test PASS
Raw: `notes/device-runs/probe-result-device-run3-ownjdk.txt` (before fixes), `…run4-ownjdk-dns-headless.txt` (after).
- All 11 checks OK on iPhone: javax.sound AudioFormat, headless AWT check, ManagementFactory (libmanagement), HttpClient, JNDI DNS, XML DOM, JFR classes, Preferences, zipfs, TLS SSLContext, German locale formatting.
- Fixes needed: `-Djava.awt.headless=true` (otherwise `UnsatisfiedLinkError: no awt`), add module `jdk.naming.dns` (Minecraft's server-address SRV lookup; not visible to jdeps).
- `jdk.jfr` classes load but `FlightRecorder.isAvailable()=false` under Zero; fine unless the user starts JFR profiling.
- JNI_CreateJavaVM rose to ~2.4 s with the larger exploded module tree (was 0.9 s). App bundle 161 MB. Both need work later (CDS/AppCDS isn't available with an exploded image; consider a jimage built by a host JDK 27, or trimming).
- Benchmark unchanged (TOTAL 2929–2942 ms).

## 2026-11-25 — Renderer and native-library survey for 26.3 (title-screen prep)
From jdeps/javap on the verified 26.3 client (dev-time analysis only):
- Renderer abstraction `com.mojang.renderpearl` with **two backends: `backend.opengl` and `backend.vulkan`**. Shaders go through shaderc (→ SPIR-V) and SPIRV-Cross (for the GL backend). VMA for Vulkan memory.
- Windowing/input: **SDL3** (`org.lwjgl.sdl`), not GLFW.
- Backend selection: enum `net.minecraft.client.PreferredGraphicsApi` {DEFAULT, OPENGL, VULKAN}; options key `preferredGraphicsBackend`; launch option `--graphicsBackend` (also `--vulkanValidation`, `--renderDebugLabels`).
- Mojang's own macOS natives include `libMoltenVK.dylib` in lwjgl-vulkan → the Vulkan backend is intended to run on MoltenVK on Apple platforms. **Plan: force `--graphicsBackend VULKAN` on iOS with MoltenVK (→ Metal).**
- Metadata JVM args of note: `-XstartOnFirstThread` (macOS), `-XX:StackShadowPages=32`, `--enable-native-access=ALL-UNNAMED`, `--add-exports java.base/jdk.internal.misc=ALL-UNNAMED`, `-Dorg.lwjgl.system.SharedLibraryExtractPath=…`.

iOS native libraries needed (macOS arm64 equivalents in the 26.3 metadata):
| macOS lib | Role | Upstream license | iOS plan |
| --- | --- | --- | --- |
| liblwjgl (3.4.3) | LWJGL core JNI | BSD-3 | build from source, framework |
| liblwjgl_stb | stb JNI | BSD-3 / stb PD-MIT | build, framework |
| liblwjgl_vma | VMA JNI | BSD-3 / MIT | build, framework |
| libSDL3 | window/input | zlib | SDL3 iOS build, framework |
| libMoltenVK | Vulkan→Metal | Apache-2.0 | MoltenVK iOS, framework |
| libshaderc | GLSL→SPIR-V | Apache-2.0 | build, framework |
| libspirv-cross | SPIR-V reflect/convert | Apache-2.0 | build, framework |
| libfreetype (Mojang 2.15.0 build) | fonts | FTL or GPLv2 (choose FTL) | build, framework |
| libopenal | audio | **LGPL-2.1** | needs a compliance decision for App Store (dynamic framework + relinkable objects, or an alternative) |
| libjemalloc | allocator | BSD-2 | skip: `-Dorg.lwjgl.system.allocator=system` |
| jtracy | Tracy profiler JNI | BSD-3 | stub or skip if not loaded by default |
| liblwjgl_opengl | GL JNI | — | not needed with Vulkan |

## 2026-11-25 — JNI libraries as embedded frameworks: PASS after a JDK patch
- Test: `probes/jvmprobe/native/probenative` built as a signed embedded framework; Java `System.load(<bundle>/Frameworks/ProbeNative.framework/ProbeNative)` then calls its native.
- Before: `System.load` "succeeded" but natives were unresolvable. `-Xlog:library` showed handle `0xfffffffffffffffb` (`RTLD_MAIN_ONLY`): in a statically linked VM, upstream `os::dll_load` never dlopens and returns the process handle (`notes/device-runs/probe-result-device-run5-framework-load.txt`).
- Fix: **`patches/jdk/0001-static-vm-dlopen-bundled-frameworks.patch`** (our patch, GPLv2+CPE like the file it touches): in a static VM on Apple, dlopen an absolute path to an existing regular file; otherwise keep the process handle. JDK's own natives are unaffected (matched earlier as builtins via `JNI_OnLoad_<name>`). Applied by `tools/build-jdk-ios.sh` after the fork patches.
- After: `framework add(2,40)=42 dlsymSelf=true`, no W+X memory (`…run7-framework-load-patched.txt`). → LWJGL's unmodified JNI libraries and SDL3/MoltenVK can ship as signed embedded frameworks (permitted in App Store apps: bundled, not downloaded).

## 2026-11-25 — LWJGL 3.4.3 + SDL3 + MoltenVK on device (title-screen plumbing)
Built:
- **`tools/build-lwjgl-ios.sh`** → `third_party/build/lwjgl-ios/liblwjgl-ios.a`: LWJGL 3.4.3 (`30fac9b95f99`) core + stb + vma JNI code for iOS arm64, mirroring `config/macos/build.xml`. Statically linked into the app; `native/lwjgl-ios/static_onload.c` adds `JNI_OnLoad_lwjgl`(wrapping LWJGL's, reporting JNI 1.8)/`_lwjgl_stb`/`_lwjgl_vma` so the static JDK treats them as built-in libraries. `native/lwjgl-ios/include/objc/objc-runtime.h` shim (iOS SDK lacks it). 1775 JNI dispatch natives present.
- **libffi 3.8.1** for JDK and LWJGL (LWJGL 3.4.3 needs `ffi_call_plan_*`, upstream since 3.7.x; one shared copy). `tools/build-jdk-ios.sh` now overrides the fork's 3.5.2 and rebuilds libffi when the version changes.
- Upstream iOS frameworks (no published checksums; ours recorded): MoltenVK **1.4.2** `MoltenVK-ios.tar` sha256 `b5d947b1660e6e9fed40b9cd2387e160aaab9e80b775c0cef7e14059405178c1` (dynamic, minos 15.0, Apache-2.0); SDL **3.4.14** `SDL3-3.4.14.dmg` sha256 `bae77509ccddcc7a443bb09730ab854c976e8f8bcf57b66d6bad6af2e17f38c2` (xcframework ios-arm64, zlib). Versions match 26.3's macOS natives. Neither imports JIT-related APIs. Stored under `third_party/src/deps/`.
- `native/jdk-ios/jdk_builtin_shims.c`: `JNI_OnLoad_fallbackLinker` — the static JDK's libfallbackLinker lacked it, so `java.lang.foreign` reported "Platform does not support native linker".

Device results (raw logs `notes/device-runs/*run8*`–`*run14*`):
- LWJGL core loads as a built-in library; Platform=MACOSX/ARM64 (JDK reports os.name "Mac OS X" on iOS). SDL3 loads from its framework; `SDL_GetVersion` = 3.4.14.
- **Native-call cost, `SDL_GetTicks`: JNI mode 71 ns/call vs FFM mode 8,949 ns/call (~126×).** LWJGL 3.4's multi-release jar switches to java.lang.foreign on Java 25+; on Zero that runs interpreted method-handle chains + libffi. **Decision: run with `-Djdk.util.jar.enableMultiRelease=false`** so LWJGL uses its JNI dispatch classes. (Probe env var `SWIFTCRAFT_LWJGL_MODE=jni|ffm`.) Watch: this flag applies to every jar on the classpath.
- Plain FFM `defaultLookup().find("strlen")` is empty in the static build (not needed by LWJGL; open item).
- **SDL video must run on the iOS main thread.** `SDL_Init(VIDEO)` needs `SDL_SetMainReady()` first; called from the JVM's pthread it traps in UIKit (`UIApplication _setIdleTimerDisabled` main-thread assertion; crash log `run11-crash.ips`). Minecraft drives SDL from its render thread (the Java main thread), so **the game thread must be the iOS main thread**, with SDL pumping the UIKit run loop (SDL's normal iOS model).
- Main-thread stack: iOS honors `-Wl,-stack_size` (LC_MAIN): default 1008 KB; 2/4/6/8 MB requests launched and reported the full size. Earlier 8/16/64 MB "refusals" were flaky `devicectl` launches (8 MB later launched first try); 16 MB+ not re-verified. Probe now links with 8 MB.
- **Zero uses ~400 bytes of C stack per Java frame** (StackProbe: 1 MB → 2,481 frames, 16 MB → 41,803). 8 MB ≈ 20k frames — ample for game code.

## Where to resume
1. Restructure the probe host: create the JVM and run Java on the **main thread** (after UIApplication launch, e.g. from a main-queue block), 8 MB main stack; re-enable `-Dswiftcraft.sdl.video=true` and finish SDL window → Vulkan instance → device → surface on the phone.
2. Then a Vulkan clear/present loop through MoltenVK, then build iOS shaderc, SPIRV-Cross, FreeType (FTL); decide OpenAL (LGPL) with the user before audio.
3. Then launch the real 26.3 client with `--graphicsBackend VULKAN` to the title screen.
4. Retest 16 MB main stack; rerun Mac benchmark baselines on an idle machine; remove `-Xlog:library` from the probe when done debugging.

## 2026-11-25 (afternoon, user away) — simulator bring-up of the full path + the real client
Everything below ran on the iPhone 17 Pro Max **simulator** (iOS 27.0) unless stated; nothing touched the phone.

Builds added
- Simulator JDK: `tools/build-jdk-ios.sh ios-simulator` → `third_party/src/jdk-swiftcraft-27/sim` (21 modules).
- `tools/build-natives-ios.sh <target>` → iOS frameworks matching Mojang's 26.3 macOS natives: **shaderc v2026.3**, **SPIRV-Cross vulkan-sdk-1.4.357.0** (6c09849), **FreeType 2.15.0**, **OpenAL Soft 1.25.2** (LGPL: test only). Exported API symbol sets match Mojang's dylibs exactly (45/169/219/175, 0 missing; compared via export tries). Fixes: shaderc must not set SHADERC_SKIP_INSTALL; OpenAL needs `-DHAVE_WFUNCTION_EFFECTS=OFF` with Xcode 27 clang.
- `tools/make-xcframeworks.sh` (device+sim), MoltenVK all-platforms xcframework (sha256 562a15a2…7276), SDL 3.4.14 source (sha256 30d4aa2b…3aeb) for reading only — SDL's tree has a CLAUDE.md asking that AI not write code for SDL contributions; we don't patch SDL.
- LWJGL static lib now also includes the **OpenGL JNI module** (227 objects; `JNI_OnLoad_lwjgl_opengl`): Minecraft's `NativeLibrariesBootstrap` loads OpenGL even when Vulkan is chosen. `org.lwjgl.opengl.libname` → `/System/Library/Frameworks/OpenGLES.framework/OpenGLES` (only needs to open).

Probe host (`probes/jvmprobe/app/main.m`) — switches via env (Home Screen launch = defaults):
- `SWIFTCRAFT_HOST=sdl` (default): `SDL_RunApp` owns UIKit (SDL 3.4.14 has `SDLUIKitSceneDelegate`); **Java runs on the main thread with the 8 MB stack**. Confirmed `main=1 stack=8192 KB`. `uikit-main` and `uikit` kept as backups.
- UIKit persists scene sessions (with their delegate class) across launches: switching hosts needs a clean install. `tools/probe.sh` uninstalls first (except suite=game).
- Native stderr/stdout → `Documents/native-*.log`; MoltenVK log level 2 (`SWIFTCRAFT_MVK_LOG=4` for verbose).

Graphics path on the simulator: **PASS** (`notes/device-runs/*-sim-sdl-graphics`)
- SDL video init (driver uikit) on the main thread, fullscreen window 1320×2868, MoltenVK via `SDL_Vulkan_LoadLibrary` (LWJGL's SDLVulkan then creates VK itself), instance (exts VK_KHR_surface, VK_EXT_metal_surface; no portability_enumeration offered when MoltenVK is used directly), device, surface, swapchain (BGRA8, 2 images, portability subset), **300-frame clear/present loop OK** with SDL event pumping.

Minecraft 26.3's Vulkan requirements (from `VulkanFeatureSets`, names only):
- "Minecraft base required": exts VK_KHR_dynamic_rendering, VK_KHR_push_descriptor, VK_KHR_synchronization2, VK_EXT_vertex_attribute_divisor, VK_KHR_swapchain; features multiDrawIndirect, drawIndirectFirstInstance, samplerAnisotropy, shaderDrawParameters, timelineSemaphore, hostQueryReset, synchronization2, dynamicRendering, vertexAttributeInstanceRateDivisor.
- "Vulkan Portability Subset": triangleFans. Optional: EXT multi_draw, fillModeNonSolid (wireframe), calibrated timestamps, AMD/NV diagnostics.
- `VulkanCapsProbe` on the **simulator GPU**: everything present (incl. triangleFans) **except drawIndirectFirstInstance**. MoltenVK also reports at draw time: "does not support drawing with a non-zero base vertex". Both are simulator-GPU limits; real Apple GPUs (A9+) support base vertex/instance → **expected to pass on the A19 Pro; verify with the graphics suite on device.**

Real 26.3 client (demo mode, `--graphicsBackend VULKAN`) in the simulator — `tools/mklaunch.py` + `tools/stage-game.sh sim` + `tools/probe.sh sim suite=game`:
1. First run: crash report "Loading library OpenGL" (fixed: OpenGL JNI + GLES libname).
2. Log4j couldn't create `logs/latest.log`: an iOS process starts in "/". Fixed: host `chdir`s into the instance dir (as the official launcher does).
3. Game reached backend selection: "No supported graphics backend… Vulkan: Device missing capabilities" (simulator GPU, see above).
4. With the opt-in **diagnostic shim** (`SWIFTCRAFT_VK_SHIM=1`, `native/vkshim`: reports + strips drawIndirectFirstInstance): the client ran its **entire startup (bootstrap, registries, resources, renderer init) up to `Minecraft.renderFrame` for the first frame**, then MoltenVK refused a base-vertex draw (simulator GPU limit). That is as far as the simulator can go.
- Watchdog shows the main thread's position every 10 s; startup on the Mac's cores took ~50 s to the first frame (interpreted). Expect several times longer on the phone.

Game data/launch spec
- `tools/mcfetch.py … --assets`: all 5,150 asset objects (488 MB) + log4j config sha1-verified into `third_party/mc-cache` (dev cache, not committed).
- `tools/mklaunch.py` → `launch/26.3-demo-vulkan/` (54 classpath entries, 61 excluded: desktop natives, kqueue/epoll, java-objc-bridge). JVM args add multi-release off, system allocator, headless, netty no-native, JNA no-extract.

## 2026-12-31 — Mac-only prep before the phone test (phone not connected, nothing installed on it)
State: HEAD de7af21, tree clean. Xcode-beta 27.0 (27A5252f), iOS/simulator SDK 27.0, simulator runtime 27.0 (24A5423a); JDK (x, sim), LWJGL libs and all xcframeworks present. mc-cache: 5,149 asset objects and all 56 launch-spec files match their published sha1 (the "5,150" above is one more than the index's 5,149 entries; none missing).

Device build
- Both November backups embed a profile that expired 2026-12-02 12:59:08 EST.
- First build failed: "No Accounts: Add a new account in Accounts settings" / "No profiles for 'dev.swiftcraft.jvmprobe' were found" (Xcode had no Apple ID; unsigned compile was fine). The user re-added the account; the second build succeeded.
- New profile, **expires 2027-01-07 02:46:48 EST** (07:46:48 UTC), includes the test iPhone. Signed entitlements: application-identifier, team-identifier, get-task-allow=true only. `codesign --verify --deep --strict`: valid on disk, satisfies its Designated Requirement (also after unzipping the archive).
- Archive: `backups/JVMProbe-device-20261231-0247-fresh-profile.zip` (backups/ is not in git).
- Added `tools/probe.sh … --build-only`, because a plain device run always tries to install.

Simulator rerun (same results as November)
- Graphics (`20261231-024050-sim-sdl-graphics`): `caps VERDICT: MISSING [drawIndirectFirstInstance]`; clear loop 300 frames, 58.0 fps. `java-foreign` FAIL is the known FFM strlen lookup gap.
- Game, no shim (`20261231-024238-sim-sdl-game`): "No supported graphics backend… Vulkan: Device missing capabilities" dialog (screenshot.png). Run with `SWIFTCRAFT_WAIT=60`, since the dialog never exits.
- Game, `SWIFTCRAFT_VK_SHIM=1` (`20261231-024519-sim-sdl-game`): reached `Minecraft.renderFrame`, then the simulator GPU refused a non-zero base vertex draw and the client crashed ("Failed to end VkCommandBuffer"). No completed frame; its screenshot.png shows the Home Screen because the app had exited. Shim remains off by default.
