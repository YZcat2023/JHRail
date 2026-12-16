<#
.SYNOPSIS
  将 JHRail 打包为 Windows x86_64 release 单文件 JHRail.exe（PCK 已内嵌）。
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

$tplDir = Join-Path $env:APPDATA 'Godot\export_templates\4.8.stable'
$tplExe = Join-Path $tplDir 'windows_release_x86_64.exe'
if (-not (Test-Path -LiteralPath $tplExe)) {
  throw ("缺少 Windows 导出模板: $tplExe`n" +
    "请从国内镜像下载 Godot_v4.8-stable_export_templates.tpz 后，把其中的 templates/windows_release_x86_64.exe 与 " +
    "templates/windows_release_x86_64_console.exe 解压到 $tplDir，并写入 version.txt（内容 4.8.stable）。")
}

$presetFile = Join-Path $root 'export_presets.cfg'
if (-not (Test-Path -LiteralPath $presetFile)) { throw "缺少 export_presets.cfg" }

$outDir = Join-Path $root 'build\windows'
New-Item -ItemType Directory -Force -Path $outDir | Out-Null
$log = Join-Path $outDir 'export.log'
$importLog = Join-Path $outDir 'import.log'
$outExe = Join-Path $outDir 'JHRail.exe'

# 清理上次产物，避免切换内嵌/分离 PCK 后残留旧文件。
foreach ($stale in @($outExe, (Join-Path $outDir 'JHRail.pck'))) { if (Test-Path -LiteralPath $stale) { Remove-Item -LiteralPath $stale -Force } }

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
$exportOutput = & $godotExe --headless --path $root --export-release $Preset $outExe 2>&1
$exportCode = $LASTEXITCODE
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

Write-Host "[3/3] 输出文件："
$files = Get-ChildItem -LiteralPath $outDir -File | Where-Object { $_.Extension -in '.exe', '.pck' } | Sort-Object Name
$total = 0
foreach ($f in $files) {
  $total += $f.Length
  $hash = (Get-FileHash -LiteralPath $f.FullName -Algorithm SHA256).Hash
  Write-Host ("{0,-20} {1,10:N2} MB  SHA256 {2}" -f $f.Name, ($f.Length / 1MB), $hash)
}
Write-Host ("合计: {0:N2} MB  输出目录: {1}" -f ($total / 1MB), $outDir)
