#!/usr/bin/env python3
"""Summarize an Apple .ips crash report: exception, termination reason, crashing thread's top frames."""
import json, sys

def main(path):
    text = open(path).read()
    _, body = text.split("\n", 1)
    d = json.loads(body)
    print(f"CRASH {path.rsplit('/', 1)[-1]}: {d.get('exception', {}).get('type')} {d.get('exception', {}).get('signal')}"
          f" | {d.get('termination', {}).get('indicator', '')}")
    asi = d.get("asi")
    if asi:
        print("  asi:", json.dumps(asi)[:400])
    threads = d.get("threads", [])
    crashed = next((t for t in threads if t.get("triggered")), threads[0] if threads else None)
    images = d.get("usedImages", [])
    if crashed:
        print(f"  thread {threads.index(crashed)} name={crashed.get('name')} queue={crashed.get('queue')}")
        for f in crashed.get("frames", [])[:25]:
            img = images[f["imageIndex"]].get("name", "?") if f.get("imageIndex", -1) < len(images) else "?"
            print(f"    {img:<22} {f.get('symbol', '?')}")

if __name__ == "__main__":
    for p in sys.argv[1:]:
        main(p)
