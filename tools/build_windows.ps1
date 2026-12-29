<#
.SYNOPSIS
  将 JHRail 打包为 Windows x86_64 release 主程序与 DLSS 运行库（PCK 已内嵌）。
.DESCRIPTION
  依赖：
  1. Godot 4.8.stable 编辑器/控制台程序（默认取项目根 godot_console.exe 或 WinGet Links）。
  2. 导出模板目录 %APPDATA%\Godot\export_templates\4.8.stable\，内含
     windows_release_x86_64.exe 与 windows_release_x86_64_console.exe。
     若本机没有模板，请从国内镜像下载 Godot_v4.8-stable_export_templates.tpz 后解压这两个文件，
     并在同目录写入 version.txt（内容为 4.8.stable）。
  用法（在项目根或任意目录均可）：
     powershell -ExecutionPolicy Bypass -File tools\build_windows.ps1
     powershell -ExecutionPolicy Bypass -File tools\build_windows.ps1 -SkipImport
#>
[CmdletBinding()]
param(
  [string]$Godot = "",
  [string]$Preset = "Windows Desktop",
  [switch]$SkipImport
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
  $cmd = Get-Command godot_console.exe -ErrorAction SilentlyContinue
  if ($cmd) { return $cmd.Source }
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
  if (Test-Path -LiteralPath (Join-Path $cand 'windows_release_x86_64.exe')) { $tplDir = $cand; break }
}
if (-not $tplDir) {
  throw ("缺少 Windows 导出模板，已查找: " + ($tplCandidates -join '; ') + "`n" +
    "请从国内镜像下载 Godot_v4.8-stable_export_templates.tpz 后，把其中的 templates/windows_release_x86_64.exe 与 " +
    "templates/windows_release_x86_64_console.exe 解压到上述任一目录。")
}
$appdataOverride = $null
if ($tplDir -eq $tplCandidates[1]) { $appdataOverride = (Join-Path $root '.toolchain\appdata') }

$presetFile = Join-Path $root 'export_presets.cfg'
if (-not (Test-Path -LiteralPath $presetFile)) { throw "缺少 export_presets.cfg" }

$outDir = Join-Path $root 'build\windows'
New-Item -ItemType Directory -Force -Path $outDir | Out-Null
$log = Join-Path $outDir 'export.log'
$importLog = Join-Path $outDir 'import.log'
$outExe = Join-Path $outDir 'JHRail-windows-0.3.0.exe'
$addon = Join-Path $root 'addons/latency_upscaling'
$manifest = Get-Content "$addon/nvidia_runtime.json" -Raw | ConvertFrom-Json
$lock = Get-Content "$addon/nvidia_runtime.lock.json" -Raw | ConvertFrom-Json
$dll = 'godot_latency_upscaling.windows.template_release.x86_64.dll'
foreach ($item in $manifest.export_files) {
  if ((Get-Sha256Hex "$addon/bin/nvidia/$item") -ne $lock.files.$item.sha256) { throw "Invalid NVIDIA file: $item" }
}

if (-not $SkipImport) {
  Write-Host "[1/3] 导入资源（--headless --import）..."
  $oldEap = $ErrorActionPreference
  $ErrorActionPreference = 'Continue'
  & $godotExe --headless --path $root --import *> $importLog
  $importCode = $LASTEXITCODE
  $ErrorActionPreference = $oldEap
  if ($importCode -ne 0) { throw "资源导入失败（exit $importCode），详见 $importLog" }
} else {
  Write-Host "[1/3] 跳过资源导入"
}

Write-Host "[2/3] 导出 Windows release（preset: $Preset）..."
$oldEap = $ErrorActionPreference
$ErrorActionPreference = 'Continue'
if ($appdataOverride) {
  Write-Host "      导出模板位于项目内 .toolchain\appdata，本次导出临时把 APPDATA 指向该目录"
}
$savedAppData = $env:APPDATA
if ($appdataOverride) { $env:APPDATA = $appdataOverride }
$exportOutput = & $godotExe --headless --path $root --export-release $Preset $outExe 2>&1
$exportCode = $LASTEXITCODE
if ($appdataOverride) { $env:APPDATA = $savedAppData }
$ErrorActionPreference = $oldEap
$exportOutput | Set-Content -LiteralPath $log -Encoding UTF8
if ($exportCode -ne 0) {
  Write-Host ($exportOutput -join "`n")
  throw "导出失败（exit $exportCode），详见 $log"
}
if (-not (Test-Path -LiteralPath $outExe)) {
  Write-Host ($exportOutput -join "`n")
  throw "导出命令结束但未生成 $outExe"
}

if (-not (Select-String -Quiet -SimpleMatch 'res://addons/latency_upscaling/latency_upscaling.gdextension' -Path "$root/.godot/extension_list.cfg")) { throw 'Missing DLSS registration' }
if ((Get-Sha256Hex "$addon/bin/$dll") -ne (Get-Sha256Hex "$outDir/$dll")) { throw 'Missing or wrong DLSS release extension' }
$runtime = Join-Path $outDir 'nvidia'
New-Item -ItemType Directory -Force -Path $runtime | Out-Null
foreach ($item in $manifest.export_files) {
  Copy-Item -LiteralPath "$addon/bin/nvidia/$item" -Destination $runtime -Force
  if ((Get-Sha256Hex "$runtime/$item") -ne $lock.files.$item.sha256) { throw "Bad copy: $item" }
}
Copy-Item "$addon/LICENSE" "$outDir/DLSS-addon-LICENSE.txt" -Force
Copy-Item "$addon/THIRD_PARTY_NOTICES.md" $outDir -Force
Copy-Item "$root/addons/True_Ray_Tracing/LICENSE.txt" "$outDir/True_Ray_Tracing-LICENSE.txt" -Force
Write-Host "[3/3] 输出文件："
$files = Get-ChildItem -LiteralPath $outDir -File | Where-Object { $_.Extension -in '.exe', '.pck' } | Sort-Object Name
$total = 0
foreach ($f in $files) {
  $total += $f.Length
  $hash = Get-Sha256Hex $f.FullName
  Write-Host ("{0,-20} {1,10:N2} MB  SHA256 {2}" -f $f.Name, ($f.Length / 1MB), $hash)
}
Write-Host ("合计: {0:N2} MB  输出目录: {1}" -f ($total / 1MB), $outDir)
