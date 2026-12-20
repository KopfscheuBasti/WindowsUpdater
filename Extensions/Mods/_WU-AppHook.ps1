<#
.SYNOPSIS
    WindowsUpdater - runs before and after every single app update in WAU.

.DESCRIPTION
    Called for each app by the small per-app files that _WU-ModStubs.ps1 creates
    (<AppID>-preinstall.ps1 / -installed.ps1 / -notinstalled.ps1):

      -Phase Pre    Is the app open? If yes, ask the user (window via _WU-Dialog.ps1).
                    Returns $true = update now, $false = skip this app for now.
      -Phase Post   After the update: forget the postponements, restart the app
                    if we closed it.

    Rules:
      - App not open                          -> update silently
      - User postponed and time not reached   -> skip silently
      - Meeting/call right now                -> skip, try again in 1 h (not counted)
      - Postponed MaxDeferrals times, or MaxDeferralHours passed since the first
        question                              -> window with countdown, then update
      - No answer                             -> try again in 1 h (not counted)
      - Anything fails while the app is open  -> skip and try again in 1 h, so
        nobody loses unsaved work because of an error. If the app is not open,
        the update goes ahead as WAU normally would.

    Developed by KopfscheuBasti · twitch.tv/KopfscheuBasti
#>
param(
    [ValidateSet('Pre', 'Post')][string]$Phase,
    $App,
    [bool]$Success = $false
)

. "$PSScriptRoot\_WU-Common.ps1"
. "$PSScriptRoot\_WU-AppInUse.ps1"
. "$PSScriptRoot\_WU-MeetingDetection.ps1"

function Show-WUDialog {
    <#
        Shows the window for one user and waits for the answer.
        Returns an object with Result (now|later|timeout|error|noanswer), Hours, Relaunch, Closed.
    #>
    param($App, [object[]]$Processes, [bool]$Forced, [int]$DeferralsLeft, [datetime]$Deadline)

    $none = [pscustomobject]@{ Result = 'noanswer'; Hours = 0; Relaunch = @(); Closed = $false }
    $dataDir = Initialize-WUDataDir
    $dialogDir = Join-Path $dataDir 'dialog'
    $id = [guid]::NewGuid().ToString('N')
    $requestPath = Join-Path $dialogDir "$id.request.json"
    $answerPath = Join-Path $dialogDir "$id.answer.json"

    $timeout = [double](Get-WUSetting 'DialogTimeoutMinutes' 10)
    $countdown = [double](Get-WUSetting 'ForceCountdownMinutes' 5)
    $grace = [int](Get-WUSetting 'CloseGraceSeconds' 60)
    $deferHours = @(Get-WUSettingList 'DeferralOptionsHours' '1,2' | ForEach-Object { [double]$_ } | Where-Object { $_ -gt 0 })

    $logo = "$(Get-WUSetting 'DialogLogo' '')"
    if (-not $logo) {
        $defaultLogo = Join-Path $PSScriptRoot '_WU-Logo.png'
        if (Test-Path -LiteralPath $defaultLogo) { $logo = $defaultLogo }
    }

    $user = ($Processes | Where-Object { $_.User } | Select-Object -First 1).User
    $request = [ordered]@{
        Id                = $id
        AppName           = "$($App.Name)"
        AppId             = "$($App.Id)"
        FromVersion       = "$($App.Version)"
        ToVersion         = "$($App.AvailableVersion)"
        Forced            = $Forced
        DeferralsLeft     = $DeferralsLeft
        Deadline          = $Deadline.ToUniversalTime().ToString('o')
        DeferHours        = $deferHours
        TimeoutMinutes    = $timeout
        CountdownMinutes  = $countdown
        CloseGraceSeconds = $grace
        Title             = "$(Get-WUSetting 'DialogTitle' 'Updater')"
        LogoPath          = $logo
        Accent            = "$(Get-WUSetting 'DialogAccentColor' '#FE6900')"
        Language          = "$(Get-WUSetting 'DialogLanguage' '')"
        ProcessIds        = @($Processes | Where-Object { -not $user -or $_.User -eq $user } | ForEach-Object { $_.Id })
    }
    ($request | ConvertTo-Json -Compress) | Set-Content -LiteralPath $requestPath -Encoding UTF8

    $dialogScript = Join-Path $PSScriptRoot '_WU-Dialog.ps1'
    $psArgs = "-NoProfile -ExecutionPolicy Bypass -WindowStyle Hidden -File `"$dialogScript`" -Request `"$requestPath`""
    $task = $null
    try {
        if ($Script:WUIsSystem) {
            if (-not $user) {
                Write-WULog "Could not tell who has $($App.Name) open." 'Yellow'
                return $none
            }
            Write-WULog "Asking $user about $($App.Name)$(if ($Forced) { ' (no more postponing)' })..." 'Cyan'
            $task = Start-WUAsUser -User $user -FilePath 'powershell.exe' -Arguments $psArgs -Purpose 'Dialog'
            if (-not $task) { return $none }
            # Wait for the answer: window time + closing time + a little extra
            $maxWait = (([math]::Max($timeout, $countdown)) * 60) + $grace + 90
            $until = (Get-Date).AddSeconds($maxWait)
            while (-not (Test-Path -LiteralPath $answerPath) -and (Get-Date) -lt $until) {
                Start-Sleep -Seconds 2
                $info = Get-ScheduledTaskInfo -TaskPath '\WAU\' -TaskName $task -ErrorAction SilentlyContinue
                $state = (Get-ScheduledTask -TaskPath '\WAU\' -TaskName $task -ErrorAction SilentlyContinue).State
                # Task already finished without writing an answer -> give up early
                if ($info -and $info.LastRunTime -gt (Get-Date).AddYears(-1) -and $state -eq 'Ready' -and -not (Test-Path -LiteralPath $answerPath)) {
                    Start-Sleep -Seconds 2
                    break
                }
            }
        }
        else {
            # User context: we already are the user, show it directly
            & powershell.exe -NoProfile -ExecutionPolicy Bypass -WindowStyle Hidden -File $dialogScript -Request $requestPath | Out-Null
        }

        if (-not (Test-Path -LiteralPath $answerPath)) { return $none }
        $answer = Get-Content -LiteralPath $answerPath -Raw -Encoding UTF8 | ConvertFrom-Json

        # The answer file was written by the user: accept only what we offered
        if ($answer.Id -ne $id) { return $none }
        switch ("$($answer.Result)") {
            'now' {
                $relaunch = @($answer.Relaunch | Where-Object { $_ -and ($Processes.Path -contains $_) })
                return [pscustomobject]@{ Result = 'now'; Hours = 0; Relaunch = $relaunch; Closed = [bool]$answer.Closed }
            }
            'later' {
                $h = [double]$answer.Hours
                if ($Forced -or ($deferHours -notcontains $h)) { return $none }
                return [pscustomobject]@{ Result = 'later'; Hours = $h; Relaunch = @(); Closed = $false }
            }
            'timeout' { return [pscustomobject]@{ Result = 'timeout'; Hours = 0; Relaunch = @(); Closed = $false } }
            default { return $none }
        }
    }
    finally {
        Remove-WUTask $task
        Remove-Item -LiteralPath $requestPath, $answerPath -Force -ErrorAction SilentlyContinue
    }
}

function Invoke-WUPreCheck {
    param($App)

    if ([int](Get-WUSetting 'AppCheck' 1) -ne 1) { return $true }

    $processes = @(Get-WUAppProcess -App $App)
    if ($processes.Count -eq 0) { return $true }   # not open -> update silently

    $names = ($processes | ForEach-Object { $_.Name } | Select-Object -Unique) -join ', '
    Write-WULog "$($App.Name) is open ($names)." 'Cyan'

    # Open for several people at once (e.g. a terminal server): nobody can decide for the others
    $users = @($processes | ForEach-Object { $_.User } | Where-Object { $_ } | Select-Object -Unique)
    if ($users.Count -gt 1) {
        Write-WULog "$($App.Name) is open for several users ($($users -join ', ')) - skipping, trying again later." 'DarkYellow'
        Register-WURerun -Hours 1
        return $false
    }

    $state = Read-WUState
    $entry = Get-WUAppState -State $state -AppId $App.Id
    $now = Get-Date

    if ($entry.NextAsk -and $now -lt $entry.NextAsk) {
        Write-WULog "Postponed by the user until $($entry.NextAsk.ToString('dd.MM. HH:mm')) - skipping $($App.Name)." 'DarkYellow'
        return $false
    }

    $meeting = Get-WUMeetingStatus -ProcessName (Get-WUSettingList 'MeetingProcesses' 'CptHost') -MaxSessionHours ([int](Get-WUSetting 'MaxDeviceSessionHours' 8))
    if ($meeting.InMeeting -and [int](Get-WUSetting 'MeetingCheck' 1) -eq 1) {
        Write-WULog "Meeting or call going on ($($meeting.Reasons -join '; ')) - not asking now." 'DarkYellow'
        Register-WURerun -Hours 1
        return $false
    }

    $maxDeferrals = [int](Get-WUSetting 'MaxDeferrals' 3)
    $maxHours = [double](Get-WUSetting 'MaxDeferralHours' 72)
    $first = $entry.FirstAsked
    if (-not $first) { $first = $now }
    $deadline = $first.AddHours($maxHours)
    $forced = ($entry.Deferrals -ge $maxDeferrals) -or ($now -ge $deadline)
    $left = [math]::Max(0, $maxDeferrals - $entry.Deferrals)

    $answer = Show-WUDialog -App $App -Processes $processes -Forced $forced -DeferralsLeft $left -Deadline $deadline

    switch ($answer.Result) {
        'now' {
            Write-WULog "User chose: update $($App.Name) now." 'Green'
            Stop-WUAppProcess -Processes $processes
            $entry.Relaunch = @($answer.Relaunch)
            $entry.RelaunchUser = "$(($processes | Where-Object { $_.User } | Select-Object -First 1).User)"
            $entry.NextAsk = $null
            Save-WUState $state
            return $true
        }
        'later' {
            $entry.Deferrals = [int]$entry.Deferrals + 1
            if (-not $entry.FirstAsked) { $entry.FirstAsked = $now }
            $entry.NextAsk = $now.AddHours($answer.Hours)
            Save-WUState $state
            Write-WULog "User postponed $($App.Name) by $($answer.Hours) h ($($entry.Deferrals)/$maxDeferrals)." 'Yellow'
            Register-WURerun -Hours $answer.Hours
            return $false
        }
        'timeout' {
            if (-not $entry.FirstAsked) { $entry.FirstAsked = $now }
            $entry.NextAsk = $now.AddHours(1)
            Save-WUState $state
            Write-WULog "No answer for $($App.Name) - asking again in 1 h (not counted)." 'Yellow'
            Register-WURerun -Hours 1
            return $false
        }
        default {
            Write-WULog "Could not ask about $($App.Name) - trying again in 1 h." 'Yellow'
            Register-WURerun -Hours 1
            return $false
        }
    }
}

function Complete-WUApp {
    param($App, [bool]$Success)
    $state = Read-WUState
    if (-not $state.ContainsKey($App.Id)) { return }
    $entry = $state[$App.Id]

    # Restart what we closed, in the session of the user who had it open
    $owner = "$($entry.RelaunchUser)"
    foreach ($exe in @($entry.Relaunch)) {
        if (-not (Test-Path -LiteralPath $exe)) { continue }
        if ($Script:WUIsSystem -and -not $owner) { continue }
        $task = Start-WUAsUser -User $owner -FilePath $exe -Purpose 'Restart'
        if ($task) { Start-Sleep -Seconds 3; Remove-WUTask $task }
        Write-WULog "Restarted $exe." 'Green'
    }

    if ($Success) {
        [void]$state.Remove($App.Id)
    }
    else {
        $entry.Relaunch = @()
        $entry.RelaunchUser = ''
    }
    Save-WUState $state
}

try {
    if ($Phase -eq 'Post') {
        Complete-WUApp -App $App -Success $Success
        return $true
    }
    return (Invoke-WUPreCheck -App $App)
}
catch {
    Write-WULog "Check for $($App.Name) failed: $($_.Exception.Message)" 'Red'
    if ($Phase -eq 'Pre') {
        # Only skip if the app might be open; otherwise do not block the update
        try { if (@(Get-WUAppProcess -App $App).Count -gt 0) { Register-WURerun -Hours 1; return $false } } catch { }
    }
    return $true
}
