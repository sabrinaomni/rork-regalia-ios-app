"""Renders Regalia's App Store Asset Library creatives from the app captures.

Outputs (screenshots/asset-library/):
  screenshots/01..05-*.png   1284 x 2778  value-prop screenshots (framed phone)
  header/product-page-header.png   3840 x 1646  (21:9, key art in the 1646 x 661 safe area)
  search/search-results.png        3840 x 2560  (3:2, key art in the 2168 x 1030 safe area)
  *-safe-area-check.png            the same art with Apple's safe area outlined (do not upload)

Specs: developer.apple.com/help/app-store-connect/reference/app-information/
creative-assets-specifications (checked 25 Nov 2026).

Run:  python3 screenshots/render_asset_library.py
"""
from __future__ import annotations

import math
import random
from pathlib import Path

from PIL import Image, ImageChops, ImageDraw, ImageFilter, ImageFont

ROOT = Path(__file__).resolve().parent
CAPTURES = ROOT / "captures" / "iphone"
FONTS = ROOT / "fonts"
ICON = ROOT.parent / "ios-regalia" / "Regalia" / "Assets.xcassets" / "AppIcon.appiconset" / "icon.png"
OUT = ROOT / "asset-library"

# Brand palette (from screenshots/deck.json and the app theme).
NAVY_TOP = (14, 24, 56)
NAVY_MID = (9, 15, 38)
NAVY_DEEP = (4, 7, 15)
GOLD = (212, 162, 76)
GOLD_LIGHT = (239, 212, 150)
CREAM = (243, 230, 200)
MUTED = (178, 170, 152)

SLIDES = [
    ("01-title-screen", "01_title_screen.png", "Stand before\nyou scroll",
     "A prayer stands between you and the feed."),
    ("02-today-home", "02_today_home.png", "Give God your\nfirst hour",
     "Scripture chosen for how you woke up."),
    ("03-armour-session", "03_armour_session.png", "Armour of God\nin eight minutes",
     "Seven pieces from Ephesians 6, one at a time."),
    ("04-the-guard", "04_the_guard.png", "The feed waits\nuntil you've stood",
     "Your chosen apps stay shut through Screen Time."),
    ("05-lock-gate", "05_lock_gate.png", "Stand for them,\nthen scroll",
     "Finish the armour and your apps open for the day."),
]


# ---------- type ----------

def font(size: int, weight: str = "SemiBold", italic: bool = False) -> ImageFont.FreeTypeFont:
    path = FONTS / ("CormorantGaramond-Italic.ttf" if italic else "CormorantGaramond.ttf")
    f = ImageFont.truetype(str(path), size)
    f.set_variation_by_name(f"{weight} Italic" if italic else weight)
    return f


def tracked(draw: ImageDraw.ImageDraw, xy, text, f, fill, tracking: float, anchor_center=True):
    widths = [draw.textlength(ch, font=f) for ch in text]
    total = sum(widths) + tracking * (len(text) - 1)
    x, y = xy
    if anchor_center:
        x -= total / 2
    for ch, w in zip(text, widths):
        draw.text((x, y), ch, font=f, fill=fill)
        x += w + tracking
    return total


def centered_lines(draw, cx, top, text, f, fill, leading: float) -> float:
    y = top
    for line in text.split("\n"):
        w = draw.textlength(line, font=f)
        draw.text((cx - w / 2, y), line, font=f, fill=fill)
        y += f.size * leading
    return y


def left_lines(draw, x, top, text, f, fill, leading: float) -> float:
    y = top
    for line in text.split("\n"):
        draw.text((x, y), line, font=f, fill=fill)
        y += f.size * leading
    return y


# ---------- atmosphere ----------

def backdrop(w: int, h: int, glows: list[tuple[float, float, float, float]], seed: int = 7) -> Image.Image:
    """Navy vertical gradient + soft gold blooms + fine grain. glows: (cx, cy, radius, strength) in 0..1 of w/h."""
    small_w, small_h = max(64, w // 8), max(64, h // 8)
    base = Image.new("RGB", (small_w, small_h))
    px = base.load()
    for y in range(small_h):
        t = y / (small_h - 1)
        if t < 0.5:
            k = t / 0.5
            c = tuple(round(a + (b - a) * k) for a, b in zip(NAVY_TOP, NAVY_MID))
        else:
            k = (t - 0.5) / 0.5
            c = tuple(round(a + (b - a) * k) for a, b in zip(NAVY_MID, NAVY_DEEP))
        for x in range(small_w):
            px[x, y] = c
    glow = Image.new("RGB", (small_w, small_h), (0, 0, 0))
    gp = glow.load()
    diag = math.hypot(small_w, small_h)
    for gx, gy, gr, gs in glows:
        cx, cy, r = gx * small_w, gy * small_h, gr * diag
        for y in range(small_h):
            for x in range(small_w):
                d = math.hypot(x - cx, y - cy) / r
                if d < 1:
                    a = (1 - d) ** 2.2 * gs
                    pr, pg, pb = gp[x, y]
                    gp[x, y] = (min(255, pr + round(GOLD[0] * a)),
                                min(255, pg + round(GOLD[1] * a * 0.82)),
                                min(255, pb + round(GOLD[2] * a * 0.55)))
    img = ImageChops.add(base, glow).resize((w, h), Image.BICUBIC).filter(ImageFilter.GaussianBlur(max(2, w // 900)))
    rng = random.Random(seed)
    noise = Image.effect_noise((max(32, w // 2), max(32, h // 2)), 18).resize((w, h), Image.BICUBIC)
    noise_rgb = Image.merge("RGB", (noise, noise, noise))
    img = Image.blend(img, ImageChops.overlay(img, noise_rgb), 0.18)
    _ = rng
    return img


def rays(img: Image.Image, origin: tuple[float, float], count: int, spread: float, length: float, alpha: int) -> None:
    w, h = img.size
    layer = Image.new("L", (w, h), 0)
    d = ImageDraw.Draw(layer)
    ox, oy = origin[0] * w, origin[1] * h
    for i in range(count):
        ang = math.pi / 2 + (i - (count - 1) / 2) * spread
        half = spread * 0.18
        p1 = (ox + math.cos(ang - half) * length * h, oy + math.sin(ang - half) * length * h)
        p2 = (ox + math.cos(ang + half) * length * h, oy + math.sin(ang + half) * length * h)
        d.polygon([(ox, oy), p1, p2], fill=alpha)
    layer = layer.filter(ImageFilter.GaussianBlur(w / 60))
    gold = Image.new("RGB", (w, h), GOLD_LIGHT)
    img.paste(Image.composite(gold, img, layer), (0, 0))


def gold_rule(draw: ImageDraw.ImageDraw, cx: float, y: float, half: float, scale: float = 1.0) -> None:
    draw.line([(cx - half, y), (cx - 18 * scale, y)], fill=GOLD, width=max(2, round(2 * scale)))
    draw.line([(cx + 18 * scale, y), (cx + half, y)], fill=GOLD, width=max(2, round(2 * scale)))
    r = 7 * scale
    draw.polygon([(cx, y - r), (cx + r, y), (cx, y + r), (cx - r, y)], fill=GOLD)


# ---------- device ----------

def rounded_mask(size, radius) -> Image.Image:
    m = Image.new("L", size, 0)
    ImageDraw.Draw(m).rounded_rectangle([0, 0, size[0] - 1, size[1] - 1], radius=radius, fill=255)
    return m


def phone(capture: Path, screen_w: int) -> Image.Image:
    """A dark titanium iPhone with a gold hairline, the capture as its screen. Returns RGBA."""
    shot = Image.open(capture).convert("RGB")
    screen_h = round(screen_w * shot.height / shot.width)
    screen = shot.resize((screen_w, screen_h), Image.LANCZOS)
    screen = screen.filter(ImageFilter.UnsharpMask(radius=2, percent=70, threshold=2))
    bezel = round(screen_w * 0.034)
    body_w, body_h = screen_w + bezel * 2, screen_h + bezel * 2
    body_r = round(body_w * 0.165)
    screen_r = body_r - bezel

    pad = round(body_w * 0.16)
    canvas = Image.new("RGBA", (body_w + pad * 2, body_h + pad * 2), (0, 0, 0, 0))

    # shadow + faint gold halo
    sh = Image.new("L", canvas.size, 0)
    ImageDraw.Draw(sh).rounded_rectangle([pad, pad + bezel * 2, pad + body_w, pad + body_h + bezel * 2], radius=body_r, fill=200)
    sh = sh.filter(ImageFilter.GaussianBlur(pad * 0.45))
    canvas.paste(Image.new("RGBA", canvas.size, (0, 0, 0, 255)), (0, 0), sh)
    halo = Image.new("L", canvas.size, 0)
    ImageDraw.Draw(halo).rounded_rectangle([pad, pad, pad + body_w, pad + body_h], radius=body_r, fill=70)
    halo = halo.filter(ImageFilter.GaussianBlur(pad * 0.3))
    canvas.paste(Image.new("RGBA", canvas.size, (*GOLD, 255)), (0, 0), halo)

    d = ImageDraw.Draw(canvas)
    d.rounded_rectangle([pad, pad, pad + body_w - 1, pad + body_h - 1], radius=body_r, fill=(18, 20, 28, 255))
    inner = max(2, bezel // 4)
    d.rounded_rectangle([pad + inner, pad + inner, pad + body_w - 1 - inner, pad + body_h - 1 - inner],
                        radius=body_r - inner, fill=(5, 6, 10, 255))
    canvas.paste(screen, (pad + bezel, pad + bezel), rounded_mask(screen.size, screen_r))
    # dynamic island
    iw, ih = round(screen_w * 0.30), round(screen_w * 0.085)
    ix = pad + bezel + (screen_w - iw) // 2
    iy = pad + bezel + round(screen_w * 0.028)
    d.rounded_rectangle([ix, iy, ix + iw, iy + ih], radius=ih // 2, fill=(0, 0, 0, 255))
    # gold hairline edge
    d.rounded_rectangle([pad, pad, pad + body_w - 1, pad + body_h - 1], radius=body_r,
                        outline=(*GOLD, 210), width=max(2, round(screen_w * 0.004)))
    # side buttons
    bw = max(3, round(screen_w * 0.008))
    for top, length in ((0.20, 0.07), (0.30, 0.11), (0.43, 0.11)):
        d.rounded_rectangle([pad - bw, pad + body_h * top, pad, pad + body_h * (top + length)], radius=bw, fill=(28, 30, 40, 255))
    d.rounded_rectangle([pad + body_w, pad + body_h * 0.30, pad + body_w + bw, pad + body_h * 0.45], radius=bw, fill=(28, 30, 40, 255))
    return canvas


def place(canvas: Image.Image, art: Image.Image, center: tuple[float, float], angle: float = 0) -> None:
    if angle:
        art = art.rotate(angle, resample=Image.BICUBIC, expand=True)
    x = round(center[0] - art.width / 2)
    y = round(center[1] - art.height / 2)
    canvas.paste(art, (x, y), art)


def icon(size: int) -> Image.Image:
    img = Image.open(ICON).convert("RGB").resize((size, size), Image.LANCZOS)
    out = Image.new("RGBA", (size, size), (0, 0, 0, 0))
    out.paste(img, (0, 0), rounded_mask((size, size), round(size * 0.2237)))
    return out


def pill(draw, cx, cy, text, f, tracking, pad_x, h, scale=1.0):
    widths = sum(draw.textlength(ch, font=f) for ch in text) + tracking * (len(text) - 1)
    w = widths + pad_x * 2
    draw.rounded_rectangle([cx - w / 2, cy - h / 2, cx + w / 2, cy + h / 2], radius=h / 2,
                           fill=(16, 20, 38), outline=GOLD, width=max(2, round(2 * scale)))
    asc, desc = f.getmetrics()
    tracked(draw, (cx, cy - (asc + desc) / 2 + 2 * scale), text, f, GOLD, tracking)


# ---------- screenshots (1284 x 2778) ----------

def render_screenshot(slug: str, capture: str, headline: str, sub: str, index: int) -> Path:
    W, H = 1284, 2778
    img = backdrop(W, H, [(0.5, 0.62, 0.55, 0.42), (0.5, 0.02, 0.35, 0.10)], seed=index)
    rays(img, (0.5, -0.05), 5, 0.16, 0.75, 34)
    d = ImageDraw.Draw(img)

    tracked(d, (W / 2, 150), "REGALIA", font(40, "SemiBold"), GOLD, 14)
    y = centered_lines(d, W / 2, 222, headline, font(124, "SemiBold"), CREAM, 1.02)
    gold_rule(d, W / 2, y + 34, 120)
    d.text((W / 2 - d.textlength(sub, font=font(50, "Medium", True)) / 2, y + 66), sub,
           font=font(50, "Medium", True), fill=MUTED)

    device = phone(CAPTURES / capture, 800)
    top = 790
    place(img, device, (W / 2, top + device.height / 2 - device.height * 0.115))

    # subscription tag sits on the backdrop under the device (2.3.2 consistency)
    pill(ImageDraw.Draw(img), W / 2, H - 70, "REQUIRES SUBSCRIPTION", font(30, "Bold"), 6, 34, 58)

    out = OUT / "screenshots" / f"{slug}.png"
    out.parent.mkdir(parents=True, exist_ok=True)
    img.save(out, "PNG", optimize=True)
    return out


# ---------- product page header (3840 x 1646) ----------

HEADER_SAFE = (1097, 493, 1097 + 1646, 493 + 661)
SEARCH_SAFE = (836, 765, 836 + 2168, 765 + 1030)


def render_header() -> tuple[Path, Path]:
    W, H = 3840, 1646
    img = backdrop(W, H, [(0.5, 0.55, 0.32, 0.50), (0.12, 0.9, 0.25, 0.22), (0.88, 0.9, 0.25, 0.22)], seed=21)
    rays(img, (0.5, -0.25), 7, 0.13, 1.4, 30)

    # auxiliary area: fanned devices either side, bleeding off the bottom
    caps = [s[1] for s in SLIDES]
    # The Guard capture is kept off the header: it still shows tester-facing preview copy.
    left = [(caps[1], 440, 1180, 9), (caps[2], 800, 1050, 4)]
    right = [(caps[0], 3040, 1050, -4), (caps[4], 3400, 1180, -9)]
    for cap, cx, cy, ang in left + right:
        dev = phone(CAPTURES / cap, 470)
        place(img, dev, (cx, cy), ang)

    # soften behind the type so it reads cleanly
    veil = Image.new("L", (W, H), 0)
    ImageDraw.Draw(veil).ellipse([1000, 300, 2840, 1350], fill=150)
    veil = veil.filter(ImageFilter.GaussianBlur(160))
    img.paste(Image.new("RGB", (W, H), NAVY_MID), (0, 0), veil)

    d = ImageDraw.Draw(img)
    sx0, sy0, sx1, sy1 = HEADER_SAFE
    cx = (sx0 + sx1) / 2
    ic = icon(190)
    img.paste(ic, (round(cx - 95), sy0 + 8), ic)
    tracked(d, (cx, sy0 + 230), "REGALIA", font(54, "SemiBold"), GOLD, 20)
    y = centered_lines(d, cx, sy0 + 300, "Stand before you scroll", font(150, "SemiBold"), CREAM, 1.0)
    gold_rule(d, cx, y + 40, 210, 1.6)
    sub = "Put on the armour of God before the feed."
    f = font(64, "Medium", True)
    d.text((cx - d.textlength(sub, font=f) / 2, y + 78), sub, font=f, fill=MUTED)

    out = OUT / "header" / "product-page-header.png"
    out.parent.mkdir(parents=True, exist_ok=True)
    img.save(out, "PNG", optimize=True)
    return out, safe_check(img, HEADER_SAFE, out.with_name("product-page-header-safe-area-check.png"))


# ---------- search results (3840 x 2560) ----------

def render_search() -> tuple[Path, Path]:
    W, H = 3840, 2560
    img = backdrop(W, H, [(0.66, 0.55, 0.36, 0.48), (0.15, 0.2, 0.25, 0.12)], seed=33)
    rays(img, (0.66, -0.2), 6, 0.14, 1.2, 28)

    sx0, sy0, sx1, sy1 = SEARCH_SAFE
    # Hero device body fits fully inside the safe area; flankers sit either side without touching it.
    # Body height = screen_h + 2 * bezel = screen_w * (874/402 + 0.068), kept just under the safe height.
    screen_w = int((sy1 - sy0 - 40) / (874 / 402 + 0.068))
    hero_cx = 2700
    place(img, phone(CAPTURES / SLIDES[1][1], 400), (2170, 1330), 8)   # Today home
    place(img, phone(CAPTURES / SLIDES[4][1], 400), (3250, 1330), -8)  # Lock gate
    place(img, phone(CAPTURES / SLIDES[2][1], screen_w), (hero_cx, (sy0 + sy1) / 2))  # Armour session

    d = ImageDraw.Draw(img)
    x = sx0 + 10
    ic = icon(170)
    img.paste(ic, (x, sy0 + 40), ic)
    tracked(d, (x + 200, sy0 + 102), "REGALIA", font(56, "SemiBold"), GOLD, 20, anchor_center=False)
    y = left_lines(d, x, sy0 + 260, "Stand before\nyou scroll", font(168, "SemiBold"), CREAM, 1.0)
    d.line([(x, y + 40), (x + 300, y + 40)], fill=GOLD, width=4)
    f = font(66, "Medium", True)
    left_lines(d, x, y + 80, "Eight minutes in the armour of God,\nthen your apps open for the day.", f, MUTED, 1.18)

    out = OUT / "search" / "search-results.png"
    out.parent.mkdir(parents=True, exist_ok=True)
    img.save(out, "PNG", optimize=True)
    return out, safe_check(img, SEARCH_SAFE, out.with_name("search-results-safe-area-check.png"))


def safe_check(img: Image.Image, box, path: Path) -> Path:
    chk = img.copy()
    d = ImageDraw.Draw(chk)
    d.rectangle(box, outline=(255, 64, 64), width=8)
    chk.thumbnail((1600, 1600))
    chk.save(path, "PNG", optimize=True)
    return path


def main() -> None:
    OUT.mkdir(exist_ok=True)
    for i, (slug, cap, head, sub) in enumerate(SLIDES):
        p = render_screenshot(slug, cap, head, sub, i)
        print(p.relative_to(ROOT), Image.open(p).size)
    for p in (*render_header(), *render_search()):
        print(p.relative_to(ROOT), Image.open(p).size)


if __name__ == "__main__":
    main()
