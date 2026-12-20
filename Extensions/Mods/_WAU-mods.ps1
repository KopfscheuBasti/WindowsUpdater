<#
.SYNOPSIS
    WindowsUpdater - pre-run check for Winget-AutoUpdate (WAU).

.DESCRIPTION
    WAU runs this file (as SYSTEM) before every update run. It answers with one
    line of JSON that tells WAU what to do:
      - "Continue": update now
      - "Postpone": try again in X hours (WAU creates a one-time task for that)

    1. Is someone in a meeting or call right now? If yes, the whole run
       (including the later user-context run) waits.
    2. Otherwise it connects the "is the app open? ask the user" check
       (_WU-AppHook.ps1) to every app that has an update waiting.

    If anything goes wrong in here, WAU continues normally: a broken check must
    never stop updates for good.

    Settings (optional) - registry, e.g. set by Intune, GPO or baramundi:
      HKLM\SOFTWARE\Policies\WindowsUpdater
        MeetingCheck           DWORD   1 = on (default), 0 = off
        MeetingPostponeHours   DWORD   hours to wait when a meeting is found (default 1)
        MeetingProcesses       SZ or MULTI_SZ   meeting-only processes, comma-separated
                                                 (default "CptHost" = Zoom meeting window)
        MaxDeviceSessionHours  DWORD   ignore microphone/camera marks older than this (default 8)
      More settings for the open-app check and the window: see README.

    Developed by KopfscheuBasti · twitch.tv/KopfscheuBasti
#>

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

try {
    . "$PSScriptRoot\_WU-Common.ps1"
    . "$PSScriptRoot\_WU-MeetingDetection.ps1"

    # 1. Meeting or call going on? Then the whole run waits.
    $meetingNote = 'Meeting check is switched off.'
    if ([int](Get-WUSetting 'MeetingCheck' 1) -eq 1) {
        $postponeHours = [double](Get-WUSetting 'MeetingPostponeHours' 1)
        $status = Get-WUMeetingStatus -ProcessName (Get-WUSettingList 'MeetingProcesses' 'CptHost') -MaxSessionHours ([int](Get-WUSetting 'MaxDeviceSessionHours' 8))
        if ($status.UserSignedIn -and $status.InMeeting) {
            $why = $status.Reasons -join '; '
            Write-WUResult -Action 'Postpone' -Message "Meeting or call detected ($why). Updates postponed by $postponeHours h." -LogLevel 'Yellow' -PostponeDuration $postponeHours
        }
        $meetingNote = 'No meeting detected.'
        if (-not $status.UserSignedIn) { $meetingNote = 'Nobody is signed in.' }
    }

    # 2. Connect the "is the app open?" check to every app that has an update waiting
    $appNote = ''
    try {
        . "$PSScriptRoot\_WU-ModStubs.ps1"
        if ([int](Get-WUSetting 'AppCheck' 1) -eq 1) {
            $count = Update-WUModStubs -AppIds (Get-WUOutdatedAppIds)
            $appNote = " Open-app check active for $count app(s)."
        }
        else {
            $null = Update-WUModStubs -AppIds @()
        }
    }
    catch {
        $appNote = " Open-app check could not be prepared ($($_.Exception.Message))."
    }

    Write-WUResult -Action 'Continue' -Message "$meetingNote Updating now.$appNote" -LogLevel 'Green'
}
catch {
    Write-WUResult -Action 'Continue' -Message "Pre-run check failed ($($_.Exception.Message)) - updating anyway." -LogLevel 'Yellow'
}
