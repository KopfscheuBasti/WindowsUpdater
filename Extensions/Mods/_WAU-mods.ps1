<#
.SYNOPSIS
    WindowsUpdater - pre-run check for Winget-AutoUpdate (WAU).

.DESCRIPTION
    WAU runs this file (as SYSTEM) before every update run. It answers with one
    line of JSON that tells WAU what to do:
      - "Continue": update now
      - "Postpone": try again in X hours (WAU creates a one-time task for that)

    Today it checks one thing: is someone in a meeting or call right now?
    If yes, the whole run (including the later user-context run) waits.

    If anything goes wrong in here, WAU continues normally: a broken check must
    never stop updates for good.

    Settings (optional) - registry, e.g. set by Intune, GPO or baramundi:
      HKLM\SOFTWARE\Policies\WindowsUpdater
        MeetingCheck           DWORD   1 = on (default), 0 = off
        MeetingPostponeHours   DWORD   hours to wait when a meeting is found (default 1)
        MeetingProcesses       SZ or MULTI_SZ   meeting-only processes, comma-separated
                                                 (default "CptHost" = Zoom meeting window)
        MaxDeviceSessionHours  DWORD   ignore microphone/camera marks older than this (default 8)

    Developed by KopfscheuBasti · twitch.tv/KopfscheuBasti
#>

$PolicyPath = 'HKLM:\SOFTWARE\Policies\WindowsUpdater'

function Write-WUResult {
    # Prints the one JSON line WAU reads, then ends this script with exit code 0
    param(
        [string]$Action,
        [string]$Message,
        [string]$LogLevel = 'White',
        [double]$PostponeDuration = 0
    )
    $result = [ordered]@{
        Action   = $Action
        Message  = "[WindowsUpdater] $Message"
        LogLevel = $LogLevel
    }
    if ($Action -eq 'Postpone') { $result.PostponeDuration = $PostponeDuration }
    Write-Output ($result | ConvertTo-Json -Compress)
    exit 0
}

function Get-WUSetting {
    # Reads one value from the policy key, or returns the default
    param([string]$Name, $Default)
    try {
        $item = Get-ItemProperty -Path $PolicyPath -Name $Name -ErrorAction Stop
        $value = $item.$Name
        if ($null -eq $value -or "$value" -eq '') { return $Default }
        return $value
    }
    catch {
        return $Default
    }
}

try {
    . "$PSScriptRoot\_WU-MeetingDetection.ps1"

    $meetingCheck = [int](Get-WUSetting 'MeetingCheck' 1)
    $postponeHours = [double](Get-WUSetting 'MeetingPostponeHours' 1)
    $maxSessionHours = [int](Get-WUSetting 'MaxDeviceSessionHours' 8)
    $processSetting = Get-WUSetting 'MeetingProcesses' 'CptHost'
    # Accept MULTI_SZ (array) or one comma-separated string
    $processNames = @($processSetting | ForEach-Object { "$_" -split ',' } | ForEach-Object { $_.Trim() } | Where-Object { $_ })

    if ($meetingCheck -ne 1) {
        Write-WUResult -Action 'Continue' -Message 'Meeting check is switched off.' -LogLevel 'Cyan'
    }

    $status = Get-WUMeetingStatus -ProcessName $processNames -MaxSessionHours $maxSessionHours

    if (-not $status.UserSignedIn) {
        Write-WUResult -Action 'Continue' -Message 'Nobody is signed in - updating now.' -LogLevel 'Green'
    }

    if ($status.InMeeting) {
        $why = $status.Reasons -join '; '
        Write-WUResult -Action 'Postpone' -Message "Meeting or call detected ($why). Updates postponed by $postponeHours h." -LogLevel 'Yellow' -PostponeDuration $postponeHours
    }

    Write-WUResult -Action 'Continue' -Message 'No meeting detected - updating now.' -LogLevel 'Green'
}
catch {
    Write-WUResult -Action 'Continue' -Message "Meeting check failed ($($_.Exception.Message)) - updating anyway." -LogLevel 'Yellow'
}
