param([string]$Python = 'python3', [switch]$BuildEngine, [switch]$Gentle, [switch]$Control, [switch]$MLTest, [switch]$ZeroTest)
if ($Gentle -and $Control) { throw "Choose one ASR profile" }
$profileArgs = @()
if ($ZeroTest) {
    if (!$Control -or !$BuildEngine -or $MLTest) { throw "ZeroTest requires -Control -BuildEngine without -MLTest" }
    $profileArgs += "--zero-test"
}
if ($MLTest) {
    if (!$Control -or !$BuildEngine) { throw "MLTest requires -Control -BuildEngine" }
    $profileArgs += "--ml-test"
}
if ($Control) { $profileArgs += "--control" }
if ($Gentle) { $profileArgs += "--gentle" }
$ErrorActionPreference = 'Stop'
$root = (Resolve-Path "$PSScriptRoot/../..").Path
$base = "$root/.toolchain/asr"
$env:ANDROID_HOME = "$root/.toolchain/android-sdk"
$env:PYTHONPATH = $base
$env:PYTHONDONTWRITEBYTECODE = '1'
$ndk = "$env:ANDROID_HOME/ndk/29.0.14206865"
$bin = "$ndk/toolchains/llvm/prebuilt/windows-x86_64/bin"
$arm = "$base/arm"
$godot = "$base/godot"
$build = "$base/arm64"
function CheckRevision($dir, $expected) {
    if ((git -C $dir rev-parse HEAD) -ne $expected) { throw "Unexpected upstream: $dir" }
    if ($dir -eq $arm -and (git -C $dir status --porcelain --untracked-files=no)) { throw "Modified upstream: $dir" }
}
CheckRevision $arm '0501f490bd9946a2e1806b5363d7ab8a9a6a5e0a'
CheckRevision $godot '6b1d9928daae3867beddb1110a99468b4b09cf34'
New-Item -ItemType Directory -Force $build | Out-Null
$env:TMP = $env:TEMP = "D:/TempFiles/$(Get-Date -Format yyyyMMdd-HHmm)-ASR"
New-Item -ItemType Directory -Force $env:TMP | Out-Null
Write-Host $env:TMP
# Keep upstream clean. Android clang also defines __linux__.
$overlay = "$build/include/host/backends/vk"
New-Item -ItemType Directory -Force $overlay | Out-Null
$header = Get-Content -Raw "$arm/include/host/backends/vk/ffxm_vk.h"
$header.Replace('#if defined(__linux__)', '#if defined(__linux__) && !defined(__ANDROID__)').Replace('<Volk/volk.h>', '<volk/volk.h>').Replace('<host/ffxm_interface.h>', '"../../../../../arm/include/host/ffxm_interface.h"') | Set-Content "$overlay/ffxm_vk.h" -Encoding ascii
$blobs = "$arm/src/backends/shared/blob_accessors"
# Android only. ASR samples neighbouring pixels between fullscreen passes.
$vk = (Get-Content -Raw "$arm/src/backends/vk/ffxm_vk.cpp").Replace("`r`n","`n")
function ReplaceOnce([string]$from, [string]$to) {
    if ($vk.IndexOf($from) -lt 0 -or $vk.IndexOf($from) -ne $vk.LastIndexOf($from)) { throw "ASR backend changed: $from" }
    $vk.Replace($from, $to)
}
$vk = ReplaceOnce 'return VK_ACCESS_SHADER_WRITE_BIT;' 'return VK_ACCESS_COLOR_ATTACHMENT_WRITE_BIT;'
$vk = ReplaceOnce 'return VK_PIPELINE_STAGE_FRAGMENT_SHADER_BIT;' 'return VK_PIPELINE_STAGE_COLOR_ATTACHMENT_OUTPUT_BIT;'
$vk = ReplaceOnce "case(FFXM_RESOURCE_STATE_PIXEL_COMPUTE_READ):`n        return VK_PIPELINE_STAGE_COMPUTE_SHADER_BIT;" "case(FFXM_RESOURCE_STATE_PIXEL_COMPUTE_READ):`n        return VK_PIPELINE_STAGE_COMPUTE_SHADER_BIT | VK_PIPELINE_STAGE_FRAGMENT_SHADER_BIT;"
$vk = ReplaceOnce 'VK_DEPENDENCY_BY_REGION_BIT, 0, nullptr' '0, 0, nullptr'
[IO.File]::WriteAllText("$build/ffxm_vk.cpp", $vk)
(Get-Content -Raw "$blobs/ffxm_fsr2_shaderblobs.cpp").Replace('memset(&outBlob,', 'memset(outBlob,') | Set-Content "$build/ffxm_fsr2_shaderblobs.cpp" -Encoding ascii
$includes = @('.', 'include', 'include/host', 'include/gpu', 'include/host/backends/vk',
    'src/components', 'src/backends/shared', 'src/backends/vk',
    'src/backends/shared/blob_accessors/prebuilt_shaders') | ForEach-Object { "-I$arm/$_" }
$flags = @('--target=aarch64-linux-android24','-std=c++20','-O2','-fPIC','-DNDEBUG','-DFFXM_FSR',
    '-DFFXM_VKLOADER_VOLK=1',"-I$build/include","-I$blobs","-I$godot/thirdparty","-I$godot/thirdparty/vulkan/include") + $includes
$objects = foreach ($source in Get-ChildItem "$arm/src" -Recurse -Filter '*.cpp') {
    $obj = "$build/$($source.BaseName).o"
    $inputFile = if ($source.Name -in @('ffxm_fsr2_shaderblobs.cpp','ffxm_vk.cpp')) { "$build/$($source.Name)" } else { $source.FullName }
    & "$bin/clang++.exe" @flags -c $inputFile -o $obj
    if ($LASTEXITCODE) { throw "Compile failed: $source" }
    $obj
}
& "$bin/llvm-ar.exe" rcs "$build/libarm_asr.a" @objects
if ($LASTEXITCODE) { throw 'Archive failed' }
& "$bin/clang.exe" --target=aarch64-linux-android24 -O2 -fPIC "-I$godot/thirdparty/vulkan/include" -c "$godot/thirdparty/volk/volk.c" -o "$build/volk.o"
if ($LASTEXITCODE) { throw 'Volk compile failed' }
& "$bin/clang++.exe" --target=aarch64-linux-android24 -shared '-Wl,--no-undefined,--whole-archive' "$build/libarm_asr.a" '-Wl,--no-whole-archive' "$build/volk.o" -ldl -llog -o "$build/libasr_link_test.so"
if ($LASTEXITCODE) { throw 'ASR link test failed' }
if ($BuildEngine) {
    $zip = "$base/swappy.zip"
    if (!(Test-Path $zip)) {
        curl.exe -fsSL https://github.com/godotengine/godot-swappy/releases/download/from-source-2025-01-31/godot-swappy.zip -o $zip
        if ($LASTEXITCODE) { throw 'Swappy download failed' }
    }
    if ((Get-FileHash $zip).Hash -ne '2DD05484DE29A3040106658D6F95915778FD71ABC3261130EADA6090ED1C153D') { throw 'Swappy SHA256 mismatch' }
    tar.exe xf $zip -C "$godot/thirdparty/swappy-frame-pacing" arm64-v8a/libswappy_static.a armeabi-v7a/libswappy_static.a x86/libswappy_static.a x86_64/libswappy_static.a
    if ($LASTEXITCODE) { throw 'Swappy extraction failed' }
    & $Python -B "$PSScriptRoot/overlay.py" @profileArgs
    if ($LASTEXITCODE) { throw "ASR overlay failed" }
    Push-Location $godot
    try {
        & $Python -B -m SCons platform=android target=template_release arch=arm64 swappy=yes production=no "-j$([Math]::Min(12,[Environment]::ProcessorCount))"
        if ($LASTEXITCODE) { throw 'Engine compile failed' }
        & $Python -B "$PSScriptRoot/template.py" @profileArgs
        if ($LASTEXITCODE) { throw "Template assembly failed" }
    } finally { Pop-Location }
}
