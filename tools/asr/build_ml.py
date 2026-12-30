"""Build the arm64-only offscreen ML tests against the pinned Arm SDK."""
import hashlib
import os
from pathlib import Path
import subprocess

here = Path(__file__).resolve().parent
tools = here.parents[1] / ".toolchain"
base = tools / "asr"
sdk = base / "neural"
lib = sdk / "prebuilt_binaries/libngsdk_android_arm.so"
out = base / "arm64/libjh_ml_test.so"
sdk_hash = "aae66e04d2eb8f7528ef522fbae19a6741ecbcb0af684a99893fde690090aacc"


def build():
    if hashlib.sha256(lib.read_bytes()).hexdigest() != sdk_hash:
        raise RuntimeError("Unexpected Arm Neural Graphics SDK Android library")
    headers = sdk / "ffx-api/include/ffx_api"
    # Extract just the two public ABI descriptors; the rest of this header pulls
    # in private FidelityFX backend dependencies we do not build or call.
    vk = (headers / "vk/ffx_api_vk.h").read_text(encoding="utf8")
    abi = vk[vk.index("#define FFX_API_CREATE_CONTEXT_DESC_TYPE_BACKEND_VK "):
             vk.index("#define FFX_API_EFFECT_ID_FGSC_VK ")]
    (out.parent / "jh_ml_abi.h").write_text(abi, encoding="utf8")
    ndk = tools / "android-sdk/ndk" / os.getenv("JH_NDK_VERSION", "29.0.14206865")
    compiler = ndk / "toolchains/llvm/prebuilt/windows-x86_64/bin/clang++.exe"
    subprocess.run([compiler, "--target=aarch64-linux-android33", "-std=c++17",
                    "-O2", "-shared", "-fPIC", "-fvisibility=hidden", "-Wall", "-Wextra", "-Wno-missing-field-initializers",
                    "-Wl,--no-undefined,-z,max-page-size=16384,-soname,libjh_ml_test.so",
                    "-I", base / "Vulkan-Headers/include", "-I", headers, "-I", out.parent,
                    here / "ml_test.cpp", lib, "-lvulkan", "-llog", "-o", out], check=True)


if __name__ == "__main__":
    build()
