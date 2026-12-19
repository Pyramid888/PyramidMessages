#!/usr/bin/env python3
from pathlib import Path
import re

from PIL import Image

ROOT = Path(__file__).resolve().parents[1]
SOURCE_ICON = ROOT / "assets" / "app_icon.jpg"
WINDOWS_RUNNER = ROOT / "windows" / "runner"
RESOURCE_FILE = WINDOWS_RUNNER / "Runner.rc"
ICON_FILE = WINDOWS_RUNNER / "resources" / "app_icon.ico"
ICON_SIZES = (16, 24, 32, 48, 64, 128, 256)


def generate_icon():
    if not SOURCE_ICON.is_file():
        raise SystemExit(f"Application icon source was not found: {SOURCE_ICON}")
    ICON_FILE.parent.mkdir(parents=True, exist_ok=True)
    try:
        with Image.open(SOURCE_ICON) as source:
            image = source.convert("RGBA")
            if image.width != image.height:
                side = min(image.width, image.height)
                left = (image.width - side) // 2
                top = (image.height - side) // 2
                image = image.crop((left, top, left + side, top + side))
            image.save(ICON_FILE, format="ICO", sizes=[(size, size) for size in ICON_SIZES])
    except Exception as error:
        raise SystemExit(f"Unable to generate the Windows application icon: {error}") from error
    if not ICON_FILE.is_file() or ICON_FILE.stat().st_size == 0:
        raise SystemExit("The Windows .ico file was not generated.")


def patch_resource_file():
    if not RESOURCE_FILE.is_file():
        raise SystemExit(f"Windows resource file was not found: {RESOURCE_FILE}")
    source = RESOURCE_FILE.read_text(encoding="utf-8-sig")
    icon_resource = 'IDI_APP_ICON ICON "resources\\\\app_icon.ico"'
    icon_pattern = re.compile(
        r'(?m)^\\s*IDI_APP_ICON\\s+ICON\\s+"[^"]+"\\s*$'
    )
    if icon_pattern.search(source):
        source = icon_pattern.sub(icon_resource, source, count=1)
    else:
        source = source.rstrip() + "\\n\\n" + icon_resource + "\\n"
    RESOURCE_FILE.write_text(source, encoding="utf-8")
    if not icon_pattern.search(source):
        raise SystemExit("Unable to configure the Windows executable icon resource.")


def main():
    if not WINDOWS_RUNNER.is_dir():
        raise SystemExit("The Windows runner has not been generated. Run flutter create first.")
    generate_icon()
    patch_resource_file()
    print(f"Windows application icon configured: {ICON_FILE}")


if __name__ == "__main__":
    main()
