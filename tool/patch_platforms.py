#!/usr/bin/env python3
"""Adds what Ytunes needs to the Android and iOS projects `flutter create` makes:
the app's name, background playback (just_audio_background) and its permissions.
Run from the project's root after `flutter create`. Safe to run twice."""
import os
import plistlib
import re

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))


def android():
    manifest = os.path.join(ROOT, "android/app/src/main/AndroidManifest.xml")
    if not os.path.exists(manifest):
        return
    t = open(manifest, encoding="utf-8").read()
    t = re.sub(r'android:label="[^"]*"', 'android:label="Ytunes"', t, count=1)
    perms = [
        "android.permission.INTERNET",
        "android.permission.WAKE_LOCK",
        "android.permission.FOREGROUND_SERVICE",
        "android.permission.FOREGROUND_SERVICE_MEDIA_PLAYBACK",
        "android.permission.POST_NOTIFICATIONS",
    ]
    for p in perms:
        if p not in t:
            t = t.replace("<application", f'<uses-permission android:name="{p}"/>\n    <application', 1)
    if "com.ryanheise.audioservice.AudioService" not in t:
        services = """
        <service android:name="com.ryanheise.audioservice.AudioService"
            android:foregroundServiceType="mediaPlayback"
            android:exported="true">
            <intent-filter>
                <action android:name="android.media.browse.MediaBrowserService" />
            </intent-filter>
        </service>
        <receiver android:name="com.ryanheise.audioservice.MediaButtonReceiver"
            android:exported="true">
            <intent-filter>
                <action android:name="android.intent.action.MEDIA_BUTTON" />
            </intent-filter>
        </receiver>
    </application>"""
        t = t.replace("</application>", services, 1)
    open(manifest, "w", encoding="utf-8").write(t)

    # just_audio_background needs the activity to be audio_service's.
    for dirpath, _, files in os.walk(os.path.join(ROOT, "android/app/src/main")):
        for f in files:
            if f == "MainActivity.kt":
                path = os.path.join(dirpath, f)
                src = open(path, encoding="utf-8").read()
                pkg = re.search(r"^package\s+(\S+)", src, re.M).group(1)
                open(path, "w", encoding="utf-8").write(
                    f"package {pkg}\n\nimport com.ryanheise.audioservice.AudioServiceActivity\n\nclass MainActivity : AudioServiceActivity()\n"
                )
            elif f == "MainActivity.java":
                path = os.path.join(dirpath, f)
                src = open(path, encoding="utf-8").read()
                pkg = re.search(r"^package\s+([^;]+);", src, re.M).group(1)
                open(path, "w", encoding="utf-8").write(
                    f"package {pkg};\n\nimport com.ryanheise.audioservice.AudioServiceActivity;\n\npublic class MainActivity extends AudioServiceActivity {{}}\n"
                )


def ios():
    plist = os.path.join(ROOT, "ios/Runner/Info.plist")
    if not os.path.exists(plist):
        return
    with open(plist, "rb") as f:
        d = plistlib.load(f)
    d["CFBundleDisplayName"] = "Ytunes"
    d["CFBundleName"] = "Ytunes"
    modes = d.get("UIBackgroundModes", [])
    if "audio" not in modes:
        modes.append("audio")
    d["UIBackgroundModes"] = modes
    d["ITSAppUsesNonExemptEncryption"] = False
    with open(plist, "wb") as f:
        plistlib.dump(d, f)


if __name__ == "__main__":
    android()
    ios()
    print("patched Android and iOS projects")
