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


def prepare_pacer():
    """Keep upstream untouched. Generate a marked local header for the Android test."""
    original = src / "include/zerofg/inline_pacer.h"
    text = original.read_text(encoding="utf8")
    old = "const uint64_t latency = std::min(kLatencyCapNs, NeedPercentile());"
    hold = "b_vsync + period_ns_ <= issue_ns + kLatencyCapNs"
    if text.count(old) != 1 or text.count(hold) != 1:
        raise RuntimeError("ZeroFG pacer changed; review the Android deadline adjustment")
    text = text.replace(old, """// JHRail: on slow sources the measured GPU tail can itself consume
    // the entire 100ms budget. Allow bounded room for the intermediate
    // vsyncs, not a fixed extra delay. Keep the normal budget at >=25 fps.
    const uint64_t extra_ns = typical > 40000000ull ?
        std::min<uint64_t>(80000000ull, 2 * (typical - 40000000ull)) : 0;
    const uint64_t budget_ns = kLatencyCapNs + extra_ns;
    const uint64_t latency = std::min(budget_ns, NeedPercentile());""")
    text = text.replace(hold, "b_vsync + period_ns_ <= issue_ns + budget_ns")
    local = obj / "jh-include/zerofg/inline_pacer.h"
    local.parent.mkdir(parents=True, exist_ok=True)
    local.write_text("// Modified by JHRail: adaptive low-rate deadline, 100-180 ms.\n" + text,
                     encoding="utf8", newline="\n")


def build(core_only=False):
    if sp.check_output(["git", "-C", src, "rev-parse", "HEAD"], text=True).strip() != pin:
        raise RuntimeError("Expected ZeroFGLabs/ZeroFG at " + pin)
    sp.run([cmake, "-S", src, "-B", obj, "-G", "Ninja", f"-DCMAKE_MAKE_PROGRAM={ninja.as_posix()}",
            f"-DCMAKE_TOOLCHAIN_FILE={ndk.as_posix()}/build/cmake/android.toolchain.cmake",
            "-DCMAKE_BUILD_TYPE=Release", "-DANDROID_ABI=arm64-v8a", "-DANDROID_PLATFORM=android-33",
            "-DANDROID_STL=c++_shared", "-DZEROFG_PREBUILT_SHADERS=ON", "-DZEROFG_DF_DIRECT_RGBA8=ON",
            f"-DZEROFG_VULKAN_HEADERS_DIR={headers.as_posix()}",
            f"-DPython3_EXECUTABLE={Path(sys.executable).as_posix()}"], check=True)
    sp.run([ninja, "-C", obj, "zerofg"], check=True)
    if core_only:
        return
    prepare_pacer()
    cc = ndk / "toolchains/llvm/prebuilt/windows-x86_64/bin/clang++.exe"
    sp.run([cc, "--target=aarch64-linux-android33", "-std=c++20", "-O3", "-shared", "-fPIC",
            "-fvisibility=hidden", "-Wall", "-Wextra", "-Wno-missing-field-initializers",
            "-Wl,--no-undefined,-z,max-page-size=16384,-soname,libjh_zerofg.so",
            "-I", headers, "-I", obj / "jh-include", "-I", src / "include", here / "zero_present.cpp", obj / "libzerofg.a",
            "-lvulkan", "-llog", "-o", out], check=True)


if __name__ == "__main__":
    build("--core-only" in sys.argv)
