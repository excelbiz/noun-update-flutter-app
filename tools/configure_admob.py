#!/usr/bin/env python3
"""Add SDK metadata to a generated Flutter runner, without enabling live ads."""
import argparse
import os
import plistlib
import re
import xml.etree.ElementTree as ET
from pathlib import Path

parser = argparse.ArgumentParser(description=__doc__)
parser.add_argument("platform", choices=["android", "ios"])
args = parser.parse_args()
platform = args.platform
demo = "ca-app-pub-3940256099942544~" + {
    "android": "3347511713", "ios": "1458002511"
}[platform]
app_id = os.environ.get("ADMOB_" + platform.upper() + "_APP_ID") or demo
if not re.fullmatch(r"ca-app-pub-[0-9]{16}~[0-9]{10}", app_id):
    raise SystemExit("Expected a valid AdMob app ID (with ~), not a banner ad unit ID.")

if platform == "android":
    android_ns = "http://schemas.android.com/apk/res/android"
    tools_ns = "http://schemas.android.com/tools"
    a = "{" + android_ns + "}"
    t = "{" + tools_ns + "}"
    ET.register_namespace("android", android_ns)
    ET.register_namespace("tools", tools_ns)
    path = Path("android/app/src/main/AndroidManifest.xml")
    document = ET.parse(path)
    root = document.getroot()
    app = root.find("application")
    if app is None:
        raise SystemExit("Expected a Flutter Android application manifest.")
    for key, value in {
        "com.google.android.gms.ads.APPLICATION_ID": app_id,
        "com.google.android.gms.ads.DELAY_APP_MEASUREMENT_INIT": "true",
    }.items():
        node = next((n for n in app.findall("meta-data") if n.get(a + "name") == key), None)
        if node is None:
            node = ET.SubElement(app, "meta-data", {a + "name": key})
        node.set(a + "value", value)

    # The News banner does not require the advertising identifier.
    key = "com.google.android.gms.permission.AD_ID"
    existing = next((n for n in root.findall("uses-permission") if n.get(a + "name") == key), None)
    if existing is None:
        existing = ET.Element("uses-permission", {a + "name": key})
        root.insert(0, existing)
    existing.set(t + "node", "remove")
    ET.indent(document)
    document.write(path, encoding="utf-8", xml_declaration=True)
else:
    path = Path("ios/Runner/Info.plist")
    data = plistlib.loads(path.read_bytes())
    data["GADApplicationIdentifier"] = app_id
    data["GADDelayAppMeasurementInit"] = True
    path.write_bytes(plistlib.dumps(data))
