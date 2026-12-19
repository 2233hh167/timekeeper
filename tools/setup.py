import os
import pathlib
import subprocess
import wave
import struct
import math

main_path = pathlib.Path("lib/main.dart")
backup = pathlib.Path("/tmp/my_main.dart")
if main_path.exists():
    backup.write_text(main_path.read_text(encoding="utf-8"), encoding="utf-8")

subprocess.run(["flutter", "create", "--project-name", "timekeeper", "--platforms=android", "."], check=True)

if backup.exists():
    main_path.write_text(backup.read_text(encoding="utf-8"), encoding="utf-8")

subprocess.run(["flutter", "pub", "add", "flutter_tts", "alarm:^1.2.2", "permission_handler:^11.3.1", "speech_to_text", "shared_preferences", "android_alarm_manager_plus:^5.1.1"], check=True)
m = pathlib.Path("android/app/src/main/AndroidManifest.xml")
s = m.read_text(encoding="utf-8")
s = s.replace('android:label="timekeeper"', 'android:label="时间管家"')

if "RECORD_AUDIO" not in s:
    perms = [
        '<uses-permission android:name="android.permission.RECEIVE_BOOT_COMPLETED"/>',
        '<uses-permission android:name="android.permission.VIBRATE"/>',
        '<uses-permission android:name="android.permission.WAKE_LOCK"/>',
        '<uses-permission android:name="android.permission.USE_FULL_SCREEN_INTENT"/>',
        '<uses-permission android:name="android.permission.SCHEDULE_EXACT_ALARM"/>',
        '<uses-permission android:name="android.permission.USE_EXACT_ALARM"/>',
        '<uses-permission android:name="android.permission.POST_NOTIFICATIONS"/>',
        '<uses-permission android:name="android.permission.FOREGROUND_SERVICE"/>',
        '<uses-permission android:name="android.permission.FOREGROUND_SERVICE_SPECIAL_USE"/>',
        '<uses-permission android:name="android.permission.MODIFY_AUDIO_SETTINGS"/>',
        '<uses-permission android:name="android.permission.RECORD_AUDIO"/>',
        '<uses-permission android:name="android.permission.INTERNET"/>',
        '<uses-permission android:name="android.permission.REQUEST_IGNORE_BATTERY_OPTIMIZATIONS"/>',
        '<queries>',
        '<intent><action android:name="android.speech.RecognitionService"/></intent>',
        '<intent><action android:name="android.intent.action.TTS_SERVICE"/></intent>',
        '</queries>'
    ]
    s = s.replace("<application", "\n".join(perms) + "\n<application", 1)

if "showWhenLocked" not in s:
    s = s.replace(
        'android:name=".MainActivity"',
        'android:name=".MainActivity"\n            android:showWhenLocked="true"\n            android:turnScreenOn="true"',
        1
    )

m.write_text(s, encoding="utf-8")

g = pathlib.Path("android/app/build.gradle.kts")
gs = g.read_text(encoding="utf-8")
if "desugaring" not in gs:
    gs = gs.replace(
        "compileOptions {",
        "compileOptions {\n        isCoreLibraryDesugaringEnabled = true",
        1
    )
    gs += '\ndependencies {\n    coreLibraryDesugaring("com.android.tools:desugar_jdk_libs:2.1.4")\n}\n'
    g.write_text(gs, encoding="utf-8")
app_gradle = pathlib.Path("android/app/build.gradle.kts")
if app_gradle.exists():
    gs2 = app_gradle.read_text(encoding="utf-8")
    gs2 = gs2.replace("compileSdk = flutter.compileSdkVersion", "compileSdk = 37")
    gs2 = gs2.replace("compileSdkVersion = flutter.compileSdkVersion", "compileSdkVersion = 37")
    app_gradle.write_text(gs2, encoding="utf-8")
os.makedirs("assets", exist_ok=True)
with wave.open("assets/alarm.wav", "w") as w:
    w.setnchannels(1)
    w.setsampwidth(2)
    w.setframerate(44100)
    frames = []
    for i in range(44100):
        t = i / 44100.0
        freq = 660 if t < 0.5 else 880
        val = int(12000 * math.sin(2 * math.pi * freq * t))
        frames.append(struct.pack("<h", val))
    w.writeframes(b"".join(frames))

p = pathlib.Path("pubspec.yaml")
ps = p.read_text(encoding="utf-8")
if "assets/alarm.wav" not in ps:
    if "uses-material-design: true" in ps:
        ps = ps.replace(
            "uses-material-design: true",
            "uses-material-design: true\n  assets:\n    - assets/alarm.wav",
            1
        )
    else:
        ps += "\nflutter:\n  assets:\n    - assets/alarm.wav\n"
    p.write_text(ps, encoding="utf-8")

print("Setup done!")
import pathlib

settings_path = pathlib.Path("android/settings.gradle.kts")
if settings_path.exists():
    content = settings_path.read_text(encoding="utf-8")
    content = content.replace('id("com.android.application") version "8.7.0"', 'id("com.android.application") version "9.1.1"')
    content = content.replace('id("org.jetbrains.kotlin.android") version "2.0.20"', 'id("org.jetbrains.kotlin.android") version "2.4.10"')
    settings_path.write_text(content, encoding="utf-8")

wrapper_path = pathlib.Path("android/gradle/wrapper/gradle-wrapper.properties")
if wrapper_path.exists():
    content = wrapper_path.read_text(encoding="utf-8")
    content = content.replace("gradle-8.10.2-bin.zip", "gradle-9.3.1-bin.zip")
    wrapper_path.write_text(content, encoding="utf-8")

props_path = pathlib.Path("android/gradle.properties")
if props_path.exists():
    ps = props_path.read_text(encoding="utf-8")
    if "android.builtInKotlin=false" not in ps:
        ps += "\nandroid.builtInKotlin=false\n"
    props_path.write_text(ps, encoding="utf-8")

print("Android toolchain versions upgraded.")
# 直接将阿里云镜像写入 settings.gradle.kts，并清空旧仓库，避免冲突
settings_path = pathlib.Path("android/settings.gradle.kts")
if settings_path.exists():
    content = settings_path.read_text(encoding="utf-8")
    # 在 pluginManagement 的 repositories 块里添加镜像
    mirror_block = """
        maven { url = uri("https://maven.aliyun.com/repository/google") }
        maven { url = uri("https://maven.aliyun.com/repository/public") }
        maven { url = uri("https://maven.aliyun.com/repository/gradle-plugin") }
    """
    if "maven.aliyun.com" not in content:
        content = content.replace("repositories {", "repositories {" + mirror_block, 1)

    # 清空 dependencyResolutionManagement 下的旧仓库，并设为 PREFER_PROJECT 模式
    dep_block = """
dependencyResolutionManagement {
    repositoriesMode.set(RepositoriesMode.PREFER_PROJECT)
    repositories {
        repositories.clear()
        maven { url = uri("https://maven.aliyun.com/repository/google") }
        maven { url = uri("https://maven.aliyun.com/repository/public") }
        maven { url = uri("https://maven.aliyun.com/repository/gradle-plugin") }
    }
}
"""
    if "dependencyResolutionManagement" not in content:
        content += "\n" + dep_block
    else:
        # 如果已存在，就替换 repositoriesMode 和 repositories 部分
        import re
        content = re.sub(
            r'dependencyResolutionManagement\s*\{[^}]*repositoriesMode\.set\([^)]+\)[^}]*repositories\s*\{[^}]*\}',
            dep_block,
            content,
            flags=re.DOTALL
        )
    settings_path.write_text(content, encoding="utf-8")
    print("settings.gradle.kts updated with mirrors and PREFER_PROJECT mode.")
import re
for gradle_file in pathlib.Path.home().joinpath(".pub-cache/hosted/pub.dev").glob("alarm-*/android/build.gradle"):
    txt = gradle_file.read_text(encoding="utf-8")
    if "namespace" not in txt:
        ns = "com.example.alarm"
        manifest = gradle_file.parent / "src/main/AndroidManifest.xml"
        if manifest.exists():
            mm = re.search(r'package="([^"]+)"', manifest.read_text(encoding="utf-8"))
            if mm:
                ns = mm.group(1)
        txt = txt.replace("android {", f'android {{\n    namespace "{ns}"', 1)
        gradle_file.write_text(txt, encoding="utf-8")
        print(f"Namespace added: {gradle_file}")
for gradle_file in pathlib.Path.home().joinpath(".pub-cache/hosted/pub.dev").glob("flutter_fgbg-*/android/build.gradle"):
    txt = gradle_file.read_text(encoding="utf-8")
    txt = txt.replace("compileSdkVersion 29", "compileSdkVersion 33")
    txt = txt.replace("compileSdkVersion 28", "compileSdkVersion 33")
    txt = txt.replace("compileSdk 29", "compileSdk 33")
    txt = txt.replace("compileSdk 28", "compileSdk 33")
    gradle_file.write_text(txt, encoding="utf-8")
for gradle_file in pathlib.Path.home().joinpath(".pub-cache/hosted/pub.dev").glob("alarm-*/android/build.gradle"):
    txt = gradle_file.read_text(encoding="utf-8")
    txt = txt.replace("compileSdkVersion 33", "compileSdkVersion 37")
    txt = txt.replace("compileSdk 33", "compileSdk 37")
    gradle_file.write_text(txt, encoding="utf-8")
