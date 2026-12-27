#!/usr/bin/env python3
# -*- coding: utf-8 -*-
"""The coloured pages of the README: the four columns at the top, the big 2.0 and its three iPhones, and, in each
language, the bands of « What it does » and the list of what is new.

    python3 docs/assets/make_pages.py            every SVG, from readme-src/ (standard library only)
    python3 docs/assets/make_pages.py --sources  the small JPEGs of readme-src/ first (Pillow, and the captures)
"""
import sys
from html import escape

from make_svgs import FONT, OUT, SRC, anim, data_uri, iphone, picture, width
from pages_text import BANDS, NEW

CAPTURES = "Aura Screenshots 2.0/pages/"
SCREEN = 2622 / 1206                       # an iPhone screen, height / width
TOP = 1760 / 1206                          # the part of it a band shows
COLOR = {                                  # each page's own colour, read at the foot of its capture
    "g-wheresun": "#42335A", "b-m83": "#A93B24", "c-flume": "#9F6359", "j-radar": "#110A58",
    "after-hours": "#2A1F19", "i-discover": "#6B2117", "f-sunset": "#27231F", "l-discovery": "#0D120C"}


def make_sources():
    from PIL import Image
    root = OUT.parent.parent
    lyrics = root / "Aura Screenshots 2.0/en/4-lyrics.png"
    jobs = [(root / CAPTURES / f"{n}.png", f"page-{n}.jpg", 440, 2622) for n in COLOR]
    jobs += [(root / CAPTURES / f"{n}.png", f"band-{n}.jpg", 700, 1760) for n, _ in BAND_PAGES if n != "lyrics"]
    jobs += [(lyrics, "band-lyrics.jpg", 700, 1760)]
    for path, name, w, crop in jobs:
        im = Image.open(path).convert("RGB").crop((0, 0, 1206, crop))
        im.resize((w, round(crop * w / 1206)), Image.LANCZOS).save(SRC / name, "JPEG", quality=80, optimize=True, progressive=True)
        print(f"readme-src/{name:24} {(SRC / name).stat().st_size / 1024:5.1f} KB")


def doc(w, h, title, body):
    return (f'<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 {w} {h}" width="{w}" height="{h}" role="img" '
            f'aria-label="{escape(title)}" font-family="{FONT}">{body}</svg>')


def page(name, w):
    return picture(data_uri(SRC / f"page-{name}.jpg"), w, w * SCREEN)


def html(x, y, w, h, body, lang, style=""):
    """Text the browser wraps by itself, in whatever font it has."""
    return (f'<foreignObject x="{x}" y="{y}" width="{w}" height="{h}"><div xmlns="http://www.w3.org/1999/xhtml" lang="{lang}" '
            f'style="box-sizing:border-box;width:{w}px;height:{h}px;display:flex;flex-direction:column;word-break:'
            f'{"keep-all" if lang == "ko" else "normal"};line-break:strict;font-family:{FONT};{style}">{body}</div></foreignObject>')


# --- top: four pages side by side; each column turns to another page in turn, its colour with it --------------
COLUMNS = [("g-wheresun", "f-sunset"), ("b-m83", "after-hours"), ("c-flume", "i-discover"), ("j-radar", "l-discovery")]


def columns():
    W, H, T, w = 1000, 640, 16, 208
    body = f'<clipPath id="all"><rect width="{W}" height="{H}" rx="24"/></clipPath><g clip-path="url(#all)">'
    for i, (first, second) in enumerate(COLUMNS):
        on = 1 + 3 * i
        turn = anim("opacity", [(0, 0), (on, 0), (on + 1, 1), (on + 4, 1), (on + 5, 0), (T, 0)], T)
        inner = page(first, w) + f'<g opacity="0">{turn}{page(second, w)}</g>'
        k = w / 230
        x = i * 250 + (250 - w - 18 * k) / 2
        body += (f'<rect x="{i * 250}" width="250.5" height="{H}" fill="{COLOR[first]}"/>'
                 f'<rect x="{i * 250}" width="250.5" height="{H}" fill="{COLOR[second]}" opacity="0">{turn}</rect>'
                 + iphone(f"c{i}", round(x, 1), 48 if i % 2 else 112, False, inner, w, w * SCREEN))
    return doc(W, H, "Playlists, albums and the Radar in Aura, each page in the colour of its artwork", body + "</g>")


# --- 2.0: the digits filled with covers, then three pages ------------------------------------------------------
def two_point_zero():
    glyphs = [("2", 205, "new-flume.jpg", -171, -58), (".", 485, "new-disc.jpg", 5, -40), ("0", 780, "new-sun.jpg", 460, -76)]
    body = ""
    for i, (g, cx, img, x, y) in enumerate(glyphs):
        body += (f'<clipPath id="g{i}"><text x="{cx}" y="486" font-size="640" font-weight="900" text-anchor="middle">{g}</text></clipPath>'
                 f'<g clip-path="url(#g{i})"><image href="{data_uri(SRC / img)}" x="{x}" y="{y}" width="640" height="640"/></g>')
    for i, (n, w, cx, y) in enumerate([("after-hours", 262, 170, 630), ("b-m83", 296, 500, 570), ("g-wheresun", 262, 830, 630)]):
        outer = w + 18 * w / 230
        body += iphone(f"t{i}", round(cx - outer / 2, 1), y, False, page(n, w), w, w * SCREEN)
    return doc(1000, 1250, "2.0, each digit filled with an album cover, above three pages of the app", body)


# --- what it does: one band a feature, in the colour of the page it shows ---------------------------------------
BAND_PAGES = [("after-hours", "#2A1F19"), ("b-m83", "#8F2F1C"), ("g-wheresun", "#42335A"), ("i-discover", "#6B2117"),
              ("j-radar", "#110A58"), ("lyrics", "#4A5556")]
CJK = ("ja", "zh-Hans", "ko")


def measure(s, size, bold=False):
    """width(), which knows Latin letters only, with a full square for each Asian character."""
    return sum(size if ord(c) > 0x2E7F else width(c, size, bold) for c in s)


def longest(title):
    """The widest thing that can't be broken in a title, for a font size of 1: a line set by hand, or a word."""
    return max(measure(p, 1, True) for p in (title.split("|") if "|" in title else title.split()))


def bands(lang):
    H, w, bezel = 600, 360, 9 * 360 / 230
    body = ""
    for i, ((name, color), (title, sub)) in enumerate(zip(BAND_PAGES, BANDS[lang])):
        right = i % 2 == 0
        px, tx, tw = (1000 - 64 - w - 2 * bezel, 64, 436) if right else (64, 64 + w + 2 * bezel + 56, 428)
        size = min(60, int(tw / longest(title))) if lang not in CJK else 54
        words = (f'<div style="font-size:{size}px;font-weight:800;line-height:{1.25 if lang in CJK else 1.06};letter-spacing:{0 if lang in CJK else -.02}em;text-wrap:balance">{escape(title).replace("|", "<br/>")}</div>'
                 f'<div style="font-size:30px;line-height:1.4;padding-top:20px;color:rgba(255,255,255,.86);text-wrap:pretty">{escape(sub)}</div>')
        shot = picture(data_uri(SRC / f"band-{name}.jpg"), w, w * TOP)
        # The text sits outside any transform, and has no opacity of its own: Safari misplaces it otherwise.
        body += (f'<g transform="translate(0 {i * H})" clip-path="url(#band)"><rect width="1000" height="{H + .5}" fill="{color}"/>'
                 + iphone(f"b{i}", round(px, 1), 72, False, shot, w, w * SCREEN) + "</g>"
                 + html(round(tx, 1), i * H, tw, H, words, lang, "justify-content:center;color:#fff;"))
    full = H * len(BAND_PAGES)
    clips = (f'<clipPath id="all"><rect width="1000" height="{full}" rx="24"/></clipPath>'
             f'<clipPath id="band"><rect width="1000" height="{H + .5}"/></clipPath>')
    return doc(1000, full, ". ".join(t for t, _ in BANDS[lang]).replace("|", ""), f'{clips}<g clip-path="url(#all)">{body}</g>')


# --- new in 2.0 -------------------------------------------------------------------------------------------------
def news(lang, light):
    ink, soft, line = ("#1F2328", "#59636E", "#D1D9E0") if light else ("#FFFFFF", "#9198A1", "#30363D")
    y, body = 0, ""
    for i, (title, sub) in enumerate(NEW[lang]):
        rows = -(-measure(sub, 31) // 984)
        size = min(48, int(984 / measure(title, 1, True)))
        h = 26 + round(size * 1.2) + 8 + int(rows) * 44 + 24
        if i:
            body += f'<rect y="{y}" width="1000" height="1.5" fill="{line}"/>'
        body += html(4, y, 992, h, f'<div style="font-size:{size}px;font-weight:700;line-height:1.2;letter-spacing:{0 if lang in CJK else -.02}em;color:{ink}">{escape(title)}</div>'
                     f'<div style="font-size:31px;line-height:44px;padding-top:8px;color:{soft}">{escape(sub)}</div>', lang, "padding-top:26px;")
        y += h
    return doc(1000, y, ". ".join(t for t, _ in NEW[lang]), body)


def main():
    if "--sources" in sys.argv:
        make_sources()
    files = {"pages.svg": columns(), "two-point-zero.svg": two_point_zero()}
    for lang in BANDS:
        files[f"bands-{lang}.svg"] = bands(lang)
        files[f"new-{lang}.svg"] = news(lang, False)
        files[f"new-{lang}-light.svg"] = news(lang, True)
    for name, body in files.items():
        (OUT / name).write_text(body, encoding="utf-8")
        print(f"{name:26} {len(body.encode()) / 1024:7.1f} KB")


if __name__ == "__main__":
    main()
