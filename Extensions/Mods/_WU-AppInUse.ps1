<#
.SYNOPSIS
    WindowsUpdater - find out whether an app that is about to be updated is open.

.DESCRIPTION
    winget does not say which program belongs to a package (Google.Chrome -> chrome.exe).
    Two ways are combined:

      1. Automatic: Windows' list of installed programs ("Apps & features") knows
         where an app is installed. Any program running from that folder counts.
      2. By hand: _WU-AppProcesses.txt next to this file, for special cases:
             Google.Chrome = chrome
             Mozilla.Firefox* = firefox, crashreporter

    Only processes in a user's desktop session count (session 0 = background services,
    the installer handles those itself).

    Developed by KopfscheuBasti · twitch.tv/KopfscheuBasti
#>

function Read-WUProcessMap {
    # Reads _WU-AppProcesses.txt -> list of @{ Pattern; Names }
    $map = @()
    $file = Join-Path $PSScriptRoot '_WU-AppProcesses.txt'
    if (-not (Test-Path -LiteralPath $file)) { return , $map }
    foreach ($line in (Get-Content -LiteralPath $file -Encoding UTF8)) {
        $clean = ($line -replace '#.*$', '').Trim()
        if (-not $clean -or $clean -notmatch '=') { continue }
        $parts = $clean -split '=', 2
        $names = @($parts[1] -split ',' | ForEach-Object { ($_.Trim() -replace '\.exe$', '') } | Where-Object { $_ })
        if ($parts[0].Trim() -and $names.Count -gt 0) {
            $map += @{ Pattern = $parts[0].Trim(); Names = $names }
        }
    }
    return , $map
}

function Test-WUSafeFolder {
    # Refuses folders that are far too broad (C:\, Program Files, Windows, ...)
    param([string]$Folder)
    if (-not $Folder) { return $false }
    try { $full = [System.IO.Path]::GetFullPath($Folder).TrimEnd('\') } catch { return $false }
    if (-not (Test-Path -LiteralPath $full -PathType Container)) { return $false }
    if (($full -split '\\').Count -lt 3) { return $false }   # at least C:\A\B
    $tooBroad = @($env:ProgramFiles, ${env:ProgramFiles(x86)}, $env:ProgramW6432, $env:ProgramData, $env:SystemDrive,
        (Join-Path $env:SystemDrive 'Users'), $env:LOCALAPPDATA, $env:APPDATA, (Join-Path $env:LOCALAPPDATA 'Programs')) |
        Where-Object { $_ } | ForEach-Object { $_.TrimEnd('\') }
    if ($tooBroad -contains $full) { return $false }
    if ($env:windir -and $full.StartsWith($env:windir, [StringComparison]::OrdinalIgnoreCase)) { return $false }
    return $true
}

function Get-WUExeFolder {
    # Folder of an exe path inside text like '"C:\x\app.exe",0' or 'C:\x\uninst.exe /S'
    param([string]$Text)
    if (-not $Text) { return $null }
    if ($Text -match '^\s*"([^"]+\.exe)"' -or $Text -match '^\s*([^",]+?\.exe)') {
        $exe = $Matches[1]
        if ($exe -match '\\(msiexec|rundll32|MsiExec)\.exe$') { return $null }
        return (Split-Path -Path $exe -Parent)
    }
    return $null
}

function Get-WUAppInstallFolder {
    # Install folders for an app, looked up by its display name
    param([string]$AppName)
    $folders = @()
    if (-not $AppName) { return , $folders }
    $keys = @(
        'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Uninstall',
        'HKLM:\SOFTWARE\WOW6432Node\Microsoft\Windows\CurrentVersion\Uninstall'
    )
    if (-not [System.Security.Principal.WindowsIdentity]::GetCurrent().IsSystem) {
        $keys += 'HKCU:\SOFTWARE\Microsoft\Windows\CurrentVersion\Uninstall'
    }
    foreach ($key in $keys) {
        foreach ($entry in (Get-ChildItem -Path $key -ErrorAction SilentlyContinue)) {
            $p = Get-ItemProperty -LiteralPath $entry.PSPath -ErrorAction SilentlyContinue
            $name = "$($p.DisplayName)".Trim()
            if (-not $name) { continue }
            # winget usually shows the same name; allow "Name" vs. "Name (x64)" style differences
            $same = ($name -eq $AppName) -or $name.StartsWith($AppName, [StringComparison]::OrdinalIgnoreCase) -or $AppName.StartsWith($name, [StringComparison]::OrdinalIgnoreCase)
            if (-not $same) { continue }
            $candidates = @("$($p.InstallLocation)".Trim('" '), (Get-WUExeFolder "$($p.DisplayIcon)"), (Get-WUExeFolder "$($p.UninstallString)"))
            foreach ($c in $candidates) {
                if ((Test-WUSafeFolder $c) -and ($folders -notcontains $c)) { $folders += $c.TrimEnd('\') }
            }
        }
    }
    return , $folders
}

function Get-WUAppProcess {
    <#
    .SYNOPSIS
        Running processes of an app in users' desktop sessions.
    .OUTPUTS
        Objects with Name, Id, Path, SessionId, User (DOMAIN\name).
    #>
    [CmdletBinding()]
    param([Parameter(Mandatory = $true)]$App)

    $names = @()
    foreach ($m in (Read-WUProcessMap)) {
        if ($App.Id -like $m.Pattern) { $names += $m.Names }
    }
    $folders = @(Get-WUAppInstallFolder -AppName $App.Name)

    $isSystem = [System.Security.Principal.WindowsIdentity]::GetCurrent().IsSystem
    $mySession = [System.Diagnostics.Process]::GetCurrentProcess().SessionId

    $found = @()
    if ($names.Count -eq 0 -and $folders.Count -eq 0) { return , $found }

    foreach ($p in (Get-CimInstance -ClassName Win32_Process -ErrorAction SilentlyContinue)) {
        if ($p.SessionId -eq 0) { continue }
        if (-not $isSystem -and $p.SessionId -ne $mySession) { continue }
        $base = ($p.Name -replace '\.exe$', '')
        $match = ($names -contains $base)
        if (-not $match -and $p.ExecutablePath) {
            foreach ($f in $folders) {
                if ($p.ExecutablePath.StartsWith("$f\", [StringComparison]::OrdinalIgnoreCase)) { $match = $true; break }
            }
        }
        if (-not $match) { continue }

        $user = $null
        try {
            $owner = Invoke-CimMethod -InputObject $p -MethodName GetOwner -ErrorAction Stop
            if ($owner.User) { $user = "$($owner.Domain)\$($owner.User)" }
        }
        catch { }
        $found += [pscustomobject]@{
            Name      = $p.Name
            Id        = [int]$p.ProcessId
            Path      = $p.ExecutablePath
            SessionId = [int]$p.SessionId
            User      = $user
        }
    }
    return , $found
}

function Stop-WUAppProcess {
    # Ends whatever is still running after the user agreed (the dialog already asked the app to close)
    param([object[]]$Processes)
    foreach ($proc in $Processes) {
        $p = Get-Process -Id $proc.Id -ErrorAction SilentlyContinue
        if ($p -and $p.Path -eq $proc.Path) {
            Stop-Process -Id $proc.Id -Force -ErrorAction SilentlyContinue
        }
    }
    Start-Sleep -Seconds 2
}
