# mcopt (reference only — out of scope for the current milestone per handoff)

Looked up 2026-11-25 at the user's request. https://github.com/noahdunnagan/mcopt
- "A native Metal renderer for Minecraft: Java Edition on Apple Silicon Macs (alpha)". Apache-2.0 (+ NOTICE requiring credit). Created 2026-10-04, last push 2026-10-08, latest release v0.3.0-alpha.2 (2026-10-08), ~569 stars.
- Targets exactly **Minecraft 26.3**, Java 25, **Fabric Loader ≥ 0.19.5**, macOS 26+. Since 0.3.0-alpha.1 no Sodium dependency (and refuses to run with Sodium).
- Source: ~226 Java files (Fabric mixins: chunk, chunkio, gen, alloc, cpu, qos, startup, lod…) + Objective-C/C native layer (`metal/src/main/native/`: mcmetal.m ~2k lines, mcown.m ~2.1k, mccap.m, lod*, rec.m) + 4 .metal shaders.
- Native APIs seen: CAMetalLayer, MTLCreateSystemDefaultDevice, `newLibraryWithSource` (runtime Metal shader compile — allowed on iOS), CoreVideo **CVDisplayLink** (macOS-only; iOS equivalent is CADisplayLink). No AppKit/NSView in the three files checked. How the native lib is loaded (likely a bundled .dylib) not yet verified — iOS would need it statically linked into the app.
- Self-reported fps (README): e.g. Mac mini M4 vanilla ~150 → ~1200 fps at 1080p RD16. Not independently verified.

Relevance to the iPhone port:
- Upside: an Apache-licensed Metal renderer for the exact target version could replace an OpenGL→Metal translation layer, and its CPU-side mixins (chunk/gen/alloc) touch the areas Zero is slowest at.
- Costs/risks: needs Fabric (mod loading — deferred to a later project); is itself a third-party mod JAR (separate App Review question per handoff); macOS-specific display-link and native loading need porting; alpha quality; its gains are measured with a JIT, and our bottleneck is likely Java CPU time, not GPU.
