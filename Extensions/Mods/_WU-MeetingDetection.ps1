<#
.SYNOPSIS
    WindowsUpdater - meeting detection (extension for Winget-AutoUpdate).

.DESCRIPTION
    Finds out whether a signed-in user is probably in a call or meeting right now,
    so updates can wait instead of disturbing them.

    Works from the SYSTEM account (that is how WAU runs its mods) and therefore
    looks at every signed-in user, not only the one who started it.

    Signals:
      1. Microphone or camera in use right now. Windows records this for its
         privacy indicator in the registry (CapabilityAccessManager). This covers
         Teams, Zoom, Webex, Google Meet in a browser and any other call app.
      2. Processes that only run during a meeting (default: Zoom's CptHost.exe).

    Stale entries are ignored: an app that crashed while using the microphone can
    leave a "still in use" mark behind. A desktop app only counts if its program
    is still running, and any entry older than MaxSessionHours is ignored.

    Compatible with Windows PowerShell 5.1. Only defines functions, prints nothing.

    Developed by KopfscheuBasti · twitch.tv/KopfscheuBasti

.EXAMPLE
    # Manual test in an elevated PowerShell (best as SYSTEM, e.g. via PsExec -s):
    . .\_WU-MeetingDetection.ps1
    Get-WUMeetingStatus | Format-List
#>

function ConvertFrom-WUFileTime {
    # Registry stores the times as Windows FILETIME (QWORD). 0 or missing -> $null
    param([object]$Value)
    try {
        if ($null -eq $Value) { return $null }
        $ticks = [int64]$Value
        if ($ticks -le 0) { return $null }
        return [DateTime]::FromFileTimeUtc($ticks)
    }
    catch {
        return $null
    }
}

function Get-WUUserName {
    # Turns a SID into DOMAIN\User for readable logs. Falls back to the SID.
    param([string]$Sid)
    try {
        $id = New-Object System.Security.Principal.SecurityIdentifier($Sid)
        return $id.Translate([System.Security.Principal.NTAccount]).Value
    }
    catch {
        return $Sid
    }
}

function Get-WUDeviceUsage {
    <#
    .SYNOPSIS
        Lists apps that are using the microphone or camera right now.
    #>
    [CmdletBinding()]
    param(
        [string[]]$Capability = @('microphone', 'webcam'),
        [int]$MaxSessionHours = 8
    )

    $usage = @()
    $nowUtc = [DateTime]::UtcNow
    $storeSubPath = 'Software\Microsoft\Windows\CurrentVersion\CapabilityAccessManager\ConsentStore'

    # All loaded user profiles (real accounts start with S-1-5-21-, skip *_Classes) plus the machine-wide store
    $roots = @()
    $sids = Get-ChildItem -Path 'Registry::HKEY_USERS' -ErrorAction SilentlyContinue |
        Where-Object { $_.PSChildName -match '^S-1-5-21-[\d-]+$' } |
        Select-Object -ExpandProperty PSChildName
    foreach ($sid in $sids) {
        $roots += [pscustomobject]@{ Sid = $sid; Path = "Registry::HKEY_USERS\$sid\$storeSubPath" }
    }
    $roots += [pscustomobject]@{ Sid = $null; Path = "Registry::HKEY_LOCAL_MACHINE\$storeSubPath" }

    # Paths of running programs, to rule out stale entries of desktop apps
    $runningPaths = @{}
    foreach ($proc in (Get-Process -ErrorAction SilentlyContinue)) {
        try {
            if ($proc.Path) { $runningPaths[$proc.Path.ToLowerInvariant()] = $true }
        }
        catch { }
    }

    foreach ($root in $roots) {
        foreach ($cap in $Capability) {
            $capPath = "$($root.Path)\$cap"
            if (-not (Test-Path -LiteralPath $capPath)) { continue }

            # Store apps (e.g. new Teams) sit directly below, desktop apps below "NonPackaged"
            $keys = @()
            $keys += Get-ChildItem -LiteralPath $capPath -ErrorAction SilentlyContinue |
                Where-Object { $_.PSChildName -ne 'NonPackaged' }
            $nonPackagedPath = "$capPath\NonPackaged"
            if (Test-Path -LiteralPath $nonPackagedPath) {
                $keys += Get-ChildItem -LiteralPath $nonPackagedPath -ErrorAction SilentlyContinue
            }

            foreach ($key in $keys) {
                $start = ConvertFrom-WUFileTime $key.GetValue('LastUsedTimeStart')
                $stopRaw = $key.GetValue('LastUsedTimeStop')

                # "In use" = started, and stop time is exactly 0
                if ($null -eq $start -or $null -eq $stopRaw) { continue }
                if ([int64]$stopRaw -ne 0) { continue }

                # Too old -> leftover from a crash, ignore
                if (($nowUtc - $start).TotalHours -gt $MaxSessionHours) { continue }

                $isDesktopApp = ($key.PSParentPath -like '*\NonPackaged')
                $app = $key.PSChildName
                if ($isDesktopApp) {
                    # Desktop apps are stored as their exe path with '#' instead of '\'
                    $app = $app -replace '#', '\'
                    if (-not $runningPaths.ContainsKey($app.ToLowerInvariant())) { continue }
                }

                $user = 'Machine'
                if ($root.Sid) { $user = Get-WUUserName $root.Sid }

                $usage += [pscustomobject]@{
                    User   = $user
                    Device = $cap
                    App    = $app
                    Since  = $start.ToLocalTime()
                }
            }
        }
    }

    return , $usage
}

function Get-WUMeetingProcess {
    <#
    .SYNOPSIS
        Lists running processes that only exist during a meeting.
    #>
    [CmdletBinding()]
    param(
        [string[]]$ProcessName = @('CptHost')
    )
    $found = @()
    $names = @($ProcessName | Where-Object { $_ -and $_.Trim() } | ForEach-Object { ($_.Trim() -replace '\.exe$', '') })
    if ($names.Count -eq 0) { return , $found }
    foreach ($proc in (Get-Process -Name $names -ErrorAction SilentlyContinue)) {
        $found += [pscustomobject]@{ Name = $proc.ProcessName; Id = $proc.Id }
    }
    return , $found
}

function Test-WUUserSignedIn {
    # Someone has a desktop open (local or remote session)
    return ((@(Get-Process -Name 'explorer' -ErrorAction SilentlyContinue)).Count -gt 0)
}

function Get-WUMeetingStatus {
    <#
    .SYNOPSIS
        Combines all signals into one answer: is someone in a meeting right now?
    .OUTPUTS
        Object with InMeeting, UserSignedIn, Reasons, Devices, Processes.
    #>
    [CmdletBinding()]
    param(
        [string[]]$ProcessName = @('CptHost'),
        [int]$MaxSessionHours = 8
    )

    $signedIn = Test-WUUserSignedIn
    $devices = @(Get-WUDeviceUsage -MaxSessionHours $MaxSessionHours)
    $processes = @(Get-WUMeetingProcess -ProcessName $ProcessName)

    $reasons = @()
    foreach ($d in $devices) {
        $deviceName = 'microphone'
        if ($d.Device -eq 'webcam') { $deviceName = 'camera' }
        $appName = Split-Path -Leaf $d.App
        $reasons += "$deviceName in use by $appName ($($d.User), since $($d.Since.ToString('HH:mm')))"
    }
    foreach ($p in $processes) {
        $reasons += "meeting process running: $($p.Name).exe"
    }

    return [pscustomobject]@{
        InMeeting    = ($reasons.Count -gt 0)
        UserSignedIn = $signedIn
        Reasons      = $reasons
        Devices      = $devices
        Processes    = $processes
    }
}
