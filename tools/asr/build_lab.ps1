param([string]$Python = 'C:\Users\Administrator\AppData\Local\Programs\Python\Python312\python.exe')
$ErrorActionPreference='Stop'
$base=(Resolve-Path "$PSScriptRoot/../../.toolchain/asr").Path
$env:PYTHONPATH=$base
$env:PYTHONDONTWRITEBYTECODE='1'
if (!(Test-Path "$base/lab")) {
    git clone -q --local --no-hardlinks "$base/godot" "$base/lab"
    if ($LASTEXITCODE) { throw 'Local checkout failed' }
}
if ((git -C "$base/lab" rev-parse HEAD) -ne '6b1d9928daae3867beddb1110a99468b4b09cf34') { throw 'Unexpected lab baseline' }
& $Python -B "$PSScriptRoot/overlay.py" --lab --control
if ($LASTEXITCODE) { throw 'Lab overlay failed' }
Push-Location "$base/lab"
try {
    & $Python -B -m SCons platform=windows arch=x86_64 target=template_release d3d12=no accesskit=no optimize=none console=yes -j10
    if ($LASTEXITCODE) { throw 'Mobile lab build failed' }
} finally { Pop-Location }
