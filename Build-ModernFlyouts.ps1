# Builds TQ Flyouts from this folder and installs it for the current user.
$ErrorActionPreference = 'Stop'
Set-Location $PSScriptRoot

Write-Host "`n=== TQ Flyouts - build & install ===`n" -ForegroundColor Green

# 1. Make sure the .NET 9 (or newer) SDK is installed
function Test-DotNetSdk {
    try { $v = (& dotnet --list-sdks) 2>$null } catch { return $false }
    return [bool]($v | Where-Object { [int]($_.Split('.')[0]) -ge 9 })
}
if (-not (Test-DotNetSdk)) {
    Write-Host "Installing the .NET 9 SDK (one-time, from Microsoft via winget)..." -ForegroundColor Yellow
    winget install --id Microsoft.DotNet.SDK.9 -e --accept-package-agreements --accept-source-agreements
    $env:Path = [Environment]::GetEnvironmentVariable('Path','Machine') + ';' + [Environment]::GetEnvironmentVariable('Path','User')
    if (-not (Test-DotNetSdk)) { throw "The .NET SDK still isn't available. Close this window, open a new one and run BUILD.bat again." }
}

# 2. Pick the right build for this PC
$arch = if ($env:PROCESSOR_ARCHITECTURE -eq 'ARM64') { 'arm64' } else { 'x64' }
$installDir = Join-Path $env:LOCALAPPDATA 'Programs\ModernFlyouts'

# Stop a running copy so the exe can be replaced
Get-Process ModernFlyouts -ErrorAction SilentlyContinue | Stop-Process -Force

Write-Host "Building ($arch). The first build downloads packages and takes a few minutes..." -ForegroundColor Yellow
dotnet publish .\ModernFlyouts\ModernFlyouts.csproj -c Release -r "win-$arch" -p:Platform=$arch `
    --self-contained true -p:PublishReadyToRun=true -p:PublishSingleFile=true -p:IncludeNativeLibrariesForSelfExtract=true `
    -o $installDir
if ($LASTEXITCODE -ne 0) { throw "Build failed - copy the red error text above and send it to Claude." }

# 3. Start Menu shortcut (and tidy away the one with the old name)
$old = Join-Path ([Environment]::GetFolderPath('Programs')) 'ModernFlyouts.lnk'
if (Test-Path $old) { Remove-Item $old }
$exe = Join-Path $installDir 'ModernFlyouts.exe'
$lnk = Join-Path ([Environment]::GetFolderPath('Programs')) 'TQ Flyouts.lnk'
$sh = (New-Object -ComObject WScript.Shell).CreateShortcut($lnk)
$sh.TargetPath = $exe; $sh.WorkingDirectory = $installDir; $sh.Save()

Write-Host "`nDone! Installed to $installDir" -ForegroundColor Green
Write-Host "Starting TQ Flyouts. Turn on 'Run at startup' in its settings if you want it every boot.`n"
Start-Process $exe
