"""Draws the app logo, a fan of four cards, in every size the app needs.

Run from the project folder with Python and Pillow: python tool/make_icons.py
"""

import math

from PIL import Image, ImageChops, ImageDraw

BLUE, NAVY = (18, 80, 138, 255), (9, 38, 70, 255)
WHITE, RED = (251, 250, 246, 255), (193, 39, 45, 255)
S = 1600  # Drawn large, then reduced for smooth edges.
CARD_W, CARD_H = 560, 860


def suit(draw, kind, cx, cy, size, color):
    def at(x, y):
        return cx + (x - 50) * size / 100, cy + (y - 50) * size / 100

    def oval(x, y, r):
        draw.ellipse([*at(x - r, y - r), *at(x + r, y + r)], fill=color)

    def heart(flip):
        points = []
        for k in range(240):
            t = k * math.pi / 120
            x = 50 + 2.8 * 16 * math.sin(t) ** 3
            y = -(13 * math.cos(t) - 5 * math.cos(2 * t)
                  - 2 * math.cos(3 * t) - math.cos(4 * t))
            points.append(at(x, 44 - 2.6 * y if flip else 46 + 2.8 * y))
        draw.polygon(points, fill=color)

    def stem():
        draw.polygon([at(46, 55), at(54, 55), at(68, 96), at(32, 96)], fill=color)

    if kind == "heart":
        heart(False)
    elif kind == "spade":
        heart(True)
        stem()
    elif kind == "diamond":
        draw.polygon([at(50, 2), at(86, 50), at(50, 98), at(14, 50)], fill=color)
    else:
        oval(50, 26, 23)
        oval(26, 60, 23)
        oval(74, 60, 23)
        oval(50, 50, 14)
        stem()


def fan():
    """Four cards turned around one point, like a hand being held."""
    art = Image.new("RGBA", (S, S), (0, 0, 0, 0))
    pivot = (S * 0.44, S * 0.86)
    cards = [
        ("spade", -34, NAVY, WHITE),
        ("club", -13, WHITE, NAVY),
        ("diamond", 8, NAVY, WHITE),
        ("heart", 29, WHITE, RED),
    ]
    for kind, angle, face, ink in cards:
        layer = Image.new("RGBA", (S, S), (0, 0, 0, 0))
        draw = ImageDraw.Draw(layer)
        left, top = pivot[0] - CARD_W * 0.30, pivot[1] - CARD_H - 60
        edge = WHITE if face == NAVY else NAVY
        draw.rounded_rectangle(
            [left, top, left + CARD_W, top + CARD_H],
            radius=72, fill=face, outline=edge, width=20,
        )
        suit(draw, kind, left + 108, top + 122, 128, ink)
        if kind == "heart":
            suit(draw, kind, left + 330, top + 500, 330, ink)
        art.alpha_composite(
            layer.rotate(-angle, Image.BICUBIC, center=pivot)
        )
    return art.crop(art.getbbox())


def icon(size, share, corner=None):
    """[share] is the part of the icon the fan may fill."""
    canvas = Image.new("RGBA", (S, S), (0, 0, 0, 0) if corner is None else BLUE)
    art = fan()
    scale = S * share / math.hypot(*art.size)
    art = art.resize([round(n * scale) for n in art.size], Image.LANCZOS)
    canvas.alpha_composite(
        art, ((S - art.width) // 2, (S - art.height) // 2)
    )
    if corner:
        mask = Image.new("L", (S, S), 0)
        ImageDraw.Draw(mask).rounded_rectangle(
            [0, 0, S - 1, S - 1], radius=S * corner, fill=255
        )
        canvas.putalpha(ImageChops.multiply(canvas.getchannel("A"), mask))
    return canvas.resize((size, size), Image.LANCZOS)


if __name__ == "__main__":
    res = "android/app/src/main/res"
    sizes = {"mdpi": 48, "hdpi": 72, "xhdpi": 96, "xxhdpi": 144, "xxxhdpi": 192}
    for name, px in sizes.items():
        icon(px, 1.08, 0.2).save(f"{res}/mipmap-{name}/ic_launcher.png")
        # Phones crop this layer to a circle or square, so it stays central.
        icon(px * 9 // 4, 0.66).save(
            f"{res}/mipmap-{name}/ic_launcher_foreground.png"
        )
    for px in (192, 512):
        icon(px, 1.08, 0.2).save(f"web/icons/Icon-{px}.png")
        icon(px, 0.78, 0).save(f"web/icons/Icon-maskable-{px}.png")
    icon(32, 1.12, 0.2).save("web/favicon.png")
