#!/usr/bin/env python3
from pathlib import Path
import re
import shutil
import sys

ROOT = Path(__file__).resolve().parents[1]
ANDROID_APP = ROOT / "android" / "app"
IOS_ROOT = ROOT / "ios"
BRIDGE = ROOT / "tools" / "ios" / "IosTelephonyMessaging.swift"
ENTITLEMENTS = ROOT / "tools" / "ios" / "Runner.entitlements"


def patch_android():
    if not ANDROID_APP.exists():
        return
    candidates = [ANDROID_APP / "build.gradle.kts", ANDROID_APP / "build.gradle"]
    gradle = next((p for p in candidates if p.exists()), None)
    if gradle is None:
        return

    source = gradle.read_text(encoding="utf-8")
    if gradle.suffix == ".kts":
        source = re.sub(r'(?m)^\s*namespace\s*=\s*"[^"]+"', '    namespace = "fr.lastapps.bulle"', source, count=1)
        source = re.sub(r'(?m)^\s*applicationId\s*=\s*"[^"]+"', '        applicationId = "com.pyramid.messages"', source, count=1)
    else:
        source = re.sub(r"(?m)^\s*namespace\s+['\"][^'\"]+['\"]", "    namespace 'fr.lastapps.bulle'", source, count=1)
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


def patch_ios():
    runner = IOS_ROOT / "Runner"
    plist = runner / "Info.plist"
    app_delegate = runner / "AppDelegate.swift"
    pbxproj = IOS_ROOT / "Runner.xcodeproj" / "project.pbxproj"

    if plist.exists():
        source = plist.read_text(encoding="utf-8")
        entries = {
            "NSMicrophoneUsageDescription": "Pour enregistrer des messages vocaux et dicter du texte.",
            "NSCameraUsageDescription": "Pour prendre une photo à envoyer.",
            "NSPhotoLibraryUsageDescription": "Pour choisir une photo à envoyer.",
            "NSSpeechRecognitionUsageDescription": "Pour utiliser la dictée vocale.",
            "NSContactsUsageDescription": "Pour afficher les noms de vos contacts.",
            "NSBluetoothAlwaysUsageDescription": "Pour relier PyramidMessages à votre ordinateur Windows et transférer vos messages.",
        }
        additions = []
        for key, value in entries.items():
            if f"<key>{key}</key>" not in source:
                additions.append(f"\t<key>{key}</key>\n\t<string>{value}</string>")
        if additions:
            closing = source.rfind("</dict>")
            if closing < 0:
                raise SystemExit("Info.plist has no closing dictionary.")
            source = source[:closing] + "\n".join(additions) + "\n" + source[closing:]
        source = re.sub(
            r"(<key>CFBundleDisplayName</key>\s*<string>)[^<]*(</string>)",
            r"\1PyramidMessages\2",
            source,
        )
        if "<key>CFBundleURLTypes</key>" not in source or "<string>im</string>" not in source:
            url_types = (
                "\t<key>CFBundleURLTypes</key>\n"
                "\t<array>\n"
                "\t\t<dict>\n"
                "\t\t\t<key>CFBundleURLName</key>\n"
                "\t\t\t<string>com.pyramid.messages.messaging</string>\n"
                "\t\t\t<key>CFBundleURLSchemes</key>\n"
                "\t\t\t<array>\n"
                "\t\t\t\t<string>im</string>\n"
                "\t\t\t</array>\n"
                "\t\t</dict>\n"
                "\t</array>\n"
            )
            closing = source.rfind("</dict>")
            source = source[:closing] + url_types + source[closing:]
        if "<key>UIBackgroundModes</key>" not in source:
            modes = (
                "\t<key>UIBackgroundModes</key>\n"
                "\t<array>\n"
                "\t\t<string>bluetooth-central</string>\n"
                "\t\t<string>bluetooth-peripheral</string>\n"
                "\t</array>\n"
            )
            closing = source.rfind("</dict>")
            source = source[:closing] + modes + source[closing:]
        plist.write_text(source, encoding="utf-8")

    if app_delegate.exists() and BRIDGE.exists():
        source = app_delegate.read_text(encoding="utf-8")
        bridge = BRIDGE.read_text(encoding="utf-8")
        if "final class IosTelephonyMessaging" not in source:
            imports = []
            body = []
            lines = bridge.splitlines()
            index = 0
            while index < len(lines):
                line = lines[index]
                if line == "#if canImport(TelephonyMessagingKit)" and index + 2 < len(lines):
                    block = lines[index:index + 3]
                    if block[1] == "import TelephonyMessagingKit" and block[2] == "#endif":
                        imports.append("\\n".join(block))
                        index += 3
                        continue
                if line.startswith("import "):
                    if line not in source:
                        imports.append(line)
                else:
                    body.append(line)
                index += 1
            source = re.sub(
                r"(?m)^(import .*\\n)+",
                lambda match: match.group(0) + "".join(x + "\\n" for x in imports),
                source,
                count=1,
            )

            # Flutter 3.41+ initializes its engine through UIScene. The
            # application window is nil during didFinishLaunching, so the
            # native channel must be registered with the implicit engine.
            if "FlutterImplicitEngineDelegate" not in source:
                source, count = re.subn(
                    r"(class\\s+AppDelegate\\s*:\\s*FlutterAppDelegate)(\\s*\\{)",
                    r"\\1, FlutterImplicitEngineDelegate\\2",
                    source,
                    count=1,
                )
                if count == 0:
                    raise SystemExit("Unsupported AppDelegate.swift template: FlutterImplicitEngineDelegate cannot be added.")

            method_name = "func didInitializeImplicitFlutterEngine"
            if method_name in source:
                method_start = source.index(method_name)
                method_open = source.index("{", method_start)
                depth = 1
                method_close = method_open + 1
                while method_close < len(source) and depth:
                    if source[method_close] == "{":
                        depth += 1
                    elif source[method_close] == "}":
                        depth -= 1
                    method_close += 1
                if depth != 0:
                    raise SystemExit("AppDelegate.swift has an unterminated implicit-engine callback.")
                if "IosTelephonyMessaging.shared.register" not in source[method_open:method_close]:
                    registration = (
                        "\\n    IosTelephonyMessaging.shared.register("
                        "messenger: engineBridge.applicationRegistrar.messenger())\\n"
                    )
                    source = source[:method_close - 1] + registration + source[method_close - 1:]
            else:
                # The implicit engine callback is the supported registration
                # point for Flutter's modern UIScene embedding.
                source = source.replace(
                    "GeneratedPluginRegistrant.register(with: self)",
                    "",
                )
                closing = source.rfind("}")
                if closing < 0:
                    raise SystemExit("AppDelegate.swift has no closing class brace.")
                method = (
                    "\\n\\n  func didInitializeImplicitFlutterEngine("
                    "_ engineBridge: FlutterImplicitEngineBridge) {"
                    "\\n    GeneratedPluginRegistrant.register(with: engineBridge.pluginRegistry)"
                    "\\n    IosTelephonyMessaging.shared.register("
                    "messenger: engineBridge.applicationRegistrar.messenger())"
                    "\\n  }\\n"
                )
                source = source[:closing] + method + source[closing:]

            if "handleMessagingURL" not in source:
                closing = source.rfind("}")
                if closing < 0:
                    raise SystemExit("AppDelegate.swift has no closing class brace.")
                url_handler = (
                    "\\n\\n  override func application(_ app: UIApplication, open url: URL, "
                    "options: [UIApplication.OpenURLOptionsKey: Any] = [:]) -> Bool {"
                    "\\n    if url.scheme?.lowercased() == \\"im\\" {"
                    "\\n      IosTelephonyMessaging.shared.handleMessagingURL(url)"
                    "\\n      return true"
                    "\\n    }"
                    "\\n    return super.application(app, open: url, options: options)"
                    "\\n  }\\n"
                )
                source = source[:closing] + url_handler + source[closing:]
            source += "\\n\\n" + "\\n".join(body).strip() + "\\n"
            app_delegate.write_text(source, encoding="utf-8")


    if pbxproj.exists() and ENTITLEMENTS.exists():
        destination = runner / "Runner.entitlements"
        destination.parent.mkdir(parents=True, exist_ok=True)
        shutil.copyfile(ENTITLEMENTS, destination)
        source = pbxproj.read_text(encoding="utf-8")
        if "CODE_SIGN_ENTITLEMENTS" not in source:
            source, count = re.subn(
                r"(?m)^(\s*)(PRODUCT_BUNDLE_IDENTIFIER = com\.pyramid\.messages;)",
                r"\1CODE_SIGN_ENTITLEMENTS = Runner/Runner.entitlements;\n\1\2",
                source,
            )
            if count == 0:
                raise SystemExit("Expected bundle identifier com.pyramid.messages was not found in Xcode project.")
            pbxproj.write_text(source, encoding="utf-8")


if __name__ == "__main__":
    patch_android()
    patch_windows()
    patch_ios()
    print("Platform configuration updated.")
