"""Gives the demo photos dates that suit the App Store pictures.

Usage: prepare_demo_photos.py <photo folder> <output folder>

The folder holds exactly 18 JPEG files, taken in name order: 01 becomes the newest. See
docs/app-store/DEMO-PHOTOS.md. Photo 17 is also saved a second time, slightly cropped, so Clean up finds
"Similar shots". That makes 19 photos, which StorePicturesUITests expects.
All other camera data, such as the place, is dropped.
"""
import datetime
import pathlib
import sys

from PIL import Image, ImageOps

# Years and days before today, newest first. The last-year ones give Memories its "On this day".
AGES = [(0, 0), (0, 0), (0, 1), (0, 1), (0, 1), (0, 2), (0, 3), (0, 4), (0, 6), (0, 20), (0, 34), (0, 36),
        (1, 0), (1, 0), (1, 0), (2, 0), (2, 0), (2, 0)]
SIMILAR = 17


def date_for(position, today):
    years, days = AGES[position]
    # 28 February stands in for 29 February.
    day = min(today.day, 28) if today.month == 2 else today.day
    return today.replace(year=today.year - years, day=day) - datetime.timedelta(days=days, minutes=5 * position)


def save(photo, date, file):
    exif = Image.Exif()
    text = date.strftime("%Y:%m:%d %H:%M:%S")
    exif[0x0132] = text
    exif[0x8769] = {0x9003: text, 0x9004: text}
    photo.save(file, quality=93, exif=exif)


def main():
    source, target = map(pathlib.Path, sys.argv[1:3])
    files = sorted(file for file in source.glob("*") if file.suffix.lower() in {".jpg", ".jpeg"})
    if len(files) != len(AGES):
        sys.exit(f"{source} needs {len(AGES)} JPEG photos and has {len(files)}. See docs/app-store/DEMO-PHOTOS.md.")
    target.mkdir(parents=True, exist_ok=True)
    today = datetime.datetime.now().replace(microsecond=0)
    for position, file in enumerate(files):
        photo = ImageOps.exif_transpose(Image.open(file)).convert("RGB")
        date = date_for(position, today)
        save(photo, date, target / f"IMG_{4100 - position * 10}.jpg")
        if position + 1 == SIMILAR:
            w, h = photo.size
            cropped = photo.crop((w // 100, h // 100, w - w // 100, h - h // 100))
            save(cropped, date - datetime.timedelta(minutes=1), target / f"IMG_{4099 - position * 10}.jpg")
    print(f"Prepared {len(list(target.glob('*.jpg')))} photos in {target}")


if __name__ == "__main__":
    main()
