# -*- coding: utf-8 -*-
"""Compose labeled single-plant cards, two D3D12 overview sheets and an offline HTML gallery."""
from __future__ import annotations

import html
import json
import math
from pathlib import Path
from urllib.parse import quote

from PIL import Image, ImageDraw, ImageFont

PROJECT = Path(r"C:\Users\Administrator\Desktop\JHRail")
RAW_ROOT = PROJECT / "captures" / "regional_flora_single" / "raw"
CATALOG = PROJECT / "plugins" / "regional_flora" / "data" / "regions.json"
OUT_ROOT = Path(r"C:\Users\Administrator\Desktop\铁路沿线区域植被_20261216")
SINGLE_ROOT = OUT_ROOT / "single"
FONT_DIR = Path(r"C:\Windows\Fonts")

REGION_ORDER = ["north_china", "south_china", "southwest", "northeast"]
REGION_SHORT = {
    "north_china": "华北",
    "south_china": "华南",
    "southwest": "西南",
    "northeast": "东北",
}
REGION_COLORS = {
    "north_china": {"accent": "#ad7d47", "soft": "#f2e6d5", "deep": "#704d2a"},
    "south_china": {"accent": "#2f8876", "soft": "#dcefe9", "deep": "#1f6254"},
    "southwest": {"accent": "#6d79a6", "soft": "#e5e8f3", "deep": "#4d5883"},
    "northeast": {"accent": "#547b61", "soft": "#e0eadf", "deep": "#385542"},
}
FORM_SHORT = {"shrub": "灌木", "tree": "乔木"}
ARCH_CN = {
    "broad_fastigiate": "窄冠阔叶乔木",
    "weeping": "垂枝乔木",
    "broad_airy": "疏冠阔叶乔木",
    "broad_spreading": "展冠阔叶乔木",
    "broad_pagoda": "层枝阔叶乔木",
    "conifer_tall": "塔形针叶乔木",
    "conifer_pine": "松型针叶乔木",
    "conifer_pine_red": "红松型针叶乔木",
    "conifer_scale": "鳞叶针叶乔木",
    "conifer_feathery": "羽枝针叶乔木",
    "conifer_deciduous": "落叶针叶乔木",
    "shrub_round": "圆丛灌木",
    "shrub_erect": "直立灌木",
    "shrub_spiny": "刺枝灌木",
    "shrub_feathery": "细枝叶灌木",
    "shrub_rhodo": "杜鹃型丛生灌木",
    "shrub_oleander": "多干窄叶灌木",
    "broad_acacia": "密冠相思型乔木",
}

INK = "#22352d"
INK_SOFT = "#52685d"
MUTED = "#7c9085"
CREAM = "#f3f5ef"
CARD = "#fbfcf8"
BORDER = "#d9e2d8"
FOOTER_BG = "#21342c"
FOOTER_ACCENT = "#dce7b9"


def cn_bold(size: int) -> ImageFont.FreeTypeFont:
    return ImageFont.truetype(str(FONT_DIR / "msyhbd.ttc"), size)


def cn_regular(size: int) -> ImageFont.FreeTypeFont:
    return ImageFont.truetype(str(FONT_DIR / "msyh.ttc"), size)


def latin_italic(size: int) -> ImageFont.FreeTypeFont:
    return ImageFont.truetype(str(FONT_DIR / "georgiai.ttf"), size)


def latin_regular(size: int) -> ImageFont.FreeTypeFont:
    return ImageFont.truetype(str(FONT_DIR / "georgia.ttf"), size)


def draw_text_fit(draw: ImageDraw.ImageDraw, xy, text, font_factory, fill, max_width: int, anchor: str, min_size: int = 12):
    size = 20
    # derive nominal size from the first rendering
    probe_size = 20
    while probe_size > min_size:
        f = font_factory(probe_size)
        if draw.textlength(text, font=f) <= max_width:
            break
        probe_size -= 1
    # font_factory captures base size outside; callers usually pass lambdas of fixed base and max width,
    # so the loop above only matters when they use the returned factory directly.
    return draw.text(xy, text, font=font_factory(probe_size), fill=fill, anchor=anchor)


def draw_fitted(draw: ImageDraw.ImageDraw, xy, text, base_size: int, factory, fill, max_width: int, anchor: str, min_size: int = 11):
    size = base_size
    while size > min_size and draw.textlength(text, font=factory(size)) > max_width:
        size -= 1
    f = factory(size)
    draw.text(xy, text, font=f, fill=fill, anchor=anchor)
    return f


def paste_rounded(canvas: Image.Image, img: Image.Image, xy, radius: int):
    mask = Image.new("L", img.size, 0)
    md = ImageDraw.Draw(mask)
    md.rounded_rectangle([0, 0, img.width - 1, img.height - 1], radius=radius, fill=255)
    canvas.paste(img, xy, mask)


def draw_pill(draw: ImageDraw.ImageDraw, x: int, y_center: int, text: str, font, bg: str, fg: str, pad_x: int = 15, height: int = 30, align_right_at: int | None = None) -> int:
    tw = draw.textlength(text, font=font)
    w = int(round(tw + pad_x * 2))
    x0 = int(x) if align_right_at is None else int(align_right_at - w)
    y0 = int(y_center - height / 2)
    draw.rounded_rectangle([x0, y0, x0 + w, y0 + height], radius=height // 2, fill=bg)
    draw.text((x0 + w / 2, y_center), text, font=font, fill=fg, anchor="mm")
    return w


def compose_single(job: dict, idx: int, total: int, raw_path: Path, out_path: Path) -> tuple[int, int]:
    raw = Image.open(raw_path).convert("RGB")
    W, H = raw.size
    footer_h = 208
    canvas = Image.new("RGB", (W, H + footer_h), FOOTER_BG)
    canvas.paste(raw, (0, 0))
    d = ImageDraw.Draw(canvas)
    rc = REGION_COLORS[job["rid"]]
    accent = rc["accent"]
    region_short = REGION_SHORT[job["rid"]]
    form_short = FORM_SHORT[job["form"]]

    # thin region accent at the top of the caption band
    d.rectangle([0, H, W, H + 5], fill=accent)

    # row 1: region pill + cn name + serial
    row1 = H + 48
    pfont = cn_bold(21)
    pw = draw_pill(d, 44, row1, region_short, pfont, accent, "#ffffff", pad_x=17, height=39)
    name_x = 44 + pw + 20
    draw_fitted(d, (name_x, row1), job["name_cn"], 47, cn_bold, "#f7f9f1", W - name_x - 250, "lm", 28)
    draw_fitted(d, (W - 44, row1), f"{form_short} {idx:02d} / {total:02d}", 22, cn_bold, "#a9c3b2", 220, "rm", 14)

    # row 2: latin name + LOD0 triangle count
    row2 = H + 96
    draw_fitted(d, (46, row2), job["latin"], 26, latin_italic, "#e4ecdf", 760, "lm", 17)
    draw_fitted(d, (W - 44, row2), f"LOD0  {int(job['tris_lod0']):,} tris", 19, cn_regular, "#a8c2b1", 240, "rm", 12)

    # row 3: archetype + dimensions + far LOD
    row3 = H + 134
    arch = ARCH_CN.get(job["archetype"], job["archetype"])
    detail = f"{arch}   ·   高 {float(job['height_m']):.1f} m   ·   冠幅 {float(job['spread_m']):.1f} m"
    draw_fitted(d, (46, row3), detail, 19, cn_regular, "#93b1a0", 800, "lm", 12)
    draw_fitted(d, (W - 44, row3), f"远景 LOD  {int(job['tris_far']):,} tris", 17, cn_regular, "#819f8e", 230, "rm", 11)

    # row 4: flowering phenology + status notes
    row4 = H + 178
    fl = job.get("flower") or {}
    if fl:
        bloom = "春季显花" if fl.get("kind", "none") != "none" else ("春季开花" if fl.get("spring_bloom") else "非春季开花")
        ftxt = f"花期 {fl.get('period', '—')}   ·   {fl.get('phenology', '')}   ·   {bloom}   ·   {fl.get('size', '')}"
    else:
        ftxt = ""
    notes = []
    if job.get("protection"):
        notes.append("保护：" + str(job["protection"]))
    if job.get("provenance") and ("引种" in str(job["provenance"]) or "原产" in str(job["provenance"]) or "栽培" in str(job["provenance"])):
        notes.append(str(job["provenance"]))
    if job.get("toxicity"):
        notes.append(str(job["toxicity"]))
    if not ftxt and not notes:
        ftxt = "花部物候信息未单独标注"
    if ftxt:
        draw_fitted(d, (46, row4), ftxt, 17, cn_regular, "#d5e2c9", 900 if not notes else 640, "lm", 10)
    if notes:
        draw_fitted(d, (W - 44, row4), "；".join(notes), 15, cn_regular, "#e8c9a6", W - (46 + 640) - 90, "rm", 9)

    out_path.parent.mkdir(parents=True, exist_ok=True)
    canvas.save(out_path, "PNG", optimize=True)
    return canvas.size


def make_thumbnail(raw_path: Path) -> Image.Image:
    raw = Image.open(raw_path).convert("RGB")
    # Crop away unused top/bottom padding while keeping the whole specimen and ground shadow.
    crop = raw.crop((0, 80, 1200, 1260))
    return crop.resize((420, 413), Image.Resampling.LANCZOS)


def compose_overview(items: list[dict], form: str, out_path: Path) -> tuple[int, int]:
    form_label = FORM_SHORT[form]
    region_counts = {rid: 0 for rid in REGION_ORDER}
    unique_count = len({(it["name_cn"], it["latin"]) for it in items})
    for it in items:
        region_counts[it["rid"]] += 1

    cols = 5
    rows = math.ceil(len(items) / cols)
    margin = 46
    gap = 18
    card_w = 440
    card_h = 530
    thumb_w, thumb_h = 420, 413
    header_h = 158
    footer_h = 58
    W = margin * 2 + cols * card_w + (cols - 1) * gap
    H = header_h + 28 + rows * card_h + (rows - 1) * gap + footer_h + 14

    canvas = Image.new("RGB", (W, H), "#edf1eb")
    d = ImageDraw.Draw(canvas)

    # header
    d.rectangle([0, 0, W, header_h], fill=INK)
    title = f"{form_label} · 单株图鉴"
    d.text((margin, 56), title, font=cn_bold(46), fill="#f7f9f1", anchor="lm")
    count_txt = f"共 {len(items)} 张卡（{unique_count} 个物种）" if unique_count != len(items) else f"共 {unique_count} 种"
    sub = f"四区铁路沿线代表植被   ·   {count_txt}   ·   按华北 / 华南 / 西南 / 东北排列   ·   Godot 4.8 D3D12 离线渲染"
    d.text((margin + 2, 112), sub, font=cn_regular(20), fill="#b9cfc0", anchor="lm")

    # header right: region counts as pills
    pill_font = cn_bold(17)
    total_legend_w = 0
    legend_sizes = []
    for rid in REGION_ORDER:
        text = f"{REGION_SHORT[rid]} {region_counts[rid]}"
        tw = d.textlength(text, font=pill_font) + 44
        legend_sizes.append((rid, text, int(round(tw))))
        total_legend_w += int(round(tw)) + 10
    lx = W - margin - total_legend_w + 10
    ly = 75
    for rid, text, pw in legend_sizes:
        rc = REGION_COLORS[rid]
        d.rounded_rectangle([lx, ly - 18, lx + pw, ly + 18], radius=18, fill="#2e473d", outline="#415f52", width=1)
        d.ellipse([lx + 13, ly - 5, lx + 23, ly + 5], fill=rc["accent"])
        d.text((lx + 31, ly - 1), text, font=pill_font, fill="#e5efe7", anchor="lm")
        lx += pw + 10

    # four-region accent strip under header
    seg_w = W / 4.0
    for i, rid in enumerate(REGION_ORDER):
        d.rectangle([int(i * seg_w), header_h, int((i + 1) * seg_w) + 1, header_h + 5], fill=REGION_COLORS[rid]["accent"])

    # cards in catalog/region order
    y0 = header_h + 28
    for i, it in enumerate(items):
        r = i // cols
        c = i % cols
        x = margin + c * (card_w + gap)
        y = y0 + r * (card_h + gap)
        rc = REGION_COLORS[it["rid"]]

        d.rounded_rectangle([x, y, x + card_w, y + card_h], radius=19, fill=CARD, outline=BORDER, width=2)

        raw_path = RAW_ROOT / it["raw_file"]
        thumb = make_thumbnail(raw_path)
        paste_rounded(canvas, thumb, (x + 10, y + 10), 13)

        # caption
        d.text((x + 18, y + 448), it["name_cn"], font=cn_bold(27), fill=INK, anchor="lm")
        pfont = cn_bold(16)
        draw_pill(d, 0, y + 448, REGION_SHORT[it["rid"]], pfont, rc["soft"], rc["deep"], pad_x=12, height=27, align_right_at=x + card_w - 16)

        latin = it["latin"]
        tris_text = f"LOD0 {int(it['tris_lod0']):,} tris"
        # keep latin left and triangle count right from colliding in very long names
        max_latin_w = card_w - 36 - int(d.textlength(tris_text, font=cn_regular(14))) - 14
        draw_fitted(d, (x + 18, y + 480), latin, 17, latin_italic, INK_SOFT, max_latin_w, "lm", 12)
        draw_fitted(d, (x + card_w - 16, y + 480), tris_text, 14, cn_regular, MUTED, 145, "rm", 11)

        arch = ARCH_CN.get(it["archetype"], it["archetype"])
        detail = f"{FORM_SHORT[it['form']]} · {arch}  ·  H {float(it['height_m']):.1f} m  ·  W {float(it['spread_m']):.1f} m"
        draw_fitted(d, (x + 18, y + 509), detail, 14, cn_regular, "#788c81", card_w - 36, "lm", 11)

    # footer
    fy = H - footer_h / 2 - 2
    foot = "逐株高清图见 single/ 目录   ·   flora_gallery.html 可按乔木 / 灌木 / 区域筛选"
    d.text((W / 2, fy), foot, font=cn_regular(17), fill="#6e8378", anchor="mm")

    out_path.parent.mkdir(parents=True, exist_ok=True)
    canvas.save(out_path, "PNG", optimize=True)
    return canvas.size


def build_gallery(jobs: list[dict], region_meta: dict, out_html: Path):
    by_form = {"shrub": 0, "tree": 0}
    for j in jobs:
        by_form[j["form"]] += 1
    serial = {}
    for form in ("shrub", "tree"):
        n = 0
        for j in jobs:
            if j["form"] == form:
                n += 1
                serial[j["pid"]] = (n, by_form[form])

    def card_html(j: dict) -> str:
        rc = REGION_COLORS[j["rid"]]
        idx, tot = serial[j["pid"]]
        rel = quote(j["single_rel"], safe="/")
        arch = ARCH_CN.get(j["archetype"], j["archetype"])
        tags = f'<span class="tag" style="background:{rc["soft"]};color:{rc["deep"]}">{REGION_SHORT[j["rid"]]}</span>'
        tags += f'<span class="tag form-tag">{FORM_SHORT[j["form"]]}</span>'
        if j.get("alias_cn"):
            tags += f'<span class="tag alias-tag" title="{html.escape(str(j["alias_cn"]))}">别名</span>'
        if j.get("protection"):
            tags += f'<span class="tag protect-tag" title="{html.escape(str(j["protection"]))}">保护</span>'
        if j.get("toxicity"):
            tags += f'<span class="tag toxic-tag" title="{html.escape(str(j["toxicity"]))}">慎用</span>'
        if j.get("provenance") and any(k in str(j["provenance"]) for k in ("引种", "原产", "栽培")):
            tags += f'<span class="tag intro-tag" title="{html.escape(str(j["provenance"]))}">引种/栽培</span>'
        fl = j.get("flower") or {}
        flower_line = ""
        if fl:
            bloom = "春季显花" if fl.get("kind", "none") != "none" else ("春季开花（不显眼）" if fl.get("spring_bloom") else "非春季开花")
            flower_line = f'<p class="flower"><b>花期</b> {html.escape(str(fl.get("period", "—")))} · {html.escape(str(fl.get("color", "")))} · {html.escape(str(fl.get("size", "")))}<br><b>物候</b> {html.escape(str(fl.get("phenology", "")))} · {bloom}</p>'
        note_bits = []
        if j.get("protection"):
            note_bits.append("保护：" + str(j["protection"]))
        if j.get("toxicity"):
            note_bits.append("注意：" + str(j["toxicity"]))
        if j.get("provenance"):
            note_bits.append(str(j["provenance"]))
        if j.get("form_note"):
            note_bits.append(str(j["form_note"]))
        if j.get("taxonomy_note"):
            note_bits.append(str(j["taxonomy_note"]))
        if j.get("caveat"):
            note_bits.append("注意：" + str(j["caveat"]))
        note_line = f'<p class="note">{html.escape("；".join(note_bits))}</p>' if note_bits else ""
        return f'''<article class="card" data-form="{j["form"]}" data-region="{j["rid"]}" data-search="{html.escape((j["name_cn"] + " " + j["latin"] + " " + str(j.get("alias_cn", ""))).lower())}">
  <button class="photo-btn" type="button" data-full="{rel}" data-caption="{html.escape(j["name_cn"] + " · " + j["latin"] + " · " + REGION_SHORT[j["rid"]])}">
    <img src="{rel}" alt="{html.escape(j["name_cn"])}" loading="lazy">
    <span class="serial">{FORM_SHORT[j["form"]]} {idx:02d}/{tot:02d}</span>
  </button>
  <div class="card-body">
    <div class="title-row"><h3>{html.escape(j["name_cn"])}</h3><div class="tags">{tags}</div></div>
    <p class="latin">{html.escape(j["latin"])}</p>
    <p class="meta">{html.escape(arch)} · LOD0 {int(j["tris_lod0"]):,} tris · 高 {float(j["height_m"]):.1f} m · 冠幅 {float(j["spread_m"]):.1f} m</p>
    {flower_line}
    {note_line}
    <div class="card-links"><a href="{rel}" target="_blank" rel="noopener">打开单株大图 ↗</a></div>
  </div>
</article>'''

    cards = "\n".join(card_html(j) for j in jobs)
    region_counts = {rid: 0 for rid in REGION_ORDER}
    for j in jobs:
        region_counts[j["rid"]] += 1
    total = len(jobs)
    unique_species = len({(j["name_cn"], j["latin"]) for j in jobs})
    flower_species = len({(j["name_cn"], j["latin"]) for j in jobs if (j.get("flower") or {}).get("kind", "none") != "none"})
    bloom_cards = sum(1 for j in jobs if (j.get("flower") or {}).get("kind", "none") != "none")
    filter_buttons = [f'<button class="filter active" type="button" data-kind="all" data-value="">全部 <span>{total}</span></button>',
                      f'<button class="filter" type="button" data-kind="form" data-value="shrub">灌木 <span>{by_form["shrub"]}</span></button>',
                      f'<button class="filter" type="button" data-kind="form" data-value="tree">乔木 <span>{by_form["tree"]}</span></button>']
    for rid in REGION_ORDER:
        filter_buttons.append(f'<button class="filter" type="button" data-kind="region" data-value="{rid}">{REGION_SHORT[rid]} <span>{region_counts[rid]}</span></button>')
    filters_html = "\n".join(filter_buttons)

    doc = f'''<!doctype html>
<html lang="zh-CN">
<head>
<meta charset="utf-8">
<meta name="viewport" content="width=device-width,initial-scale=1">
<title>四区铁路沿线代表植被 · 单株图鉴</title>
<style>
:root{{--ink:{INK};--muted:{MUTED};--bg:#edf1eb;--card:#fbfcf8;--line:{BORDER};}}
*{{box-sizing:border-box}}
html{{scroll-behavior:smooth}}
body{{margin:0;background:var(--bg);color:var(--ink);font-family:"Microsoft YaHei","Segoe UI",system-ui,-apple-system,sans-serif}}
header.hero{{background:var(--ink);color:#f7f9f1;padding:44px 5vw 34px}}
.hero-inner{{max-width:1460px;margin:0 auto}}
.eyebrow{{color:#a9c3b2;font-size:14px;letter-spacing:.18em;text-transform:uppercase;margin:0 0 10px}}
.hero h1{{font-size:clamp(28px,3.4vw,48px);line-height:1.15;margin:0 0 12px;font-weight:700}}
.hero p{{margin:0;color:#c2d5c8;font-size:15px;line-height:1.65;max-width:1080px}}
.hero p strong{{color:#eef4e7}}
.stats{{display:flex;flex-wrap:wrap;gap:10px;margin-top:22px}}
.stat{{background:#2b443a;border:1px solid #3d5b4e;border-radius:999px;padding:8px 16px;font-size:14px;color:#e2ede4}}
.stat b{{color:#fff;font-size:17px;margin-right:4px}}
.overview-band{{max-width:1460px;margin:28px auto 0;padding:0 5vw;display:grid;grid-template-columns:1fr 1fr;gap:18px}}
.overview-card{{display:block;position:relative;border-radius:18px;overflow:hidden;border:1px solid var(--line);background:#dde6dc;min-height:230px;text-decoration:none;color:#fff;box-shadow:0 8px 24px rgba(34,53,45,.08)}}
.overview-card img{{display:block;width:100%;height:300px;object-fit:cover;object-position:top center;transition:transform .25s ease}}
.overview-card:hover img{{transform:scale(1.015)}}
.overview-label{{position:absolute;left:16px;bottom:16px;background:rgba(31,50,42,.88);backdrop-filter:blur(6px);padding:10px 15px;border-radius:12px;font-weight:700;font-size:16px}}
.overview-label span{{display:block;font-weight:400;color:#c2d5c8;font-size:12px;margin-top:2px}}
main{{max-width:1460px;margin:0 auto;padding:26px 5vw 60px}}
.toolbar{{display:flex;flex-wrap:wrap;gap:12px;align-items:center;justify-content:space-between;margin:6px 0 20px}}
.filters{{display:flex;flex-wrap:wrap;gap:8px}}
.filter{{border:1px solid var(--line);background:#f9fbf6;color:var(--ink);border-radius:999px;padding:8px 14px;font:inherit;font-size:14px;cursor:pointer;transition:all .15s ease}}
.filter span{{color:#7d9085;margin-left:3px;font-size:12px}}
.filter:hover{{border-color:#9eb6a8;background:#fff}}
.filter.active{{background:var(--ink);border-color:var(--ink);color:#fff}}
.filter.active span{{color:#bdd1c4}}
.search-wrap{{display:flex;align-items:center;gap:10px;background:#fff;border:1px solid var(--line);border-radius:999px;padding:7px 14px}}
.search-wrap input{{border:0;outline:0;background:transparent;font:inherit;font-size:14px;color:var(--ink);width:190px}}
.result-note{{font-size:13px;color:var(--muted);white-space:nowrap}}
.grid{{display:grid;grid-template-columns:repeat(auto-fill,minmax(248px,1fr));gap:18px}}
.card{{background:var(--card);border:1px solid var(--line);border-radius:18px;overflow:hidden;display:flex;flex-direction:column;box-shadow:0 4px 16px rgba(34,53,45,.045);transition:transform .18s ease,box-shadow .18s ease}}
.card:hover{{transform:translateY(-2px);box-shadow:0 12px 28px rgba(34,53,45,.11)}}
.photo-btn{{position:relative;display:block;border:0;padding:0;margin:0;background:#c9d6cd;cursor:zoom-in;width:100%;aspect-ratio:1200/1608;overflow:hidden}}
.photo-btn img{{display:block;width:100%;height:100%;object-fit:cover;transition:transform .25s ease}}
.photo-btn:hover img{{transform:scale(1.025)}}
.serial{{position:absolute;right:10px;bottom:10px;background:rgba(31,50,42,.78);color:#ecf3e8;font-size:12px;border-radius:999px;padding:4px 10px;letter-spacing:.03em}}
.card-body{{padding:14px 15px 15px;display:flex;flex-direction:column;gap:7px;flex:1}}
.title-row{{display:flex;align-items:flex-start;justify-content:space-between;gap:8px}}
.title-row h3{{margin:0;font-size:21px;line-height:1.2}}
.tags{{display:flex;gap:5px;flex-wrap:wrap;justify-content:flex-end}}
.tag{{display:inline-block;font-size:12px;line-height:1;padding:6px 8px;border-radius:999px;font-weight:700;white-space:nowrap}}
.form-tag{{background:#edf1eb;color:#4a5e53}}
.protect-tag{{background:#f5e3c2;color:#7a5316}}
.toxic-tag{{background:#f6d7d7;color:#8a2424}}
.intro-tag{{background:#e3dff2;color:#4f407f}}
.alias-tag{{background:#e6eef2;color:#3c5d6b}}
.latin{{margin:0;font-family:Georgia,"Times New Roman",serif;font-style:italic;font-size:14px;color:#53675d}}
.meta{{margin:0;font-size:12.5px;line-height:1.55;color:#788b81}}
.flower{{margin:0;font-size:12.5px;line-height:1.55;color:#455c50;background:#eef4ea;border-radius:10px;padding:7px 9px}}
.flower b{{color:#2e6f5c;font-weight:700}}
.note{{margin:0;font-size:12px;line-height:1.5;color:#7b5a3c;background:#faf1e5;border-radius:10px;padding:7px 9px}}
.card-links a{{font-size:13px;color:#2e6f5c;text-decoration:none;font-weight:600;margin-top:auto}}
.card-links a:hover{{text-decoration:underline}}
.empty{{grid-column:1/-1;text-align:center;padding:70px 20px;color:var(--muted);display:none}}
footer{{max-width:1460px;margin:0 auto;padding:0 5vw 46px;color:#7c9085;font-size:13px;line-height:1.7}}
.lightbox{{position:fixed;inset:0;background:rgba(15,24,20,.86);display:none;align-items:center;justify-content:center;padding:28px;z-index:100}}
.lightbox.open{{display:flex}}
.lightbox-inner{{max-width:min(94vw,1100px);max-height:94vh;display:flex;flex-direction:column;gap:12px;align-items:center}}
.lightbox img{{display:block;max-width:100%;max-height:82vh;border-radius:14px;box-shadow:0 24px 70px rgba(0,0,0,.45);background:#23362d}}
.lightbox-caption{{color:#eef4ea;font-size:15px;text-align:center;background:rgba(31,50,42,.82);padding:9px 16px;border-radius:999px}}
.lightbox-close{{position:absolute;right:24px;top:20px;width:42px;height:42px;border-radius:50%;border:0;background:rgba(255,255,255,.14);color:#fff;font-size:24px;cursor:pointer}}
@media(max-width:820px){{.overview-band{{grid-template-columns:1fr}}.overview-card img{{height:210px}}.toolbar{{align-items:flex-start;flex-direction:column}}.search-wrap{{width:100%}}.search-wrap input{{width:100%}}}}
</style>
</head>
<body>
<header class="hero">
  <div class="hero-inner">
    <p class="eyebrow">JHRail · Regional Flora · Specimen Plates</p>
    <h1>四区铁路沿线代表植被 · 单株图鉴</h1>
    <p>华北 / 华南 / 西南 / 东北四区共 <strong>{total} 张木本图鉴卡（{unique_species} 个唯一物种，{total - unique_species} 个跨区重复种）</strong> 的逐株 D3D12 离线截图，含中文名、学名、区域、树形原型、LOD0 面数、高/冠幅与花期物候。{flower_species} 个春季显花物种（{bloom_cards} 张卡）已按真实花色与花序形态挂花，木棉、兴安杜鹃按“先花后叶”呈现；引种、保护、安全性及分布存疑项均加注说明。所有叶片采用单层薄卡（非水密、不面向 3D 打印），适合实时场景。</p>
    <div class="stats">
      <span class="stat"><b>{total}</b>图鉴卡</span>
      <span class="stat"><b>{unique_species}</b>唯一物种</span>
      <span class="stat"><b>{by_form["shrub"]}</b>灌木卡</span>
      <span class="stat"><b>{by_form["tree"]}</b>乔木卡</span>
      <span class="stat"><b>{flower_species}</b>春季显花种</span>
      <span class="stat"><b>4</b>区域</span>
      <span class="stat"><b>1200×1608</b>单株 PNG</span>
    </div>
  </div>
</header>

<section class="overview-band" aria-label="总览图">
  <a class="overview-card" href="shrub_overview_D3D12.png" target="_blank" rel="noopener">
    <img src="shrub_overview_D3D12.png" alt="灌木总览">
    <div class="overview-label">灌木总览 · {by_form["shrub"]} 张卡（{len({(j["name_cn"], j["latin"]) for j in jobs if j["form"] == "shrub"})} 种）<span>点击查看完整总览图 ↗</span></div>
  </a>
  <a class="overview-card" href="tree_overview_D3D12.png" target="_blank" rel="noopener">
    <img src="tree_overview_D3D12.png" alt="乔木总览">
    <div class="overview-label">乔木总览 · {by_form["tree"]} 张卡（{len({(j["name_cn"], j["latin"]) for j in jobs if j["form"] == "tree"})} 种）<span>点击查看完整总览图 ↗</span></div>
  </a>
</section>

<main>
  <div class="toolbar">
    <div class="filters" id="filters">{filters_html}</div>
    <div class="search-wrap"><input id="search" type="search" placeholder="搜索中文名 / 学名…" aria-label="搜索植物"></div>
    <div class="result-note" id="resultNote">显示 {total} / {total}</div>
  </div>
  <section class="grid" id="grid">
{cards}
    <div class="empty" id="empty">没有匹配的植物，换个关键词试试。</div>
  </section>
</main>

<footer>JHRail regional_flora 插件 · 木本 LOD0 约 {min(int(j["tris_lod0"]) for j in jobs):,}–{max(int(j["tris_lod0"]) for j in jobs):,} 三角形 · 单株原图位于 single/ 目录 · 花期物候据《中国植物志》/Flora of China · HTML 离线可打开，无需联网。</footer>

<div class="lightbox" id="lightbox" aria-hidden="true">
  <button class="lightbox-close" id="lightboxClose" type="button" aria-label="关闭">×</button>
  <div class="lightbox-inner">
    <img id="lightboxImg" src="" alt="">
    <div class="lightbox-caption" id="lightboxCaption"></div>
  </div>
</div>

<script>
(function(){{
  const grid = document.getElementById('grid');
  const cards = Array.from(grid.querySelectorAll('.card'));
  const filters = Array.from(document.querySelectorAll('.filter'));
  const search = document.getElementById('search');
  const note = document.getElementById('resultNote');
  const empty = document.getElementById('empty');
  let activeKind = 'all', activeValue = '';
  function apply(){{
    const q = search.value.trim().toLowerCase();
    let shown = 0;
    cards.forEach(c => {{
      const okKind = activeKind === 'all' || (activeKind === 'form' ? c.dataset.form : c.dataset.region) === activeValue;
      const okSearch = !q || c.dataset.search.includes(q);
      const ok = okKind && okSearch;
      c.style.display = ok ? '' : 'none';
      if (ok) shown++;
    }});
    note.textContent = `显示 ${{shown}} / ${{cards.length}}`;
    empty.style.display = shown === 0 ? 'block' : 'none';
  }}
  filters.forEach(btn => btn.addEventListener('click', () => {{
    filters.forEach(b => b.classList.remove('active'));
    btn.classList.add('active');
    activeKind = btn.dataset.kind;
    activeValue = btn.dataset.value;
    apply();
  }}));
  search.addEventListener('input', apply);

  const lightbox = document.getElementById('lightbox');
  const lightboxImg = document.getElementById('lightboxImg');
  const caption = document.getElementById('lightboxCaption');
  function openBox(src, text){{
    lightboxImg.src = src; lightboxImg.alt = text; caption.textContent = text;
    lightbox.classList.add('open'); lightbox.setAttribute('aria-hidden','false');
    document.body.style.overflow = 'hidden';
  }}
  function closeBox(){{
    lightbox.classList.remove('open'); lightbox.setAttribute('aria-hidden','true');
    lightboxImg.src = ''; document.body.style.overflow = '';
  }}
  cards.forEach(c => c.querySelector('.photo-btn').addEventListener('click', e => {{
    const b = e.currentTarget;
    openBox(b.dataset.full, b.dataset.caption);
  }}));
  document.getElementById('lightboxClose').addEventListener('click', closeBox);
  lightbox.addEventListener('click', e => {{ if(e.target === lightbox) closeBox(); }});
  document.addEventListener('keydown', e => {{ if(e.key === 'Escape') closeBox(); }});
}})();
</script>
</body>
</html>
'''
    out_html.write_text(doc, encoding="utf-8")


def main():
    raw_manifest_path = RAW_ROOT / "_raw_manifest.json"
    raw_manifest = json.loads(raw_manifest_path.read_text(encoding="utf-8"))
    jobs = raw_manifest["jobs"]
    catalog = json.loads(CATALOG.read_text(encoding="utf-8"))
    region_meta = {r["id"]: r for r in catalog["regions"]}
    species_meta = {}
    for rid, reg in region_meta.items():
        for sp in reg["species"]:
            species_meta[(rid, sp["id"])] = sp
    for j in jobs:
        sp = species_meta.get((j["rid"], j["sid"]), {})
        for k in ("flower", "provenance", "protection", "toxicity", "caveat", "form_note", "taxonomy_note", "alias_cn"):
            if k in sp:
                j[k] = sp[k]

    # deterministic display order: region order, then catalog order within region (trees/shrubs interleaved as catalog lists them)
    order_rank = {rid: i for i, rid in enumerate(REGION_ORDER)}
    catalog_rank = {}
    for rid, reg in region_meta.items():
        for idx, sp in enumerate(reg["species"]):
            catalog_rank[(rid, sp["id"])] = idx
    jobs.sort(key=lambda j: (order_rank[j["rid"]], catalog_rank.get((j["rid"], j["sid"]), 999)))

    shrubs = [j for j in jobs if j["form"] == "shrub"]
    trees = [j for j in jobs if j["form"] == "tree"]
    summary = catalog.get("catalog_summary", {})
    assert len(jobs) == 41 and len(shrubs) + len(trees) == 41, (len(jobs), len(shrubs), len(trees))
    assert len(shrubs) == int(summary.get("woody_forms", {}).get("shrub", len(shrubs))), (len(shrubs), summary)

    # assign per-form serial numbers
    serial = {}
    for form, arr in (("shrub", shrubs), ("tree", trees)):
        for i, j in enumerate(arr, 1):
            serial[j["pid"]] = (i, len(arr))

    # compose all singles
    single_manifest = []
    for j in jobs:
        raw_path = RAW_ROOT / j["raw_file"]
        assert raw_path.exists(), raw_path
        out_rel = f"single/{j['rid']}/{j['sid']}_{j['name_cn']}.png"
        out_path = OUT_ROOT / out_rel
        size = compose_single(j, serial[j["pid"]][0], serial[j["pid"]][1], raw_path, out_path)
        rec = dict(j)
        rec["single_rel"] = out_rel
        rec["single_file"] = str(out_path)
        rec["single_size"] = list(size)
        rec["serial"] = f"{FORM_SHORT[j['form']]} {serial[j['pid']][0]:02d}/{serial[j['pid']][1]:02d}"
        rec["arch_cn"] = ARCH_CN.get(j["archetype"], j["archetype"])
        single_manifest.append(rec)
        print("single", out_rel, out_path.stat().st_size)

    # two overview sheets
    shrub_size = compose_overview(shrubs, "shrub", OUT_ROOT / "shrub_overview_D3D12.png")
    tree_size = compose_overview(trees, "tree", OUT_ROOT / "tree_overview_D3D12.png")
    print("overview shrub", shrub_size, (OUT_ROOT / "shrub_overview_D3D12.png").stat().st_size)
    print("overview tree", tree_size, (OUT_ROOT / "tree_overview_D3D12.png").stat().st_size)

    # manifest
    unique_woody = len({(j["name_cn"], j["latin"]) for j in jobs})
    out_manifest = {
        "generated_date": "2026-12-16",
        "revised_date": "2026-12-17",
        "renderer": "Godot 4.8 D3D12 Forward+ / MSAA 4x / 1200x1400 raw render",
        "single_size": [1200, 1608],
        "overview_images": {
            "shrub": {"file": "shrub_overview_D3D12.png", "size": list(shrub_size), "count": len(shrubs)},
            "tree": {"file": "tree_overview_D3D12.png", "size": list(tree_size), "count": len(trees)},
        },
        "counts": {
            "total": len(jobs),
            "shrub": len(shrubs),
            "tree": len(trees),
            "unique_species": unique_woody,
            "duplicate_cards": len(jobs) - unique_woody,
            "spring_showy_species": len({(j["name_cn"], j["latin"]) for j in jobs if (j.get("flower") or {}).get("kind", "none") != "none"}),
        },
        "catalog_summary": summary,
        "regions": {
            rid: {
                "name": region_meta[rid].get("name", rid),
                "short": REGION_SHORT[rid],
                "shrub": sum(1 for j in shrubs if j["rid"] == rid),
                "tree": sum(1 for j in trees if j["rid"] == rid),
                "total": sum(1 for j in jobs if j["rid"] == rid),
            }
            for rid in REGION_ORDER
        },
        "species": single_manifest,
    }
    (SINGLE_ROOT / "single_shots_manifest.json").write_text(json.dumps(out_manifest, ensure_ascii=False, indent=2), encoding="utf-8")

    # HTML gallery expects jobs with single_rel, which single_manifest has
    build_gallery(single_manifest, region_meta, OUT_ROOT / "flora_gallery.html")
    print("wrote", OUT_ROOT / "flora_gallery.html")
    print("wrote", SINGLE_ROOT / "single_shots_manifest.json")


if __name__ == "__main__":
    main()
