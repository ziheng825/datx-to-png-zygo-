param(
    [string]$Version = "1.3.0",
    [string]$RuntimeSource = ""
)

$ErrorActionPreference = "Stop"
$AppRoot = (Resolve-Path (Join-Path $PSScriptRoot "..")).Path
$Workspace = (Resolve-Path (Join-Path $AppRoot "..")).Path
$Backend = Join-Path $AppRoot "backend"
$VendoredRuntime = Join-Path $Backend "runtime"

if ($RuntimeSource) {
    $RuntimeSource = (Resolve-Path -LiteralPath $RuntimeSource).Path
    New-Item -ItemType Directory -Force -Path $VendoredRuntime | Out-Null
    Copy-Item -Path (Join-Path $RuntimeSource "*") -Destination $VendoredRuntime -Recurse -Force
} elseif (-not (Test-Path -LiteralPath (Join-Path $VendoredRuntime "python.exe"))) {
    throw "Python runtime not found. Pass -RuntimeSource with a portable Python runtime."
}

Push-Location $AppRoot
try {
    flutter pub get
    flutter analyze
    flutter test
    & (Join-Path $VendoredRuntime "python.exe") -B -X utf8 (Join-Path $PSScriptRoot "backend_smoke_test.py")
    flutter build windows --release
} finally {
    Pop-Location
}

$Release = Join-Path $AppRoot "build\windows\x64\runner\Release"
if (-not (Test-Path -LiteralPath (Join-Path $Release "datx_studio.exe"))) {
    throw "Flutter release executable was not created."
}

$Dist = Join-Path $AppRoot "dist"
$Stage = Join-Path $Dist "DATX-Studio"
$Zip = Join-Path $Dist "DATX-Studio-$Version-windows-x64.zip"
New-Item -ItemType Directory -Force -Path $Dist | Out-Null

$resolvedDist = [IO.Path]::GetFullPath($Dist)
$resolvedStage = [IO.Path]::GetFullPath($Stage)
if (-not $resolvedStage.StartsWith($resolvedDist, [StringComparison]::OrdinalIgnoreCase)) {
    throw "Refusing to clean a staging path outside dist: $resolvedStage"
}
if (Test-Path -LiteralPath $Stage) {
    Remove-Item -LiteralPath $Stage -Recurse -Force
}
New-Item -ItemType Directory -Path $Stage | Out-Null

Copy-Item -Path (Join-Path $Release "*") -Destination $Stage -Recurse -Force
Move-Item -LiteralPath (Join-Path $Stage "datx_studio.exe") -Destination (Join-Path $Stage "DATX Studio.exe")

$BackendStage = Join-Path $Stage "backend"
New-Item -ItemType Directory -Force -Path $BackendStage | Out-Null
Copy-Item -LiteralPath (Join-Path $Backend "datx_png.py") -Destination $BackendStage
Copy-Item -LiteralPath (Join-Path $Backend "mx_proxy.py") -Destination $BackendStage
Copy-Item -Path $VendoredRuntime -Destination $BackendStage -Recurse -Force

$Readme = @"
DATX Studio $Version

运行 DATX Studio.exe。无需安装 Python、Mx 或联网。
请完整保留 data、runtime 及 backend 文件夹，不要只复制 EXE。

800 um 高通滤波是离线近似，不等同于 ZYGO Mx 官方计算。
论文中的 Sa、Sq、Sz 请以 Mx 结果为准。
"@
Set-Content -LiteralPath (Join-Path $Stage "使用说明.txt") -Value $Readme -Encoding utf8

if (Test-Path -LiteralPath $Zip) {
    Remove-Item -LiteralPath $Zip -Force
}
Compress-Archive -LiteralPath $Stage -DestinationPath $Zip -CompressionLevel Optimal

$hash = (Get-FileHash -Algorithm SHA256 -LiteralPath $Zip).Hash.ToLowerInvariant()
Set-Content -LiteralPath (Join-Path $Dist "SHA256SUMS.txt") -Value "$hash  $(Split-Path $Zip -Leaf)" -Encoding ascii
Write-Output $Zip
Write-Output "SHA256 $hash"
