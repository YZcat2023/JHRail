from pathlib import Path
from zipfile import ZipFile, ZIP_DEFLATED
import hashlib, sys

base = Path(__file__).resolve().parents[2] / ".toolchain"
release = base / "appdata/Godot/export_templates/4.8.stable/android_release.apk"
libs = base / "asr/godot/platform/android/java/lib/libs/release/arm64-v8a"
target = base / "asr/arm64" / ("android_control.apk" if "--control" in sys.argv else "android_gentle.apk" if "--gentle" in sys.argv else "android_asr.apk")
replace = {"lib/arm64-v8a/"+name: (libs/name).read_bytes()
           for name in ("libgodot_android.so", "libc++_shared.so")}
engine = replace["lib/arm64-v8a/libgodot_android.so"]
if b"JHRail Arm ASR: Vulkan dispatch OK" not in engine:
    raise RuntimeError("Missing ASR code in engine")
with ZipFile(release) as src, ZipFile(target, "w") as dst:
    assert replace.keys() <= set(src.namelist())
    for info in src.infolist():
        if info.filename.startswith("lib/") and not info.filename.startswith("lib/arm64-v8a/"):
            continue
        dst.writestr(info, replace[info.filename] if info.filename in replace else src.read(info))
    dst.write(base/"asr/godot/thirdparty/swappy-frame-pacing/LICENSE", "assets/swappy_license.txt", ZIP_DEFLATED)
    dst.write(base/"asr/arm/LICENSES/MIT.txt", "assets/arm_asr_license.txt", ZIP_DEFLATED)
with ZipFile(target) as apk:
    assert apk.testzip() is None
    for name, data in replace.items():
        assert apk.read(name) == data
print(target, hashlib.sha256(engine).hexdigest())
