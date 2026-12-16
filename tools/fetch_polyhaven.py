import json, os, sys, time, urllib.request
BASE = r"C:\Users\Administrator\Desktop\JHRail\assets\textures"
JOBS = [
    ("leafy_grass", "2k", ["Diffuse", "nor_gl", "arm"], "terrain"),
    ("bark_brown_01", "1k", ["Diffuse", "nor_gl"], "trees"),
    ("brick_wall_001", "1k", ["Diffuse", "nor_gl"], "buildings"),
    ("clay_roof_tiles", "1k", ["Diffuse", "nor_gl"], "buildings"),
    ("clay_plaster", "1k", ["Diffuse", "nor_gl"], "buildings"),
]
def fetch(url, dest, timeout=180):
    for attempt in range(4):
        try:
            req = urllib.request.Request(url, headers={"User-Agent": "JHRail-asset-fetch/1.0"})
            with urllib.request.urlopen(req, timeout=timeout) as r, open(dest, "wb") as f:
                while True:
                    b = r.read(1 << 20)
                    if not b: break
                    f.write(b)
            return True
        except Exception as e:
            print("retry", attempt, url, e, flush=True); time.sleep(2)
    return False
for tid, res, maps, sub in JOBS:
    try:
        req = urllib.request.Request("https://api.polyhaven.com/files/" + tid, headers={"User-Agent": "JHRail-asset-fetch/1.0"})
        meta = json.load(urllib.request.urlopen(req, timeout=40))
    except Exception as e:
        print("META FAIL", tid, e, flush=True); continue
    for m in maps:
        node = meta.get(m, {}).get(res, {}).get("jpg")
        if not node:
            print("MISSING", tid, m, res, flush=True); continue
        dest = os.path.join(BASE, sub, f"{tid}_{m}_{res}.jpg")
        ok = fetch(node["url"], dest)
        print(("OK " if ok else "FAIL ") + dest + (f" ({os.path.getsize(dest)})" if ok else ""), flush=True)
