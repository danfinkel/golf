"""Turns raw simulator screens into App Store screenshots.

    compose.py <raw folder> <output folder>

Writes one set per accepted size, as RGB PNGs (Apple refuses transparency),
plus an overview.png for looking at them together. Needs Pillow and the Inter
font (apt: fonts-inter python3-pil).
"""
import sys
from pathlib import Path

from PIL import Image, ImageDraw, ImageFilter, ImageFont

# In listing order. Search results show the first three. Captions promise only
# what the screen shows; strokes gained, shot patterns and hole maps
# need rounds with shot tracking, which CSV files don't have, so those say so.
SLIDES = [
    ("home", "Your golf,\nat a glance", "Practice, rounds and handicap in one place"),
    ("progress", "See where you\nlose strokes", "Strokes gained, for rounds with shot tracking"),
    ("import", "Bring your\nown data", "Import CSV files. No account needed."),
    ("shot-pattern", "Know where\nto aim", "Your practice shots, on holes with shot tracking"),
    ("round", "Every round,\nbroken down", "Putts, fairways, greens and scoring"),
    ("clubs", "Know how far\neach club goes", "Carry distances and gaps from your practice"),
    ("strikes", "Find the center\nof the face", "Strike patterns, shot by shot"),
    ("hole-map", "Replay\nevery hole", "Shot maps, for rounds with shot tracking"),
    ("leaderboard", "Play against\nyour friends", "An optional feed with a weekly leaderboard"),
]

# Apple's sizes for the large and medium iPhone displays with Dynamic Island.
SIZES = {"6.9-inch": (1320, 2868), "6.3-inch": (1206, 2622)}

FONTS = Path("/usr/share/fonts/opentype/inter")
TOP, BOTTOM = (0x24, 0x66, 0x40), (0x0F, 0x33, 0x21)  # The app's Fairway header.
WHITE, SOFT = (255, 255, 255), (0xCF, 0xE3, 0xD4)


def font(name, size):
    return ImageFont.truetype(str(FONTS / name), size)


def background(size):
    ramp = Image.new("RGB", (1, 256))
    for y in range(256):
        ramp.putpixel((0, y), tuple(round(a + (b - a) * y / 255) for a, b in zip(TOP, BOTTOM)))
    return ramp.resize(size, Image.Resampling.BICUBIC)


def rounded(size, radius):
    """An antialiased rounded rectangle mask."""
    big = Image.new("L", (size[0] * 2, size[1] * 2))
    ImageDraw.Draw(big).rounded_rectangle((0, 0, big.width - 1, big.height - 1), radius * 2, fill=255)
    return big.resize(size, Image.Resampling.LANCZOS)


def slide(screen, title, detail):
    width, height = SIZES["6.9-inch"]
    canvas = background((width, height))
    draw = ImageDraw.Draw(canvas)
    big, small = font("InterDisplay-ExtraBold.otf", 128), font("Inter-Medium.otf", 45)
    draw.multiline_text((width / 2, 130), title, font=big, fill=WHITE, anchor="ma", align="center", spacing=22)
    if draw.textlength(detail, small) > width - 120:
        sys.exit(f"Caption too long: {detail}")
    draw.text((width / 2, 478), detail, font=small, fill=SOFT, anchor="ma")

    # The whole screen, in a plain dark frame (not a drawing of an iPhone).
    top, bezel = 610, 16
    shown = height - top - 80 - 2 * bezel
    screen = screen.resize((round(screen.width * shown / screen.height), shown), Image.Resampling.LANCZOS)
    outer = (screen.width + 2 * bezel, screen.height + 2 * bezel)
    left = (width - outer[0]) // 2

    shadow = Image.new("L", (width // 4, height // 4))
    ImageDraw.Draw(shadow).rounded_rectangle(
        (left // 4, (top + 30) // 4, (left + outer[0]) // 4, (top + 30 + outer[1]) // 4), 32, fill=120)
    shadow = shadow.filter(ImageFilter.GaussianBlur(12)).resize((width, height), Image.Resampling.BICUBIC)
    canvas.paste((0, 0, 0), mask=shadow)
    canvas.paste((0x0A, 0x14, 0x0E), (left, top), rounded(outer, 136))
    canvas.paste(screen, (left + bezel, top + bezel), rounded(screen.size, 120))
    return canvas


def main():
    raw, out = Path(sys.argv[1]), Path(sys.argv[2])
    made, missing = [], []
    for number, (name, title, detail) in enumerate(SLIDES, 1):
        source = raw / f"{name}.png"
        if not source.exists():
            missing.append(name)
            continue
        full = slide(Image.open(source).convert("RGB"), title, detail)
        for folder, size in SIZES.items():
            (out / folder).mkdir(parents=True, exist_ok=True)
            image = full if full.size == size else full.resize(size, Image.Resampling.LANCZOS)
            image.save(out / folder / f"{number:02d}-{name}.png")
        made.append(full.resize((440, 956), Image.Resampling.LANCZOS))
    if made:
        columns = 4
        rows = -(-len(made) // columns)
        sheet = Image.new("RGB", (columns * 470 + 30, rows * 986 + 30), "white")
        for i, image in enumerate(made):
            sheet.paste(image, (30 + i % columns * 470, 30 + i // columns * 986))
        sheet.save(out / "overview.png")
    print(f"Made {len(made)} screenshots in {len(SIZES)} sizes")
    if missing:
        sys.exit(f"No screen captured for: {', '.join(missing)}")


if __name__ == "__main__":
    main()
