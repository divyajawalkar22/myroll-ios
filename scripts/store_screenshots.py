"""Builds the App Store pictures from simulator pictures.

Draft:  python scripts/store_screenshots.py <pictures folder> <output folder> --draft
Final:  python scripts/store_screenshots.py <pictures folder> <output folder>

Final needs <pictures folder>/medium and /large, as scripts/store-pictures.sh makes them, and stops when a
picture is missing or has the wrong size. Draft takes one flat folder, skips missing pictures and stamps DRAFT
on the rest, so a draft is never uploaded by mistake.

Needs Pillow, and Segoe UI Black (part of Windows) or another heavy font given with --font.
"""
import argparse
import pathlib
import sys

from PIL import Image, ImageDraw, ImageFont

INK, LIME, WHITE, PANEL = "#0A0A0B", "#D4FF3F", "#F5F5F2", "#2A2A2F"

# Apple's exact sizes for iPhone with Dynamic Island, checked 2026-12-25.
SIZES = {"large": (1320, 2868), "medium": (1206, 2622)}

# Picture name, headline, whether it needs Pro (Apple's rule 2.3.2), background, lime line of the headline.
PICTURES = [
    ("sort", ["Sort your roll", "with a swipe."], False, LIME, None),
    ("trash", ["Left to Trash.", "Right to undo."], False, INK, 1),
    ("albums", ["Every trip", "in its album."], True, INK, 1),
    ("cleanup", ["Find the clutter.", "You decide."], True, INK, 0),
    ("memories", ["Old days,", "back again."], True, LIME, None),
    ("search", ["Find it by name,", "tag or date."], True, INK, 1),
    ("editor", ["Crop it. Fix it.", "Keep it."], True, INK, 1),
    ("locked", ["Private photos,", "locked away."], True, INK, 1),
]


def rounded(size, radius):
    """A smooth rounded mask."""
    big = Image.new("L", (size[0] * 4, size[1] * 4))
    ImageDraw.Draw(big).rounded_rectangle((0, 0, big.width - 1, big.height - 1), radius * 4, fill=255)
    return big.resize(size, Image.LANCZOS)


def width(text, font, tracking):
    return sum(font.getlength(letter) + tracking for letter in text) - tracking


def write(draw, x, y, text, font, fill, tracking):
    for letter in text:
        draw.text((x, y), letter, font=font, fill=fill, anchor="ls")
        x += font.getlength(letter) + tracking


def pill(canvas, right, bottom, text, font, fill, color, unit):
    draw = ImageDraw.Draw(canvas)
    w, h = round(font.getlength(text) + 52 * unit), round(70 * unit)
    box = (right - w, bottom - h)
    canvas.paste(Image.new("RGB", (w, h), fill), box, rounded((w, h), round(22 * unit)))
    draw.text((box[0] + w / 2, box[1] + h / 2), text, font=font, fill=color, anchor="mm")


def compose(source, size, headline, is_pro, background, accent, font_path, is_draft):
    w, h = size
    unit = w / 1320
    canvas = Image.new("RGB", size, background)
    draw = ImageDraw.Draw(canvas)
    main = INK if background == LIME else WHITE

    margin, tracking = round(90 * unit), -5 * unit
    points = round(168 * unit)
    while True:
        font = ImageFont.truetype(font_path, points)
        if max(width(line, font, tracking) for line in headline) <= w - 2 * margin:
            break
        points -= 2
    for row, line in enumerate(headline):
        write(draw, margin, round((330 + row * 176) * unit), line, font, LIME if row == accent else main, tracking)

    small = ImageFont.truetype(font_path, round(40 * unit))
    if is_pro:
        pill(canvas, w - margin, round(150 * unit), "PRO", small, main, background, unit)

    # The whole app screen, so nothing of it is hidden.
    top, bottom, border = round(640 * unit), round(92 * unit), round(14 * unit)
    phone_h = h - top - bottom
    phone_w = round(phone_h * source.width / source.height)
    phone = source.convert("RGB").resize((phone_w, phone_h), Image.LANCZOS)
    x, radius = (w - phone_w) // 2, round(118 * unit)
    outer = (phone_w + 2 * border, phone_h + 2 * border)
    canvas.paste(Image.new("RGB", outer, INK if background == LIME else PANEL), (x - border, top - border), rounded(outer, radius + border))
    canvas.paste(phone, (x, top), rounded(phone.size, radius))
    if is_draft:
        pill(canvas, w - round(30 * unit), h - round(12 * unit), "DRAFT", small, "#FF3B5C", WHITE, unit)
    return canvas


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument("pictures", type=pathlib.Path)
    parser.add_argument("output", type=pathlib.Path)
    parser.add_argument("--draft", action="store_true")
    parser.add_argument("--font", default="C:/Windows/Fonts/seguibl.ttf")
    options = parser.parse_args()

    problems, made = [], []
    for label, size in SIZES.items():
        folder = options.pictures if options.draft else options.pictures / label
        for number, (name, headline, is_pro, background, accent) in enumerate(PICTURES, 1):
            file = folder / f"ui-store-{name}.png"
            if not file.exists():
                problems.append(f"{label}: no picture for '{name}'")
                continue
            source = Image.open(file)
            if source.size != size and not options.draft:
                problems.append(f"{label}: {file.name} is {source.width}x{source.height}, not {size[0]}x{size[1]}")
                continue
            made.append((label, f"{number}-{name}.png", compose(source, size, headline, is_pro, background, accent, options.font, options.draft)))

    for problem in problems:
        print(("Skipped, " if options.draft else "Problem, ") + problem)
    if problems and not options.draft:
        sys.exit("Nothing was saved.")
    for label, name, picture in made:
        (options.output / label).mkdir(parents=True, exist_ok=True)
        picture.save(options.output / label / name)
        assert picture.mode == "RGB" and picture.size == SIZES[label]
    # One small overview to look at.
    row = [picture.resize((330, round(330 * picture.height / picture.width)), Image.LANCZOS) for label, _, picture in made if label == "large"]
    if row:
        sheet = Image.new("RGB", (len(row) * 350 + 20, row[0].height + 40), "#6B6B70")
        for index, picture in enumerate(row):
            sheet.paste(picture, (20 + index * 350, 20))
        sheet.save(options.output / "overview.png")
    print(f"Saved {len(made)} pictures in {options.output}")


if __name__ == "__main__":
    main()
