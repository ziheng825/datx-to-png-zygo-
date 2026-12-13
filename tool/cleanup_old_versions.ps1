param(
    [string]$KeepVersion = "1.3.0"
)

$ErrorActionPreference = "Stop"
$Workspace = (Resolve-Path (Join-Path $PSScriptRoot "..\..")).Path.TrimEnd("\")
$Dist = (Resolve-Path (Join-Path $Workspace "app\dist")).Path.TrimEnd("\")
$Keep = @(
    "DATX-Studio-$KeepVersion",
    "DATX-Studio-$KeepVersion-windows-x64.zip",
    "SHA256SUMS-$KeepVersion.txt"
)

$Removed = [System.Collections.Generic.List[string]]::new()
foreach ($Item in Get-ChildItem -LiteralPath $Dist -Force) {
    $Full = [IO.Path]::GetFullPath($Item.FullName)
    if (-not $Full.StartsWith($Dist + "\", [StringComparison]::OrdinalIgnoreCase)) {
        throw "Unsafe dist path: $Full"
    }
    if ($Keep -contains $Item.Name) {
        continue
    }
    if ($Item.PSIsContainer) {
        Remove-Item -LiteralPath $Full -Recurse -Force
    } else {
        Remove-Item -LiteralPath $Full -Force
    }
    $Removed.Add($Item.Name)
}

foreach ($Name in @("test_output", "app\test_data", "app\test_output")) {
    $Target = [IO.Path]::GetFullPath((Join-Path $Workspace $Name))
    if (-not $Target.StartsWith($Workspace + "\", [StringComparison]::OrdinalIgnoreCase)) {
        throw "Unsafe test path: $Target"
    }
    if (Test-Path -LiteralPath $Target) {
        Remove-Item -LiteralPath $Target -Recurse -Force
        $Removed.Add($Name)
    }
}

Write-Output "Removed:"
$Removed | Sort-Object
Write-Output ""
Write-Output "Remaining dist:"
Get-ChildItem -LiteralPath $Dist -Force |
    Select-Object Mode, Name, Length |
    Format-Table -AutoSize
