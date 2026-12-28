"""The README's buttons, and the drawing helpers make_pages.py builds every block of the page with.

    python3 docs/assets/make_svgs.py     writes btn-*.svg, plus their -fr versions (standard library only)

Everything is SMIL (<animate>, <animateTransform>), so it plays inside GitHub's <img> sandbox: no scripts, no
external files, no webfonts. Pictures go in as base64 data URIs.
"""
import base64
import unicodedata
from pathlib import Path

OUT = Path(__file__).parent
ACCENT = "#EB534D"          # brand coral
BG, BG2, EDGE = "#121212", "#0D0D0D", "#262626"
FONT = "-apple-system,BlinkMacSystemFont,'SF Pro Display','Helvetica Neue',Arial,sans-serif"

# --- text metrics (Helvetica widths per 1000 em: close enough to SF to place things) ------------------------
_LOW = "abcdefghijklmnopqrstuvwxyz"
_UP = _LOW.upper()
REG = dict(zip(_LOW, [556, 556, 500, 556, 556, 278, 556, 556, 222, 222, 500, 222, 833, 556, 556, 556, 556, 333,
                      500, 278, 556, 500, 722, 500, 500, 500]))
BOLD = dict(zip(_LOW, [556, 611, 556, 611, 556, 333, 611, 611, 278, 278, 556, 278, 889, 611, 611, 611, 611, 389,
                       556, 333, 611, 556, 778, 556, 556, 500]))
_CAPS = [722, 722, 722, 722, 667, 611, 778, 722, 278, 556, 722, 611, 833, 722, 778, 667, 778, 722, 667, 611, 722,
         667, 944, 667, 667, 611]
for _t in (REG, BOLD):
    _t.update(zip(_UP, _CAPS))
    _t.update({c: 556 for c in "0123456789"})
    _t.update({" ": 278, ".": 278, ",": 278, "-": 333, "'": 238, "’": 278, "·": 278, "&": 722, "+": 584,
               "−": 584, ":": 333, "(": 333, ")": 333, "/": 278, "…": 1000, "!": 333, "?": 611})


def width(s, size, bold=False):
    t = BOLD if bold else REG
    base = (unicodedata.normalize("NFD", c)[0] for c in s)
    return sum(t.get(c, 600) for c in base) / 1000 * size


def esc(s):
    return s.replace("&", "&amp;").replace("<", "&lt;").replace(">", "&gt;")


def text(x, y, s, size, fill="#fff", weight=400, anchor=None, op=None, extra=""):
    a = f' text-anchor="{anchor}"' if anchor else ""
    o = f' fill-opacity="{op}"' if op is not None else ""
    return (f'<text x="{x:g}" y="{y:g}" font-family="{FONT}" font-size="{size:g}" font-weight="{weight}" '
            f'fill="{fill}"{o}{a}{extra}>{esc(s)}</text>')


def svg(w, h, body, title, defs=""):
    return (f'<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 {w} {h}" width="{w}" height="{h}" role="img">'
            f'<title>{esc(title)}</title>{f"<defs>{defs}</defs>" if defs else ""}{body}</svg>\n')


# --- SMIL ----------------------------------------------------------------------------------------------------
EASE = ".45 0 .25 1"


def kt(t, total):
    return f"{min(1, max(0, t / total)):.4f}".rstrip("0").rstrip(".") or "0"


def anim(attr, kf, total, ease=True, tag="animate", extra=""):
    """kf = [(t, value)] from 0 to total; equal times make a jump. Eased (or linear) between keys."""
    times = ";".join(kt(t, total) for t, _ in kf)
    vals = ";".join(f"{v:g}" if isinstance(v, (int, float)) else str(v) for _, v in kf)
    mode = (f'calcMode="spline" keySplines="{";".join([EASE] * (len(kf) - 1))}"' if ease else 'calcMode="linear"')
    return (f'<{tag} attributeName="{attr}" values="{vals}" keyTimes="{times}" dur="{total:g}s" {mode} '
            f'repeatCount="indefinite"{extra}/>')


# --- icons (24-unit boxes, SF Symbols-like) ------------------------------------------------------------------
ICONS = {
    "play": ("f", "M7 4.8v14.4c0 .9 1 1.4 1.7.9l11-7.2a1.1 1.1 0 0 0 0-1.8l-11-7.2C8 3.4 7 3.9 7 4.8z"),
    "pause": ("f", "M6 5.2C6 4.5 6.5 4 7.2 4h1.6c.7 0 1.2.5 1.2 1.2v13.6c0 .7-.5 1.2-1.2 1.2H7.2C6.5 20 6 19.5 6 18.8z"
                   "M14 5.2c0-.7.5-1.2 1.2-1.2h1.6c.7 0 1.2.5 1.2 1.2v13.6c0 .7-.5 1.2-1.2 1.2h-1.6c-.7 0-1.2-.5-1.2-1.2z"),
    "back": ("f", "M11.5 6.3v11.4c0 .8-.9 1.2-1.5.7L3.4 13a1.3 1.3 0 0 1 0-2L10 5.6c.6-.5 1.5-.1 1.5.7z"
                  "M21 6.3v11.4c0 .8-.9 1.2-1.5.7L12.9 13a1.3 1.3 0 0 1 0-2l6.6-5.4c.6-.5 1.5-.1 1.5.7z"),
    "fwd": ("f", "M12.5 6.3v11.4c0 .8.9 1.2 1.5.7l6.6-5.4a1.3 1.3 0 0 0 0-2L14 5.6c-.6-.5-1.5-.1-1.5.7z"
                 "M3 6.3v11.4c0 .8.9 1.2 1.5.7l6.6-5.4a1.3 1.3 0 0 0 0-2L4.5 5.6C3.9 5.1 3 5.5 3 6.3z"),
    "shuffle": ("s", "M3 7h3.5c2.5 0 3.7 1.3 5 3.5l1 1.8c1.3 2.2 2.5 3.7 5 3.7H21M3 17h3.5c1.6 0 2.7-.6 3.6-1.7"
                     "M14 8.7C14.9 7.6 16 7 17.5 7H21M18.5 4.5 21 7l-2.5 2.5M18.5 14.5 21 17l-2.5 2.5"),
    "repeat": ("s", "M4 11.5V9.5A3.5 3.5 0 0 1 7.5 6H20M17 3l3 3-3 3M20 12.5v2A3.5 3.5 0 0 1 16.5 18H4M7 21l-3-3 3-3"),
    "heart": ("s", "M12 20s-7.5-4.6-7.5-10.2A4.3 4.3 0 0 1 12 7.2a4.3 4.3 0 0 1 7.5 2.6C19.5 15.4 12 20 12 20z"),
    "heartf": ("f", "M12 20.5s-8-4.8-8-10.6A4.6 4.6 0 0 1 12 7a4.6 4.6 0 0 1 8 2.9c0 5.8-8 10.6-8 10.6z"),
    "dots": ("f", "M3.3 12a1.7 1.7 0 1 0 3.4 0 1.7 1.7 0 1 0-3.4 0M10.3 12a1.7 1.7 0 1 0 3.4 0 1.7 1.7 0 1 0-3.4 0"
                  "M17.3 12a1.7 1.7 0 1 0 3.4 0 1.7 1.7 0 1 0-3.4 0"),
    "quote": ("s", "M6 4h12a3 3 0 0 1 3 3v8a3 3 0 0 1-3 3h-6l-5 3.5V18H6a3 3 0 0 1-3-3V7a3 3 0 0 1 3-3zM9 9v3M15 9v3"),
    "airplay": ("s", "M6.5 17H5a3 3 0 0 1-3-3V6a3 3 0 0 1 3-3h14a3 3 0 0 1 3 3v8a3 3 0 0 1-3 3h-1.5M12 14.5l4.5 6h-9z"),
    "list": ("s", "M9 6h12M9 12h12M9 18h12M4 6h.5M4 12h.5M4 18h.5"),
    "note": ("f", "M9 17.2V6.6c0-.6.4-1.1 1-1.2l8.8-1.8c.6-.1 1.2.4 1.2 1v10.5a3 3 0 1 1-2-2.8V8l-7 1.5v7.7a3 3 0 1 1-2-2.8z"),
    "speaker": ("f", "M4 9.5h3.2L11.5 6v12l-4.3-3.5H4zM14.5 9a4.2 4.2 0 0 1 0 6M17 6.5a7.8 7.8 0 0 1 0 11"),
    "download": ("s", "M12 3.5v11.5M7 10.5l5 5 5-5M4.5 20h15"),
    "grid": ("s", "M4 4h6.5v6.5H4zM13.5 4H20v6.5h-6.5zM4 13.5h6.5V20H4zM13.5 13.5H20V20h-6.5z"),
    "code": ("s", "M8 7l-5 5 5 5M16 7l5 5-5 5M14 4.5l-4 15"),
    "check": ("s", "M7 12.5l3.2 3.2L17 9"),
    "laptop": ("s", "M5 6a1.5 1.5 0 0 1 1.5-1.5h11A1.5 1.5 0 0 1 19 6v9H5zM2.5 15h19l-1 3a1.5 1.5 0 0 1-1.4 1H4.9a1.5 1.5 0 0 1-1.4-1z"),
}


def icon(name, cx, cy, size, color="#fff", sw=2, op=None):
    kind, d = ICONS[name]
    o = f' opacity="{op}"' if op is not None else ""
    paint = (f'fill="{color}"' if kind == "f" else
             f'fill="none" stroke="{color}" stroke-width="{sw}" stroke-linecap="round" stroke-linejoin="round"')
    if name == "speaker":  # a filled cone with stroked waves
        return (f'<g transform="translate({cx - size / 2:g} {cy - size / 2:g}) scale({size / 24:g})"{o}>'
                f'<path d="M4 9.5h3.2L11.5 6v12l-4.3-3.5H4z" fill="{color}"/><path d="M14.5 9a4.2 4.2 0 0 1 0 6'
                f'M17 6.5a7.8 7.8 0 0 1 0 11" fill="none" stroke="{color}" stroke-width="2" stroke-linecap="round"/></g>')
    return (f'<path transform="translate({cx - size / 2:g} {cy - size / 2:g}) scale({size / 24:g})" d="{d}" '
            f'{paint}{o}/>')


RIM = [(0, "#C9CACF"), (.18, "#75767C"), (.5, "#4C4D52"), (.82, "#7C7D83"), (1, "#B4B5BA")]


def shell(uid, x, y, w, h, r, bezel, light, inner):
    """A device around a screen of (w, h): a lit metal band, black glass, a faint reflection on top."""
    W, H, R, t = w + 2 * bezel, h + 2 * bezel, r + bezel, 2.6
    stops = "".join(f'<stop offset="{o}" stop-color="{c}"/>' for o, c in RIM)
    return (f'<linearGradient id="{uid}rim" x1="0" y1="0" x2=".35" y2="1">{stops}</linearGradient>'
            f'<linearGradient id="{uid}gl" x1="0" y1="0" x2=".6" y2="1"><stop offset="0" stop-color="#fff" '
            f'stop-opacity=".07"/><stop offset="1" stop-color="#fff" stop-opacity="0"/></linearGradient>'
            f'<rect x="{x}" y="{y}" width="{W}" height="{H}" rx="{R}" fill="url(#{uid}rim)"/>'
            f'<rect x="{x + .6}" y="{y + .6}" width="{W - 1.2}" height="{H - 1.2}" rx="{R - .6}" fill="none" '
            f'stroke="#fff" stroke-opacity=".35" stroke-width=".8"/>'
            f'<rect x="{x + t}" y="{y + t}" width="{W - 2 * t}" height="{H - 2 * t}" rx="{R - t}" fill="#050506"/>'
            f'<clipPath id="{uid}sc"><rect width="{w}" height="{h}" rx="{r}"/></clipPath>'
            f'<g transform="translate({x + bezel} {y + bezel})"><g clip-path="url(#{uid}sc)">{inner}</g></g>'
            f'<rect x="{x + t}" y="{y + t}" width="{W - 2 * t}" height="{(H - 2 * t) * .45:.1f}" rx="{R - t}" '
            f'fill="url(#{uid}gl)"/>')


def watch(uid, x, y, w, h, light, inner, band=34):
    """An Apple Watch: band stubs, crown, the case around a w×h screen."""
    bt, bb = ("#D6D6DB", "#B5B5BC") if light else ("#5A5B60", "#3A3B3F")
    cw = w + 16
    band = (f'<linearGradient id="{uid}bn" x1="0" y1="0" x2="0" y2="1"><stop offset="0" stop-color="{bt}"/>'
            f'<stop offset="1" stop-color="{bb}"/></linearGradient>'
            f'<path d="M{x + 14} {y + 8}L{x + 20} {y - band}h{cw - 40}L{x + cw - 14} {y + 8}z" fill="url(#{uid}bn)"/>'
            f'<path d="M{x + 14} {y + h + 8}L{x + 20} {y + h + 16 + band}h{cw - 40}L{x + cw - 14} {y + h + 8}z" '
            f'fill="url(#{uid}bn)"/>')
    crown = (f'<rect x="{x + cw - 2}" y="{y + h * 0.28:.1f}" width="7" height="{h * 0.2:.1f}" rx="2.5" fill="{bt}" '
             f'stroke="{bb}"/><rect x="{x + cw - 1}" y="{y + h * 0.58:.1f}" width="4" height="{h * 0.2:.1f}" rx="2" fill="{bb}"/>')
    return band + crown + shell(uid, x, y, w, h, w * 0.22, 8, light, inner)


# --- real captures (docs/assets/readme-src/) -----------------------------------------------------------------
SRC = OUT / "readme-src"


def data_uri(path):
    kind = "webp" if path.suffix == ".webp" else "jpeg"
    return f"data:image/{kind};base64," + base64.b64encode(path.read_bytes()).decode()


def picture(uri, w, h, extra=""):
    return f'<image href="{uri}" width="{w:g}" height="{h:g}" preserveAspectRatio="xMidYMid slice"{extra}/>'


def crossfade(layers, T, fade=1.0):
    """Shows `layers` in turn, T / n seconds each. The first stays underneath; each later one fades in over the
    one before, which drops away once covered; the last fades out to reveal the first again."""
    n, seg = len(layers), T / len(layers)
    out = layers[0]
    for k in range(1, n):
        on = k * seg
        if k < n - 1:
            off = (k + 1) * seg
            kf = [(0, 0), (on - fade, 0), (on, 1), (off, 1), (off + 0.01, 0), (T, 0)]
        else:
            kf = [(0, 0), (on - fade, 0), (on, 1), (T - fade, 1), (T, 0)]
        out += f'<g opacity="0">{anim("opacity", kf, T)}{layers[k]}</g>'
    return out


# --- hero: Aura on every screen it runs on, real captures crossfading inside them -----------------------------
PHONE_W, PHONE_H, PHONE_R, PHONE_BEZEL = 230, 500, 33, 9   # 1206 × 2622 captures


def iphone(uid, x, y, light, inner, w=PHONE_W, h=PHONE_H):
    k = w / PHONE_W
    b, r = PHONE_BEZEL * k, PHONE_R * k
    side = "#BDBDC3" if light else "#8E8F95"
    buttons = (f'<rect x="{x - 3}" y="{y + 96 * k:.1f}" width="3.5" height="{24 * k:.1f}" rx="1.5" fill="{side}"/>'
               f'<rect x="{x - 3}" y="{y + 134 * k:.1f}" width="3.5" height="{44 * k:.1f}" rx="1.5" fill="{side}"/>'
               f'<rect x="{x + w + 2 * b - 0.5:.1f}" y="{y + 144 * k:.1f}" width="3.5" height="{66 * k:.1f}" rx="1.5" fill="{side}"/>')
    island = f'<rect x="{w / 2 - 36 * k:.1f}" y="{11 * k:.1f}" width="{72 * k:.1f}" height="{21 * k:.1f}" rx="{10.5 * k:.1f}" fill="#000"/>'
    return buttons + shell(uid, x, y, w, h, r, b, light, inner + island)


# --- buttons -------------------------------------------------------------------------------------------------
BUTTONS = {
    "download": ("download", "Download IPA", "Télécharger l’IPA", False),
    "mac": ("laptop", "Download for Mac", "Télécharger pour Mac", False),
    "features": ("grid", "Features", "Fonctions", False),
    "source": ("code", "Build from source", "Compiler", False),
}


def button(icon_name, label, accent):
    tw = width(label, 14.5, True)
    w, h = round(tw + 60), 40
    bg, fg, edge, ic = (ACCENT, "#fff", ACCENT, "#fff") if accent else (BG, "#F2F2F2", "#333", ACCENT)
    body = (f'<rect x=".5" y=".5" width="{w - 1}" height="{h - 1}" rx="{h / 2 - .5}" fill="{bg}" stroke="{edge}"/>'
            + icon(icon_name, 27, 20, 17, ic, sw=2.2)
            + text(44, 25, label, 14.5, fg, 600, extra=f' textLength="{tw:.0f}" lengthAdjust="spacing"'))
    return svg(w, h, body, label)


def kofi(fr):
    """The tip button: a coral pill lit from above, the cup in a glass disc with its steam
    rising, two lines of type and a chevron — an App Store button more than a badge."""
    top, sub = (("Offrir un café", "Soutenir Aura sur Ko-fi") if fr else ("Buy me a coffee", "Support Aura on Ko-fi"))
    tw = max(width(top, 18, True), width(sub, 13))
    h = 68
    w = round(16 + 44 + 14 + tw + 22 + 12 + 18)
    cx, cy = 16 + 22, h / 2
    steam = "".join(
        f'<path d="M{dx} -9Q{dx + 2.4} -12 {dx} -15Q{dx - 2.4} -18 {dx} -21" stroke-width="2" opacity="0">'
        f'<animate attributeName="opacity" values="0;.95;0" dur="2.6s" begin="{d}s" repeatCount="indefinite"/>'
        f'<animateTransform attributeName="transform" type="translate" values="0 3;0 -3" dur="2.6s" begin="{d}s" '
        f'repeatCount="indefinite"/></path>' for dx, d in ((-5, 0), (1, 1.3)))
    cup = (f'<g transform="translate({cx} {cy + 3})" fill="none" stroke="#fff" stroke-width="2.4" '
           f'stroke-linecap="round" stroke-linejoin="round">{steam}'
           f'<path d="M-10 -6H6V3A7 7 0 0 1 -1 10H-3A7 7 0 0 1 -10 3Z" fill="#fff"/>'
           f'<path d="M6 -3H8.5A3.5 3.5 0 0 1 8.5 4H6"/></g>')
    defs = ('<linearGradient id="kfg" x1="0" y1="0" x2="0" y2="1"><stop offset="0" stop-color="#FF6F61"/>'
            f'<stop offset="1" stop-color="#D93F3A"/></linearGradient>'
            '<linearGradient id="kfh" x1="0" y1="0" x2="0" y2="1"><stop offset="0" stop-color="#fff" '
            'stop-opacity=".35"/><stop offset=".5" stop-color="#fff" stop-opacity="0"/></linearGradient>')
    tx = 16 + 44 + 14
    chev = (f'<path d="M{w - 30} {h / 2 - 6}l6 6-6 6" fill="none" stroke="#fff" stroke-width="2.4" '
            f'stroke-linecap="round" stroke-linejoin="round" opacity=".85"/>')
    body = (f'<rect width="{w}" height="{h}" rx="{h / 2}" fill="url(#kfg)"/>'
            f'<rect x="1" y="1" width="{w - 2}" height="{h - 2}" rx="{h / 2 - 1}" fill="url(#kfh)"/>'
            f'<rect x=".5" y=".5" width="{w - 1}" height="{h - 1}" rx="{h / 2 - .5}" fill="none" stroke="#fff" '
            f'stroke-opacity=".22"/>'
            f'<circle cx="{cx}" cy="{cy}" r="22" fill="#fff" fill-opacity=".2"/>' + cup
            + text(tx, 31, top, 18, weight=700) + text(tx, 50, sub, 13, weight=500, op=0.88) + chev)
    return svg(w, h, body, f"{top} on Ko-fi", defs)


def main():
    files = {"btn-tip.svg": kofi(False), "btn-tip-fr.svg": kofi(True)}
    for key, (ic, en, fr, accent) in BUTTONS.items():
        files[f"btn-{key}.svg"] = button(ic, en, accent)
        files[f"btn-{key}-fr.svg"] = button(ic, fr, accent)
    for name, body in files.items():
        (OUT / name).write_text(body)
        print(f"{name:26} {len(body.encode()) / 1024:7.1f} KB")


if __name__ == "__main__":
    main()
