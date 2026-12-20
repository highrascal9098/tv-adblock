$ErrorActionPreference = 'Stop'
$scripts = Join-Path (Split-Path $PSScriptRoot -Parent) 'scripts'

function Assert([bool]$cond, [string]$msg) {
    if (-not $cond) { throw "ASSERT FAILED: $msg" }
}
function Assert-Eq($actual, $expected, [string]$msg) {
    $a = ($actual | Out-String).Trim()
    $e = ($expected | Out-String).Trim()
    if ($a -ne $e) { throw "ASSERT FAILED: $msg (expected [$e], got [$a])" }
}

# 1. Parse all scripts
foreach ($f in @("$scripts\CleanTvLib.ps1", "$scripts\Clean-TV.ps1", "$scripts\Get-APKs.ps1", "$scripts\Install-ADB.ps1", "$scripts\Install-CustomApp.ps1")) {
    $t = $null; $e = $null
    [System.Management.Automation.Language.Parser]::ParseFile($f, [ref]$t, [ref]$e) | Out-Null
    Assert ($e.Count -eq 0) "parse $f : $($e | ForEach-Object { $_.Message })"
}
Write-Host 'OK parse all scripts'

# 2. Lib tests
. "$scripts\CleanTvLib.ps1"

# Protected guard
foreach ($p in @('com.google.android.gms', 'com.google.android.gms.feedback', 'com.android.vending', 'com.google.android.gsf.login', 'com.google.android.apps.tv.launcherx', 'com.google.android.youtube', 'com.google.android.katniss', 'com.google.android.inputmethod.latin', 'com.android.systemui', 'com.google.android.tv.remote.service', 'org.smarttube.stable', 'com.tvadblock', 'com.adguard.android.tv', 'com.netflix.ninja', 'com.amazon.amazonvideo.livingroom', 'in.startv.hotstar', 'com.disney.disneyplus', 'com.android.vpndialogs')) {
    Assert (Test-ProtectedPackage $p) "protected: $p"
}
foreach ($p in @('com.google.android.feedback', 'com.google.android.tv.bugreportsender', 'com.vendor.telemetry', 'com.google.android.videos', 'com.google.android.music', 'com.google.android.apps.magazines')) {
    Assert (-not (Test-ProtectedPackage $p)) "not protected: $p"
}
Write-Host 'OK protected guard'

# Package line parser
$lines = @(
    'package:com.google.android.feedback',
    '  package:com.google.android.tv.bugreportsender  ',
    'package:com.android.vending',
    'garbage line',
    '',
    'package:com.google.android.feedback'
)
$pk = @(ConvertFrom-PackageLines -Lines $lines)
Assert-Eq $pk @('com.android.vending', 'com.google.android.feedback', 'com.google.android.tv.bugreportsender') 'package parser'
Assert-Eq @(ConvertFrom-PackageLines -Lines @()) @() 'package parser empty'
Write-Host 'OK package parser'

# Account parser
$dump = @(
    'Accounts: 2',
    '  Account {name=someone@gmail.com, type=com.google}',
    '  Account {name=1234567890, type=com.google.android.gms.auth}',
    'Active accounts: 2',
    '  Account {name=someone@gmail.com, type=com.google}',
    'something else'
)
$ac = @(ConvertFrom-AccountDump -Lines $dump)
Assert-Eq $ac @('1234567890|com.google.android.gms.auth', 'someone@gmail.com|com.google') 'account parser'
Assert-Eq @(ConvertFrom-AccountDump -Lines @('Can''t find service: account')) @() 'account parser empty'
Write-Host 'OK account parser'

# Target selection
$installed = @(
    'com.google.android.feedback',
    'com.google.android.tv.bugreportsender',
    'com.google.android.gms',
    'com.google.android.gms.feedback',          # protected
    'com.android.vending',
    'com.google.android.videos',
    'com.google.android.music',
    'com.google.android.apps.magazines',
    'com.google.android.youtube',
    'com.google.android.katniss',
    'com.acme.telemetry',
    'com.acme.telemetry.service',
    'com.acme.crashreporter',
    'com.acme.bugreport',
    'com.acme.mytelemetry',                      # not a label boundary, should not match
    'com.acme.bugreports',
    'com.acme.account.telemetry'                 # protected word
)
$safe = @(Get-CleanTargets -InstalledSystemEnabled $installed)
Assert-Eq $safe @('com.acme.bugreport', 'com.acme.crashreporter', 'com.acme.telemetry', 'com.acme.telemetry.service', 'com.google.android.feedback', 'com.google.android.tv.bugreportsender') 'safe targets'
$all = @(Get-CleanTargets -InstalledSystemEnabled $installed -IncludePreinstalledBloat)
Assert-Eq $all @('com.acme.bugreport', 'com.acme.crashreporter', 'com.acme.telemetry', 'com.acme.telemetry.service', 'com.google.android.apps.magazines', 'com.google.android.feedback', 'com.google.android.music', 'com.google.android.tv.bugreportsender', 'com.google.android.videos') 'targets with bloat'
Assert-Eq @(Get-CleanTargets -InstalledSystemEnabled @()) @() 'no targets empty'
Write-Host 'OK target selection'

# 3. Full-flow simulation with mocked adb via dot-sourcing
. "$scripts\Clean-TV.ps1"
Write-Host "InvocationName after dot-source: '$($MyInvocation.InvocationName)'"
$hasMain = [bool](Get-Command Invoke-Main -ErrorAction SilentlyContinue)
Write-Host "Invoke-Main defined after dot-source: $hasMain"
Assert $hasMain 'dot-source did not run Invoke-Main (should define it)'

$script:mockCalls = New-Object 'System.Collections.Generic.List[string]'
$script:mockState = $null

function New-MockState {
    $enabled = New-Object 'System.Collections.Generic.HashSet[string]'
    foreach ($p in @(
            'com.google.android.gms', 'com.google.android.gsf', 'com.android.vending',
            'com.google.android.feedback', 'com.google.android.tv.bugreportsender',
            'com.google.android.videos', 'com.google.android.music', 'com.google.android.apps.magazines', 'com.google.android.youtube',
            'com.android.systemui', 'com.android.tv.settings',
            'org.smarttube.stable', 'com.tvadblock', 'com.netflix.ninja')) { [void]$enabled.Add($p) }
    return @{
        Enabled    = $enabled
        Disabled   = (New-Object 'System.Collections.Generic.HashSet[string]')
        System     = New-Object 'System.Collections.Generic.HashSet[string]'
        ThirdParty = (New-Object 'System.Collections.Generic.HashSet[string]')
        Accounts   = @('someone@gmail.com|com.google', '1234567890|com.google.android.gms.auth')
    }
}
function Reset-Mock {
    $script:mockState = New-MockState
    foreach ($p in $script:mockState.Enabled) {
        if ($p -like 'com.google.*' -or $p -like 'com.android.*') { [void]$script:mockState.System.Add($p) }
        else { [void]$script:mockState.ThirdParty.Add($p) }
    }
    $script:mockCalls.Clear()
}

function Find-Adb { return 'C:\fake\adb.exe' }
function Invoke-Adb {
    param([string]$Adb, [string[]]$Arguments)
    $script:mockCalls.Add(($Arguments -join ' '))
    $st = $script:mockState
    if ($Arguments[0] -eq 'connect') { return [pscustomobject]@{ Output = @("connected to $($Arguments[1])"); ExitCode = 0 } }
    if ($Arguments[0] -eq 'devices') { return [pscustomobject]@{ Output = @('List of devices attached', "192.168.1.50:5555`tdevice", ''); ExitCode = 0 } }
    if ($Arguments[0] -eq '-s') {
        $cmd = $Arguments[3]
        if ($cmd -eq 'getprop ro.product.brand') { return [pscustomobject]@{ Output = @('Google'); ExitCode = 0 } }
        if ($cmd -eq 'getprop ro.product.model') { return [pscustomobject]@{ Output = @('Chromecast HD'); ExitCode = 0 } }
        if ($cmd -eq 'getprop ro.build.version.release') { return [pscustomobject]@{ Output = @('12'); ExitCode = 0 } }
        if ($cmd -eq 'dumpsys account') {
            $out = @("Accounts: $($st.Accounts.Count)")
            foreach ($a in $st.Accounts) {
                $name, $type = $a -split '\|'
                if ($script:dropAccount -and $st.Disabled.Count -gt 0 -and $name -eq 'someone@gmail.com') { continue }
                $out += "  Account {name=$name, type=$type}"
            }
            return [pscustomobject]@{ Output = $out; ExitCode = 0 }
        }
        if ($cmd -eq 'pm list packages -e') { return [pscustomobject]@{ Output = @($st.Enabled | ForEach-Object { "package:$_" }); ExitCode = 0 } }
        if ($cmd -eq 'pm list packages -d') { return [pscustomobject]@{ Output = @($st.Disabled | ForEach-Object { "package:$_" }); ExitCode = 0 } }
        if ($cmd -eq 'pm list packages -s') { return [pscustomobject]@{ Output = @($st.System | ForEach-Object { "package:$_" }); ExitCode = 0 } }
        if ($cmd -eq 'pm list packages -3') {
            $tp = @($st.ThirdParty)
            if ($script:dropApp -and $st.Disabled.Count -gt 0) { $tp = @($tp | Where-Object { $_ -ne 'com.tvadblock' }) }
            return [pscustomobject]@{ Output = @($tp | ForEach-Object { "package:$_" }); ExitCode = 0 }
        }
        if ($cmd -match '^pm disable-user --user 0 (\S+)$') {
            $pkg = $Matches[1]
            if ($st.Enabled.Contains($pkg)) {
                [void]$st.Enabled.Remove($pkg); [void]$st.Disabled.Add($pkg)
                return [pscustomobject]@{ Output = @("Package $pkg new state: disabled-user"); ExitCode = 0 }
            }
            return [pscustomobject]@{ Output = @("Error: package not found"); ExitCode = 1 }
        }
        if ($cmd -match '^pm enable (\S+)$') {
            $pkg = $Matches[1]
            if ($st.Disabled.Contains($pkg)) {
                [void]$st.Disabled.Remove($pkg); [void]$st.Enabled.Add($pkg)
                return [pscustomobject]@{ Output = @("Package $pkg new state: enabled"); ExitCode = 0 }
            }
            return [pscustomobject]@{ Output = @("Package $pkg new state: enabled"); ExitCode = 0 }
        }
        if ($cmd -match '^pm trim-caches') {
            return [pscustomobject]@{ Output = @('Success'); ExitCode = 0 }
        }
        throw "Unexpected mock shell command: $cmd"
    }
    throw "Unexpected adb args: $($Arguments -join ' ')"
}

$journal = Join-Path $env:TEMP 'clean-journal-test.json'
if (Test-Path $journal) { Remove-Item $journal -Force }
$script:dropAccount = $false
$script:dropApp = $false

# Scenario A: DryRun makes no mutating call
Reset-Mock
$script:journalPath = $journal
$TvIp = '192.168.1.50'; $Port = 5555; $DryRun = $true; $Undo = $false; $IncludePreinstalledBloat = $false; $TrimCaches = $false; $JournalPath = $journal
$env:TV_ADBLOCK_QUIET = '1'
Invoke-Main
Assert (-not ($script:mockCalls | Where-Object { $_ -match 'disable-user|pm enable|trim-caches' })) 'DryRun made changes'
Assert (-not (Test-Path $journal)) 'DryRun wrote journal'
Write-Host 'OK dry-run: no changes'

# Scenario B: real clean, default (telemetry only)
Reset-Mock
$DryRun = $false; $IncludePreinstalledBloat = $false; $TrimCaches = $true
Invoke-Main
Assert ((Test-Path $journal)) 'journal not written'
$j = Get-Content -Raw $journal | ConvertFrom-Json
Assert-Eq @($j.disabledPackages) @('com.google.android.feedback', 'com.google.android.tv.bugreportsender') 'journal disabledPackages'
Assert ($script:mockState.Disabled.Contains('com.google.android.feedback')) 'feedback disabled'
Assert ($script:mockState.Enabled.Contains('com.google.android.videos')) 'videos NOT disabled by default'
Assert (-not ($script:mockCalls | Where-Object { $_ -match 'pm enable' })) 'unexpected enable in clean'
Assert (($script:mockCalls | Where-Object { $_ -match 'pm trim-caches' }).Count -eq 1) 'trim-caches not called'
Assert-Eq @($j.accountsBefore) @('1234567890|com.google.android.gms.auth', 'someone@gmail.com|com.google') 'accounts recorded'
Write-Host 'OK clean default: telemetry disabled, videos kept, journal written'

# Scenario C: Undo restores
$Undo = $true; $DryRun = $false
$script:mockCalls.Clear()
Invoke-Main
Assert ($script:mockState.Disabled.Count -eq 0) 'undo left disabled packages'
Assert ($script:mockState.Enabled.Contains('com.google.android.feedback')) 'feedback not restored'
$j = Get-Content -Raw $journal | ConvertFrom-Json
Assert ($j.PSObject.Properties.Name -contains 'undoneAt') 'undoneAt missing'
Write-Host 'OK undo restores everything'

# Scenario D: verification rollback when an account disappears
Reset-Mock
$Undo = $false; $DryRun = $false; $TrimCaches = $false
$script:dropAccount = $true
$threw = $false
try { Invoke-Main } catch { $threw = $true; $err = "$_" }
Assert $threw 'should have thrown on missing account'
Assert ($err -match 'Account missing') "error message unexpected: $err"
Assert ($script:mockState.Disabled.Count -eq 0) 'rollback failed to re-enable all packages'
Assert ($script:mockState.Enabled.Contains('com.google.android.feedback')) 'rollback did not restore feedback'
Write-Host 'OK verification rollback on account loss'

# Scenario E: verification rollback when a third-party app disappears
Reset-Mock
$script:dropAccount = $false; $script:dropApp = $true
$threw = $false
try { Invoke-Main } catch { $threw = $true; $err = "$_" }
Assert $threw 'should have thrown on missing third-party app'
Assert ($err -match 'Third-party app missing') "error message unexpected: $err"
Assert ($script:mockState.Disabled.Count -eq 0) 'rollback failed (app scenario)'
Write-Host 'OK verification rollback on third-party app loss'

# Scenario F: IncludePreinstalledBloat
Reset-Mock
Remove-Item $journal -Force -ErrorAction SilentlyContinue
$script:dropApp = $false; $IncludePreinstalledBloat = $true; $TrimCaches = $false
Invoke-Main
$j = Get-Content -Raw $journal | ConvertFrom-Json
Assert-Eq @($j.disabledPackages) @('com.google.android.apps.magazines', 'com.google.android.feedback', 'com.google.android.music', 'com.google.android.tv.bugreportsender', 'com.google.android.videos') 'bloat targets'
Assert ($script:mockState.Enabled.Contains('com.google.android.youtube')) 'youtube stays enabled'
Assert ($script:mockState.Enabled.Contains('com.tvadblock')) 'tvadblock stays enabled'
Write-Host 'OK include-preinstalled-bloat'

Remove-Item $journal -Force -ErrorAction SilentlyContinue
Write-Host 'ALL HARNESS TESTS PASSED'

