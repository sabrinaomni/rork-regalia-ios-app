"""Renders Regalia's App Store Asset Library creatives from the app captures.

Outputs (screenshots/asset-library/):
  screenshots/01..05-*.png         1284 x 2778  ASO value-prop screenshots (opaque RGB PNG)
  header/product-page-header.png   3840 x 1646  (21:9, key art in the 1646 x 661 safe area, opaque RGB PNG)
  search/search-results.png        3840 x 2560  (3:2, key art in the 2168 x 1030 safe area, opaque RGB PNG)
  *-safe-area-check.png            the same art with Apple's safe area outlined (do not upload)
  retention/retention-message.png  3840 x 2160  retention message image (opaque RGB PNG)

Specs: developer.apple.com/help/app-store-connect/reference/app-information/
creative-assets-specifications (checked 25 Nov 2026).

Run:  python3 screenshots/render_asset_library.py            (screenshots, header, search)
      python3 screenshots/render_asset_library.py retention  (only the retention image)
      python3 screenshots/render_asset_library.py all        (everything including retention)
"""
from __future__ import annotations

import math
import random
import sys
from pathlib import Path

from PIL import Image, ImageChops, ImageDraw, ImageFilter, ImageFont

ROOT = Path(__file__).resolve().parent
CAPTURES = ROOT / "captures" / "iphone"
FONTS = ROOT / "fonts"
ICON = next((ROOT.parent / "ios-regalia").glob("*/Assets.xcassets/AppIcon.appiconset/icon.png"))
OUT = ROOT / "asset-library"

# High-contrast, vibrant Regalia palette (Strava-inspired energy on Regalia navy & gold).
NAVY_TOP = (12, 22, 58)
NAVY_MID = (7, 13, 36)
NAVY_DEEP = (3, 6, 16)
GOLD = (245, 184, 46)
GOLD_VIVID = (255, 200, 54)
GOLD_LIGHT = (255, 224, 128)
PURE_WHITE = (255, 255, 255)
SUB_BRIGHT = (224, 232, 248)
CREAM = (243, 230, 200)
MUTED = (178, 170, 152)

# ASO-aligned slides reusing the 5 existing captures (no "Requires subscription" badge).
SLIDES = [
    ("01-title-screen", "01_title_screen.png",
     "LOCK APPS.", "START WITH GOD.",
     "Your daily dopamine detox and morning routine."),
    ("02-today-home", "02_today_home.png",
     "OWN YOUR", "MORNING ROUTINE",
     "A daily Bible verse matched to how you wake up."),
    ("03-armour-session", "03_armour_session.png",
     "DEEP FOCUS", "IN 8 MINUTES",
     "Walk the Armour of God from Ephesians 6."),
    ("04-the-guard", "04_the_guard.png",
     "BLOCK THE FEED.", "KEEP YOUR FOCUS.",
     "Screen Time locks distracting apps automatically."),
    ("05-lock-gate", "05_lock_gate.png",
     "STAND FIRST.", "UNLOCK YOUR DAY.",
     "Finish prayer and your apps open for the day."),
]


# ---------- typography ----------

def sans(size: int, weight: int = 900) -> ImageFont.FreeTypeFont:
    f = ImageFont.truetype(str(FONTS / "Montserrat.ttf"), size)
    f.set_variation_by_axes([weight])
    return f


def serif(size: int, weight: str = "SemiBold", italic: bool = False) -> ImageFont.FreeTypeFont:
    path = FONTS / ("CormorantGaramond-Italic.ttf" if italic else "CormorantGaramond.ttf")
    f = ImageFont.truetype(str(path), size)
    f.set_variation_by_name(f"{weight} Italic" if italic else weight)
    return f


def tracked(draw: ImageDraw.ImageDraw, xy, text, f, fill, tracking: float, anchor_center=True):
    widths = [draw.textlength(ch, font=f) for ch in text]
    total = sum(widths) + tracking * max(0, len(text) - 1)
    x, y = xy
    if anchor_center:
        x -= total / 2
    for ch, w in zip(text, widths):
        draw.text((x, y), ch, font=f, fill=fill)
        x += w + tracking
    return total


def fit_sans(text: str, max_width: float, max_size: int, weight: int = 900, min_size: int = 44) -> ImageFont.FreeTypeFont:
    probe = ImageDraw.Draw(Image.new("RGB", (10, 10)))
    for sz in range(max_size, min_size - 1, -2):
        f = sans(sz, weight)
        if probe.textlength(text, font=f) <= max_width:
            return f
    return sans(min_size, weight)


def draw_glow_text(img: Image.Image, xy: tuple[float, float], text: str, f: ImageFont.FreeTypeFont,
                   fill: tuple[int, int, int], glow_color: tuple[int, int, int],
                   glow_radius: float = 18, glow_strength: float = 0.45, anchor_center: bool = True) -> float:
    """Draws bold text with a subtle vibrant halo behind it for Strava-style pop."""
    w, h = img.size
    probe = ImageDraw.Draw(img)
    tw = probe.textlength(text, font=f)
    x = xy[0] - tw / 2 if anchor_center else xy[0]
    y = xy[1]

    # Localized glow patch so 4K renders stay fast.
    bbox = probe.textbbox((x, y), text, font=f)
    pad = int(glow_radius * 3)
    x0 = max(0, int(bbox[0]) - pad)
    y0 = max(0, int(bbox[1]) - pad)
    x1 = min(w, int(bbox[2]) + pad)
    y1 = min(h, int(bbox[3]) + pad)
    pw, ph = x1 - x0, y1 - y0
    if pw > 0 and ph > 0:
        mask = Image.new("L", (pw, ph), 0)
        ImageDraw.Draw(mask).text((x - x0, y - y0), text, font=f, fill=int(255 * glow_strength))
        mask = mask.filter(ImageFilter.GaussianBlur(glow_radius))
        patch = img.crop((x0, y0, x1, y1))
        tinted = Image.new("RGB", (pw, ph), glow_color)
        img.paste(Image.composite(tinted, patch, mask), (x0, y0))

    d = ImageDraw.Draw(img)
    d.text((x, y), text, font=f, fill=fill)
    return bbox[3]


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
    """Deep midnight navy gradient + vibrant gold blooms + subtle texture."""
    small_w, small_h = max(64, w // 8), max(64, h // 8)
    base = Image.new("RGB", (small_w, small_h))
    px = base.load()
    for y in range(small_h):
        t = y / (small_h - 1)
        if t < 0.48:
            k = t / 0.48
            c = tuple(round(a + (b - a) * k) for a, b in zip(NAVY_TOP, NAVY_MID))
        else:
            k = (t - 0.48) / 0.52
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
                    a = (1 - d) ** 2.1 * gs
                    pr, pg, pb = gp[x, y]
                    gp[x, y] = (min(255, pr + round(GOLD_VIVID[0] * a)),
                                min(255, pg + round(GOLD_VIVID[1] * a * 0.80)),
                                min(255, pb + round(GOLD_VIVID[2] * a * 0.35)))
    img = ImageChops.add(base, glow).resize((w, h), Image.BICUBIC).filter(ImageFilter.GaussianBlur(max(2, w // 900)))
    rng = random.Random(seed)
    noise = Image.effect_noise((max(32, w // 2), max(32, h // 2)), 16).resize((w, h), Image.BICUBIC)
    noise_rgb = Image.merge("RGB", (noise, noise, noise))
    img = Image.blend(img, ImageChops.overlay(img, noise_rgb), 0.14)
    _ = rng
    return img


def rays(img: Image.Image, origin: tuple[float, float], count: int, spread: float, length: float, alpha: int) -> None:
    w, h = img.size
    layer = Image.new("L", (w, h), 0)
    d = ImageDraw.Draw(layer)
    ox, oy = origin[0] * w, origin[1] * h
    for i in range(count):
        ang = math.pi / 2 + (i - (count - 1) / 2) * spread
        half = spread * 0.20
        p1 = (ox + math.cos(ang - half) * length * h, oy + math.sin(ang - half) * length * h)
        p2 = (ox + math.cos(ang + half) * length * h, oy + math.sin(ang + half) * length * h)
        d.polygon([(ox, oy), p1, p2], fill=alpha)
    layer = layer.filter(ImageFilter.GaussianBlur(w / 55))
    gold = Image.new("RGB", (w, h), GOLD_LIGHT)
    img.paste(Image.composite(gold, img, layer), (0, 0))


def accent_bar(draw: ImageDraw.ImageDraw, cx: float, y: float, half: float, height: int = 8) -> None:
    draw.rounded_rectangle([cx - half, y - height / 2, cx + half, y + height / 2],
                           radius=height // 2, fill=GOLD_VIVID)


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
    """A dark titanium iPhone with a vibrant gold hairline, the capture as its screen. Returns RGBA."""
    shot = Image.open(capture).convert("RGB")
    screen_h = round(screen_w * shot.height / shot.width)
    screen = shot.resize((screen_w, screen_h), Image.LANCZOS)
    screen = screen.filter(ImageFilter.UnsharpMask(radius=2, percent=75, threshold=2))
    bezel = round(screen_w * 0.034)
    body_w, body_h = screen_w + bezel * 2, screen_h + bezel * 2
    body_r = round(body_w * 0.165)
    screen_r = body_r - bezel

    pad = round(body_w * 0.16)
    canvas = Image.new("RGBA", (body_w + pad * 2, body_h + pad * 2), (0, 0, 0, 0))

    # drop shadow + vibrant gold rim glow
    sh = Image.new("L", canvas.size, 0)
    ImageDraw.Draw(sh).rounded_rectangle([pad, pad + bezel * 2, pad + body_w, pad + body_h + bezel * 2], radius=body_r, fill=215)
    sh = sh.filter(ImageFilter.GaussianBlur(pad * 0.45))
    canvas.paste(Image.new("RGBA", canvas.size, (0, 0, 0, 255)), (0, 0), sh)
    halo = Image.new("L", canvas.size, 0)
    ImageDraw.Draw(halo).rounded_rectangle([pad, pad, pad + body_w, pad + body_h], radius=body_r, fill=95)
    halo = halo.filter(ImageFilter.GaussianBlur(pad * 0.30))
    canvas.paste(Image.new("RGBA", canvas.size, (*GOLD_VIVID, 255)), (0, 0), halo)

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
    # crisp gold hairline edge
    d.rounded_rectangle([pad, pad, pad + body_w - 1, pad + body_h - 1], radius=body_r,
                        outline=(*GOLD_VIVID, 235), width=max(2, round(screen_w * 0.0045)))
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


# ---------- screenshots (1284 x 2778, opaque RGB PNG) ----------

def render_screenshot(slug: str, capture: str, line1: str, line2: str, sub: str, index: int) -> Path:
    W, H = 1284, 2778
    img = backdrop(W, H, [(0.5, 0.62, 0.58, 0.50), (0.5, 0.12, 0.42, 0.16)], seed=index + 10)
    rays(img, (0.5, -0.04), 5, 0.17, 0.78, 42)
    d = ImageDraw.Draw(img)

    # Eyebrow badge
    tracked(d, (W / 2, 138), "REGALIA", sans(34, 800), GOLD_VIVID, 14)

    # Two-tone bold Strava-style headline
    max_text_w = W - 120
    f1 = fit_sans(line1, max_text_w, 108, weight=900)
    f2 = fit_sans(line2, max_text_w, 108, weight=900)
    # Keep both lines visually matched in size for tight athletic lockup
    shared_sz = min(f1.size, f2.size)
    hf = sans(shared_sz, 900)

    y1 = 212
    draw_glow_text(img, (W / 2, y1), line1, hf, PURE_WHITE, (180, 210, 255), glow_radius=14, glow_strength=0.22)
    y2 = y1 + int(shared_sz * 1.12)
    bottom = draw_glow_text(img, (W / 2, y2), line2, hf, GOLD_VIVID, GOLD_VIVID, glow_radius=22, glow_strength=0.45)

    d = ImageDraw.Draw(img)
    accent_bar(d, W / 2, bottom + 40, 74, height=8)

    sf = fit_sans(sub, W - 150, 40, weight=600, min_size=30)
    d.text((W / 2 - d.textlength(sub, font=sf) / 2, bottom + 74), sub, font=sf, fill=SUB_BRIGHT)

    # Generous, clean phone framing (no subscription pill at the bottom)
    device = phone(CAPTURES / capture, 845)
    top = 735
    place(img, device, (W / 2, top + device.height / 2 - device.height * 0.11))

    out = OUT / "screenshots" / f"{slug}.png"
    out.parent.mkdir(parents=True, exist_ok=True)
    img.convert("RGB").save(out, "PNG", optimize=True)
    return out


# ---------- product page header (3840 x 1646, opaque RGB PNG) ----------

HEADER_SAFE = (1097, 493, 1097 + 1646, 493 + 661)
SEARCH_SAFE = (836, 765, 836 + 2168, 765 + 1030)


def render_header() -> tuple[Path, Path]:
    W, H = 3840, 1646
    img = backdrop(W, H, [(0.5, 0.52, 0.36, 0.56), (0.12, 0.88, 0.28, 0.28), (0.88, 0.88, 0.28, 0.28)], seed=21)
    rays(img, (0.5, -0.22), 7, 0.14, 1.45, 38)

    # Outer bleed: symmetrically fanned devices (kept cleanly outside the safe area)
    caps = [s[1] for s in SLIDES]
    left = [(caps[1], 420, 1180, 9), (caps[2], 780, 1060, 4)]
    right = [(caps[0], 3060, 1060, -4), (caps[4], 3420, 1180, -9)]
    for cap, cx, cy, ang in left + right:
        dev = phone(CAPTURES / cap, 470)
        place(img, dev, (cx, cy), ang)

    # Dark vignette veil behind safe-area typography for razor-sharp contrast
    veil = Image.new("L", (W, H), 0)
    ImageDraw.Draw(veil).ellipse([980, 260, 2860, 1400], fill=165)
    veil = veil.filter(ImageFilter.GaussianBlur(150))
    img.paste(Image.new("RGB", (W, H), NAVY_MID), (0, 0), veil)

    sx0, sy0, sx1, sy1 = HEADER_SAFE
    cx = (sx0 + sx1) / 2
    safe_w = (sx1 - sx0) - 96

    # Top lockup: App icon + REGALIA inside top of safe area
    ic = icon(148)
    d = ImageDraw.Draw(img)
    brand_f = sans(48, 800)
    brand_w = tracked(ImageDraw.Draw(Image.new("RGB", (10, 10))), (0, 0), "REGALIA", brand_f, GOLD_VIVID, 18, anchor_center=False)
    lockup_w = ic.width + 32 + brand_w
    lx = round(cx - lockup_w / 2)
    ly = sy0 + 22
    img.paste(ic, (lx, ly), ic)
    d = ImageDraw.Draw(img)
    tracked(d, (lx + ic.width + 32, ly + 46), "REGALIA", brand_f, GOLD_VIVID, 18, anchor_center=False)

    # Two-tone bold Strava-style headline strictly inside safe area
    l1, l2 = "DOPAMINE DETOX.", "MORNING FOCUS."
    hf = sans(min(fit_sans(l1, safe_w, 128, 900).size, fit_sans(l2, safe_w, 128, 900).size), 900)
    y1 = sy0 + 210
    draw_glow_text(img, (cx, y1), l1, hf, PURE_WHITE, (180, 210, 255), glow_radius=16, glow_strength=0.22)
    y2 = y1 + int(hf.size * 1.12)
    bottom = draw_glow_text(img, (cx, y2), l2, hf, GOLD_VIVID, GOLD_VIVID, glow_radius=24, glow_strength=0.45)

    d = ImageDraw.Draw(img)
    accent_bar(d, cx, bottom + 34, 96, height=10)
    sub = "Lock distracting apps until you stand in prayer."
    sf = fit_sans(sub, safe_w, 48, weight=600, min_size=34)
    d.text((cx - d.textlength(sub, font=sf) / 2, bottom + 64), sub, font=sf, fill=SUB_BRIGHT)

    out = OUT / "header" / "product-page-header.png"
    out.parent.mkdir(parents=True, exist_ok=True)
    img.convert("RGB").save(out, "PNG", optimize=True)
    return out, safe_check(img, HEADER_SAFE, out.with_name("product-page-header-safe-area-check.png"))


# ---------- search results (3840 x 2560, opaque RGB PNG) ----------

def render_search() -> tuple[Path, Path]:
    W, H = 3840, 2560
    img = backdrop(W, H, [(0.68, 0.52, 0.38, 0.54), (0.20, 0.35, 0.30, 0.18)], seed=33)
    rays(img, (0.68, -0.18), 6, 0.15, 1.25, 34)

    sx0, sy0, sx1, sy1 = SEARCH_SAFE
    # Hero device fits fully inside the right side of Apple's safe area; flankers in outer bleed.
    screen_w = int((sy1 - sy0 - 50) / (874 / 402 + 0.068))
    hero_cx = 2720
    place(img, phone(CAPTURES / SLIDES[1][1], 395), (2180, 1340), 8)   # Today home
    place(img, phone(CAPTURES / SLIDES[4][1], 395), (3270, 1340), -8)  # Lock gate
    place(img, phone(CAPTURES / SLIDES[2][1], screen_w), (hero_cx, (sy0 + sy1) / 2))  # Armour session

    # Soft dark veil on the left so headline reads cleanly over the left flanker glow
    veil = Image.new("L", (W, H), 0)
    ImageDraw.Draw(veil).ellipse([560, 620, 2240, 1980], fill=140)
    veil = veil.filter(ImageFilter.GaussianBlur(140))
    img.paste(Image.new("RGB", (W, H), NAVY_MID), (0, 0), veil)

    x = sx0 + 28
    left_max_w = 1280  # keeps all text cleanly left of the hero device inside safe area
    ic = icon(158)
    img.paste(ic, (x, sy0 + 44), ic)
    d = ImageDraw.Draw(img)
    tracked(d, (x + 190, sy0 + 96), "REGALIA", sans(52, 800), GOLD_VIVID, 18, anchor_center=False)

    l1, l2, l3 = "LOCK APPS.", "OWN YOUR", "MORNING."
    hf = sans(min(
        fit_sans(l1, left_max_w, 136, 900).size,
        fit_sans(l2, left_max_w, 136, 900).size,
        fit_sans(l3, left_max_w, 136, 900).size,
    ), 900)
    y1 = sy0 + 258
    draw_glow_text(img, (x, y1), l1, hf, PURE_WHITE, (180, 210, 255), glow_radius=16, glow_strength=0.22, anchor_center=False)
    y2 = y1 + int(hf.size * 1.10)
    draw_glow_text(img, (x, y2), l2, hf, GOLD_VIVID, GOLD_VIVID, glow_radius=24, glow_strength=0.45, anchor_center=False)
    y3 = y2 + int(hf.size * 1.10)
    bottom = draw_glow_text(img, (x, y3), l3, hf, GOLD_VIVID, GOLD_VIVID, glow_radius=24, glow_strength=0.45, anchor_center=False)

    d = ImageDraw.Draw(img)
    d.rounded_rectangle([x, bottom + 40, x + 220, bottom + 50], radius=5, fill=GOLD_VIVID)
    sf = sans(50, 600)
    left_lines(d, x, bottom + 78, "Daily Scripture, focus,\nand dopamine detox.", sf, SUB_BRIGHT, 1.24)

    out = OUT / "search" / "search-results.png"
    out.parent.mkdir(parents=True, exist_ok=True)
    img.convert("RGB").save(out, "PNG", optimize=True)
    return out, safe_check(img, SEARCH_SAFE, out.with_name("search-results-safe-area-check.png"))


# ---------- retention message image (3840 x 2160, opaque RGB PNG) ----------

EMBLEMS = ROOT / "retention" / "emblems"
ARMOUR = [("belt", "Belt"), ("breastplate", "Breastplate"), ("sandals", "Sandals"), ("shield", "Shield"),
          ("helmet", "Helmet"), ("sword", "Sword"), ("prayer", "Prayer")]
RETENTION_SAFE = (384, 216, 3840 - 384, 2160 - 216)
EMBLEM_FIT = {"belt": (0.80, 0), "sword": (0.68, -40)}


def emblem_cutout(path: Path, size: int, angle: float = 0) -> Image.Image:
    src = Image.open(path).convert("RGB")
    bg = src.getpixel((6, 6))
    diff = ImageChops.difference(src, Image.new("RGB", src.size, bg)).convert("L")
    mask = diff.point(lambda v: 0 if v < 14 else min(255, (v - 14) * 6)).filter(ImageFilter.GaussianBlur(1.2))
    box = mask.point(lambda v: 255 if v > 60 else 0).getbbox() or (0, 0, *src.size)
    obj, m = src.crop(box), mask.crop(box)
    if angle:
        obj = obj.rotate(angle, resample=Image.BICUBIC, expand=True)
        m = m.rotate(angle, resample=Image.BICUBIC, expand=True)
        b2 = m.getbbox()
        if b2:
            obj, m = obj.crop(b2), m.crop(b2)
    k = size / max(obj.size)
    ns = (max(1, round(obj.width * k)), max(1, round(obj.height * k)))
    obj, m = obj.resize(ns, Image.LANCZOS), m.resize(ns, Image.LANCZOS)
    out = Image.new("RGBA", (size, size), (0, 0, 0, 0))
    rgba = obj.convert("RGBA")
    rgba.putalpha(m)
    out.paste(rgba, ((size - ns[0]) // 2, (size - ns[1]) // 2), rgba)
    return out


def medallion(piece: str, d: int) -> Image.Image:
    pad = round(d * 0.22)
    S = d + pad * 2
    out = Image.new("RGBA", (S, S), (0, 0, 0, 0))
    halo = Image.new("L", (S, S), 0)
    ImageDraw.Draw(halo).ellipse([pad, pad, pad + d, pad + d], fill=90)
    halo = halo.filter(ImageFilter.GaussianBlur(pad * 0.45))
    out.paste(Image.new("RGBA", (S, S), (*GOLD, 255)), (0, 0), halo)

    disc = Image.new("RGB", (d, d))
    px = disc.load()
    for y in range(0, d, 2):
        for x in range(0, d, 2):
            t = min(1.0, math.hypot(x - d * 0.38, y - d * 0.32) / (d * 0.8))
            c = tuple(round(a + (b - a) * t) for a, b in zip((24, 34, 74), (6, 9, 22)))
            for dy in (0, 1):
                for dx in (0, 1):
                    if x + dx < d and y + dy < d:
                        px[x + dx, y + dy] = c
    out.paste(disc, (pad, pad), rounded_mask((d, d), d // 2))

    fit, tilt = EMBLEM_FIT.get(piece, (0.66, 0))
    em = emblem_cutout(EMBLEMS / f"{piece}.png", round(d * fit), tilt)
    out.paste(em, (pad + (d - em.width) // 2, pad + (d - em.height) // 2), em)

    dr = ImageDraw.Draw(out)
    w1 = max(3, round(d * 0.014))
    dr.ellipse([pad, pad, pad + d - 1, pad + d - 1], outline=(*GOLD, 255), width=w1)
    inset = round(d * 0.045)
    dr.ellipse([pad + inset, pad + inset, pad + d - 1 - inset, pad + d - 1 - inset],
               outline=(*GOLD, 140), width=max(2, w1 // 2))
    return out


def render_retention() -> tuple[Path, Path]:
    W, H = 3840, 2160
    img = backdrop(W, H, [(0.5, 0.62, 0.42, 0.34), (0.5, 0.0, 0.3, 0.10)], seed=47)
    rays(img, (0.5, -0.2), 7, 0.13, 1.25, 26)
    d = ImageDraw.Draw(img)
    cx = W / 2

    tracked(d, (cx, 330), "REGALIA", serif(64, "SemiBold"), GOLD, 26)
    centered_lines(d, cx, 420, "Keep standing", serif(230, "SemiBold"), CREAM, 1.0)
    gold_rule(d, cx, 735, 260, 2.0)

    disc, pitch, row_y = 340, 430, 1225
    x0 = cx - pitch * (len(ARMOUR) - 1) / 2
    lab = serif(48, "SemiBold")
    for i, (piece, label) in enumerate(ARMOUR):
        mx = x0 + i * pitch
        place(img, medallion(piece, disc), (mx, row_y))
        tracked(ImageDraw.Draw(img), (mx, row_y + disc / 2 + 70), label.upper(), lab, GOLD_LIGHT, 5)

    d = ImageDraw.Draw(img)
    ref = "Ephesians 6"
    f = serif(78, "Medium", True)
    d.text((cx - d.textlength(ref, font=f) / 2, 1700), ref, font=f, fill=MUTED)

    out = OUT / "retention" / "retention-message.png"
    out.parent.mkdir(parents=True, exist_ok=True)
    img.convert("RGB").save(out, "PNG", optimize=True)
    return out, safe_check(img, RETENTION_SAFE, out.with_name("retention-message-margin-check.png"))


def safe_check(img: Image.Image, box, path: Path) -> Path:
    chk = img.copy()
    d = ImageDraw.Draw(chk)
    d.rectangle(box, outline=(255, 64, 64), width=8)
    chk.thumbnail((1600, 1600))
    chk.save(path, "PNG", optimize=True)
    return path


def main() -> None:
    OUT.mkdir(exist_ok=True)
    mode = sys.argv[1] if len(sys.argv) > 1 else "aso"
    if mode == "retention":
        for p in render_retention():
            im = Image.open(p)
            print(p.relative_to(ROOT), im.size, im.mode)
        return

    outputs: list[Path] = []
    for i, (slug, cap, l1, l2, sub) in enumerate(SLIDES):
        outputs.append(render_screenshot(slug, cap, l1, l2, sub, i))
    outputs.extend(render_header())
    outputs.extend(render_search())
    if mode == "all":
        outputs.extend(render_retention())

    for p in outputs:
        im = Image.open(p)
        assert im.mode == "RGB", f"Expected RGB opaque PNG, got {im.mode} for {p}"
        print(p.relative_to(ROOT), im.size, im.mode)


if __name__ == "__main__":
    main()
