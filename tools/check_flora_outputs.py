from pathlib import Path
import json
import re
from urllib.parse import unquote
from PIL import Image

root = Path(r"C:\Users\Administrator\Desktop\铁路沿线区域植被_20261216")
qa = Path(r"C:\Users\Administrator\Desktop\JHRail\captures\regional_flora_single")
for name, box in [("shrub_overview_D3D12.png", (0, 0, 1200, 760)), ("tree_overview_D3D12.png", (0, 100, 1200, 860))]:
    im = Image.open(root / name)
    im.crop(box).save(qa / ("check_" + name))

html = (root / "flora_gallery.html").read_text(encoding="utf-8")
refs = set(re.findall(r'(?:src|href)="([^"]+)"', html))
missing = []
for r in sorted(refs):
    if r.startswith(("http", "#", "data:")) or not r:
        continue
    fp = root / unquote(r)
    if not fp.exists():
        missing.append(r)
print("cards", html.count('<article class="card"'), "refs", len(refs), "missing", missing)
m = json.loads((root / "single" / "single_shots_manifest.json").read_text(encoding="utf-8"))
print("counts", m["counts"], "regions", {k: v["total"] for k, v in m["regions"].items()})
print("files_ok", all(Path(s["single_file"]).exists() for s in m["species"]))
print("single_dims", sorted(set(tuple(s["single_size"]) for s in m["species"])))
print("overviews", m["overview_images"])
