param(
    [string]$Version = "1.3.0"
)

$ErrorActionPreference = "Stop"
$AppRoot = (Resolve-Path (Join-Path $PSScriptRoot "..")).Path
$Release = Join-Path $AppRoot "build\windows\x64\runner\Release"
$Backend = Join-Path $AppRoot "backend"
$Dist = Join-Path $AppRoot "dist"
$Stage = Join-Path $Dist "DATX-Studio-$Version"
$Zip = Join-Path $Dist "DATX-Studio-$Version-windows-x64.zip"

if (-not (Test-Path -LiteralPath (Join-Path $Release "datx_studio.exe"))) {
    throw "Flutter release executable was not created."
}
if (Test-Path -LiteralPath $Stage) {
    throw "Staging directory already exists: $Stage"
}

New-Item -ItemType Directory -Force -Path $Dist | Out-Null
New-Item -ItemType Directory -Path $Stage | Out-Null
Copy-Item -Path (Join-Path $Release "*") -Destination $Stage -Recurse -Force
Move-Item -LiteralPath (Join-Path $Stage "datx_studio.exe") -Destination (Join-Path $Stage "DATX Studio.exe")

$BackendStage = Join-Path $Stage "backend"
New-Item -ItemType Directory -Path $BackendStage | Out-Null
Copy-Item -LiteralPath (Join-Path $Backend "datx_png.py") -Destination $BackendStage
Copy-Item -LiteralPath (Join-Path $Backend "mx_proxy.py") -Destination $BackendStage
Copy-Item -Path (Join-Path $Backend "runtime") -Destination $BackendStage -Recurse -Force

$Readme = @"
DATX Studio $Version

运行 DATX Studio.exe。无需安装 Python、Mx 或联网。
请完整保留 data 及 backend 文件夹，不要只复制 EXE。

800 um 高通滤波是离线近似，不等同于 ZYGO Mx 官方计算。
论文中的 Sa、Sq、Sz 请以 Mx 结果为准。
"@
Set-Content -LiteralPath (Join-Path $Stage "使用说明.txt") -Value $Readme -Encoding utf8

if (Test-Path -LiteralPath $Zip) {
    Remove-Item -LiteralPath $Zip -Force
}
Compress-Archive -LiteralPath $Stage -DestinationPath $Zip -CompressionLevel Optimal

$Hash = (Get-FileHash -Algorithm SHA256 -LiteralPath $Zip).Hash.ToLowerInvariant()
Set-Content -LiteralPath (Join-Path $Dist "SHA256SUMS-$Version.txt") -Value "$Hash  $(Split-Path $Zip -Leaf)" -Encoding ascii
Write-Output $Zip
Write-Output "SHA256 $Hash"
