# Pure helper functions for Clean-TV.ps1. No adb calls live here, so this file
# can be dot-sourced and unit-tested on its own.

# Packages that are telemetry / crash-reporting only. Matched by exact name or
# by SafeTelemetryPattern against system packages that are currently enabled.
$script:SafeTelemetryExact = @(
    'com.google.android.feedback',
    'com.google.android.tv.bugreportsender'
)

# Preinstalled, non-auth Google apps that are hidden ONLY when the caller opts
# in with -IncludePreinstalledBloat. Disabling hides them; data is kept.
$script:PreinstalledBloatExact = @(
    'com.google.android.videos',
    'com.google.android.music',
    'com.google.android.apps.magazines'
)

$script:SafeTelemetryPattern = '(?i)(^|[._-])(telemetry|bugreport(sender)?|feedback|crashreport(er)?|errorreport(er)?)([._-]|$)'

# Never disable these, no matter what. Defense in depth: candidate selection
# skips anything matching here, and the apply/undo/rollback paths re-check.
$script:ProtectedExact = @(
    'com.google.android.gms',
    'com.google.android.gsf',
    'com.google.android.gsf.login',
    'com.android.vending',
    'com.google.android.webview',
    'com.android.webview',
    'com.google.android.ext.services',
    'com.google.android.ext.shared',
    'com.google.android.backuptransport',
    'com.google.android.tvlauncher',
    'com.google.android.apps.tv.launcherx',
    'com.google.android.katniss',
    'com.google.android.play.games',
    'com.google.android.youtube',
    'com.google.android.apps.youtube.music',
    'com.google.android.inputmethod.latin',
    'com.google.android.tts',
    'com.google.android.marvin.talkback',
    'com.google.android.tv.remote.service',
    'com.google.android.packageinstaller',
    'com.android.packageinstaller',
    'com.android.vpndialogs',
    'com.android.systemui',
    'com.android.settings',
    'com.android.tv.settings',
    'com.android.shell'
)

# Substrings that mark a package as identity / store / user-facing infrastructure
# which must never be hidden by this tool.
$script:ProtectedWords = @(
    'gms', 'gsf', 'vending', 'account', 'signin', 'sign-in', 'login', 'auth',
    'launcher', 'youtube', 'smarttube', 'adguard', 'tvadblock', 'netflix',
    'hotstar', 'disney', 'prime', 'amazon', 'assistant', 'search', 'keyboard',
    'inputmethod', 'setupwizard', 'setupwraith', 'webview', 'systemui', 'vpn',
    'settings', 'packageinstaller', 'talkback', 'accessibility', 'play.games',
    'playgames', 'shell'
)

function Test-ProtectedPackage {
    param(
        [Parameter(Mandatory = $true)]
        [string]$Name
    )

    $lower = $Name.ToLowerInvariant()
    foreach ($exact in $script:ProtectedExact) {
        if ($lower -eq $exact) { return $true }
    }
    foreach ($word in $script:ProtectedWords) {
        if ($lower.Contains($word)) { return $true }
    }
    return $false
}

function Get-CleanTargets {
    param(
        [string[]]$InstalledSystemEnabled = @(),
        [switch]$IncludePreinstalledBloat
    )

    $seen = New-Object 'System.Collections.Generic.HashSet[string]'
    foreach ($pkg in @($InstalledSystemEnabled)) {
        if ([string]::IsNullOrWhiteSpace($pkg)) { continue }
        $name = $pkg.Trim()
        if (Test-ProtectedPackage -Name $name) { continue }

        $isTelemetry = ($script:SafeTelemetryExact -contains $name) -or ($name -match $script:SafeTelemetryPattern)
        $isBloat = $IncludePreinstalledBloat.IsPresent -and ($script:PreinstalledBloatExact -contains $name)
        if ($isTelemetry -or $isBloat) { [void]$seen.Add($name) }
    }
    return @($seen | Sort-Object)
}

function ConvertFrom-PackageLines {
    param(
        [string[]]$Lines = @()
    )

    $result = New-Object 'System.Collections.Generic.List[string]'
    foreach ($line in @($Lines)) {
        if ($null -eq $line) { continue }
        $text = ([string]$line).Trim()
        if ($text -match '^package:(\S+)\s*$') {
            $result.Add($Matches[1])
        }
    }
    return @($result | Sort-Object -Unique)
}

function ConvertFrom-AccountDump {
    param(
        [string[]]$Lines = @()
    )

    $result = New-Object 'System.Collections.Generic.List[string]'
    foreach ($line in @($Lines)) {
        if ($null -eq $line) { continue }
        $match = [regex]::Match([string]$line, 'Account\s*\{\s*name=([^,}]+),\s*type=([^}]+)\}')
        if ($match.Success) {
            $result.Add($match.Groups[1].Value.Trim() + '|' + $match.Groups[2].Value.Trim())
        }
    }
    return @($result | Sort-Object -Unique)
}
