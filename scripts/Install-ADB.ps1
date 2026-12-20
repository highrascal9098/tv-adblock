param(
    [Parameter(Mandatory = $true)]
    [string]$TvIp,
    [int]$Port = 5555,
    [string]$ApkDir = (Join-Path (Split-Path $PSScriptRoot -Parent) 'apks')
)

$ErrorActionPreference = 'Stop'
$ProgressPreference = 'SilentlyContinue'
$ApkDir = [System.IO.Path]::GetFullPath($ApkDir)

function Find-Adb {
    $command = Get-Command adb.exe -ErrorAction SilentlyContinue
    if ($command) { return $command.Source }
    $candidates = @(
        (Join-Path $env:LOCALAPPDATA 'Android\Sdk\platform-tools\adb.exe'),
        'C:\platform-tools\adb.exe'
    )
    foreach ($candidate in $candidates) {
        if (Test-Path $candidate) { return $candidate }
    }
    return $null
}

$adb = Find-Adb
if (-not $adb) {
    $tools = Join-Path $env:LOCALAPPDATA 'tv-adblock-tools'
    New-Item -ItemType Directory -Force -Path $tools | Out-Null
    $zip = Join-Path $tools 'platform-tools.zip'
    Write-Host 'adb was not found. Downloading Android platform-tools...'
    Invoke-WebRequest -Uri 'https://dl.google.com/android/repository/platform-tools-latest-windows.zip' -OutFile $zip -UseBasicParsing
    Expand-Archive -Path $zip -DestinationPath $tools -Force
    $adb = Join-Path $tools 'platform-tools\adb.exe'
    if (-not (Test-Path $adb)) { throw 'Failed to provision adb.' }
}
Write-Host "Using adb: $adb"

$apks = @()
foreach ($name in @('SmartTube.apk', 'AdGuardTV.apk')) {
    $path = Join-Path $ApkDir $name
    if (Test-Path $path) {
        $apks += $path
    } else {
        Write-Warning "Missing $name (run Get-APKs.ps1 first)."
    }
}
if ($apks.Count -eq 0) { throw "No APKs found in $ApkDir." }

$target = "$TvIp`:$Port"
Write-Host "Connecting to $target ..."
& $adb connect $target | Out-Host
Start-Sleep -Seconds 2

$devices = & $adb devices
$line = $devices | Where-Object { $_ -match [regex]::Escape($target) }
if (-not $line) {
    throw "adb could not connect to $target. Is Network debugging enabled and the TV awake on the same network?"
}
if ($line -match 'unauthorized') {
    throw "The TV reports 'unauthorized'. Accept the 'Allow USB debugging' prompt on the TV, then run this again."
}
if ($line -match 'offline') {
    throw "The TV is 'offline' to adb. Toggle Network debugging off/on on the TV and reconnect."
}

foreach ($apk in $apks) {
    Write-Host "Installing $(Split-Path $apk -Leaf) ..."
    & $adb -s $target install -r $apk | Out-Host
}

Write-Host ''
Write-Host 'Done. On the TV:'
Write-Host '  1. Open "AdGuard for Android TV" and press Enable, then accept the VPN prompt.'
Write-Host '  2. Open SmartTube from the app row and sign in to YouTube.'
Write-Host '  3. Optional: Settings > Accounts & Sign In > your profile > Apps only mode.'
