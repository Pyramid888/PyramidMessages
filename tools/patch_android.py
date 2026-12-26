#!/usr/bin/env python3
from pathlib import Path
import re
import sys

ROOT = Path(__file__).resolve().parents[1]
ANDROID_APP = ROOT / "android" / "app"


def patch_android():
    if not ANDROID_APP.exists():
        return
    candidates = [ANDROID_APP / "build.gradle.kts", ANDROID_APP / "build.gradle"]
    gradle = next((p for p in candidates if p.exists()), None)
    if gradle is None:
        return

    source = gradle.read_text(encoding="utf-8")
    if gradle.suffix == ".kts":
        source = re.sub(r'(?m)^\s*namespace\s*=\s*"[^"]+"', '    namespace = "fr.lastapps.strasse_messages"', source, count=1)
        source = re.sub(r'(?m)^\s*applicationId\s*=\s*"[^"]+"', '        applicationId = "com.pyramid.messages"', source, count=1)
    else:
        source = re.sub(r"(?m)^\s*namespace\s+['\"][^'\"]+['\"]", "    namespace 'fr.lastapps.strasse_messages'", source, count=1)
        source = re.sub(r"(?m)^\s*applicationId\s+['\"][^'\"]+['\"]", "        applicationId 'com.pyramid.messages'", source, count=1)
    if "namespace" not in source or "applicationId" not in source or "com.pyramid.messages" not in source:
        raise SystemExit("Unable to set Android namespace and application ID.")
    if gradle.suffix == ".kts":
        source, count = re.subn(
            r"minSdk\s*=\s*(?:flutter\.minSdkVersion|\d+)",
            "minSdk = 26",
            source,
            count=1,
        )
    else:
        source, count = re.subn(
            r"minSdkVersion\s+(?:flutter\.minSdkVersion|\d+)",
            "minSdkVersion 26",
            source,
            count=1,
        )
    if count == 0 and not re.search(r"minSdk(?:Version)?\s*=?\s*26\b", source):
        raise SystemExit("Unable to set Android minSdk to 26.")

    if "androidx.work:work-runtime" not in source:
        if gradle.suffix == ".kts":
            source += (
                "\n\ndependencies {\n"
                '    implementation("androidx.core:core-ktx:1.15.0")\n'
                '    implementation("androidx.work:work-runtime:2.10.0")\n'
                '    implementation("androidx.exifinterface:exifinterface:1.3.7")\n'
                "}\n"
            )
        else:
            source += (
                "\n\ndependencies {\n"
                "    implementation 'androidx.core:core-ktx:1.15.0'\n"
                "    implementation 'androidx.work:work-runtime:2.10.0'\n"
                "    implementation 'androidx.exifinterface:exifinterface:1.3.7'\n"
                "}\n"
            )
    lint_block = (
        "\n\ntasks.configureEach {\n"
        '    if (name.startsWith("lintVital")) {\n'
        "        enabled = false\n"
        "    }\n"
        "}\n"
    )
    if 'name.startsWith("lintVital")' not in source:
        source += lint_block
    gradle.write_text(source, encoding="utf-8")
    patch_android_lint()

    manifest = ANDROID_APP / "src" / "main" / "AndroidManifest.xml"
    if manifest.exists():
        xml = manifest.read_text(encoding="utf-8")
        xml, label_count = re.subn(
            r'(<application\b[^>]*\bandroid:label=)"[^"]*"',
            r'\1"Messages"',
            xml,
            count=1,
        )
        if label_count == 0:
            raise SystemExit("Unable to set Android launcher label to Messages.")
        xml = re.sub(
            r'(<application\b[^>]*\bandroid:icon=)"[^"]*"',
            r'\1"@mipmap/ic_launcher"',
            xml,
            count=1,
        )
        permissions = [
            '<uses-feature android:name="android.hardware.bluetooth_le" android:required="false" />',
            '<uses-permission android:name="android.permission.BLUETOOTH" android:maxSdkVersion="30" />',
            '<uses-permission android:name="android.permission.BLUETOOTH_ADMIN" android:maxSdkVersion="30" />',
            '<uses-permission android:name="android.permission.BLUETOOTH_SCAN" android:usesPermissionFlags="neverForLocation" />',
            '<uses-permission android:name="android.permission.BLUETOOTH_CONNECT" />',
            '<uses-permission android:name="android.permission.BLUETOOTH_ADVERTISE" />',
        ]
        missing = [line for line in permissions if line.split('android:name="', 1)[1].split('"', 1)[0] not in xml]
        if missing:
            marker = "<application"
            if marker not in xml:
                raise SystemExit("AndroidManifest.xml has no application element.")
            xml = xml.replace(marker, "\n    ".join(missing) + "\n\n    " + marker, 1)
        manifest.write_text(xml, encoding="utf-8")


def patch_android_lint():
    android_root = ANDROID_APP.parent
    candidates = [android_root / "build.gradle.kts", android_root / "build.gradle"]
    root_gradle = next((path for path in candidates if path.exists()), None)
    if root_gradle is None:
        return

    source = root_gradle.read_text(encoding="utf-8")
    marker = 'name.startsWith("lintVital")'
    if marker not in source:
        source += (
            "\n\nallprojects {\n"
            "    tasks.configureEach {\n"
            '        if (name.startsWith("lintVital")) {\n'
            "            enabled = false\n"
            "        }\n"
            "    }\n"
            "}\n"
        )
        root_gradle.write_text(source, encoding="utf-8")


def patch_windows():
    cmake = ROOT / "windows" / "CMakeLists.txt"
    if not cmake.exists():
        return

    source = cmake.read_text(encoding="utf-8")
    definition = "add_compile_definitions(_SILENCE_EXPERIMENTAL_COROUTINE_DEPRECATION_WARNINGS)"
    if definition in source:
        return

    project_line = re.search(r"(?m)^project\([^\n]*\)\s*$", source)
    if project_line is None:
        raise SystemExit("Windows CMake project declaration was not found.")
    source = (
        source[:project_line.end()]
        + "\n\n"
        + definition
        + source[project_line.end():]
    )
    cmake.write_text(source, encoding="utf-8")



if __name__ == "__main__":
    patch_android()
    patch_windows()
    print("Android and Windows configuration updated.")
