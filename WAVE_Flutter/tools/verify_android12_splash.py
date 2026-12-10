#!/usr/bin/env python3
"""Static Android 12+ / Flutter single-splash source check for WAVE Build 27."""
from pathlib import Path
import struct
import sys
import xml.etree.ElementTree as ET
import zlib

ROOT = Path(__file__).resolve().parents[1]
ANDROID = "{http://schemas.android.com/apk/res/android}"
PASS = []
FAIL = []

def check(name, condition, detail=""):
    (PASS if condition else FAIL).append((name, detail))

def parse_xml(path):
    try:
        return ET.parse(path).getroot()
    except Exception as exc:
        FAIL.append((str(path.relative_to(ROOT)), f"XML parse error: {exc}"))
        return None

v31 = ROOT / "android/app/src/main/res/values-v31/styles.xml"
base_styles = ROOT / "android/app/src/main/res/values/styles.xml"
manifest = ROOT / "android/app/src/main/AndroidManifest.xml"
colors = ROOT / "android/app/src/main/res/values/colors.xml"
transparent_png = ROOT / "android/app/src/main/res/drawable-nodpi/wave_splash_transparent.png"
app_dart = ROOT / "lib/app.dart"

v31_root = parse_xml(v31) if v31.exists() else None
base_root = parse_xml(base_styles) if base_styles.exists() else None
manifest_root = parse_xml(manifest) if manifest.exists() else None
colors_root = parse_xml(colors) if colors.exists() else None

def find_style(root, name):
    if root is None:
        return None
    for node in root.findall("style"):
        if node.get("name") == name:
            return node
    return None

def item_value(style, name):
    if style is None:
        return None
    for item in style.findall("item"):
        if item.get("name") == name:
            return (item.text or "").strip()
    return None

launch31 = find_style(v31_root, "LaunchTheme")
normal31 = find_style(v31_root, "NormalTheme")
launch_base = find_style(base_root, "LaunchTheme")
normal_base = find_style(base_root, "NormalTheme")

check("values-v31 LaunchTheme exists", launch31 is not None)
check("values-v31 NormalTheme exists", normal31 is not None)
check("base LaunchTheme exists", launch_base is not None)
check("base NormalTheme exists", normal_base is not None)
check("system splash background is WAVE color",
      item_value(launch31, "android:windowSplashScreenBackground") == "@color/wave_splash_background")
check("system splash icon is transparent asset",
      item_value(launch31, "android:windowSplashScreenAnimatedIcon") == "@drawable/wave_splash_transparent")
check("system splash icon animation is zero",
      item_value(launch31, "android:windowSplashScreenAnimationDuration") == "0")
check("system splash icon background matches",
      item_value(launch31, "android:windowSplashScreenIconBackgroundColor") == "@color/wave_splash_background")
check("NormalTheme keeps WAVE background",
      item_value(normal31, "android:windowBackground") == "@color/wave_splash_background")

color_value = None
if colors_root is not None:
    for c in colors_root.findall("color"):
        if c.get("name") == "wave_splash_background":
            color_value = (c.text or "").strip().upper()
check("WAVE splash color is pale white #F9FFFF", color_value == "#F9FFFF")

if manifest_root is not None:
    app = manifest_root.find("application")
    activity = app.find("activity") if app is not None else None
    check("launcher activity uses LaunchTheme",
          activity is not None and activity.get(ANDROID + "theme") == "@style/LaunchTheme")
    normal_meta = None
    if activity is not None:
        for meta in activity.findall("meta-data"):
            if meta.get(ANDROID + "name") == "io.flutter.embedding.android.NormalTheme":
                normal_meta = meta
                break
    check("Flutter NormalTheme metadata is wired",
          normal_meta is not None and normal_meta.get(ANDROID + "resource") == "@style/NormalTheme")
else:
    check("Manifest exists and parses", False)

# Verify the 1x1 transparent PNG (PNG color type 6 / RGBA, all alpha bytes zero).
png_ok = False
png_detail = "missing or invalid PNG"
if transparent_png.exists():
    data = transparent_png.read_bytes()
    try:
        if data[:8] == b"\x89PNG\r\n\x1a\n":
            pos, idat = 8, b""
            width = height = color_type = None
            while pos < len(data):
                length = struct.unpack(">I", data[pos:pos+4])[0]
                kind = data[pos+4:pos+8]
                chunk = data[pos+8:pos+8+length]
                pos += 12 + length
                if kind == b"IHDR":
                    width, height, bit_depth, color_type, _, _, _ = struct.unpack(">IIBBBBB", chunk)
                elif kind == b"IDAT":
                    idat += chunk
                elif kind == b"IEND":
                    break
            raw = zlib.decompress(idat)
            # The approved 1x1 asset should be a single unfiltered RGBA scanline.
            png_ok = width == 1 and height == 1 and color_type == 6 and len(raw) == 5 and raw[0] == 0 and raw[4] == 0
            png_detail = f"{width}x{height}, color_type={color_type}, alpha={raw[4] if len(raw) == 5 else 'unknown'}"
    except Exception as exc:
        png_detail = str(exc)
check("transparent system icon is 1x1 RGBA with alpha=0", png_ok, png_detail)

if app_dart.exists():
    app_text = app_dart.read_text(encoding="utf-8")
    check("Flutter app configures WaveSplashScreen once",
          app_text.count("home: WaveSplashScreen(") == 1)
else:
    check("Flutter app.dart exists", False)

for name, detail in PASS:
    print(f"PASS  {name}" + (f" — {detail}" if detail else ""))
for name, detail in FAIL:
    print(f"FAIL  {name}" + (f" — {detail}" if detail else ""))

print(f"\nSummary: {len(PASS)} passed, {len(FAIL)} failed.")
print("NOTE: static source verification only; Android 12+ physical cold-start/upgrade tests remain required.")
sys.exit(1 if FAIL else 0)
