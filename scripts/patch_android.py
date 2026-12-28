#!/usr/bin/env python3
"""Patch folder android/ hasil `flutter create` untuk Omegles.

Folder android/ tidak di-commit: template-nya tergantung versi Flutter,
jadi CI (dan dev lokal) men-generate-nya lalu menjalankan skrip ini.

    flutter create --platforms=android --org web.id.tofulabs \
        --project-name omegles /tmp/gen
    cp -r /tmp/gen/android ./android
    python3 scripts/patch_android.py

Yang diubah:
- AndroidManifest: label "Omegles", izin kamera/mic/internet.
  Signaling full Cloudflare wss/https, jadi cleartext tidak diizinkan.
- app/build.gradle.kts: minSdk 24.
"""

import re
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
MANIFEST = ROOT / "android/app/src/main/AndroidManifest.xml"
APP_GRADLE = ROOT / "android/app/build.gradle.kts"

PERMISSIONS = [
    "android.permission.INTERNET",
    "android.permission.ACCESS_NETWORK_STATE",
    "android.permission.CAMERA",
    "android.permission.RECORD_AUDIO",
    "android.permission.MODIFY_AUDIO_SETTINGS",
    "android.permission.BLUETOOTH_CONNECT",
]


def patch_manifest() -> None:
    text = MANIFEST.read_text()
    if 'android:label="Omegles"' not in text:
        text = re.sub(r'android:label="[^"]*"', 'android:label="Omegles"', text, count=1)
    missing = [p for p in PERMISSIONS if p not in text]
    if missing:
        tags = "\n".join(
            f'    <uses-permission android:name="{p}"/>' for p in missing
        )
        text = text.replace("    <application", tags + "\n    <application", 1)
    MANIFEST.write_text(text)


def patch_gradle() -> None:
    text = APP_GRADLE.read_text()
    text = text.replace("minSdk = flutter.minSdkVersion", "minSdk = 24")
    if "abiFilters" not in text:
        # Universal HP saja (32-bit + 64-bit), buang x86_64 emulator.
        text = text.replace(
            "minSdk = 24",
            'minSdk = 24\n        ndk { abiFilters += listOf("armeabi-v7a", "arm64-v8a") }',
            1,
        )
    APP_GRADLE.write_text(text)


def main() -> int:
    for path in (MANIFEST, APP_GRADLE):
        if not path.exists():
            print(f"tidak ketemu: {path} — generate android/ dulu", file=sys.stderr)
            return 1
    patch_manifest()
    patch_gradle()
    print("android/ ter-patch: label, izin, minSdk 24")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
