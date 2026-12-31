"""Generate a separate Vulkan 1.1 ZeroFG source tree from the pinned release."""
import shutil
import subprocess as sp
import struct
from pathlib import Path

# Only single memory or single image dependencies occur in the pinned DF/HUD
# passes. Preserve ranges, layouts and ownership; widen split sync2 bits.
BARRIER = """
  PFN_vkCmdPipelineBarrier legacy_barrier = nullptr;
  static VkPipelineStageFlags stages(VkPipelineStageFlags2 value) {
    if (value & VK_PIPELINE_STAGE_2_BLIT_BIT) value |= VK_PIPELINE_STAGE_TRANSFER_BIT;
    return VkPipelineStageFlags(value);
  }
  static VkAccessFlags access11(VkAccessFlags2 value) {
    if (value & VK_ACCESS_2_SHADER_SAMPLED_READ_BIT) value |= VK_ACCESS_SHADER_READ_BIT;
    if (value & VK_ACCESS_2_SHADER_STORAGE_WRITE_BIT) value |= VK_ACCESS_SHADER_WRITE_BIT;
    return VkAccessFlags(value);
  }
  void barrier11(VkCommandBuffer cmd, const VkMemoryBarrier2 &b) {
    VkMemoryBarrier v{VK_STRUCTURE_TYPE_MEMORY_BARRIER, nullptr,
                      access11(b.srcAccessMask), access11(b.dstAccessMask)};
    legacy_barrier(cmd, stages(b.srcStageMask), stages(b.dstStageMask), 0,
                   1, &v, 0, nullptr, 0, nullptr);
  }
  void barrier11(VkCommandBuffer cmd, const VkImageMemoryBarrier2 &b) {
    VkImageMemoryBarrier v{VK_STRUCTURE_TYPE_IMAGE_MEMORY_BARRIER, nullptr,
      access11(b.srcAccessMask), access11(b.dstAccessMask), b.oldLayout, b.newLayout,
      b.srcQueueFamilyIndex, b.dstQueueFamilyIndex, b.image, b.subresourceRange};
    legacy_barrier(cmd, stages(b.srcStageMask), stages(b.dstStageMask), 0,
                   0, nullptr, 0, nullptr, 1, &v);
  }
"""


def patch(path, old, new, count=1):
    data = path.read_text(encoding="utf8")
    if data.count(old) != count:
        raise RuntimeError(f"ZeroFG 1.1 anchor mismatch: {path}: {old}")
    path.write_text(data.replace(old, new), encoding="utf8")


def prepare(src, dst):
    dst.mkdir(parents=True, exist_ok=True)
    for name in ("src", "include", "shaders"):
        shutil.copytree(src/name, dst/name, dirs_exist_ok=True)
    shutil.copyfile(src/"CMakeLists.txt", dst/"CMakeLists.txt")
    # Use upstream's exact variant names and flags, including phase / RGBA8.
    manifest = dst/"variants.txt"
    manifest.write_text("")
    patch(dst/"CMakeLists.txt", '  set(_output "${_zerofg_shader_output_dir}/${output_name}.h")',
          '  set(_output "${_zerofg_shader_output_dir}/${output_name}.h")\n'
          '  file(APPEND "${CMAKE_CURRENT_SOURCE_DIR}/variants.txt" "${subdir}/${source_name}|${output_name}|${symbol}|${ARGN}\\n")')
    dispatch = dst/"src/vulkan_dispatch.h"
    patch(dispatch, "  PFN_vkCmdPipelineBarrier2 cmd_pipeline_barrier_2 = nullptr;", BARRIER)
    patch(dispatch, 'cmd_pipeline_barrier_2 = reinterpret_cast<PFN_vkCmdPipelineBarrier2>(\n'
          '        get_device_proc_addr(device, "vkCmdPipelineBarrier2"));',
          'legacy_barrier = reinterpret_cast<PFN_vkCmdPipelineBarrier>(get_device_proc_addr(device, "vkCmdPipelineBarrier"));')
    for name in ("df/df_context.cc", "hud/hud_layer.cc"):
        path = dst/"src"/name
        patch(path, "dispatch_.cmd_pipeline_barrier_2(cmd, &dependency);",
              "dispatch_.barrier11(cmd, barrier);", 2)
        patch(path, "dispatch_.cmd_pipeline_barrier_2", "dispatch_.legacy_barrier")
    patch(dst/"src/df/df_context.cc", "VK_API_VERSION_1_3 || !capabilities_.synchronization2_enabled", "VK_API_VERSION_1_1")
    patch(dst/"src/zerofg.cc", "VK_API_VERSION_1_3 ||\n      !create_info.capabilities.synchronization2_enabled", "VK_API_VERSION_1_1")


def compile_variants(src, ndk):
    tools = ndk/"shader-tools/windows-x86_64"
    seen = set()
    for line in (src/"variants.txt").read_text().splitlines():
        shader, name, symbol, flags = line.split("|")
        args = [f for f in flags.split(";") if f]
        data = sp.check_output([tools/"glslc.exe", "--target-env=vulkan1.1", "-O",
                                *args, src/"shaders"/shader, "-o", "-"])
        sp.run([tools/"spirv-val.exe", "--target-env", "vulkan1.1", "-"], input=data, check=True)
        words = ",".join(hex(i) for i, in struct.iter_unpack("<I", data))
        target = src/"shaders/prebuilt/rc3"/(name+".h")
        target.write_text(f"#pragma once\n#include <cstdint>\ninline constexpr uint32_t {symbol}[] = {{{words}}};\n")
        seen.add(target)
    if seen != set((src/"shaders/prebuilt/rc3").glob("*.h")):
        raise RuntimeError("Vulkan 1.1 shader coverage mismatch")
    print(f"ZeroFG Vulkan 1.1: {len(seen)} shader variants validated")
