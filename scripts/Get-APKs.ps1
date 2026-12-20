param(
    [string]$OutDir = (Join-Path (Split-Path $PSScriptRoot -Parent) 'apks')
)

$ErrorActionPreference = 'Stop'
$ProgressPreference = 'SilentlyContinue'
New-Item -ItemType Directory -Force -Path $OutDir | Out-Null
$OutDir = [System.IO.Path]::GetFullPath($OutDir)

Write-Host 'Fetching the latest SmartTube release from GitHub...'
$headers = @{
    'User-Agent' = 'tv-adblock-kit'
    'Accept'     = 'application/vnd.github+json'
}
$release = Invoke-RestMethod -Uri 'https://api.github.com/repos/yuliskov/SmartTube/releases/latest' -Headers $headers

$asset = $release.assets | Where-Object { $_.name -match 'stable' -and $_.name -match 'universal\.apk$' } | Select-Object -First 1
if (-not $asset) {
    $asset = $release.assets | Where-Object { $_.name -match 'universal\.apk$' } | Select-Object -First 1
}
if (-not $asset) {
    throw "No universal APK found in SmartTube release $($release.tag_name)."
}

$smartTubePath = Join-Path $OutDir 'SmartTube.apk'
Write-Host "Downloading $($asset.name) ($([math]::Round($asset.size / 1MB, 1)) MB)..."
Invoke-WebRequest -Uri $asset.browser_download_url -OutFile $smartTubePath -UseBasicParsing

if ($asset.digest -and $asset.digest -match '^sha256:(.+)$') {
    $expected = $Matches[1].ToLowerInvariant()
    $actual = (Get-FileHash -Algorithm SHA256 -Path $smartTubePath).Hash.ToLowerInvariant()
    if ($actual -ne $expected) {
        Remove-Item $smartTubePath -Force
        throw "SmartTube checksum mismatch. Expected $expected but got $actual. Deleted the download."
    }
    Write-Host "SmartTube checksum verified (sha256 $actual)."
} else {
    Write-Warning 'This release publishes no digest; checksum verification was skipped.'
}

Write-Host 'Downloading AdGuard for Android TV (official agrd.io/tvapk redirect)...'
$adguardPath = Join-Path $OutDir 'AdGuardTV.apk'
Invoke-WebRequest -Uri 'https://agrd.io/tvapk' -OutFile $adguardPath -UseBasicParsing -MaximumRedirection 10

Write-Host ''
Get-ChildItem $OutDir -Filter *.apk | ForEach-Object {
    '{0,-20} {1,8:N1} MB' -f $_.Name, ($_.Length / 1MB)
}
Write-Host ''
Write-Host 'Done. Next (from the repo root):  .\scripts\Install-ADB.ps1 -TvIp <TV-IP-ADDRESS>'
