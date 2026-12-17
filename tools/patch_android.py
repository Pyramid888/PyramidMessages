#!/usr/bin/env python3
"""À lancer APRÈS `flutter create` : minSdk 26 + dépendances natives (WorkManager, ExifInterface)."""
import os, re, sys
root = os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", "android", "app")
path = next((os.path.join(root, f) for f in ("build.gradle.kts", "build.gradle") if os.path.exists(os.path.join(root, f))), None)
if not path:
    sys.exit("build.gradle introuvable : lancez d'abord `flutter create` (voir README).")
s = open(path, encoding="utf-8").read()
kts = path.endswith(".kts")
if "bulle-patched" in s:
    print("déjà patché"); sys.exit(0)
s = re.sub(r"minSdk(Version)?\s*=?\s*(flutter\.minSdkVersion|\d+)", "minSdk = 26" if kts else "minSdkVersion 26", s)
if kts:
    deps = '\n// bulle-patched\ndependencies {\n    implementation("androidx.core:core-ktx:1.15.0")\n    implementation("androidx.work:work-runtime:2.10.0")\n    implementation("androidx.exifinterface:exifinterface:1.3.7")\n}\n'
else:
    deps = "\n// bulle-patched\ndependencies {\n    implementation 'androidx.core:core-ktx:1.15.0'\n    implementation 'androidx.work:work-runtime:2.10.0'\n    implementation 'androidx.exifinterface:exifinterface:1.3.7'\n}\n"
open(path, "w", encoding="utf-8").write(s + deps)
print("OK :", path)

# ---- iOS : textes d'autorisation (image_picker, record, speech_to_text) ----
plist = os.path.join(root, "..", "..", "ios", "Runner", "Info.plist")
if os.path.exists(plist):
    t = open(plist, encoding="utf-8").read()
    add = {
        "NSMicrophoneUsageDescription": "Pour enregistrer des messages vocaux et dicter du texte.",
        "NSCameraUsageDescription": "Pour prendre une photo à envoyer.",
        "NSPhotoLibraryUsageDescription": "Pour choisir une photo à envoyer.",
        "NSSpeechRecognitionUsageDescription": "Pour la dictée vocale du clavier.",
        "NSContactsUsageDescription": "Pour afficher le nom de vos contacts.",
    }
    ins = "".join(f"\t<key>{k}</key>\n\t<string>{v}</string>\n" for k, v in add.items() if k not in t)
    if ins:
        t = t.replace("</dict>\n</plist>", ins + "</dict>\n</plist>")
        open(plist, "w", encoding="utf-8").write(t)
        print("OK : Info.plist")


# ---- iOS : pont TelephonyMessagingKit (UE, iOS 26) ----
appdel = os.path.join(root, "..", "..", "ios", "Runner", "AppDelegate.swift")
bridge = os.path.join(os.path.dirname(os.path.abspath(__file__)), "ios", "IosTelephonyMessaging.swift")
if os.path.exists(appdel) and os.path.exists(bridge):
    t = open(appdel, encoding="utf-8").read()
    if "IosTelephonyMessaging" not in t:
        reg_new = "GeneratedPluginRegistrant.register(with: engineBridge.pluginRegistry)"
        if "didInitializeImplicitFlutterEngine" in t and reg_new in t:
            t = t.replace(reg_new, reg_new + "\n    IosTelephonyMessaging.shared.register(messenger: engineBridge.applicationRegistrar.messenger())")
        else:
            legacy = "GeneratedPluginRegistrant.register(with: self)"
            t = t.replace(legacy, legacy + "\n    if let c = window?.rootViewController as? FlutterViewController { IosTelephonyMessaging.shared.register(messenger: c.binaryMessenger) }")
        t += "\n" + open(bridge, encoding="utf-8").read()
        open(appdel, "w", encoding="utf-8").write(t)
        print("OK : AppDelegate.swift (pont iOS)")


# ---- iOS : droit « Default Carrier Messaging App » SANS Xcode ----
import shutil
ios_dir = os.path.join(root, "..", "..", "ios")
ent_src = os.path.join(os.path.dirname(os.path.abspath(__file__)), "ios", "Runner.entitlements")
pbx = os.path.join(ios_dir, "Runner.xcodeproj", "project.pbxproj")
if os.path.exists(pbx) and os.path.exists(ent_src) and not os.environ.get('BULLE_NO_CARRIER'):
    shutil.copy(ent_src, os.path.join(ios_dir, "Runner", "Runner.entitlements"))
    t = open(pbx, encoding="utf-8").read()
    if "CODE_SIGN_ENTITLEMENTS" not in t:
        t = t.replace("PRODUCT_BUNDLE_IDENTIFIER = fr.lastapps.bulle;",
                      "CODE_SIGN_ENTITLEMENTS = Runner/Runner.entitlements;\n\t\t\t\tPRODUCT_BUNDLE_IDENTIFIER = fr.lastapps.bulle;")
        open(pbx, "w", encoding="utf-8").write(t)
        print("OK : droit carrier-messaging-app ajouté au projet iOS (sans Xcode)")


# ---- Nom affiché sur l'écran d'accueil iPhone ----
_plist = os.path.join(root, "..", "..", "ios", "Runner", "Info.plist")
if os.path.exists(_plist):
    _t = open(_plist, encoding="utf-8").read()
    import re as _re
    _t = _re.sub(r"(<key>CFBundleDisplayName</key>\s*<string>)[^<]*(</string>)", r"\1PyramidMessages\2", _t)
    open(_plist, "w", encoding="utf-8").write(_t)
    print("OK : nom affiché PyramidMessages (iOS)")
