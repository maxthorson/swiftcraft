#!/usr/bin/env python3
"""Fetch and verify a Minecraft version's client JAR and Java libraries (dev-time analysis).

Usage: tools/mcfetch.py <version.json> <out_dir> [--os osx|linux|windows] [--no-client] [--assets] [--jobs N]

- Every file is checked against the size and sha1 in the version metadata.
- Downloads go to <out_dir>/.staging first and move into place only once verified,
  so an interruption never leaves a partial file at the final path.
- Files already present with the right sha1 are reused, so a rerun fetches only
  missing or invalid files.
- Library rules are evaluated for the chosen OS so we see what the desktop launcher would use.
"""
import hashlib, json, os, sys, urllib.request
from concurrent.futures import ThreadPoolExecutor

def sha1(path):
    h = hashlib.sha1()
    with open(path, "rb") as f:
        for chunk in iter(lambda: f.read(1 << 20), b""):
            h.update(chunk)
    return h.hexdigest()

def rules_allow(rules, os_name):
    if not rules:
        return True
    allowed = False
    for r in rules:
        if "features" in r:
            continue  # feature-gated rules don't apply to library selection
        os_rule = r.get("os")
        if os_rule is None or os_rule.get("name") == os_name:
            allowed = r["action"] == "allow"
    return allowed

def fetch(url, size, digest, dest, staging):
    if os.path.exists(dest) and os.path.getsize(dest) == size and sha1(dest) == digest:
        return "reused"
    os.makedirs(os.path.dirname(dest), exist_ok=True)
    os.makedirs(staging, exist_ok=True)
    tmp = os.path.join(staging, digest + ".part%d" % os.getpid())
    with urllib.request.urlopen(url, timeout=60) as r, open(tmp, "wb") as f:
        while chunk := r.read(1 << 20):
            f.write(chunk)
    got_size, got = os.path.getsize(tmp), sha1(tmp)
    if got_size != size or got != digest:
        os.remove(tmp)
        raise ValueError(f"{url}: expected {size}/{digest}, got {got_size}/{got}")
    os.replace(tmp, dest)
    return "downloaded"

def main():
    argv = sys.argv[1:]
    for opt in ("--os", "--jobs"):
        if opt in argv:
            i = argv.index(opt); del argv[i:i + 2]
    args = [a for a in argv if not a.startswith("--")]
    os_name = sys.argv[sys.argv.index("--os") + 1] if "--os" in sys.argv else "osx"
    meta_path, out = args
    meta = json.load(open(meta_path))
    staging = os.path.join(out, ".staging")
    jobs = []
    if "--no-client" not in sys.argv:
        c = meta["downloads"]["client"]
        jobs.append((c["url"], c["size"], c["sha1"],
                     os.path.join(out, "versions", meta["id"], meta["id"] + ".jar")))
    for lib in meta["libraries"]:
        if not rules_allow(lib.get("rules"), os_name):
            continue
        a = lib.get("downloads", {}).get("artifact")
        if a:
            jobs.append((a["url"], a["size"], a["sha1"], os.path.join(out, "libraries", a["path"])))
    log = meta.get("logging", {}).get("client", {}).get("file")
    if log:
        jobs.append((log["url"], log["size"], log["sha1"], os.path.join(out, "assets", "log_configs", log["id"])))
    if "--assets" in sys.argv:
        ai = meta["assetIndex"]
        index_path = os.path.join(out, "assets", "indexes", ai["id"] + ".json")
        fetch(ai["url"], ai["size"], ai["sha1"], index_path, staging)
        for obj in json.load(open(index_path))["objects"].values():
            h = obj["hash"]
            jobs.append((f"https://resources.download.minecraft.net/{h[:2]}/{h}", obj["size"], h,
                         os.path.join(out, "assets", "objects", h[:2], h)))
    def one(job):
        url, size, digest, dest = job
        try:
            return fetch(url, size, digest, dest, staging), None
        except Exception as e:  # keep going; report every failure at the end
            return "failed", str(e)
    jobs = list({j[3]: j for j in jobs}.values())  # identical asset objects share one path
    n = int(sys.argv[sys.argv.index("--jobs") + 1]) if "--jobs" in sys.argv else 8
    counts, failures = {}, []
    with ThreadPoolExecutor(n) as pool:
        for status, err in pool.map(one, jobs):
            counts[status] = counts.get(status, 0) + 1
            if err: failures.append(err)
    print(json.dumps({"version": meta["id"], "os": os_name, "files": len(jobs), **counts}))
    for f in failures:
        print("FAILED", f, file=sys.stderr)
    sys.exit(1 if failures else 0)

if __name__ == "__main__":
    main()
