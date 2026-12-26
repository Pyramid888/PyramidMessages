#!/usr/bin/env python3
from pathlib import Path
import re
from PIL import Image

ROOT = Path(__file__).resolve().parents[1]
SOURCE_ICON = ROOT / "assets" / "app_icon_windows.png"
WINDOWS_RUNNER = ROOT / "windows" / "runner"
RESOURCE_FILE = WINDOWS_RUNNER / "Runner.rc"
ICON_FILE = WINDOWS_RUNNER / "resources" / "app_icon.ico"
ICON_SIZES = (16, 24, 32, 48, 64, 128, 256)


def generate_icon():
    if not SOURCE_ICON.is_file():
        raise SystemExit(f"Windows application icon was not generated: {SOURCE_ICON}")
    ICON_FILE.parent.mkdir(parents=True, exist_ok=True)
    try:
        with Image.open(SOURCE_ICON) as source:
            image = source.convert("RGB")
            image.save(ICON_FILE, format="ICO", sizes=[(size, size) for size in ICON_SIZES])
    except Exception as error:
        raise SystemExit(f"Unable to generate the Windows application icon: {error}") from error
    if not ICON_FILE.is_file() or ICON_FILE.stat().st_size == 0:
        raise SystemExit("The Windows .ico file was not generated.")


def patch_resource_file():
    if not RESOURCE_FILE.is_file():
        raise SystemExit(f"Windows resource file was not found: {RESOURCE_FILE}")
    source = RESOURCE_FILE.read_text(encoding="utf-8-sig")
    icon_resource = 'IDI_APP_ICON ICON "resources/app_icon.ico"'
    icon_pattern = re.compile(r'(?m)^\s*IDI_APP_ICON\s+ICON\s+"[^"]+"\s*$')
    if icon_pattern.search(source):
        source = icon_pattern.sub(icon_resource, source, count=1)
    else:
        source = source.rstrip() + "\n\n" + icon_resource + "\n"
    RESOURCE_FILE.write_text(source, encoding="utf-8")
    if not icon_pattern.search(source):
        raise SystemExit("Unable to configure the Windows executable icon resource.")


def patch_window_title():
    main_file = WINDOWS_RUNNER / "main.cpp"
    if not main_file.is_file():
        raise SystemExit(f"Windows runner entry point was not found: {main_file}")

    source = main_file.read_text(encoding="utf-8-sig")
    title_pattern = re.compile(r'(window\\.Create\\(L")[^"]+(",\\s*origin,\\s*size\\);)')
    updated, replacements = title_pattern.subn(r'\\1StrasseMessages\\2', source, count=1)
    if replacements != 1:
        if 'window.Create(L"StrasseMessages", origin, size);' in source:
            return
        raise SystemExit("Unable to locate the Windows window title in windows/runner/main.cpp.")

    main_file.write_text(updated, encoding="utf-8")
    if 'window.Create(L"StrasseMessages", origin, size);' not in updated:
        raise SystemExit("Windows window title validation failed.")


def main():
    if not WINDOWS_RUNNER.is_dir():
        raise SystemExit("The Windows runner has not been generated. Run flutter create first.")
    generate_icon()
    patch_resource_file()
    patch_window_title()
    print(f"Windows application icon configured: {ICON_FILE}")
    print("Windows application window title set to StrasseMessages.")


if __name__ == "__main__":
    main()
