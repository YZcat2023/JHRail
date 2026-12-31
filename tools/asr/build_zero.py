"""Build the pinned ZeroFG core and JHRail's Android-only presentation bridge."""
from pathlib import Path
import os
import subprocess as sp
import sys

here = Path(__file__).resolve().parent
base = here.parents[1] / ".toolchain/asr"
src = base / "ZeroFG"
pin = "3103dd4a2ade73c3128c6431c5c07c92577fe9c3"
out = base / "arm64/libjh_zerofg.so"
ndk = base.parent / "android-sdk/ndk" / os.getenv("JH_NDK_VERSION", "29.0.14206865")
cmake = base / "mltools/cmake/data/bin/cmake.exe"
ninja = base / "mltools/bin/ninja.exe"
headers = base / "Vulkan-Headers/include"
obj = base / "zero-arm64"


def shaders():
    compiler = ndk / "shader-tools/windows-x86_64/glslc.exe"
    validate = compiler.with_name("spirv-val.exe")
    generated = []
    for stage in ("vert", "frag", "comp"):
        target = obj / ("resolve." + stage + ".spv")
        sp.run([compiler, "--target-env=vulkan1.1", "-O", here / ("zero_resolve."+stage), "-o", target], check=True)
        sp.run([validate, "--target-env", "vulkan1.1", target], check=True)
        blob = target.read_bytes()
        words = ",".join(hex(int.from_bytes(blob[i:i+4], "little")) for i in range(0, len(blob), 4))
        generated.append("constexpr uint32_t resolve_" + stage + "[] = {" + words + "};")
    (obj / "resolve_spv.h").write_text("\n".join(generated),encoding="ascii")


def build(core_only=False, legacy=False):
    source, directory, library = src, obj, out
    if legacy:
        import zero_legacy
        source = base/"zero11-source"
        directory = base/"zero11-arm64"
        library = out.with_name("libjh_zerofg11.so")
    if sp.check_output(["git", "-C", src, "rev-parse", "HEAD"], text=True).strip() != pin:
        raise RuntimeError("Expected ZeroFGLabs/ZeroFG at " + pin)
    if legacy:
        zero_legacy.prepare(src, source)
    sp.run([cmake, "-S", source, "-B", directory, "-G", "Ninja", f"-DCMAKE_MAKE_PROGRAM={ninja.as_posix()}",
            f"-DCMAKE_TOOLCHAIN_FILE={ndk.as_posix()}/build/cmake/android.toolchain.cmake",
            "-DCMAKE_BUILD_TYPE=Release", "-DANDROID_ABI=arm64-v8a", "-DANDROID_PLATFORM=android-33",
            "-DANDROID_STL=c++_shared", "-DZEROFG_PREBUILT_SHADERS=ON", "-DZEROFG_DF_DIRECT_RGBA8=ON",
            f"-DZEROFG_VULKAN_HEADERS_DIR={headers.as_posix()}",
            f"-DPython3_EXECUTABLE={Path(sys.executable).as_posix()}"], check=True)
    if legacy:
        zero_legacy.compile_variants(source, ndk)
    sp.run([ninja, "-C", directory, "zerofg"], check=True)
    if core_only:
        return
    obj.mkdir(exist_ok=True)
    shaders()
    cc = ndk / "toolchains/llvm/prebuilt/windows-x86_64/bin/clang++.exe"
    sp.run([cc, "--target=aarch64-linux-android33", "-std=c++20", "-O3", "-shared", "-fPIC",
            "-fvisibility=hidden", "-Wall", "-Wextra", "-Wno-missing-field-initializers",
            f"-Wl,--no-undefined,-z,max-page-size=16384,-soname,{library.name}",
            f"-DJH_ZERO_LEGACY={int(legacy)}",
            "-I", headers, "-I", obj, "-I", src / "include", here / "zero_present.cpp", directory / "libzerofg.a",
            "-lvulkan", "-llog", "-o", library], check=True)
    return library


if __name__ == "__main__":
    build("--core-only" in sys.argv)
