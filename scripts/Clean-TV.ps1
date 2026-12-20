<#
.SYNOPSIS
Safely clean an Android TV / Google TV over adb without losing apps, accounts or logins.

.DESCRIPTION
Disabled (not uninstalled) only:
  * default: system telemetry / bug-report / crash-report packages, and
  * with -IncludePreinstalledBloat: a few preinstalled, non-auth Google apps
    (Google Play Movies & TV, Play Music, Play Newsstand / Magazines).

Never uninstalls anything, never runs "pm clear", never clears app data, never
touches accounts, sign-in, Play services, Play Store, launchers, keyboards,
VPNs, media apps, or any third-party app. Before/after snapshots verify that
accounts and third-party apps are unchanged; if anything looks wrong the
script re-enables everything it disabled and stops.

Every hidden package is recorded in a journal so -Undo restores it.

.PARAMETER TvIp
TV IP address on the local network. If omitted, uses the single already-connected adb device.

.PARAMETER Port
adb TCP port (default 5555).

.PARAMETER DryRun
Show what would be done and change nothing.

.PARAMETER Undo
Re-enable every package recorded in the journal.

.PARAMETER IncludePreinstalledBloat
Also hide (reversibly) the curated preinstalled non-auth apps listed in CleanTvLib.ps1.

.PARAMETER TrimCaches
Also run "pm trim-caches" - clears cache files only, never app data or logins.

.PARAMETER JournalPath
Where to store the undo journal (default: clean-journal.json next to this script).

.EXAMPLE
.\scripts\Clean-TV.ps1 -TvIp 192.168.1.50 -DryRun

.EXAMPLE
.\scripts\Clean-TV.ps1 -TvIp 192.168.1.50

.EXAMPLE
.\scripts\Clean-TV.ps1 -TvIp 192.168.1.50 -Undo
#>
[CmdletBinding()]
param(
    [string]$TvIp = '',
    [int]$Port = 5555,
    [switch]$DryRun,
    [switch]$Undo,
    [switch]$IncludePreinstalledBloat,
    [switch]$TrimCaches,
    [string]$JournalPath = ''
)

$ErrorActionPreference = 'Stop'
$ProgressPreference = 'SilentlyContinue'

if ([string]::IsNullOrWhiteSpace($JournalPath)) {
    $JournalPath = Join-Path $PSScriptRoot 'clean-journal.json'
}
. (Join-Path $PSScriptRoot 'CleanTvLib.ps1')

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

function Install-Adb {
    $tools = Join-Path $env:LOCALAPPDATA 'tv-adblock-tools'
    New-Item -ItemType Directory -Force -Path $tools | Out-Null
    $zip = Join-Path $tools 'platform-tools.zip'
    Write-Host 'adb was not found. Downloading Android platform-tools...'
    Invoke-WebRequest -Uri 'https://dl.google.com/android/repository/platform-tools-latest-windows.zip' -OutFile $zip -UseBasicParsing
    Expand-Archive -Path $zip -DestinationPath $tools -Force
    $adbPath = Join-Path $tools 'platform-tools\adb.exe'
    if (-not (Test-Path $adbPath)) { throw 'Failed to provision adb.' }
    return $adbPath
}

function Invoke-Adb {
    param(
        [Parameter(Mandatory = $true)][string]$Adb,
        [Parameter(Mandatory = $true)][string[]]$Arguments
    )

    $previous = $ErrorActionPreference
    $ErrorActionPreference = 'Continue'
    try {
        $output = @(& $Adb @Arguments 2>&1 | ForEach-Object { "$_" })
        $code = $LASTEXITCODE
    } finally {
        $ErrorActionPreference = $previous
    }
    return [pscustomobject]@{ Output = $output; ExitCode = $code }
}

function Invoke-TvShell {
    param(
        [Parameter(Mandatory = $true)][string]$Adb,
        [Parameter(Mandatory = $true)][string]$Serial,
        [Parameter(Mandatory = $true)][string]$Command
    )

    return Invoke-Adb -Adb $Adb -Arguments @('-s', $Serial, 'shell', $Command)
}

function Connect-Tv {
    param(
        [Parameter(Mandatory = $true)][string]$Adb,
        [string]$TvIp = '',
        [int]$Port = 5555
    )

    if ($TvIp) {
        $target = "${TvIp}:${Port}"
        Write-Host "Connecting to $target ..."
        $connect = Invoke-Adb -Adb $Adb -Arguments @('connect', $target)
        foreach ($line in @($connect.Output)) { Write-Host "  $line" }
        Start-Sleep -Seconds 2

        $devices = Invoke-Adb -Adb $Adb -Arguments @('devices')
        $line = @($devices.Output | Where-Object { $_ -match ('^' + [regex]::Escape($target) + '\s') }) | Select-Object -First 1
        if (-not $line) {
            throw "adb could not connect to $target. Is Network debugging enabled and the TV awake on the same network? ($($connect.Output -join ' '))"
        }
        if ($line -match 'unauthorized') {
            throw "The TV reports 'unauthorized'. Accept the 'Allow USB debugging' prompt on the TV, then run this again."
        }
        if ($line -match 'offline') {
            throw "The TV is 'offline' to adb. Toggle Network debugging off/on on the TV and run this again."
        }
        if ($line -notmatch '\sdevice\s*$') {
            throw "Unexpected adb state for ${target}: $line"
        }
        return $target
    }

    $devices = Invoke-Adb -Adb $Adb -Arguments @('devices')
    $ready = @()
    foreach ($l in @($devices.Output)) {
        if ($l -match '^(\S+)\s+device\s*$') { $ready += $Matches[1] }
    }
    if ($ready.Count -eq 1) {
        Write-Host "Using already-connected device: $($ready[0])"
        return $ready[0]
    }
    if ($ready.Count -eq 0) {
        throw 'No adb device is connected. Pass -TvIp <TV-IP> (enable Network debugging on the TV first).'
    }
    throw "Multiple adb devices are connected ($($ready -join ', ')). Pass -TvIp <TV-IP>."
}

function Get-PackageSet {
    param(
        [Parameter(Mandatory = $true)][string]$Adb,
        [Parameter(Mandatory = $true)][string]$Serial,
        [string[]]$ListArgs = @()
    )

    $command = 'pm list packages'
    if ($ListArgs -and $ListArgs.Count -gt 0) { $command += ' ' + ($ListArgs -join ' ') }
    $result = Invoke-TvShell -Adb $Adb -Serial $Serial -Command $command

    $set = New-Object 'System.Collections.Generic.HashSet[string]'
    foreach ($pkg in @(ConvertFrom-PackageLines -Lines $result.Output)) {
        if ($pkg) { [void]$set.Add([string]$pkg) }
    }
    return ,$set
}

function Get-AccountList {
    param(
        [Parameter(Mandatory = $true)][string]$Adb,
        [Parameter(Mandatory = $true)][string]$Serial
    )

    $result = Invoke-TvShell -Adb $Adb -Serial $Serial -Command 'dumpsys account'
    return @(ConvertFrom-AccountDump -Lines $result.Output)
}

function Invoke-Main {
    $Adb = Find-Adb
    if (-not $Adb) { $Adb = Install-Adb }
    if ($env:TV_ADBLOCK_QUIET -ne '1') { Write-Host "Using adb: $Adb" }

    $serial = Connect-Tv -Adb $Adb -TvIp $TvIp -Port $Port

    $brand = [string]@((Invoke-TvShell -Adb $Adb -Serial $serial -Command 'getprop ro.product.brand').Output)[0]
    $model = [string]@((Invoke-TvShell -Adb $Adb -Serial $serial -Command 'getprop ro.product.model').Output)[0]
    $release = [string]@((Invoke-TvShell -Adb $Adb -Serial $serial -Command 'getprop ro.build.version.release').Output)[0]
    if ([string]::IsNullOrWhiteSpace($brand)) { $brand = 'unknown' }
    if ([string]::IsNullOrWhiteSpace($model)) { $model = 'unknown' }
    if ([string]::IsNullOrWhiteSpace($release)) { $release = 'unknown' }
    Write-Host "Connected: $brand $model (Android $release) at $serial"

    if ($Undo) {
        if (-not (Test-Path -LiteralPath $JournalPath)) {
            throw "No clean journal at $JournalPath - nothing to undo."
        }
        $journal = Get-Content -Raw -LiteralPath $JournalPath | ConvertFrom-Json
        $pkgs = @()
        if ($journal.PSObject.Properties.Name -contains 'disabledPackages') {
            $pkgs = @($journal.disabledPackages | ForEach-Object { [string]$_ } | Where-Object { $_ })
        }
        if ($pkgs.Count -eq 0) {
            Write-Host 'The journal has no disabled packages - nothing to undo.'
            return
        }

        Write-Host "Undoing clean (journal: $JournalPath)..."
        $enabledNow = Get-PackageSet -Adb $Adb -Serial $serial -ListArgs @('-e')
        $failed = @()
        foreach ($pkg in $pkgs) {
            if (Test-ProtectedPackage -Name $pkg) {
                Write-Warning "Refusing to run pm enable on protected package: $pkg"
                $failed += $pkg
                continue
            }
            if ($enabledNow.Contains($pkg)) {
                Write-Host "  already enabled: $pkg"
                continue
            }
            if ($DryRun) {
                Write-Host "  would re-enable: $pkg"
                continue
            }
            $result = Invoke-TvShell -Adb $Adb -Serial $serial -Command "pm enable $pkg"
            $enabledNow = Get-PackageSet -Adb $Adb -Serial $serial -ListArgs @('-e')
            if ($enabledNow.Contains($pkg)) {
                Write-Host "  restored: $pkg"
            } else {
                Write-Warning "  failed to enable ${pkg}: $(($result.Output -join ' ').Trim())"
                $failed += $pkg
            }
        }

        if ($DryRun) {
            Write-Host ''
            Write-Host 'DRY RUN - nothing on the TV was changed.'
            return
        }
        if ($failed.Count -gt 0) {
            throw "Undo incomplete for: $($failed -join ', '). Check the TV connection and run -Undo again."
        }

        $enabledNow = Get-PackageSet -Adb $Adb -Serial $serial -ListArgs @('-e')
        $stillDisabled = @($pkgs | Where-Object { -not $enabledNow.Contains($_) })
        if ($stillDisabled.Count -gt 0) {
            throw "Undo verification failed - still not enabled: $($stillDisabled -join ', ')"
        }
        $accountsNow = @(Get-AccountList -Adb $Adb -Serial $serial)

        $journal | Add-Member -NotePropertyName undoneAt -NotePropertyValue ((Get-Date).ToString('o')) -Force
        $journal | Add-Member -NotePropertyName accountsAfterUndo -NotePropertyValue ([object[]]@($accountsNow)) -Force
        $journal | ConvertTo-Json -Depth 6 | Set-Content -LiteralPath $JournalPath -Encoding UTF8

        Write-Host ''
        Write-Host "Undo complete: $($pkgs.Count) package(s) re-enabled. Accounts still on TV: $($accountsNow.Count)."
        return
    }

    Write-Host ''
    Write-Host 'Taking a before-snapshot (accounts, third-party apps, package state)...'
    $accountsBefore = @(Get-AccountList -Adb $Adb -Serial $serial)
    $thirdPartyBefore = Get-PackageSet -Adb $Adb -Serial $serial -ListArgs @('-3')
    $enabledBefore = Get-PackageSet -Adb $Adb -Serial $serial -ListArgs @('-e')
    $disabledBefore = Get-PackageSet -Adb $Adb -Serial $serial -ListArgs @('-d')
    $systemPkgs = Get-PackageSet -Adb $Adb -Serial $serial -ListArgs @('-s')

    $systemEnabled = @($systemPkgs | Where-Object { $enabledBefore.Contains($_) } | Sort-Object)
    $targets = @(Get-CleanTargets -InstalledSystemEnabled $systemEnabled -IncludePreinstalledBloat:$IncludePreinstalledBloat)

    Write-Host ("Accounts: {0} | third-party apps: {1} | enabled system packages: {2}" -f $accountsBefore.Count, $thirdPartyBefore.Count, $systemEnabled.Count)

    if ($DryRun) {
        Write-Host ''
        Write-Host 'DRY RUN - nothing on the TV will be changed.'
        if ($targets.Count -eq 0) {
            Write-Host 'No telemetry-only packages matched on this TV.'
        } else {
            Write-Host 'Packages that WOULD be disabled (hidden only - not uninstalled, data kept):'
            foreach ($pkg in $targets) { Write-Host "  - $pkg" }
        }
        if (-not $IncludePreinstalledBloat) {
            $withBloat = @(Get-CleanTargets -InstalledSystemEnabled $systemEnabled -IncludePreinstalledBloat)
            $extra = @($withBloat | Where-Object { $targets -notcontains $_ })
            if ($extra.Count -gt 0) {
                Write-Host 'With -IncludePreinstalledBloat it would ALSO hide (opt-in visible preinstalled apps):'
                foreach ($pkg in $extra) { Write-Host "  - $pkg" }
            }
        }
        if ($TrimCaches) {
            Write-Host 'With -TrimCaches it would also clear app cache files only (never data/logins).'
        }
        Write-Host ''
        Write-Host 'Nothing is ever uninstalled; accounts, logins and third-party apps are never touched.'
        return
    }

    if ($targets.Count -gt 0) {
        Write-Host ''
        Write-Host 'Hiding telemetry packages (reversible; nothing is uninstalled):'
        foreach ($pkg in $targets) {
            if (Test-ProtectedPackage -Name $pkg) {
                Write-Warning "  internal guard skipped protected package: $pkg"
                continue
            }
            $result = Invoke-TvShell -Adb $Adb -Serial $serial -Command "pm disable-user --user 0 $pkg"
            $detail = (($result.Output -join ' ').Trim())
            if ($detail) { Write-Host "  $detail" }
        }
    }

    $disabledAfter = Get-PackageSet -Adb $Adb -Serial $serial -ListArgs @('-d')
    $newlyDisabled = @($disabledAfter | Where-Object { -not $disabledBefore.Contains($_) } | Sort-Object)
    $failed = @()
    foreach ($pkg in $targets) {
        if (-not $disabledAfter.Contains($pkg)) {
            $failed += $pkg
            Write-Warning "  could not disable $pkg (left as it was)"
        }
    }

    Write-Host ''
    Write-Host 'Verifying: accounts, third-party apps, sign-in/store packages...'
    $accountsAfter = @(Get-AccountList -Adb $Adb -Serial $serial)
    $thirdPartyAfter = Get-PackageSet -Adb $Adb -Serial $serial -ListArgs @('-3')
    $enabledAfter = Get-PackageSet -Adb $Adb -Serial $serial -ListArgs @('-e')

    $problems = @()
    foreach ($acct in $accountsBefore) {
        if ($accountsAfter -notcontains $acct) { $problems += "Account missing after clean: $acct" }
    }
    foreach ($pkg in $thirdPartyBefore) {
        if (-not $thirdPartyAfter.Contains($pkg)) { $problems += "Third-party app missing after clean: $pkg" }
    }
    foreach ($guard in @('com.google.android.gms', 'com.google.android.gsf', 'com.android.vending')) {
        if ($enabledBefore.Contains($guard) -and -not $enabledAfter.Contains($guard)) {
            $problems += "Sign-in/store package was disabled (must never happen): $guard"
        }
    }
    foreach ($pkg in $newlyDisabled) {
        if (($targets -notcontains $pkg) -or (Test-ProtectedPackage -Name $pkg)) {
            $problems += "Unexpected package disabled: $pkg"
        }
    }

    if ($problems.Count -gt 0) {
        Write-Warning 'VERIFICATION FAILED - rolling back every package disabled in this run...'
        foreach ($pkg in $newlyDisabled) {
            $rollback = Invoke-TvShell -Adb $Adb -Serial $serial -Command "pm enable $pkg"
            Write-Warning ("  pm enable {0}: {1}" -f $pkg, (($rollback.Output -join ' ').Trim()))
        }
        throw ("Verification failed (rollback attempted): " + ($problems -join '; '))
    }

    if ($TrimCaches) {
        Write-Host ''
        Write-Host 'Trimming app cache files only (app data, accounts and logins are untouched)...'
        $trim = Invoke-TvShell -Adb $Adb -Serial $serial -Command 'pm trim-caches 1099511627776'
        $trimText = (($trim.Output -join ' ').Trim())
        if ($trimText) { Write-Host "  $trimText" }
        if ($trim.ExitCode -ne 0) {
            Write-Warning 'pm trim-caches reported an error; caches were not trimmed (nothing else was affected).'
        }
    }

    if ($newlyDisabled.Count -eq 0) {
        Write-Host ''
        Write-Host 'Clean complete: nothing new needed to be hidden. No journal was changed.'
        if ($failed.Count -gt 0) { Write-Host ("  Left as-is (pm refused): {0}" -f ($failed -join ', ')) }
        return
    }

    $existingDisabled = @()
    if (Test-Path -LiteralPath $JournalPath) {
        try {
            $existingJournal = Get-Content -Raw -LiteralPath $JournalPath | ConvertFrom-Json
            if ($existingJournal.PSObject.Properties.Name -contains 'disabledPackages') {
                $existingDisabled = @($existingJournal.disabledPackages | ForEach-Object { [string]$_ } | Where-Object { $_ })
            }
        } catch {
            Write-Warning "Existing journal at $JournalPath could not be parsed; writing a fresh one."
            $existingDisabled = @()
        }
    }
    $allDisabled = @(@($existingDisabled) + @($newlyDisabled) | Sort-Object -Unique)
    $mode = 'telemetry-only'
    if ($IncludePreinstalledBloat) { $mode = 'telemetry+preinstalled-bloat' }

    $journal = [ordered]@{
        version          = 1
        createdAt        = (Get-Date).ToString('o')
        tv               = $serial
        brand            = $brand
        model            = $model
        androidRelease   = $release
        mode             = $mode
        disabledPackages = [object[]]$allDisabled
        disabledThisRun  = [object[]]@($newlyDisabled)
        accountsBefore   = [object[]]@($accountsBefore)
        accountsAfter    = [object[]]@($accountsAfter)
        thirdPartyBefore = [object[]]@($thirdPartyBefore | Sort-Object)
        thirdPartyAfter  = [object[]]@($thirdPartyAfter | Sort-Object)
    }
    $journal | ConvertTo-Json -Depth 6 | Set-Content -LiteralPath $JournalPath -Encoding UTF8

    Write-Host ''
    Write-Host 'Clean complete.'
    Write-Host ("  Newly hidden (reversible, not uninstalled): {0}" -f $newlyDisabled.Count)
    foreach ($pkg in $newlyDisabled) { Write-Host "    - $pkg" }
    if ($failed.Count -gt 0) {
        Write-Host ("  Left as-is (could not disable): {0}" -f $failed.Count)
        foreach ($pkg in $failed) { Write-Host "    - $pkg" }
    }
    Write-Host ("  Accounts verified after clean: {0} (all intact)" -f $accountsAfter.Count)
    Write-Host ("  Third-party apps verified after clean: {0} (all intact)" -f $thirdPartyAfter.Count)
    Write-Host "  Undo journal: $JournalPath"
    Write-Host ''
    Write-Host 'Nothing was uninstalled and no app data was cleared. Logins are intact.'
    Write-Host 'To restore everything hidden:  .\scripts\Clean-TV.ps1 -TvIp <TV-IP> -Undo'
}

if ($MyInvocation.InvocationName -ne '.') {
    Invoke-Main
}
