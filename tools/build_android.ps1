<#
.SYNOPSIS
  将 JHRail 打包为 Android release APK（arm64-v8a，非 Gradle 构建，直接使用预编译模板）。
.DESCRIPTION
  依赖：
  1. Godot 4.8.stable 编辑器/控制台程序（默认取项目根 godot_console.exe 或 WinGet Links）。
  2. 导出模板：%APPDATA%\Godot\export_templates\4.8.stable\android_release.apk（官方 tpz 内的
     templates/android_release.apk，可只按 HTTP Range 取这一个成员）。
  3. Android SDK（platform-tools、platforms;android-36、build-tools;36.1.0）与 JDK 17；
     Godot 编辑器设置 export/android/java_sdk_path、android_sdk_path、debug_keystore 需指向有效路径。
  4. 本脚本的 release 导出使用预设内 keystore/release 配置的调试证书签名，仅用于侧载试用，不是上架签名。
  用法：
     powershell -ExecutionPolicy Bypass -File tools\build_android.ps1
     powershell -ExecutionPolicy Bypass -File tools\build_android.ps1 -SkipImport -DeliverToDesktop
#>
[CmdletBinding()]
param(
  [string]$Godot = "",
  [string]$Preset = "Android",
  [switch]$SkipImport,
  [switch]$DeliverToDesktop,
  [string]$DeliverDir = ""
)

$ErrorActionPreference = 'Stop'
# Get-FileHash 在部分 PowerShell 5.1 环境里不可用（模块路径被上层进程改掉），这里用 .NET 自算。
function Get-Sha256Hex([string]$Path) {
  $sha = [System.Security.Cryptography.SHA256]::Create()
  $fs = [System.IO.File]::OpenRead($Path)
  try { $bytes = $sha.ComputeHash($fs) } finally { $fs.Dispose(); $sha.Dispose() }
  return (($bytes | ForEach-Object { $_.ToString('x2') }) -join '')
}
$root = Split-Path -Parent $PSScriptRoot
Set-Location -LiteralPath $root

function Find-Godot {
  if ($Godot) {
    if (Test-Path -LiteralPath $Godot) { return (Resolve-Path -LiteralPath $Godot).Path }
    throw "找不到指定的 Godot 程序: $Godot"
  }
  $cands = @(
    (Join-Path $root 'godot_console.exe'),
    (Join-Path $env:LOCALAPPDATA 'Microsoft\WinGet\Links\godot_console.exe'),
    (Join-Path $root 'godot.exe')
  )
  foreach ($c in $cands) {
    if (Test-Path -LiteralPath $c) { return (Resolve-Path -LiteralPath $c).Path }
  }
  throw "找不到 godot_console.exe / godot.exe，可用 -Godot 指定路径"
}

$godotExe = Find-Godot
$versionLine = ((& $godotExe --version 2>&1) | Select-Object -First 1).ToString().Trim()
if ($versionLine -notmatch '^4\.8\.stable') {
  Write-Warning "当前 Godot 版本为 $versionLine，导出模板按 4.8.stable 准备。"
}

# 模板查找顺序：%APPDATA% 标准位置 -> 项目内 .toolchain\appdata（2026-12-28 本机实际安装位置）
$tplCandidates = @(
  (Join-Path $env:APPDATA 'Godot\export_templates\4.8.stable'),
  (Join-Path $root '.toolchain\appdata\Godot\export_templates\4.8.stable')
)
$tplDir = $null
foreach ($cand in $tplCandidates) {
  if (Test-Path -LiteralPath (Join-Path $cand 'android_release.apk')) { $tplDir = $cand; break }
}
if (-not $tplDir) {
  throw ("缺少 Android 导出模板，已查找: " + ($tplCandidates -join '; ') + "`n" +
    "请从官方 Godot_v4.8-stable_export_templates.tpz 取出 templates/android_release.apk 放到上述任一目录。")
}
if ($tplDir -eq $tplCandidates[1]) {
  # 本机模板、Android SDK、JDK 17 与签名证书都配在项目内这份 APPDATA 里，整段打包沿用。
  $env:APPDATA = (Join-Path $root '.toolchain\appdata')
  Write-Host "      使用项目内 .toolchain\appdata 的导出模板与 Android SDK 配置"
}

$presetFile = Join-Path $root 'export_presets.cfg'
if (-not (Test-Path -LiteralPath $presetFile)) { throw "缺少 export_presets.cfg" }

# 版本号一律从 export_presets.cfg 对应预设里取，避免脚本内写死导致包名与文件名对不上。
# version/name 落在 [preset.N.options] 段里，所以按行扫描并沿用当前 preset 的名字。
$verName = ''
$features = ''
$tplRel = ''
$curPreset = ''
foreach ($line in Get-Content -LiteralPath $presetFile) {
  if ($line -match '^\[preset\.\d+\]') { $curPreset = ''; continue }
  if ($line -match '^name="([^"]+)"') { $curPreset = $Matches[1]; continue }
  if ($curPreset -ne $Preset) { continue }
  if (-not $verName -and $line -match '^version/name="([^"]+)"') { $verName = $Matches[1] }
  if (-not $features -and $line -match '^custom_features="([^"]*)"') { $features = $Matches[1] }
  if (-not $tplRel -and $line -match '^custom_template/release="([^"]*)"') { $tplRel = $Matches[1] }
}
if (-not $verName) { throw "export_presets.cfg 里找不到预设 $Preset 的 version/name" }
Write-Host "      预设版本：$verName"

# SGSR/ZeroFG 只在专门编译过的 Android 模板里存在（jh_zero_test + libjh_zerofg.so）。
# 预设声明了 jh_zero_test 却指向没有 ZeroFG 引擎的模板时直接失败，避免又出无 SGSR 的包。
if ($features -match 'jh_zero_test') {
  if (-not $tplRel) { throw "预设 $Preset 已声明 jh_zero_test，但没有 custom_template/release" }
  $tplPath = if ($tplRel.StartsWith('res://')) { Join-Path $root ($tplRel.Substring(6) -replace '/', '\') } else { $tplRel }
  if (-not (Test-Path -LiteralPath $tplPath)) { throw "找不到 Android 导出模板：$tplPath" }
  # The engine is compressed in the template. Check the actual ABI on both sides,
  # not just the presence of a .so filename in the ZIP directory.
  Add-Type -AssemblyName System.IO.Compression.FileSystem
  $tplZip = [IO.Compression.ZipFile]::OpenRead($tplPath)
  try {
    foreach ($lib in 'libgodot_android.so','libjh_zerofg.so','libjh_zerofg11.so') {
      $entry = $tplZip.GetEntry("lib/arm64-v8a/$lib")
      if (!$entry) { throw "Android 模板缺少 $lib" }
      $reader = [IO.StreamReader]::new($entry.Open(), [Text.Encoding]::ASCII, $false)
      try { $blob = $reader.ReadToEnd() } finally { $reader.Dispose() }
      if (!$blob.Contains('jh_zero_present_v8') -or !$blob.Contains('jh_zero_control') -or
          ($lib -eq 'libgodot_android.so' -and (!$blob.Contains('jh_graphics_boot_v1') -or !$blob.Contains('libjh_zerofg11.so')))) {
        throw "Android 模板 $lib 缺少启动恢复或插帧接口不匹配。请用 tools/asr/build.ps1 -BuildEngine -Control -ZeroTest 重建。"
      }
      $blob = $null
    }
  } finally { $tplZip.Dispose() }
  Write-Host "      SGSR/ZeroFG 引擎模板：$tplRel"
} else {
  Write-Warning "预设 $Preset 未启用 jh_zero_test：这个包不会有 SGSR/ZeroFG"
}

$outDir = if ($Preset -eq "Android ASR") { Join-Path $root "build\android-asr.30" } else { Join-Path $root ("build\android-" + $verName) }
New-Item -ItemType Directory -Force -Path $outDir | Out-Null
$log = Join-Path $outDir 'export.log'
$importLog = Join-Path $outDir 'import.log'
$outApk = Join-Path $outDir 'JHRail.apk'

# 清理上次产物，避免残留旧 APK / v4 签名 sidecar。
foreach ($stale in @($outApk, ($outApk + '.idsig'))) {
  if (Test-Path -LiteralPath $stale) { Remove-Item -LiteralPath $stale -Force }
}

if (-not $SkipImport) {
  Write-Host "[1/4] 导入资源（--headless --import）..."
  $oldEap = $ErrorActionPreference
  $ErrorActionPreference = 'Continue'
  & $godotExe --headless --path $root --import *> $importLog
  $importCode = $LASTEXITCODE
  $ErrorActionPreference = $oldEap
  if ($importCode -ne 0) { throw "资源导入失败（exit $importCode），详见 $importLog" }
} else {
  Write-Host "[1/4] 跳过资源导入"
}

# ImageTexture serialization needs a real rendering device, not the headless dummy.
& $godotExe --path $root --minimized --resolution 640x360 --script res://tools/bake_android_coaches.gd
if ($LASTEXITCODE -ne 0) { throw "Android coach mesh bake failed" }

if ($features -match 'jh_shared_default') {
  & $godotExe --path $root --minimized --resolution 640x360 --script res://tools/share_default.gd
  if ($LASTEXITCODE -ne 0) { throw "Xihe shared mesh verification failed" }
}

Write-Host "[2/4] 导出 Android release（preset: $Preset）..."
$oldEap = $ErrorActionPreference
$ErrorActionPreference = 'Continue'
$restoreSigning = @{}
try {
  if ($Preset -eq 'Android ASR') {
    # Reuse the Android signing configuration without copying it into the ASR preset.
    $options = ((Get-Content -Raw $presetFile) -split '\[preset\.1\.options\]')[1].Split('[')[0]
    foreach ($item in @('PATH','USER','PASSWORD')) {
      $key = "GODOT_ANDROID_KEYSTORE_RELEASE_$item"
      $suffix = if ($item -eq 'PATH') { '' } else { "_$item".ToLowerInvariant() }
      if (!$([Environment]::GetEnvironmentVariable($key)) -and $options -match "(?m)^keystore/release$suffix=`"([^`"]+)`"") {
        $restoreSigning[$key] = $null
        [Environment]::SetEnvironmentVariable($key,$Matches[1])
      }
    }
  }
  $exportOutput = & $godotExe --headless --path $root --export-release $Preset $outApk 2>&1
  $exportCode = $LASTEXITCODE
} finally {
  foreach ($key in $restoreSigning.Keys) { [Environment]::SetEnvironmentVariable($key,$null) }
}
$ErrorActionPreference = $oldEap
$exportOutput | Set-Content -LiteralPath $log -Encoding UTF8
if ($exportCode -ne 0) {
  Write-Host ($exportOutput -join "`n")
  throw "导出失败（exit $exportCode），详见 $log"
}
if (-not (Test-Path -LiteralPath $outApk)) {
  Write-Host ($exportOutput -join "`n")
  throw "导出命令结束但未生成 $outApk"
}

# Verify the actual release archive before signing checks and delivery.
Add-Type -AssemblyName System.IO.Compression.FileSystem
$archive = [IO.Compression.ZipFile]::OpenRead($outApk)
try {
  $xihe = 'default'
  if ($features -match 'jh_shared_default') {
    $xihe = 'default_shared'
    if ($archive.GetEntry('assets/assets/mobile_routes/default.res') -or !$archive.GetEntry('assets/assets/treegen_library.res')) { throw 'Bad shared route payload' }
  }
  foreach ($route in @($xihe, 'blank')) {
    $entry = $archive.GetEntry("assets/assets/mobile_routes/$route.res")
    if (-not $entry -or $entry.Length -eq 0) { throw "Missing packaged route $route" }
  }
  foreach ($entry in $archive.Entries) {
    if ($entry.FullName -match '^assets/(tools/|assets/mobile_routes/(jinghu_2000|xihe_10m))' -or $entry.FullName -match '/offline_scenery\.gd') {
      throw "Disallowed route payload $($entry.FullName)"
    }
  }
} finally {
  $archive.Dispose()
}

Write-Host "[3/4] 校验 APK 签名与包信息..."
$esFile = Join-Path $env:APPDATA 'Godot\editor_settings-4.8.tres'
$sdkPath = $env:ANDROID_HOME
if (-not $sdkPath -and (Test-Path -LiteralPath $esFile)) {
  $m = Select-String -LiteralPath $esFile -Pattern '^export/android/android_sdk_path = "([^"]+)"' | Select-Object -First 1
  if ($m) { $sdkPath = $m.Matches[0].Groups[1].Value }
}
$javaHome = $env:JAVA_HOME
if (-not $javaHome -and (Test-Path -LiteralPath $esFile)) {
  $m = Select-String -LiteralPath $esFile -Pattern '^export/android/java_sdk_path = "([^"]+)"' | Select-Object -First 1
  if ($m) { $javaHome = $m.Matches[0].Groups[1].Value }
}
if ($sdkPath -and (Test-Path -LiteralPath $sdkPath)) {
  $bt = Get-ChildItem -LiteralPath (Join-Path $sdkPath 'build-tools') -Directory | Sort-Object Name -Descending | Select-Object -First 1
  if ($bt) {
    $apksigner = Join-Path $bt.FullName 'apksigner.bat'
    $aapt2 = Join-Path $bt.FullName 'aapt2.exe'
    $oldJava = $env:JAVA_HOME
    if ($javaHome) { $env:JAVA_HOME = $javaHome }
    $verifyEap = $ErrorActionPreference
    $ErrorActionPreference = 'Continue'
    try {
      if (Test-Path -LiteralPath $apksigner) {
        & $apksigner verify --print-certs $outApk 2>&1 | Select-Object -First 6 | ForEach-Object { Write-Host "  $_" }
        if ($LASTEXITCODE -ne 0) { throw "apksigner 校验失败" }
      }
      if (Test-Path -LiteralPath $aapt2) {
        & $aapt2 dump badging $outApk 2>$null | Where-Object { $_ -match "^(package:|application-label:|native-code:|launchable-activity:)" } | Select-Object -First 4 | ForEach-Object { Write-Host "  $_" }
      }
    } finally {
      $ErrorActionPreference = $verifyEap
      $env:JAVA_HOME = $oldJava
    }
  }
} else {
  Write-Warning "未找到 Android SDK，跳过 apksigner / aapt2 校验。"
}

Write-Host "[4/4] 输出文件："
$apkInfo = Get-Item -LiteralPath $outApk
$hash = Get-Sha256Hex $apkInfo.FullName
Write-Host ("{0,-20} {1,10:N2} MB  ({2:N0} bytes)  SHA256 {3}" -f $apkInfo.Name, ($apkInfo.Length / 1MB), $apkInfo.Length, $hash)
Write-Host ("输出目录: {0}" -f $outDir)

if ($DeliverToDesktop) {
  if (-not $DeliverDir) {
    $DeliverDir = Join-Path ([Environment]::GetFolderPath('Desktop')) ('JHRail-Android-' + (Get-Date).ToString('MMdd'))
  }
  if (-not [System.IO.Path]::IsPathRooted($DeliverDir)) {
    $DeliverDir = Join-Path ([Environment]::GetFolderPath('Desktop')) $DeliverDir
  }
  New-Item -ItemType Directory -Force -Path $DeliverDir | Out-Null
  $dest = Join-Path $DeliverDir ("JHRail-android-" + $verName + ".apk")
  Copy-Item -LiteralPath $outApk -Destination $dest -Force
  $destHash = Get-Sha256Hex $dest
  if ($destHash -ne $hash) { throw "Desktop 副本 SHA256 与导出 APK 不一致" }
  Write-Host ("已交付: {0}  (SHA256 一致)" -f $dest)
}


