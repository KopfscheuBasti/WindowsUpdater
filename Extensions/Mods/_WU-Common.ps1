<#
.SYNOPSIS
    WindowsUpdater - shared helpers: settings, logging, data folders, state, re-run scheduling.

.DESCRIPTION
    Dot-sourced by the other _WU-*.ps1 files. Defines functions only, prints nothing.
    Compatible with Windows PowerShell 5.1.

    Settings come from the registry key HKLM\SOFTWARE\Policies\WindowsUpdater
    (set by Intune, GPO, baramundi or by hand). See README for the full list.

    Developed by KopfscheuBasti · twitch.tv/KopfscheuBasti
#>

$Script:WUPolicyPath = 'HKLM:\SOFTWARE\Policies\WindowsUpdater'
$Script:WUModsDir = $PSScriptRoot
$Script:WUInstallDir = Split-Path -Path $PSScriptRoot -Parent
$Script:WUIsSystem = [System.Security.Principal.WindowsIdentity]::GetCurrent().IsSystem

# Well-known SIDs (language independent)
$Script:WUSidSystem = 'S-1-5-18'
$Script:WUSidAdmins = 'S-1-5-32-544'
$Script:WUSidUsers = 'S-1-5-32-545'
$Script:WUSidCreatorOwner = 'S-1-3-0'

function Get-WUSetting {
    # One value from the policy key, or the default when missing/empty
    param([string]$Name, $Default)
    try {
        $item = Get-ItemProperty -Path $Script:WUPolicyPath -Name $Name -ErrorAction Stop
        $value = $item.$Name
        if ($null -eq $value -or "$value" -eq '') { return $Default }
        return $value
    }
    catch {
        return $Default
    }
}

function Get-WUSettingList {
    # A list setting: MULTI_SZ or one comma-separated string
    param([string]$Name, [string]$Default)
    $raw = Get-WUSetting $Name $Default
    return @($raw | ForEach-Object { "$_" -split ',' } | ForEach-Object { $_.Trim() } | Where-Object { $_ })
}

function Write-WULog {
    # Writes into WAU's log when running inside WAU, otherwise to the verbose stream
    param([string]$Message, [string]$Color = 'White')
    $text = "[WindowsUpdater] $Message"
    if (Get-Command -Name 'Write-ToLog' -ErrorAction SilentlyContinue) {
        Write-ToLog $text $Color
    }
    else {
        Write-Verbose $text
    }
}

function Get-WUDataDir {
    # SYSTEM: C:\ProgramData\WindowsUpdater   User context: %LOCALAPPDATA%\WindowsUpdater
    if ($Script:WUIsSystem) { return (Join-Path $env:ProgramData 'WindowsUpdater') }
    return (Join-Path $env:LOCALAPPDATA 'WindowsUpdater')
}

function New-WURule {
    param([string]$Sid, [string]$Rights, [string]$Inherit = 'ContainerInherit,ObjectInherit', [string]$Propagate = 'None')
    $account = New-Object System.Security.Principal.SecurityIdentifier($Sid)
    return New-Object System.Security.AccessControl.FileSystemAccessRule($account, $Rights, $Inherit, $Propagate, 'Allow')
}

function Initialize-WUDataDir {
    <#
        Creates the data folders and, as SYSTEM, locks them down:
          WindowsUpdater\          SYSTEM + Administrators full, Users read
          WindowsUpdater\dialog\   additionally: Users may create files (their answers),
                                   and only edit/delete the files they created themselves
        Owner is always reset to Administrators, so a folder that a user created
        beforehand cannot be used to tamper with the state.
    #>
    $root = Get-WUDataDir
    $dialog = Join-Path $root 'dialog'
    foreach ($dir in @($root, $dialog)) {
        if (-not (Test-Path -LiteralPath $dir)) { New-Item -ItemType Directory -Path $dir -Force | Out-Null }
    }
    if (-not $Script:WUIsSystem) { return $root }

    $admins = New-Object System.Security.Principal.SecurityIdentifier($Script:WUSidAdmins)

    $acl = New-Object System.Security.AccessControl.DirectorySecurity
    $acl.SetOwner($admins)
    $acl.SetAccessRuleProtection($true, $false)
    $acl.AddAccessRule((New-WURule $Script:WUSidSystem 'FullControl'))
    $acl.AddAccessRule((New-WURule $Script:WUSidAdmins 'FullControl'))
    $acl.AddAccessRule((New-WURule $Script:WUSidUsers 'ReadAndExecute'))
    Set-Acl -LiteralPath $root -AclObject $acl

    $acl = New-Object System.Security.AccessControl.DirectorySecurity
    $acl.SetOwner($admins)
    $acl.SetAccessRuleProtection($true, $false)
    $acl.AddAccessRule((New-WURule $Script:WUSidSystem 'FullControl'))
    $acl.AddAccessRule((New-WURule $Script:WUSidAdmins 'FullControl'))
    $acl.AddAccessRule((New-WURule $Script:WUSidUsers 'ReadAndExecute'))
    # "Create files" on this folder only
    $acl.AddAccessRule((New-WURule $Script:WUSidUsers 'CreateFiles' 'None' 'None'))
    # Whoever created a file may change/delete it (needed for write-then-rename of the answer)
    $acl.AddAccessRule((New-WURule $Script:WUSidCreatorOwner 'Modify' 'ContainerInherit,ObjectInherit' 'InheritOnly'))
    Set-Acl -LiteralPath $dialog -AclObject $acl

    return $root
}

#region State (deferrals per app)

function ConvertTo-WUDate {
    param([object]$Value)
    if ($null -eq $Value -or "$Value" -eq '') { return $null }
    try { return [DateTime]::Parse("$Value", [Globalization.CultureInfo]::InvariantCulture, [Globalization.DateTimeStyles]::RoundtripKind).ToLocalTime() }
    catch { return $null }
}

function Read-WUState {
    # Returns a hashtable: AppId -> @{ FirstAsked; Deferrals; NextAsk; Relaunch; RelaunchUser }
    $state = @{}
    $path = Join-Path (Get-WUDataDir) 'state.json'
    if (-not (Test-Path -LiteralPath $path)) { return $state }
    try {
        $json = Get-Content -LiteralPath $path -Raw -Encoding UTF8 | ConvertFrom-Json
        foreach ($prop in $json.PSObject.Properties) {
            $v = $prop.Value
            $state[$prop.Name] = @{
                FirstAsked = ConvertTo-WUDate $v.FirstAsked
                Deferrals  = [int]$v.Deferrals
                NextAsk    = ConvertTo-WUDate $v.NextAsk
                Relaunch     = @($v.Relaunch | Where-Object { $_ })
                RelaunchUser = "$($v.RelaunchUser)"
            }
        }
    }
    catch {
        Write-WULog "State file unreadable, starting fresh ($($_.Exception.Message))" 'Yellow'
    }
    return $state
}

function Save-WUState {
    param([hashtable]$State)
    $dir = Initialize-WUDataDir
    $out = [ordered]@{}
    foreach ($key in ($State.Keys | Sort-Object)) {
        $e = $State[$key]
        $first = $null; $next = $null
        if ($e.FirstAsked) { $first = $e.FirstAsked.ToUniversalTime().ToString('o') }
        if ($e.NextAsk) { $next = $e.NextAsk.ToUniversalTime().ToString('o') }
        $out[$key] = [ordered]@{
            FirstAsked = $first
            Deferrals  = [int]$e.Deferrals
            NextAsk    = $next
            Relaunch     = @($e.Relaunch)
            RelaunchUser = "$($e.RelaunchUser)"
        }
    }
    $path = Join-Path $dir 'state.json'
    $tmp = "$path.tmp"
    ($out | ConvertTo-Json -Depth 5) | Set-Content -LiteralPath $tmp -Encoding UTF8
    Move-Item -LiteralPath $tmp -Destination $path -Force
}

function Get-WUAppState {
    param([hashtable]$State, [string]$AppId)
    if (-not $State.ContainsKey($AppId)) {
        $State[$AppId] = @{ FirstAsked = $null; Deferrals = 0; NextAsk = $null; Relaunch = @(); RelaunchUser = '' }
    }
    return $State[$AppId]
}

#endregion

function Register-WURerun {
    <#
        Makes sure WAU runs again in $Hours hours (SYSTEM only).
        Keeps a single one-time task \WAU\Postponed-WindowsUpdater; an earlier time wins.
        The task deletes itself after it ran.
    #>
    param([double]$Hours)
    if (-not $Script:WUIsSystem) {
        Write-WULog 'User context: no extra run scheduled, the next regular run will ask again.' 'DarkYellow'
        return
    }
    $when = (Get-Date).AddHours($Hours)
    $taskPath = '\WAU\'
    $taskName = 'Postponed-WindowsUpdater'
    try {
        $existing = Get-ScheduledTask -TaskPath $taskPath -TaskName $taskName -ErrorAction SilentlyContinue
        if ($existing) {
            $start = $null
            try { $start = [DateTime]::Parse($existing.Triggers[0].StartBoundary) } catch { }
            if ($start -and $start -gt (Get-Date) -and $start -le $when) {
                Write-WULog "Next run already planned for $($start.ToString('dd.MM. HH:mm'))." 'DarkYellow'
                return
            }
            Unregister-ScheduledTask -TaskPath $taskPath -TaskName $taskName -Confirm:$false
        }
        $script = Join-Path $Script:WUInstallDir 'Winget-Upgrade.ps1'
        $action = New-ScheduledTaskAction -Execute 'powershell.exe' -Argument "-NoProfile -ExecutionPolicy Bypass -File `"$script`""
        $trigger = New-ScheduledTaskTrigger -Once -At $when
        $trigger.EndBoundary = $when.AddMinutes(1).ToString('yyyy-MM-ddTHH:mm:ss')
        $settings = New-ScheduledTaskSettingsSet -AllowStartIfOnBatteries -DontStopIfGoingOnBatteries -StartWhenAvailable -ExecutionTimeLimit (New-TimeSpan -Hours 2) -DeleteExpiredTaskAfter (New-TimeSpan -Seconds 0)
        $principal = New-ScheduledTaskPrincipal -UserId 'SYSTEM' -LogonType ServiceAccount -RunLevel Highest
        Register-ScheduledTask -TaskPath $taskPath -TaskName $taskName -Action $action -Trigger $trigger -Settings $settings -Principal $principal -Description 'WindowsUpdater: run again after a postponed update' | Out-Null
        Write-WULog "Next run planned for $($when.ToString('dd.MM. HH:mm'))." 'DarkYellow'
    }
    catch {
        Write-WULog "Could not plan the next run: $($_.Exception.Message)" 'Red'
    }
}

function Start-WUAsUser {
    <#
        Starts a program in the desktop session of one user (SYSTEM only),
        through a one-time scheduled task that runs as that user.
        Returns the task name so the caller can clean up, or $null on failure.
    #>
    param([string]$User, [string]$FilePath, [string]$Arguments = '', [string]$Purpose = 'Run')
    if (-not $Script:WUIsSystem) {
        Start-Process -FilePath $FilePath -ArgumentList $Arguments
        return $null
    }
    $taskPath = '\WAU\'
    $taskName = "WindowsUpdater-$Purpose-$([guid]::NewGuid().ToString('N').Substring(0, 8))"
    try {
        if ($Arguments) { $action = New-ScheduledTaskAction -Execute $FilePath -Argument $Arguments }
        else { $action = New-ScheduledTaskAction -Execute $FilePath }
        $principal = New-ScheduledTaskPrincipal -UserId $User -LogonType Interactive -RunLevel Limited
        $settings = New-ScheduledTaskSettingsSet -AllowStartIfOnBatteries -DontStopIfGoingOnBatteries -ExecutionTimeLimit (New-TimeSpan -Hours 1)
        Register-ScheduledTask -TaskPath $taskPath -TaskName $taskName -Action $action -Principal $principal -Settings $settings -Description "WindowsUpdater: $Purpose" | Out-Null
        Start-ScheduledTask -TaskPath $taskPath -TaskName $taskName
        return $taskName
    }
    catch {
        Write-WULog "Could not start '$FilePath' for $User`: $($_.Exception.Message)" 'Red'
        Remove-WUTask $taskName
        return $null
    }
}

function Remove-WUTask {
    param([string]$TaskName)
    if (-not $TaskName) { return }
    Unregister-ScheduledTask -TaskPath '\WAU\' -TaskName $TaskName -Confirm:$false -ErrorAction SilentlyContinue
}
