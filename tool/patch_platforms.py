#!/usr/bin/env python3
"""Adds what Ytunes needs to the Android and iOS projects `flutter create` makes:
the app's name, background playback (just_audio_background) and its permissions.
Run from the project's root after `flutter create`. Safe to run twice."""
import os
import plistlib
import re

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))


# audio_service's activity, plus the visualizer: Android's Visualizer on the player's
# audio session, its FFT sent to Dart on "ytunes/visualizer".
MAIN_ACTIVITY = """package PKG

import android.media.audiofx.Visualizer
import android.os.Handler
import android.os.Looper
import com.ryanheise.audioservice.AudioServiceActivity
import io.flutter.embedding.engine.FlutterEngine
import android.content.Intent
import io.flutter.plugin.common.EventChannel
import io.flutter.plugin.common.MethodChannel

class MainActivity : AudioServiceActivity() {
    private var visualizer: Visualizer? = null
    private val main = Handler(Looper.getMainLooper())
    private var share: MethodChannel? = null

    // Text shared to Ytunes (Android's Share menu): a YouTube link to open.
    private fun sharedText(intent: Intent?): String? =
        if (intent?.action == Intent.ACTION_SEND) intent.getStringExtra(Intent.EXTRA_TEXT) else null

    override fun onNewIntent(intent: Intent) {
        super.onNewIntent(intent)
        sharedText(intent)?.let { share?.invokeMethod("shared", it) }
    }

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        val channel = MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "ytunes/share")
        share = channel
        channel.setMethodCallHandler { call, result ->
            if (call.method == "initial") result.success(sharedText(intent)) else result.notImplemented()
        }
        EventChannel(flutterEngine.dartExecutor.binaryMessenger, "ytunes/visualizer").setStreamHandler(object : EventChannel.StreamHandler {
            override fun onListen(arguments: Any?, events: EventChannel.EventSink) {
                val session = (arguments as? Number)?.toInt() ?: 0
                try {
                    visualizer?.release()
                    val v = Visualizer(session)
                    val range = Visualizer.getCaptureSizeRange()
                    v.captureSize = 256.coerceIn(range[0], range[1])
                    v.setDataCaptureListener(object : Visualizer.OnDataCaptureListener {
                        override fun onWaveFormDataCapture(vis: Visualizer?, waveform: ByteArray?, rate: Int) {}
                        override fun onFftDataCapture(vis: Visualizer?, fft: ByteArray?, rate: Int) {
                            if (fft != null) {
                                val copy = fft.copyOf()
                                main.post { events.success(copy) }
                            }
                        }
                    }, (Visualizer.getMaxCaptureRate() * 2 / 3), false, true)
                    v.enabled = true
                    visualizer = v
                } catch (e: Exception) {
                    events.error("visualizer", e.message, null)
                }
            }

            override fun onCancel(arguments: Any?) {
                visualizer?.release()
                visualizer = null
            }
        })
    }

    override fun onDestroy() {
        visualizer?.release()
        visualizer = null
        super.onDestroy()
    }
}
"""

AIRPLAY_SWIFT = """

/// The AirPlay button: the system's route picker, shown in Flutter as "ytunes/airplay".
class YtunesAirPlayFactory: NSObject, FlutterPlatformViewFactory {
    func create(withFrame frame: CGRect, viewIdentifier viewId: Int64, arguments args: Any?) -> FlutterPlatformView {
        return YtunesAirPlayView(frame: frame)
    }

    static func register(_ registry: FlutterPluginRegistry) {
        let r: FlutterPluginRegistrar? = registry.registrar(forPlugin: "YtunesAirPlay")
        r?.register(YtunesAirPlayFactory(), withId: "ytunes/airplay")
    }
}

class YtunesAirPlayView: NSObject, FlutterPlatformView {
    private let picker: AVRoutePickerView

    init(frame: CGRect) {
        picker = AVRoutePickerView(frame: frame)
        picker.tintColor = UIColor(white: 1, alpha: 0.75)
        picker.activeTintColor = UIColor.white
        picker.backgroundColor = .clear
        super.init()
    }

    func view() -> UIView {
        return picker
    }
}
"""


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
        # Recognize song, and the visualizer (Android's Visualizer needs it).
        "android.permission.RECORD_AUDIO",
        "android.permission.MODIFY_AUDIO_SETTINGS",
        # Finding Chromecasts (Bonjour / multicast DNS).
        "android.permission.CHANGE_WIFI_MULTICAST_STATE",
        "android.permission.ACCESS_WIFI_STATE",
        "android.permission.ACCESS_NETWORK_STATE",
    ]
    for p in perms:
        if p not in t:
            t = t.replace("<application", f'<uses-permission android:name="{p}"/>\n    <application', 1)
    if "ytunes-links" not in t:
        # YouTube links (Open with / supported links), ytunes:// links, and Share.
        hosts = "".join(f'<data android:host="{h}"/>' for h in ["music.youtube.com", "www.youtube.com", "youtube.com", "m.youtube.com", "youtu.be"])
        filters = f"""
            <!-- ytunes-links -->
            <intent-filter>
                <action android:name="android.intent.action.VIEW"/>
                <category android:name="android.intent.category.DEFAULT"/>
                <category android:name="android.intent.category.BROWSABLE"/>
                <data android:scheme="https"/>{hosts}
            </intent-filter>
            <intent-filter>
                <action android:name="android.intent.action.VIEW"/>
                <category android:name="android.intent.category.DEFAULT"/>
                <category android:name="android.intent.category.BROWSABLE"/>
                <data android:scheme="ytunes"/>
            </intent-filter>
            <intent-filter>
                <action android:name="android.intent.action.SEND"/>
                <category android:name="android.intent.category.DEFAULT"/>
                <data android:mimeType="text/plain"/>
            </intent-filter>
        </activity>"""
        t = t.replace("</activity>", filters, 1)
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

    # Release lint crashes on some plugins' sources (image_picker on current Android lint);
    # lint isn't what decides whether the app works, so it doesn't stop the build.
    for name in ("build.gradle.kts", "build.gradle"):
        gradle = os.path.join(ROOT, "android/app", name)
        if os.path.exists(gradle):
            g = open(gradle, encoding="utf-8").read()
            if "checkReleaseBuilds" not in g:
                g = re.sub(r"(\nandroid\s*\{)", "\\1\n    lint {\n        checkReleaseBuilds = false\n        abortOnError = false\n    }", g, count=1)
                open(gradle, "w", encoding="utf-8").write(g)

    # just_audio_background needs the activity to be audio_service's.
    for dirpath, _, files in os.walk(os.path.join(ROOT, "android/app/src/main")):
        for f in files:
            if f == "MainActivity.kt":
                path = os.path.join(dirpath, f)
                src = open(path, encoding="utf-8").read()
                pkg = re.search(r"^package\s+(\S+)", src, re.M).group(1)
                open(path, "w", encoding="utf-8").write(MAIN_ACTIVITY.replace("PKG", pkg))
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
    types = d.get("CFBundleURLTypes", [])
    if not any("ytunes" in t.get("CFBundleURLSchemes", []) for t in types):
        types.append({"CFBundleURLName": "io.github.hoailam331.ytunes", "CFBundleURLSchemes": ["ytunes"]})
    d["CFBundleURLTypes"] = types
    # app_links on iOS: don't let Flutter's own deep linking take the links.
    d["FlutterDeepLinkingEnabled"] = False
    d["NSLocalNetworkUsageDescription"] = "Ytunes looks for TVs and speakers with Chromecast on your Wi-Fi to play music on them."
    services = d.get("NSBonjourServices", [])
    for svc in ["_googlecast._tcp"]:
        if svc not in services:
            services.append(svc)
    d["NSBonjourServices"] = services
    # The phone serves downloaded songs to the TV over plain HTTP on the Wi-Fi.
    ats = d.get("NSAppTransportSecurity", {})
    ats["NSAllowsLocalNetworking"] = True
    d["NSAppTransportSecurity"] = ats
    d["NSPhotoLibraryUsageDescription"] = "Ytunes lets you pick a picture for your playlist's cover."
    d["NSCameraUsageDescription"] = "Ytunes lets you take a picture for your playlist's cover."
    d["NSMicrophoneUsageDescription"] = "Ytunes listens for a few seconds to recognize the song playing around you."
    with open(plist, "wb") as f:
        plistlib.dump(d, f)

    # The AirPlay button's native view, registered next to the plugins.
    delegate = os.path.join(ROOT, "ios/Runner/AppDelegate.swift")
    if os.path.exists(delegate):
        src = open(delegate, encoding="utf-8").read()
        if "YtunesAirPlayFactory" not in src:
            m = re.search(r"GeneratedPluginRegistrant\.register\(with:\s*([^)]+)\)", src)
            if m:
                reg = m.group(1).strip()
                src = src.replace(m.group(0), m.group(0) + f"\n    YtunesAirPlayFactory.register({reg})\n    YtunesAudio.register({reg})", 1)
                # Ytunes' own iPhone player (tool/ios_audio.swift): its imports at the top.
                audio = open(os.path.join(ROOT, "tool/ios_audio.swift"), encoding="utf-8").read()
                imports = [l for l in audio.splitlines() if l.startswith("import ")]
                body = "\n".join(l for l in audio.splitlines() if not l.startswith("import "))
                src = src.replace("import UIKit", "import UIKit\nimport AVKit\n" + "\n".join(imports), 1)
                src += AIRPLAY_SWIFT + body
                open(delegate, "w", encoding="utf-8").write(src)
            else:
                print("AppDelegate: no plugin registration found; AirPlay button left out")


if __name__ == "__main__":
    android()
    ios()
    print("patched Android and iOS projects")
