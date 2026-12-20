param(
    [Parameter(Mandatory = $true)]
    [string]$TvIp,
    [int]$Port = 5555,
    [string]$ApkPath = '',
    [switch]$EnableAccessibility
)

$ErrorActionPreference = 'Stop'
$ProgressPreference = 'SilentlyContinue'

$repoRoot = Split-Path $PSScriptRoot -Parent
if (-not $ApkPath) {
    $repoApk = Join-Path $repoRoot 'apk\TVShortcuts-debug.apk'
    $buildOutput = Join-Path $repoRoot 'tvshortcuts\app\build\outputs\apk\debug\app-debug.apk'
    $localCopy = Join-Path $PSScriptRoot 'TVShortcuts-debug.apk'
    if (Test-Path $repoApk) { $ApkPath = $repoApk }
    elseif (Test-Path $buildOutput) { $ApkPath = $buildOutput }
    elseif (Test-Path $localCopy) { $ApkPath = $localCopy }
    else { $ApkPath = $repoApk }
}
$ApkPath = [System.IO.Path]::GetFullPath($ApkPath)

if (-not (Test-Path $ApkPath)) {
    throw "APK not found at $ApkPath. Pass -ApkPath <path-to-apk> or rebuild from tvshortcuts\ (see README: Rebuild from source)."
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

function Invoke-AdbCapture {
    param([string[]]$Arguments)
    $previous = $ErrorActionPreference
    $ErrorActionPreference = 'Continue'
    try {
        $captured = @(& $adb @Arguments 2>&1 | ForEach-Object { "$_" })
    } finally {
        $ErrorActionPreference = $previous
    }
    return ,$captured
}

$target = "${TvIp}:${Port}"
Write-Host "Connecting to $target ..."
& $adb connect $target | Out-Host
Start-Sleep -Seconds 2

$devices = & $adb devices
$line = $devices | Where-Object { $_ -match ('^' + [regex]::Escape($target) + '\s') } | Select-Object -First 1
if (-not $line) {
    throw "adb could not connect to $target. Is Network debugging enabled and the TV awake on the same network?"
}
if ($line -match 'unauthorized') {
    throw "The TV reports 'unauthorized'. Accept the 'Allow USB debugging' prompt on the TV, then run this again."
}
if ($line -match 'offline') {
    throw "The TV is 'offline' to adb. Toggle Network debugging off/on on the TV and run this again."
}

Write-Host "Installing TV Shortcuts ($(Split-Path $ApkPath -Leaf))..."
$install = Invoke-AdbCapture -Arguments @('-s', $target, 'install', '-r', $ApkPath)
$install | ForEach-Object { Write-Host $_ }
if (-not (($install -join ' ') -match 'Success')) {
    throw "adb install did not report Success. Output: $($install -join ' ')"
}

if ($EnableAccessibility) {
    $component = 'org.tvshortcuts/org.tvshortcuts.KeyService'
    Write-Host 'Enabling the TV Shortcuts accessibility service via adb...'
    # Best effort for Android 13+ sideloaded apps ("Allow restricted settings").
    Invoke-AdbCapture -Arguments @('-s', $target, 'shell', 'appops', 'set', 'org.tvshortcuts', 'ACCESS_RESTRICTED_SETTINGS', 'allow') | Out-Null

    $currentOut = Invoke-AdbCapture -Arguments @('-s', $target, 'shell', 'settings', 'get', 'secure', 'enabled_accessibility_services')
    $current = (($currentOut -join '').Trim())
    if ($current -eq 'null' -or $current -eq '') {
        $newValue = $component
    } elseif (($current -split ':') -contains $component) {
        $newValue = $current
    } else {
        $newValue = "${current}:${component}"
    }
    if ($newValue -ne $current) {
        Invoke-AdbCapture -Arguments @('-s', $target, 'shell', 'settings', 'put', 'secure', 'enabled_accessibility_services', $newValue) | Out-Null
    }
    Invoke-AdbCapture -Arguments @('-s', $target, 'shell', 'settings', 'put', 'secure', 'accessibility_enabled', '1') | Out-Null
    Start-Sleep -Seconds 1

    $afterOut = Invoke-AdbCapture -Arguments @('-s', $target, 'shell', 'settings', 'get', 'secure', 'enabled_accessibility_services')
    $after = (($afterOut -join '').Trim())
    if (($after -split ':') -contains $component) {
        Write-Host 'Accessibility service is enabled via adb.'
    } else {
        Write-Warning "adb could not confirm the accessibility service. On the TV: open TV Shortcuts > 'Enable TV Shortcuts in Accessibility settings' and turn it on. If the switch is greyed out: Settings > Apps > TV Shortcuts > Allow restricted settings, then try again."
    }
}

Write-Host ''
Write-Host 'Done. On the TV:'
Write-Host '  1. Open "TV Shortcuts" from the app row (if -EnableAccessibility was not passed, enable it in Accessibility settings first).'
Write-Host '  2. Remote: 200 opens JioHotstar, 201 opens ETV Win.'
Write-Host '  3. To make 201 open one serial in ETV Win: press 999, type 201, open the serial with the remote, press 999 again.'
Write-Host '  4. Press Info / # (or type 998) for the selectable shortcut list (Up/Down, OK to open).'
Write-Host '  Note: digits only trigger shortcuts when they start a configured number; other numbers change channels as usual.'
