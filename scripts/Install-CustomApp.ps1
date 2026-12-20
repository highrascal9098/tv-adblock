param(
    [Parameter(Mandatory = $true)]
    [string]$TvIp,
    [int]$Port = 5555,
    [string]$ApkPath = ''
)

$ErrorActionPreference = 'Stop'
$ProgressPreference = 'SilentlyContinue'

if (-not $ApkPath) {
    $localCopy = Join-Path $PSScriptRoot 'TVAdBlock-debug.apk'
    $repoRoot = Split-Path $PSScriptRoot -Parent
    $repoApk = Join-Path $repoRoot 'apk\TVAdBlock-debug.apk'
    $buildOutput = Join-Path $repoRoot 'android\app\build\outputs\apk\debug\app-debug.apk'
    if (Test-Path $repoApk) { $ApkPath = $repoApk }
    elseif (Test-Path $buildOutput) { $ApkPath = $buildOutput }
    elseif (Test-Path $localCopy) { $ApkPath = $localCopy }
    else { $ApkPath = $repoApk }
}
$ApkPath = [System.IO.Path]::GetFullPath($ApkPath)

if (-not (Test-Path $ApkPath)) {
    throw "APK not found at $ApkPath. Build the app first (see README: Rebuild from source), or pass -ApkPath <path-to-apk>."
}

function Find-Adb {
    $command = Get-Command adb.exe -ErrorAction SilentlyContinue
    if ($command) { return $command.Source }
    $candidates = @(
        (Join-Path $env:LOCALAPPDATA 'tv-adblock-tools\platform-tools\adb.exe'),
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
    throw "The TV is 'offline' to adb. Toggle Network debugging off/on on the TV and run this again."
}

Write-Host "Installing TV AdBlock ($(Split-Path $ApkPath -Leaf))..."
& $adb -s $target install -r $ApkPath | Out-Host

Write-Host ''
Write-Host 'Done. On the TV: open "TV AdBlock" from the app row, press Start protection and accept the VPN prompt.'
Write-Host 'If AdGuard for Android TV is running, disconnect it first - Android allows only one VPN at a time.'
