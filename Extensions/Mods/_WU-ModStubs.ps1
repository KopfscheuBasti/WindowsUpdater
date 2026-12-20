<#
.SYNOPSIS
    WindowsUpdater - connects the app check to WAU without changing WAU itself.

.DESCRIPTION
    WAU looks for per-app mod files before and after each update
    (<AppID>-preinstall.ps1, <AppID>-installed.ps1, <AppID>-notinstalled.ps1).
    Before every run, _WAU-mods.ps1 calls Update-WUModStubs, which writes small
    files with these names for every app that has an update waiting. Each of
    them just hands over to _WU-AppHook.ps1.

    Why this way: the official WAU.msi and WAU's self-update keep working
    unchanged, and nothing in WAU's own code has to be patched.

    Files an admin made by hand are never touched: if <AppID>-preinstall.ps1
    already exists without our marker, that app is skipped by WindowsUpdater.

    Developed by KopfscheuBasti · twitch.tv/KopfscheuBasti
#>

$Script:WUStubMarker = '# WindowsUpdater-generated'

function Get-WUStubContent {
    param([ValidateSet('preinstall', 'installed', 'notinstalled')][string]$Kind)
    switch ($Kind) {
        'preinstall' {
            # WAU skips the app when this returns exactly $false. $app comes from WAU's Update-App.
            return @"
$Script:WUStubMarker - re-created before every run, do not edit
`$r = & "`$PSScriptRoot\_WU-AppHook.ps1" -Phase Pre -App `$app
if ((@(`$r) | Select-Object -Last 1) -eq `$false) { return `$false }
return `$true
"@
        }
        'installed' {
            return @"
$Script:WUStubMarker - re-created before every run, do not edit
`$null = & "`$PSScriptRoot\_WU-AppHook.ps1" -Phase Post -App `$app -Success `$true
"@
        }
        'notinstalled' {
            # Keeps WAU's global failure mod working, which a per-app file would otherwise replace
            return @"
$Script:WUStubMarker - re-created before every run, do not edit
`$null = & "`$PSScriptRoot\_WU-AppHook.ps1" -Phase Post -App `$app -Success `$false
if (Test-Path "`$PSScriptRoot\_WAU-notinstalled.ps1") { & "`$PSScriptRoot\_WAU-notinstalled.ps1" }
"@
        }
    }
}

function Test-WUGeneratedFile {
    param([string]$Path)
    try { return ((Get-Content -LiteralPath $Path -TotalCount 1 -ErrorAction Stop) -like "$Script:WUStubMarker*") }
    catch { return $false }
}

function Update-WUModStubs {
    <#
        Writes the per-app files for the given app IDs and removes our old ones.
        Returns how many apps are connected.
    #>
    param([string[]]$AppIds, [string]$ModsDir = $PSScriptRoot)

    $kinds = @('preinstall', 'installed', 'notinstalled')
    $wanted = @{}
    $connected = 0

    foreach ($id in ($AppIds | Where-Object { $_ } | Select-Object -Unique)) {
        # Only IDs that are safe as file names (letters, digits, . - _ +)
        if ($id -notmatch '^[A-Za-z0-9][A-Za-z0-9._+-]*$') { continue }

        $own = Join-Path $ModsDir "$id-preinstall.ps1"
        if ((Test-Path -LiteralPath $own) -and -not (Test-WUGeneratedFile $own)) {
            Write-WULog "$id has its own preinstall mod - not adding the open-app check." 'DarkYellow'
            continue
        }
        foreach ($kind in $kinds) {
            $file = Join-Path $ModsDir "$id-$kind.ps1"
            $wanted[$file.ToLowerInvariant()] = $true
            if ((Test-Path -LiteralPath $file) -and -not (Test-WUGeneratedFile $file)) { continue }
            Set-Content -LiteralPath $file -Value (Get-WUStubContent $kind) -Encoding UTF8
        }
        $connected++
    }

    # Clean up our files for apps that no longer have an update waiting
    foreach ($f in (Get-ChildItem -LiteralPath $ModsDir -Filter '*.ps1' -File -ErrorAction SilentlyContinue)) {
        if ($f.Name -like '_*') { continue }
        if ($f.Name -notmatch '-(preinstall|installed|notinstalled)\.ps1$') { continue }
        if ($wanted.ContainsKey($f.FullName.ToLowerInvariant())) { continue }
        if (Test-WUGeneratedFile $f.FullName) { Remove-Item -LiteralPath $f.FullName -Force -ErrorAction SilentlyContinue }
    }
    return $connected
}

function Get-WUOutdatedAppIds {
    # Asks winget through WAU's own function (only available inside a WAU run)
    if (-not (Get-Command -Name 'Get-WingetOutdatedApps' -ErrorAction SilentlyContinue)) { return @() }
    # WAU's own variable lives in a parent scope; Get-Variable finds it there
    $src = Get-Variable -Name 'WingetSourceCustom' -ValueOnly -ErrorAction SilentlyContinue
    if (-not $src) { $src = 'winget' }
    $list = Get-WingetOutdatedApps -src $src
    if ($list -is [string]) { return @() }   # "No update found ..."
    return @($list | ForEach-Object { $_.Id } | Where-Object { $_ })
}
