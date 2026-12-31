# Swiftcraft

An experiment in running Minecraft: Java Edition on an iPhone, using an interpreter-only OpenJDK (no JIT, no
private entitlements) and the game's own Vulkan renderer translated to Metal by MoltenVK.

**NOT AN OFFICIAL MINECRAFT PRODUCT. NOT APPROVED BY OR ASSOCIATED WITH MOJANG OR MICROSOFT.**

## No game files here

This repository contains no Minecraft code, libraries or assets. `launch/` only lists the file names a launch needs.
For development, `tools/mcfetch.py` downloads files from Mojang's servers and checks them against Mojang's published
checksums. The planned app has players import their own copy of the game after signing in with an account that owns it.

## Status (December 31, 2026)

- The 26.3 client runs in demo mode on an iPhone 17 Pro Max, and playing in a world works.
- It holds about 50 FPS in a loaded world on low settings, up from about 2 on the first run. In the latest comparison,
  the average was 54 FPS over three runs, with the phone cooled by a fan. Loading new land is slower.
- The speed came from lighter settings, a profile-guided build of the Java interpreter, and cheaper particle and sound
  checks in the game tick. Those checks are patched in memory at launch. The game's files are not changed.
- Touch controls work in the world and in menus. A few actions, like chat and dropping items, are still missing.
- The speed and touch code is newer than this snapshot and is not published here yet.
- Microsoft sign-in, the ownership check and in-app import are planned, not built.

## Layout

| Path | Contents |
| --- | --- |
| `probes/jvmprobe` | The iOS test app that hosts the Java VM and launches the client |
| `native`, `patches` | iOS shims, and a small OpenJDK patch for loading libraries bundled in the app |
| `tools` | Build, fetch, launch and log-collection scripts |
| `launch` | Launch arguments and file lists for the demo-mode test |
| `notes` | Engineering log, licensing notes and open questions |

The notes mention raw logs in `notes/device-runs/` and a copy of Mojang's version metadata. Neither is published here.
Device and simulator scripts read `SWIFTCRAFT_DEVICE` and `SWIFTCRAFT_SIM`; device builds also need your own Apple team
ID in `probes/jvmprobe/project.yml`.

## Third-party software

The build scripts download OpenJDK, LWJGL, SDL, MoltenVK and other components from their own projects; each keeps its
own license. See `notes/03-policy-and-review.md` for the inventory and unresolved questions.
