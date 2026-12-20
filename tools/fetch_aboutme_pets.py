#!/usr/bin/env python3
"""Download a pet pack from hunmer/aboutme-pets via jsDelivr CDN.

Usage:
    python -I tools/fetch_aboutme_pets.py [pack] [dest_dir] [workers]

Defaults: pack=dsh1, dest_dir=tools/_debug/aboutme-pets, workers=8

Enumerates files from the GitHub API git-tree endpoint (one unauthenticated
call), then fetches each file from the jsDelivr CDN in parallel so we never
hit raw.githubusercontent.com and never approach the API core rate limit.
"""
import json
import os
import sys
import time
import urllib.error
import urllib.parse
import urllib.request
from concurrent.futures import ThreadPoolExecutor, as_completed

REPO = "hunmer/aboutme-pets"
BRANCH = "main"
UA = {"User-Agent": "FishPet-fetch/1.0", "Accept": "*/*"}
CDN = f"https://cdn.jsdelivr.net/gh/{REPO}@{BRANCH}/"
TREE_URL = f"https://api.github.com/repos/{REPO}/git/trees/{BRANCH}?recursive=1"
MAX_RETRIES = 4


def http_get(url, timeout=120):
    req = urllib.request.Request(url, headers=UA)
    with urllib.request.urlopen(req, timeout=timeout) as r:
        return r.read()


def cdn_url(path):
    return CDN + "/".join(urllib.parse.quote(seg) for seg in path.split("/"))


def download_one(args):
    path, dest_root = args
    dest = os.path.join(dest_root, path)
    if os.path.exists(dest) and os.path.getsize(dest) > 0:
        return (path, True, 0)  # already present
    last = None
    for attempt in range(1, MAX_RETRIES + 1):
        try:
            data = http_get(cdn_url(path))
            os.makedirs(os.path.dirname(dest), exist_ok=True)
            with open(dest, "wb") as f:
                f.write(data)
            return (path, True, len(data))
        except (urllib.error.HTTPError, urllib.error.URLError, TimeoutError,
                ConnectionError, OSError) as e:
            last = e
            time.sleep(1.5 * attempt)
    return (path, False, repr(last))


def main():
    pack = sys.argv[1] if len(sys.argv) > 1 else "dsh1"
    dest_root = sys.argv[2] if len(sys.argv) > 2 else "tools/_debug/aboutme-pets"
    workers = int(sys.argv[3]) if len(sys.argv) > 3 else 8

    print(f"Fetching tree for {REPO}@{BRANCH} ...", flush=True)
    tree = json.loads(http_get(TREE_URL).decode("utf-8"))
    files = [
        t["path"] for t in tree.get("tree", [])
        if t["type"] == "blob" and t["path"].startswith(f"pets/{pack}/")
    ]
    print(f"Pack '{pack}': {len(files)} files, {workers} workers.",
          flush=True)

    ok = 0
    failed = []
    total_bytes = 0
    t0 = time.time()
    jobs = [(p, dest_root) for p in files]
    with ThreadPoolExecutor(max_workers=workers) as ex:
        futs = {ex.submit(download_one, j): j[0] for j in jobs}
        done = 0
        for fut in as_completed(futs):
            path, good, info = fut.result()
            done += 1
            if good:
                ok += 1
                total_bytes += info
            else:
                failed.append((path, info))
            if done % 20 == 0 or done == len(files):
                print(f"  {done}/{len(files)} ok={ok} fail={len(failed)} "
                      f"{total_bytes/1024/1024:.1f}MB "
                      f"{time.time()-t0:.0f}s", flush=True)

    print(f"\nDone. ok={ok} failed={len(failed)} "
          f"total={total_bytes/1024/1024:.1f}MB", flush=True)
    for path, err in failed[:50]:
        print(f"  FAIL {path}: {err}", flush=True)
    sys.exit(2 if failed else 0)


if __name__ == "__main__":
    main()
