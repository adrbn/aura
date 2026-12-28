#!/usr/bin/env python3
# -*- coding: utf-8 -*-
"""The README's pictures: the big 2.0, the four columns, then one coloured block after another, in each language, in a
wide version and in one for phones. The words come from readme_text.json and pages_text.py.

    python3 docs/assets/make_pages.py            every SVG of readme/, from readme-src/ (standard library only)
    python3 docs/assets/make_pages.py --sources  the small captures of readme-src/ first (Pillow, and the captures)

phone-home.jpg, phone-now-playing.jpg and phone-radio.jpg are not used here: open-source-ios-apps shows them from
this address, so keep the three files.
"""
import json
import re
import sys
from html import escape

from make_svgs import FONT, OUT, SRC, anim, crossfade, data_uri, iphone, picture, shell, watch, width
from pages_text import AROUND, BANDS, NEW, NO_SERVER

TEXT = json.loads((OUT / "readme_text.json").read_text(encoding="utf-8"))

CAPTURES = "Aura Screenshots 2.0/pages/"
SCREEN = 2622 / 1206                       # an iPhone screen, height / width
TOP = 1760 / 1206                          # the part of it a band shows
COLOR = {                                  # each page's own colour, read at the foot of its capture
    "g-wheresun": "#42335A", "b-m83": "#A93B24", "c-flume": "#9F6359", "j-radar": "#110A58",
    "after-hours": "#2A1F19", "i-discover": "#6B2117", "f-sunset": "#27231F", "l-discovery": "#0D120C"}


def make_sources():
    from PIL import Image
    root = OUT.parent.parent
    pages = root / CAPTURES
    jobs = [(pages / f"{n}.png", f"page-{n}.jpg", 440, (0, 0, 1206, 2622), 88) for n in COLOR]
    jobs += [(pages / f"{n}.png", f"band-{n}.jpg", 700, (0, 0, 1206, 1760), 88)
             for n, *_ in SECTIONS if n != "lyrics"]
    jobs += [(root / "Aura Screenshots 2.0/en/4-lyrics.png", "band-lyrics.jpg", 700, (0, 0, 1206, 1760), 88),
             (pages / "g-wheresun.png", "wide-wing.jpg", 1206, (0, 0, 1206, 1206), 88)]
    jobs += [(OUT / f"{a}.webp", f"wide-{a}.webp", 1240, None, 80) for a in MAC + TV]
    jobs += [(OUT / "shots-watch.webp", f"watch-{k}.webp", 416, (k * 456, 0, k * 456 + 416, 496), 84) for k in range(4)]
    for path, name, w, crop, q in jobs:
        im = Image.open(path).convert("RGB")
        im = im.crop(crop) if crop else im
        im = im.resize((w, round(im.height * w / im.width)), Image.LANCZOS)
        # 4:4:4 JPEG for the photos: WebP turns the dark fade under a cover into steps.
        if name.endswith("webp"):
            im.save(SRC / name, "WEBP", quality=q, method=6)
        else:
            im.save(SRC / name, "JPEG", quality=q, subsampling=0, optimize=True, progressive=True)
        print(f"readme-src/{name:24} {(SRC / name).stat().st_size / 1024:5.1f} KB")


def doc(w, h, title, body):
    return (f'<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 {w} {h}" width="{w}" height="{h}" role="img" '
            f'aria-label="{escape(title)}" font-family="{FONT}">{body}</svg>')


def page(name, w):
    return picture(data_uri(SRC / f"page-{name}.jpg"), w, w * SCREEN)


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
    return doc(1000, 520, "2.0, each digit filled with an album cover", body)


# --- words: SVG does not wrap lines, so they are wrapped here ---------------------------------------------------
CJK = ("ja", "zh-Hans", "ko")
SOFT = "rgba(255,255,255,.84)"
SHADE = "rgba(0,0,0,.2)"                   # what is under a band, a shade darker than it
NOT_FIRST = "、。，．！？：；）」』】》〉・ー…,.!?:;)%"          # never at the head of a line


def measure(s, size, bold=False):
    """width(), which knows Latin letters only, with a full square for each Asian character."""
    return sum(size if ord(c) > 0x2E7F else width(c, size, bold) for c in s)


def pieces(s, lang):
    """What may not be broken: words, or single characters in Japanese and Chinese, whose Latin words stay whole."""
    if lang not in ("ja", "zh-Hans"):
        return [w + " " for w in s.split(" ")]
    out = []
    for c in s:
        latin = c != " " and ord(c) < 0x2E80
        if out and (c in NOT_FIRST or c == " " or latin and ord(out[-1][-1]) < 0x2E80 and out[-1][-1] != " " or out[-1][-1] in "「『（《〈"):
            out[-1] += c
        else:
            out.append(c)
    return out


# Japanese has no spaces to break a title at: these are cut between words by hand.
BREAKS = {"すべてのデバイスで": "すべての|デバイスで",
          "Aura はあなた自身のサーバにある音楽を再生します。": "Aura はあなた自身の|サーバにある音楽を|再生します。",
          "NetEase による歌詞タイミングの確認": "NetEase による|歌詞タイミングの確認",
          "ロスレス、本格的なイコライザ付き": "ロスレス、|本格的なイコライザ付き",
          "ロック画面、コントロールセンター、Dynamic Island、AirPlay、Google Cast":
          "ロック画面、|コントロールセンター、|Dynamic Island、|AirPlay、Google Cast"}


def wrap(s, size, room, lang, bold=False, balance=False):
    """Lines of at most `room`, as wide as Arial sets them; « | » breaks by hand; `balance` evens them out."""
    s = BREAKS.get(s, s)
    if lang in ("ja", "zh-Hans"):                             # a line end in the README is no space here
        s = re.sub("(?<=[\u3001-\u9fff\uff00-\uffef]) +(?=[\u3001-\u9fff])", "", s)
    if "|" in s:
        return [line for part in s.split("|") for line in wrap(part, size, room, lang, bold)]
    words = pieces(s, lang)

    def fill(limit):
        rows = [""]
        for w in words:
            if rows[-1] and measure((rows[-1] + w).rstrip(), size, bold) > limit:
                rows.append("")
            rows[-1] += w
        return [r.strip() for r in rows]
    rows = fill(room)
    if balance and len(rows) > 1:
        limit = room
        while limit > room * .4 and len(fill(limit - 8)) == len(rows):
            limit -= 8
        rows = fill(limit)
    return rows


def text(x, y, s, size, room, lang, weight=400, fill=SOFT, lead=None, balance=False, anchor="start"):
    """A paragraph whose box starts at `y`; returns it with the y under it."""
    big = weight >= 700
    lead = lead or (1.28 if lang in CJK else 1.08) if size >= 40 else lead or (1.55 if lang in CJK else 1.42)
    rows = wrap(s, size, room, lang, big, balance)
    tight = f' letter-spacing="{-.022 * size:.1f}"' if size >= 40 and lang not in CJK else ""
    spans = "".join(f'<tspan x="{x:g}" y="{y + (i + .5) * lead * size + .355 * size:.1f}">{escape(r)}</tspan>' for i, r in enumerate(rows))
    return (f'<text font-size="{size:g}" font-weight="{weight}" fill="{fill}" text-anchor="{anchor}"{tight}>{spans}</text>',
            y + len(rows) * lead * size)


def fit(s, size, room, lang):
    """The largest size, up to `size`, at which the longest word of a title stays on its line."""
    longest = max(measure(p.strip(), 1, True) for part in s.split("|") for p in ([part] if "|" in s else pieces(part, lang)))
    return min(size, int(room / longest))


def grid(x, y, room, items, lang, wide):
    """Titles and sentences, in two columns on a wide screen, each new one under the shorter column."""
    gap, n = 56, 2 if wide and len(items) > 1 else 1
    w = (room - gap * (n - 1)) / n
    t_size, s_size = (27, 22.5) if wide else (28, 24)
    ends, out = [y] * n, ""
    for title, sentence in items:
        k = ends.index(min(ends))
        cx = x + k * (w + gap)
        a, b = text(cx, ends[k], title, t_size, w, lang, 700, "#fff", 1.25 if lang not in CJK else 1.4, True)
        c, d = text(cx, b + 5, sentence, s_size, w, lang)
        out += a + c
        ends[k] = d + 34
    return out, max(ends) - 34


def block(w, h, ground, title, body, corners=""):
    """A coloured block; `corners` rounds its top or its foot, where a run of blocks starts or ends."""
    h, r = round(h), 24
    top, foot = (r if "top" in corners else 0), (r if "foot" in corners else 0)
    # Overlaps its own edges, so that two stacked blocks leave no hairline between them.
    shape = f'<rect x="-9" y="-9" width="{w + 18}" height="{h + 18}" fill="{ground}"/>{body}'
    if corners:
        path = f"M0 {top}a{top} {top} 0 0 1 {top} {-top}H{w - top}a{top} {top} 0 0 1 {top} {top}V{h - foot}a{foot} {foot} 0 0 1 {-foot} {foot}H{foot}a{foot} {foot} 0 0 1 {-foot} {-foot}z"
        shape = f'<clipPath id="corners"><path d="{path}"/></clipPath><g clip-path="url(#corners)">{shape}</g>'
    return doc(w, h, title, shape)


# --- what it does: a page of the app and its headline, then everything there is to say about it -----------------
# capture, colour, headline (a row of BANDS), sentences (rows of « items » or « cells » in readme_text.json)
SECTIONS = [("after-hours", "#2A1F19", 0, ["i13", "i8", "i11"]),
            ("b-m83", "#8F2F1C", 1, ["c0", "i0", "i1", "i2", "i4", "i12"]),
            ("f-sunset", "#42335A", 2, ["i9", "i10", "i14", "c4"]),
            ("i-discover", "#6B2117", 3, ["c2", "i3"]),
            ("j-radar", "#110A58", 4, ["c3"]),
            ("lyrics", "#4A5556", 5, ["c1", "i5", "i6", "i7"]),
            ("home-941", "#7A4A32", None, ["i17", "i16", "i18", "i15", "i20", "i21", "i19", "i22"])]


def rows(lang, keys):
    return [TEXT[lang]["items" if k[0] == "i" else "cells"][int(k[1:])] for k in keys]


def section(lang, wide, i):
    name, ground, band, keys = SECTIONS[i]
    title, sentence = BANDS[lang][band] if band is not None else (TEXT[lang]["groups"][3], AROUND[lang])
    items = rows(lang, keys)
    capture = data_uri(SRC / f"band-{name}.jpg")
    if wide:
        W, H, w, bezel = 1000, 600, 360, 9 * 360 / 230
        right = i % 2 == 0
        px, tx, tw = (1000 - 64 - w - 2 * bezel, 64, 436) if right else (64, 64 + w + 2 * bezel + 56, 428)
        size = fit(title, 60, tw, lang)
        a, mid = text(0, 0, title, size, tw, lang, 800, "#fff", balance=True)
        b, end = text(0, mid + 20, sentence, 30, tw, lang)
        shot = iphone("p", round(px, 1), 72, False, picture(capture, w, w * TOP), w, w * SCREEN)
        y = (H - end) / 2
        body = (f'<clipPath id="band"><rect width="{W}" height="{H}"/></clipPath><g clip-path="url(#band)">{shot}</g>'
                + text(tx, y, title, size, tw, lang, 800, "#fff", balance=True)[0] + text(tx, y + mid + 20, sentence, 30, tw, lang)[0])
        g, end = grid(64, H + 60, 872, items, lang, True)
        body += f'<rect x="-9" y="{H}" width="{W + 18}" height="{end + 90 - H:.0f}" fill="{SHADE}"/>'
        return block(W, end + 68, ground, title.replace("|", ""), body + g)
    W, w, bezel = 500, 330, 9 * 330 / 230
    size = fit(title, 54, 436, lang)
    a, y = text(32, 56, title, size, 436, lang, 800, "#fff", balance=True)
    b, y = text(32, y + 14, sentence, 27, 436, lang)
    top, foot = y + 40, y + 40 + 470
    shot = iphone("p", round((W - w) / 2 - bezel, 1), round(top, 1), False, picture(capture, w, w * TOP), w, w * SCREEN)
    g, end = grid(32, foot + 44, 436, items, lang, False)
    body = (f'<clipPath id="band"><rect width="{W}" height="{foot:.1f}"/></clipPath><g clip-path="url(#band)">{shot}</g>{a}{b}'
            f'<rect x="-9" y="{foot:.1f}" width="{W + 18}" height="{end + 70 - foot:.0f}" fill="{SHADE}"/>{g}')
    return block(W, end + 52, ground, title.replace("|", ""), body)


# --- blocks of words --------------------------------------------------------------------------------------------
def words(lang, wide, ground, title, paragraphs, size=84, corners="", items=(), foot=72):
    """A large title, paragraphs under it (text, size, weight), then a grid."""
    W, x = (1000, 64) if wide else (500, 32)
    room = W - 2 * x
    k = 1 if wide else .68
    y = 80 if wide else 56
    body = ""
    if title:
        body, y = text(x, y, title, fit(title, round(size * k), room, lang), room, lang, 800, "#fff", balance=True)
        y += 26 if wide else 18
    for s, fs, weight in paragraphs:
        a, y = text(x, y, s, fs if wide else max(24, fs * .84), room, lang, weight, "#fff" if weight > 400 else SOFT, 1.42 if lang not in CJK else 1.6)
        body += a
        y += 18
    if items:
        g, y = grid(x, y + (30 if wide else 22), room, items, lang, wide)
        body += g
        y += 18
    return block(W, y - 18 + (foot if wide else foot * .78), ground, title.replace("|", "") or lang, body, corners)


# --- captures every language shares -----------------------------------------------------------------------------
MAC, TV = ["mac-1-home", "mac-2-album"], ["tv-1-lyrics", "tv-2-ambient", "tv-3-home", "tv-4-library"]
CORAL, SKY, DUSK, FLUME = "#B3342E", "#23546D", "#42335A", "#8A5048"
WATCH_G, MAC_G, TV_G, DUO_G = "#5A2C12", "#3F2A4B", "#1F4E66", "#552230"


def wing():
    fade = (f'<linearGradient id="t" x2="0" y2="1"><stop stop-color="{SKY}"/><stop offset="1" stop-color="{SKY}" stop-opacity="0"/></linearGradient>'
            f'<linearGradient id="f" x2="0" y2="1"><stop stop-color="{DUSK}" stop-opacity="0"/><stop offset="1" stop-color="{DUSK}"/></linearGradient>')
    body = (f'{fade}<image href="{data_uri(SRC / "wide-wing.jpg")}" width="1000" height="1000"/>'
            f'<rect x="-9" y="-9" width="1018" height="79" fill="url(#t)"/><rect x="-9" y="860" width="1018" height="150" fill="url(#f)"/>')
    return block(1000, 1000, DUSK, "A playlist with its own photo, edge to edge in Aura", body)


def trio():
    body = ""
    for i, (n, w, cx, y) in enumerate([("l-discovery", 270, 168, 70), ("c-flume", 304, 500, 10), ("f-sunset", 270, 832, 70)]):
        body += iphone(f"t{i}", round(cx - (w + 18 * w / 230) / 2, 1), y, False, page(n, w), w, w * SCREEN)
    return block(1000, 640, FLUME, "An artist, an album and a playlist, each page in the colour of its artwork", body)


def watches(wide):
    w, h = 186, 186 * 496 / 416
    W, spots = (1000, [(38 + k * 240, 62) for k in range(4)]) if wide else (500, [(36 + k % 2 * 226, 62 + k // 2 * 330) for k in range(4)])
    body = "".join(watch(f"w{k}", x, y, w, h, False, picture(data_uri(SRC / f"watch-{k}.webp"), w, h)) for k, (x, y) in enumerate(spots))
    return block(W, 370 if wide else 700, WATCH_G, "Aura on the Apple Watch, four screens", body)


def screens(names, ground, ratio, r, bezel, label):
    w = 872 - 2 * bezel
    layers = [picture(data_uri(SRC / f"wide-{n}.webp"), w, w * ratio) for n in names]
    return block(1000, w * ratio + 2 * bezel + 72, ground, label, shell("s", 64, 0, w, w * ratio, r, bezel, False, crossfade(layers, 5 * len(layers))))


def duo():
    w = 418
    shots = "".join(shell(f"d{i}", x, 0, w, w * 619 / 880, 22, 9, False, picture(data_uri(SRC / f"{n}.jpg"), w, w * 619 / 880))
                    for i, (n, x) in enumerate([("duo-album", 50), ("duo-now-playing", 514)]))
    return block(1000, 312 + 72, DUO_G, "An album and Now Playing on the iPhone Duo, open", shots)


# --- where to get it: one row a build, each one a link ----------------------------------------------------------
def build_row(lang, wide, col, ground, corners=""):
    table = TEXT[lang]["get"]
    title, action = table[0][col], table[6][col]
    facts = [(row[0], re.sub(r"OS (\d)", "OS\u00a0\\1", row[col])) for row in table[1:6] if row[col] not in ("–", "-", "—")]
    W, x = (1000, 64) if wide else (500, 32)
    y = 56 if wide else 48
    head, end = text(x, y, title, fit(title, 52 if wide else 42, 540 if wide else 436, lang), 540 if wide else 436, lang, 800, "#fff")
    size = 26
    pw = measure(action, size, True) * 1.04 + 64
    if wide:
        px, py = W - x - pw, y - 2
    else:
        px, py = x, end + 18
        end = py + 60
    pill = (f'<rect x="{px:.1f}" y="{py:.1f}" width="{pw:.1f}" height="60" rx="30" fill="#fff"/>'
            f'<text x="{px + pw / 2:.1f}" y="{py + 39:.1f}" font-size="{size}" font-weight="700" fill="{ground}" text-anchor="middle">{escape(action)}</text>')
    g, end = grid(x, end + 30, W - 2 * x, facts, lang, wide)
    return block(W, end + 56, ground, f"{title}: {action}", head + pill + g, corners)


# --- the tip jar, and everyone who helped -----------------------------------------------------------------------
def tip(lang, wide):
    W, x = (1000, 64) if wide else (500, 32)
    svg = (OUT / TEXT[lang]["tip"][0]).read_text(encoding="utf-8")
    line = TEXT[lang]["star"]
    bw, bh = map(int, re.search(r'viewBox="0 0 (\d+) (\d+)"', svg).groups())
    b_h = 102 if wide else 85
    b_w = round(bw * b_h / bh)
    a, y = text(W / 2, (28 if wide else 20) + b_h + 28, line, 27 if wide else 25, W - 2 * x, lang, 400, SOFT, anchor="middle", balance=True)
    button = svg.replace(f'width="{bw}" height="{bh}" role="img"', f'x="{(W - b_w) / 2}" y="{28 if wide else 20}" width="{b_w}" height="{b_h}"', 1)
    assert f'width="{b_w}"' in button, "the tip button has another size"
    return block(W, y + 72, CORAL, TEXT[lang]["tip"][1], button + a)


def thanks(lang, wide):
    W, x = (1000, 64) if wide else (500, 32)
    ink = "#110A58"
    size = 34 if wide else 27
    head, y = text(x, 80 if wide else 56, TEXT[lang]["thanks"], 84 if wide else 57, W - 2 * x, lang, 800, "#fff")
    sub, y = text(x, y + 14, TEXT[lang]["thanksto"], 28 if wide else 25, W - 2 * x, lang)
    names, y = text(x, y + 34, "\u2002 ".join(n.replace(" ", "\u00a0") for n in TEXT["en"]["names"]), size, W - 2 * x, "en", 700, "#fff", 1.62)
    return block(W, y + 64, ink, TEXT[lang]["thanks"], head + sub + names, "foot")


def read(lang):
    """The button that unfolds the whole page as real text: to copy, translate, search, and for search engines."""
    label = TEXT[lang]["read"]
    w, h = round(measure(label, 14.5, True) * 1.04 + 62), 40
    body = (f'<rect x=".5" y=".5" width="{w - 1}" height="{h - 1}" rx="19.5" fill="#121212" stroke="#333"/>'
            f'<path d="M19 13.5h16M19 20h16M19 26.5h10" fill="none" stroke="{CORAL}" stroke-width="2.2" stroke-linecap="round"/>'
            f'<text x="44" y="25" font-size="14.5" font-weight="600" fill="#fff">{escape(label)}</text>')
    return doc(w, h, label, body)


# --- everything, in the order of the page -----------------------------------------------------------------------
def pictures(lang):
    """(name, function of `wide`) for each block of one language."""
    t = TEXT[lang]
    first, _, rest = t["intro"].partition("。" if lang in ("ja", "zh-Hans") else ". ")
    first += "。" if lang in ("ja", "zh-Hans") else "."
    out = [("intro", lambda wide: words(lang, wide, CORAL, first, [(rest, 30, 400), (t["note"], 30, 700)], 92, "top", foot=88))]
    out += [(f"section-{i + 1}", lambda wide, i=i: section(lang, wide, i)) for i in range(len(SECTIONS))]
    title, sentence = NO_SERVER[lang]
    out += [("no-server", lambda wide: words(lang, wide, SKY, title, [(sentence, 32, 400)], 116, foot=56)),
            ("new", lambda wide: words(lang, wide, FLUME, t["heads"]["new"], [], 104, items=NEW[lang], foot=84)),
            ("watch", lambda wide: words(lang, wide, WATCH_G, t["heads"]["devices"], [], 104, items=[["Apple Watch", on_the_wrist(t, lang)], ["CarPlay, " + t["devices"]["carplay"][1], t["devices"]["carplay"][2]]], foot=20)),
            ("mac", lambda wide: words(lang, wide, MAC_G, "Mac", [(note(t, "mac"), 27, 700), (t["devices"]["mac"][2], 27, 400)], 84, foot=52)),
            ("tv", lambda wide: words(lang, wide, TV_G, "Apple TV", [(note(t, "tv"), 27, 700), (t["devices"]["tv"][2], 27, 400)], 84, foot=52)),
            ("duo", lambda wide: words(lang, wide, DUO_G, "iPhone Duo", [(t["devices"]["duo"][2], 27, 400)], 84, foot=52)),
            ("get", lambda wide: words(lang, wide, CORAL, t["heads"]["get"], [(t["free"], 32, 400)], 104, foot=52)),
            ("get-app-store", lambda wide: build_row(lang, wide, 1, "#8F2F1C")),
            ("get-ipa", lambda wide: build_row(lang, wide, 2, "#42335A")),
            ("get-mac", lambda wide: build_row(lang, wide, 3, "#110A58", "foot")),
            ("privacy", lambda wide: words(lang, wide, "#1F4E66", t["heads"]["privacy"], [(t["privacy"], 30, 400)], 84, "top")),
            ("ai", lambda wide: words(lang, wide, "#4A5556", t["heads"]["ai"], [(t["ai"], 30, 400)], 84)),
            ("support", lambda wide: words(lang, wide, CORAL, t["heads"]["support"], [(t["support"], 30, 400)], 84, foot=20)),
            ("tip", lambda wide: tip(lang, wide)),
            ("thanks", lambda wide: thanks(lang, wide))]
    return out


def note(t, key):
    return t["devices"][key][1]


def on_the_wrist(t, lang):
    """The Apple Watch part of a text that ends on a sentence about CarPlay."""
    stop = "。" if lang in ("ja", "zh-Hans") else ". "
    return t["cells"][5][1].rstrip("。").rpartition(stop)[0] + stop.strip()


def main():
    if "--sources" in sys.argv:
        make_sources()
    only = [a for a in sys.argv[1:] if not a.startswith("--")]
    files = {"2-0.svg": two_point_zero(), "columns.svg": columns(), "wing.svg": wing(), "trio.svg": trio(),
             "watch.svg": watches(True), "watch-phone.svg": watches(False), "duo.svg": duo(),
             "mac.svg": screens(MAC, MAC_G, 1088 / 1600, 14, 5, "Home, then an album, in Aura on a Mac"),
             "tv.svg": screens(TV, TV_G, 9 / 16, 6, 11, "Lyrics, the ambient screen, Home and the Library on an Apple TV")}
    for lang in only or BANDS:
        files[f"{lang}/read.svg"] = read(lang)
        for name, draw in pictures(lang):
            files[f"{lang}/{name}.svg"] = draw(True)
            files[f"{lang}/{name}-phone.svg"] = draw(False)
    for name, body in files.items():
        path = OUT / "readme" / name
        path.parent.mkdir(parents=True, exist_ok=True)
        path.write_text(body, encoding="utf-8")
    print(f"{len(files)} pictures, {sum(len(b.encode()) for b in files.values()) / 1048576:.1f} MB")


if __name__ == "__main__":
    main()
