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

$tplDir = Join-Path $env:APPDATA 'Godot\export_templates\4.8.stable'
$tplApk = Join-Path $tplDir 'android_release.apk'
if (-not (Test-Path -LiteralPath $tplApk)) {
  throw ("缺少 Android 导出模板: $tplApk`n" +
    "请从官方 Godot_v4.8-stable_export_templates.tpz 取出 templates/android_release.apk 放到 $tplDir。")
}

$presetFile = Join-Path $root 'export_presets.cfg'
if (-not (Test-Path -LiteralPath $presetFile)) { throw "缺少 export_presets.cfg" }

$outDir = Join-Path $root 'build\android'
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

Write-Host "[2/4] 导出 Android release（preset: $Preset）..."
$oldEap = $ErrorActionPreference
$ErrorActionPreference = 'Continue'
$exportOutput = & $godotExe --headless --path $root --export-release $Preset $outApk 2>&1
$exportCode = $LASTEXITCODE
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
$hash = (Get-FileHash -LiteralPath $apkInfo.FullName -Algorithm SHA256).Hash
Write-Host ("{0,-20} {1,10:N2} MB  ({2:N0} bytes)  SHA256 {3}" -f $apkInfo.Name, ($apkInfo.Length / 1MB), $apkInfo.Length, $hash)
Write-Host ("输出目录: {0}" -f $outDir)

if ($DeliverToDesktop) {
  if (-not $DeliverDir) {
    $DeliverDir = Join-Path ([Environment]::GetFolderPath('Desktop')) ('JHRail-Android-' + (Get-Date).ToString('MMdd'))
  }
  New-Item -ItemType Directory -Force -Path $DeliverDir | Out-Null
  $dest = Join-Path $DeliverDir 'JHRail.apk'
  Copy-Item -LiteralPath $outApk -Destination $dest -Force
  $destHash = (Get-FileHash -LiteralPath $dest -Algorithm SHA256).Hash
  if ($destHash -ne $hash) { throw "Desktop 副本 SHA256 与导出 APK 不一致" }
  Write-Host ("已交付: {0}  (SHA256 一致)" -f $dest)
}