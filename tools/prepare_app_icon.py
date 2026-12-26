from pathlib import Path
from PIL import Image, ImageDraw

ROOT = Path(__file__).resolve().parents[1]
SOURCE = ROOT / "assets" / "app_icon.jpg"
ANDROID_ICON = ROOT / "assets" / "app_icon.png"
WINDOWS_ICON = ROOT / "assets" / "app_icon_windows.png"
SIZE = 512


def make_gradient(size):
    image = Image.new("RGB", (size, size))
    pixels = image.load()
    for y in range(size):
        for x in range(size):
            t = (x + y) / (2 * (size - 1))
            left = (42, 213, 235)
            right = (0, 61, 242)
            pixels[x, y] = tuple(round(left[i] * (1 - t) + right[i] * t) for i in range(3))
    return image


def main():
    if not SOURCE.is_file():
        raise SystemExit(f"Original app icon source is missing: {SOURCE}")

    with Image.open(SOURCE) as opened:
        source = opened.convert("RGB")
    side = min(source.size)
    left = (source.width - side) // 2
    top = (source.height - side) // 2
    source = source.crop((left, top, left + side, top + side))
    source = source.resize((SIZE, SIZE), Image.Resampling.LANCZOS)

    mask = Image.new("L", (SIZE, SIZE), 0)
    ImageDraw.Draw(mask).rounded_rectangle(
        (0, 0, SIZE - 1, SIZE - 1),
        radius=round(SIZE * 0.245),
        fill=255,
    )

    android = source.convert("RGBA")
    android.putalpha(mask)
    ANDROID_ICON.parent.mkdir(parents=True, exist_ok=True)
    android.save(ANDROID_ICON, format="PNG", optimize=True)

    windows = Image.new("RGBA", (SIZE, SIZE))
    windows.paste(make_gradient(SIZE).convert("RGBA"), (0, 0))
    windows.alpha_composite(android)
    windows.convert("RGB").save(WINDOWS_ICON, format="PNG", optimize=True)

    with Image.open(ANDROID_ICON) as check:
        if check.mode != "RGBA" or check.size != (SIZE, SIZE):
            raise SystemExit("Android icon validation failed.")
        if check.getpixel((0, 0))[3] != 0:
            raise SystemExit("Android icon corners must be transparent.")
    with Image.open(WINDOWS_ICON) as check:
        if check.mode != "RGB" or check.size != (SIZE, SIZE):
            raise SystemExit("Windows icon validation failed.")
    print("Generated Android adaptive icon and full-bleed Windows icon.")


if __name__ == "__main__":
    main()
