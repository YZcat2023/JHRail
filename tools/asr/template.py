from pathlib import Path
from zipfile import ZipFile, ZIP_DEFLATED, ZIP_STORED
import hashlib, sys

base = Path(__file__).resolve().parents[2] / ".toolchain"
release = base / "appdata/Godot/export_templates/4.8.stable/android_release.apk"
libs = base / "asr/godot/platform/android/java/lib/libs/release/arm64-v8a"
target = base / "asr/arm64" / ("android_control.apk" if "--control" in sys.argv else "android_gentle.apk" if "--gentle" in sys.argv else "android_asr.apk")
replace = {"lib/arm64-v8a/"+name: (libs/name).read_bytes()
           for name in ("libgodot_android.so", "libc++_shared.so")}
if "--ml-test" in sys.argv and "--ml-engine" in sys.argv:
    replace["lib/arm64-v8a/libgodot_android.so"] = Path(sys.argv[sys.argv.index("--ml-engine")+1]).read_bytes()
if "--zero-test" in sys.argv and "--zero-engine" in sys.argv:
    replace["lib/arm64-v8a/libgodot_android.so"] = Path(sys.argv[sys.argv.index("--zero-engine")+1]).read_bytes()
engine = replace["lib/arm64-v8a/libgodot_android.so"]
if b"JHRail Arm ASR: Vulkan dispatch OK" not in engine:
    raise RuntimeError("Missing ASR code in engine")
extra = {}
if "--zero-test" in sys.argv:
    if "--ml-test" in sys.argv or "--control" not in sys.argv or b"JH_ML_LAYERS" in engine:
        raise RuntimeError("ZeroFG requires a separate Android control engine without ML emulation")
    if not all(marker in engine for marker in (b"jh_zero_present_v8", b"jh_zero_control", b"JH_ZERO_DEVICE", b"libjh_zerofg11.so", b"jh_graphics_boot_v1")):
        raise RuntimeError("Missing ZeroFG driver hooks")
    import build_zero
    build_zero.build()
    compat = build_zero.build(legacy=True)
    extra["lib/arm64-v8a/" + compat.name] = compat.read_bytes()
    extra["assets/licenses/SGSR-LICENSE.txt"] = Path(__file__).with_name("SGSR-LICENSE.txt").read_bytes()
    target = base / "asr/arm64/android_zero_test.apk"
    extra["lib/arm64-v8a/" + build_zero.out.name] = build_zero.out.read_bytes()
    extra["assets/licenses/ZeroFG-Apache-2.0.txt"] = (build_zero.src/"LICENSE").read_bytes()
    extra["assets/licenses/ZeroFG-NOTICE.txt"] = (
        "ZeroFG — frame generation for mobile GPUs\nhttps://github.com/ZeroFGLabs/ZeroFG\n"
        "Copyright 2026 hy300leosquizz and the ZeroFG contributors\n"
        f"Version: 1.3.0 (commit {build_zero.pin})\nUsed under: Apache-2.0\nLocal changes: separate Vulkan 1.1 backend with legacy barriers and recompiled shaders; JHRail handles scheduling and compositing\n"
    ).encode()
elif b"jh_zero_present" in engine:
    raise RuntimeError("Refusing to place ZeroFG engine in non-ZeroFG template")
if "--ml-test" in sys.argv:
    if b"JH_ML_LAYERS" not in engine or "--control" not in sys.argv:
        raise RuntimeError("ML test requires the instrumented test engine")
    target = base / "asr/arm64/android_ml_test.apk"
    import build_ml
    if b"jh_ml_test" not in engine:
        raise RuntimeError("Missing ML self-test binding")
    build_ml.build()
    for path in (build_ml.lib, build_ml.out):
        extra["lib/arm64-v8a/" + path.name] = path.read_bytes()
    extra["assets/licenses/Arm_NG_SDK.txt"] = (build_ml.sdk/"LICENSES/MIT.txt").read_bytes()
    extra["assets/licenses/Arm_models.txt"] = (
        "Arm NSS 1.0.1 and NFRU 2.0.0 - Arm AI Model Community License v1.0 (PRE-1154)\n"
        "https://huggingface.co/Arm/neural-frame-rate-upscaling/blob/main/Arm_AI_Model_Community_License_v1_0_PRE-1154.pdf\n"
    ).encode()
    for layer in ("Graph", "Tensor"):
        name = f"libVkLayer_{layer}.so"
        blob = (base/"asr/mb"/layer.lower()/name).read_bytes()
        if blob[:5] != b"\x7fELF\x02" or blob[18:20] != b"\xb7\x00" or f"VK_LAYER_ML_{layer}_Emulation".encode() not in blob:
            raise RuntimeError("Invalid Android layer: " + name)
        extra["lib/arm64-v8a/"+name] = blob
    for license_path in ("ml-emulation/LICENSES/Apache-2.0.txt", "SPIRV-Tools/LICENSE", "SPIRV-Headers/LICENSE",
                         "SPIRV-Cross/LICENSE", "glslang/LICENSE.txt", "Vulkan-Headers/LICENSE.md", "json/LICENSE.MIT"):
        extra["assets/licenses/" + license_path.split("/")[0] + ".txt"] = (base/"asr"/license_path).read_bytes()
with ZipFile(release) as src, ZipFile(target, "w") as dst:
    assert replace.keys() <= set(src.namelist())
    for info in src.infolist():
        if info.filename.startswith("lib/") and not info.filename.startswith("lib/arm64-v8a/"):
            continue
        dst.writestr(info, replace[info.filename] if info.filename in replace else src.read(info))
    dst.write(base/"asr/godot/thirdparty/swappy-frame-pacing/LICENSE", "assets/swappy_license.txt", ZIP_DEFLATED)
    dst.write(base/"asr/arm/LICENSES/MIT.txt", "assets/arm_asr_license.txt", ZIP_DEFLATED)
    for name, data in extra.items():
        dst.writestr(name, data, ZIP_STORED if name.endswith(".so") else ZIP_DEFLATED)
with ZipFile(target) as apk:
    assert apk.testzip() is None
    for name, data in {**replace, **extra}.items():
        assert apk.read(name) == data
print(target, hashlib.sha256(engine).hexdigest())
