"""Puts the card drawing, logo/cards.png, in the logo and every app icon size.

Run from the project folder with Python and Pillow: python tool/make_icons.py
"""

from PIL import Image, ImageDraw, ImageFont

BLACK, WHITE = (0, 0, 0, 255), (255, 255, 255, 255)
CARDS = Image.open("logo/cards.png").convert("RGBA")


def cards(height):
    width = round(CARDS.width * height / CARDS.height)
    return CARDS.resize((width, round(height)), Image.LANCZOS)


def icon(size, share, corner=None):
    """[share] is the part of the height the cards fill."""
    n = 1024
    canvas = Image.new("RGBA", (n, n), (0, 0, 0, 0))
    if corner is not None:
        ImageDraw.Draw(canvas).rounded_rectangle(
            [0, 0, n - 1, n - 1], radius=n * corner, fill=WHITE)
    art = cards(n * share)
    canvas.alpha_composite(art, ((n - art.width) // 2, (n - art.height) // 2))
    return canvas.resize((size, size), Image.LANCZOS)


def full_logo():
    n = 2000
    logo = Image.new("RGBA", (n, n), WHITE)
    art = cards(800)
    logo.alpha_composite(art, ((n - art.width) // 2, 460))
    font = ImageFont.truetype("assets/fonts/SourceSerif4-Regular.ttf", 226)
    ImageDraw.Draw(logo).text(
        (n / 2, 460 + 800 + 200), "MA TEKELCH", font=font, fill=BLACK,
        anchor="ms")
    return logo.convert("RGB")


if __name__ == "__main__":
    full_logo().save("logo/ma-tekelch.png")
    # Only its shape counts: the app gives it the colour of the theme.
    cards(560).save("assets/logo.png", optimize=True)
    res = "android/app/src/main/res"
    sizes = {"mdpi": 48, "hdpi": 72, "xhdpi": 96, "xxhdpi": 144, "xxxhdpi": 192}
    for name, px in sizes.items():
        icon(px, 0.74, 0.2).save(f"{res}/mipmap-{name}/ic_launcher.png")
        # Phones crop this layer to a circle or square, so it stays central.
        icon(px * 9 // 4, 0.44).save(
            f"{res}/mipmap-{name}/ic_launcher_foreground.png")
    for px in (192, 512):
        icon(px, 0.74, 0.2).save(f"web/icons/Icon-{px}.png")
        icon(px, 0.56, 0).save(f"web/icons/Icon-maskable-{px}.png")
    icon(32, 0.86, 0.2).save("web/favicon.png")
