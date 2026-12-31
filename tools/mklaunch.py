#!/usr/bin/env python3
"""Turn a Minecraft version JSON into an iOS launch spec (dev tool; the app will do the same in Swift).

Usage: tools/mklaunch.py <version.json> <out_dir> [--demo] [--backend VULKAN|OPENGL|DEFAULT] [--username NAME]

Writes, with paths relative to the game root (the host substitutes ${root}):
  classpath.txt   one entry per line: client JAR + Java libraries for iOS
  jvm-args.txt    one JVM option per line (metadata JVM args minus desktop-only ones, plus iOS ones)
  game-args.txt   one game argument per line
  files.txt       every file the launch needs (relative to root), for staging onto a device
  excluded.txt    libraries left out and why
Layout under the root mirrors the official launcher: versions/<id>/<id>.jar, libraries/..., assets/...,
and the instance (game directory) at instance/.
"""
import json, os, sys

# Desktop natives and macOS-only Java libraries that must not be on the iOS classpath. (Loading any native
# code from them would mean executing code that isn't part of the signed app.)
EXCLUDE_PREFIXES = {
    "ca.weblite:java-objc-bridge": "macOS Objective-C bridge (ships macOS natives)",
    "io.netty:netty-transport-native-kqueue": "macOS kqueue transport (native)",
    "io.netty:netty-transport-native-epoll": "Linux epoll transport (native)",
}

def rules_allow(rules, os_name="osx", features=None):
    if not rules:
        return True
    allowed = False
    for r in rules:
        if "features" in r:
            if not all((features or {}).get(k) == v for k, v in r["features"].items()):
                continue
        elif "os" in r and r["os"].get("name") not in (None, os_name):
            continue
        allowed = r["action"] == "allow"
    return allowed

def flatten(args, features):
    out = []
    for a in args:
        if isinstance(a, str):
            out.append(a)
        elif rules_allow(a.get("rules"), features=features):
            v = a["value"]
            out.extend(v if isinstance(v, list) else [v])
    return out

def main():
    argv = sys.argv[1:]
    opts = {}
    for k in ("--backend", "--username"):
        if k in argv:
            i = argv.index(k); opts[k] = argv[i + 1]; del argv[i:i + 2]
    demo = "--demo" in argv
    meta_path, out = [a for a in argv if not a.startswith("--")]
    meta = json.load(open(meta_path))
    vid = meta["id"]
    os.makedirs(out, exist_ok=True)

    classpath, files, excluded = [], [], []
    for lib in meta["libraries"]:
        name = lib["name"]
        reason = next((why for p, why in EXCLUDE_PREFIXES.items() if name.startswith(p)), None)
        if reason is None and len(name.split(":")) > 3 and name.split(":")[3].startswith("natives"):
            reason = "desktop native library (iOS builds are bundled in the app)"
        if reason is None and not rules_allow(lib.get("rules")):
            reason = "OS rule excludes it on macOS"
        art = lib.get("downloads", {}).get("artifact")
        if reason:
            excluded.append(f"{name}\t{reason}")
            continue
        if art:
            classpath.append("libraries/" + art["path"])
    client = f"versions/{vid}/{vid}.jar"
    classpath.append(client)
    files += classpath

    log = meta.get("logging", {}).get("client", {})
    jvm = [
        "--add-exports=java.base/jdk.internal.misc=ALL-UNNAMED",
        "--enable-native-access=ALL-UNNAMED",
        # iOS host additions (see notes/01-feasibility-log.md)
        "-Djdk.util.jar.enableMultiRelease=false",      # LWJGL JNI downcalls, ~126x cheaper than FFM on Zero
        "-Dorg.lwjgl.system.allocator=system",         # no jemalloc on iOS
        "-Djava.awt.headless=true",
        "-Dio.netty.transport.noNative=true",
        "-Djna.nosys=true", "-Djna.noclasspath=true",  # never extract/load JNA's desktop dispatch library
        "-Dminecraft.launcher.brand=swiftcraft", "-Dminecraft.launcher.version=0.1",
    ]
    if log.get("file"):
        jvm.append(log["argument"].replace("${path}", "${root}/assets/log_configs/" + log["file"]["id"]))
        files.append("assets/log_configs/" + log["file"]["id"])
    # Dropped from metadata: -XstartOnFirstThread (macOS launcher flag; the iOS host already runs the game on the
    # main thread), -Djava.library.path/-Djna.tmpdir/-Dorg.lwjgl.system.SharedLibraryExtractPath/-Dio.netty.native.workdir
    # (no extracted natives on iOS), -cp (the host sets java.class.path), x86/Windows-only options.
    for a in flatten(meta["arguments"]["jvm"], {}):
        if a.startswith("-XX:StackShadowPages"):
            jvm.append(a)

    features = {"is_demo_user": demo}
    subs = {
        "${auth_player_name}": opts.get("--username", "Player"),
        "${version_name}": vid,
        "${game_directory}": "${root}/instance",
        "${assets_root}": "${root}/assets",
        "${assets_index_name}": meta["assetIndex"]["id"],
        "${auth_uuid}": "00000000000000000000000000000000",
        "${auth_access_token}": "0",
        "${clientid}": "",
        "${auth_xuid}": "",
        "${version_type}": meta["type"],
    }
    game = []
    for a in flatten(meta["arguments"]["game"], features):
        game.append(subs.get(a, a))
    if opts.get("--backend"):
        game += ["--graphicsBackend", opts["--backend"]]
    files.append(f"assets/indexes/{meta['assetIndex']['id']}.json")

    def write(name, lines):
        with open(os.path.join(out, name), "w") as f:
            f.write("\n".join(lines) + "\n")
    write("classpath.txt", classpath)
    write("jvm-args.txt", jvm)
    write("game-args.txt", game)
    write("files.txt", files)
    write("excluded.txt", excluded)
    write("main-class.txt", [meta["mainClass"]])
    print(f"classpath={len(classpath)} jvm={len(jvm)} game={len(game)} excluded={len(excluded)} -> {out}")

if __name__ == "__main__":
    main()
