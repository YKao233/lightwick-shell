#!/usr/bin/env python3
"""生成小花手帐的 App 图标（legacy PNG + adaptive icon）。

两套图形：
  book  —— 奶白底 + 珊瑚粉本子 + 奶白小花 + 两条书写线
  bloom —— 奶白底 + 淡紫圆 + 奶白小花 + 粉花心 + 一条书写线
运行：python3 tools/make_icon.py [book|bloom]   默认 book
产物：android/app/src/main/res/mipmap-*/…，以及 build/icon/ 下的预览图。
"""
import math
import os
import sys

from PIL import Image, ImageDraw

SS = 4
BASE = 1024
CREAM = (248, 242, 233)
PINK = (243, 183, 174)
PINK_D = (227, 156, 147)
PAPER = (255, 253, 246)
FLOWER = (255, 250, 242)
CORE = (195, 168, 206)
LILAC = (201, 182, 216)

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
RES = os.path.join(ROOT, "android/app/src/main/res")
OUT = os.path.join(ROOT, "build/icon")


def _canvas():
    W = BASE * SS
    img = Image.new("RGBA", (W, W), (0, 0, 0, 0))
    return img, ImageDraw.Draw(img), W, W / BASE


def _flower(d, u, cx, cy, ring, pr, core_r, core_color):
    for i in range(5):
        a = -math.pi / 2 + i * 2 * math.pi / 5
        x = cx + ring * math.cos(a)
        y = cy + ring * math.sin(a)
        d.ellipse([(x - pr) * u, (y - pr) * u, (x + pr) * u, (y + pr) * u], fill=FLOWER)
    d.ellipse([(cx - core_r) * u, (cy - core_r) * u, (cx + core_r) * u, (cy + core_r) * u],
              fill=core_color)


def art_layer(variant="book"):
    img, d, W, u = _canvas()

    def rrect(box, r, fill):
        d.rounded_rectangle([v * u for v in box], radius=r * u, fill=fill)

    if variant == "book":
        rrect([296, 272, 728, 752], 56, PINK)
        rrect([296, 272, 366, 752], 56, PINK_D)
        rrect([340, 272, 366, 752], 0, PINK_D)
        rrect([696, 300, 726, 724], 15, PAPER)
        _flower(d, u, 512, 470, 96, 64, 48, CORE)
        rrect([404, 636, 620, 660], 12, PAPER)
        rrect([452, 700, 572, 724], 12, PAPER)
    else:
        d.ellipse([212 * u, 212 * u, 812 * u, 812 * u], fill=LILAC)
        _flower(d, u, 512, 486, 110, 72, 54, PINK)
        rrect([400, 690, 624, 714], 12, PAPER)
    return img


def compose(size, rounded=True, scale=1.0, bg=True, variant="book"):
    W = size * SS
    canvas = Image.new("RGBA", (W, W), (0, 0, 0, 0))
    if bg:
        d = ImageDraw.Draw(canvas)
        if rounded:
            d.rounded_rectangle([0, 0, W - 1, W - 1], radius=int(W * 0.215), fill=CREAM)
        else:
            d.rectangle([0, 0, W, W], fill=CREAM)
    span = int(W * scale)
    art = art_layer(variant).resize((span, span), Image.LANCZOS)
    off = (W - span) // 2
    canvas.alpha_composite(art, (off, off))
    return canvas.resize((size, size), Image.LANCZOS)


def main():
    variant = sys.argv[1] if len(sys.argv) > 1 else "book"
    os.makedirs(OUT, exist_ok=True)

    compose(1024, variant=variant).save(os.path.join(OUT, f"icon-{variant}-1024.png"))
    compose(512, variant=variant).save(os.path.join(OUT, f"preview-{variant}-512.png"))
    compose(96, variant=variant).save(os.path.join(OUT, f"preview-{variant}-96.png"))

    legacy = {"mdpi": 48, "hdpi": 72, "xhdpi": 96, "xxhdpi": 144, "xxxhdpi": 192}
    for dens, px in legacy.items():
        p = os.path.join(RES, f"mipmap-{dens}")
        os.makedirs(p, exist_ok=True)
        compose(px, variant=variant).save(os.path.join(p, "ic_launcher.png"))

    fg = {"mdpi": 108, "hdpi": 162, "xhdpi": 216, "xxhdpi": 324, "xxxhdpi": 432}
    for dens, px in fg.items():
        p = os.path.join(RES, f"mipmap-{dens}")
        os.makedirs(p, exist_ok=True)
        compose(px, bg=False, scale=1.0, variant=variant).save(
            os.path.join(p, "ic_launcher_foreground.png"))

    anydpi = os.path.join(RES, "mipmap-anydpi-v26")
    os.makedirs(anydpi, exist_ok=True)
    with open(os.path.join(anydpi, "ic_launcher.xml"), "w", encoding="utf-8") as f:
        f.write(
            '<?xml version="1.0" encoding="utf-8"?>\n'
            '<adaptive-icon xmlns:android="http://schemas.android.com/apk/res/android">\n'
            '    <background android:drawable="@color/ic_launcher_background"/>\n'
            '    <foreground android:drawable="@mipmap/ic_launcher_foreground"/>\n'
            '    <monochrome android:drawable="@mipmap/ic_launcher_foreground"/>\n'
            '</adaptive-icon>\n'
        )
    values = os.path.join(RES, "values")
    os.makedirs(values, exist_ok=True)
    with open(os.path.join(values, "ic_launcher_background.xml"), "w", encoding="utf-8") as f:
        f.write(
            '<?xml version="1.0" encoding="utf-8"?>\n'
            "<resources>\n"
            '    <color name="ic_launcher_background">#F8F2E9</color>\n'
            "</resources>\n"
        )
    print("done:", variant)


if __name__ == "__main__":
    main()
