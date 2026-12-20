# Test-Checkliste: Meeting-Erkennung

Bitte **nicht auf einem Arbeitsrechner** testen, sondern in einer VM oder der Windows Sandbox.
Für Test 4 und 5 braucht es eine VM mit Mikrofon oder Kamera (bzw. durchgereichtem Gerät) und Zoom.

## Vorbereitung

1. Windows-VM mit aktuellem Windows 10/11, winget vorhanden (`winget --version` in PowerShell).
2. [PsExec](https://learn.microsoft.com/sysinternals/downloads/psexec) herunterladen, um als SYSTEM zu testen (so läuft es später auch).
3. Den Ordner `Extensions\Mods` aus dem Repo nach `C:\Test\Mods` kopieren.

## Teil A: Erkennung allein testen (ohne WAU)

PowerShell **als Administrator** öffnen, dann eine SYSTEM-PowerShell starten:

```powershell
psexec -s -i powershell.exe
```

In der neuen SYSTEM-PowerShell:

```powershell
Set-ExecutionPolicy -Scope Process Bypass
cd C:\Test\Mods
. .\_WU-MeetingDetection.ps1
Get-WUMeetingStatus | Format-List
.\_WAU-mods.ps1
```

| # | Situation | Erwartet bei `Get-WUMeetingStatus` | Erwartet bei `_WAU-mods.ps1` | ✔ |
|---|---|---|---|---|
| 1 | Nichts läuft | `InMeeting : False`, `UserSignedIn : True` | `"Action":"Continue"` … „No meeting detected“ | |
| 2 | Windows-Sprachrekorder nimmt auf | `InMeeting : True`, Grund „microphone in use by …SoundRecorder…“ | `"Action":"Postpone"`, `"PostponeDuration":1` | |
| 3 | Windows-Kamera-App offen | `InMeeting : True`, Grund „camera in use by …“ | `"Action":"Postpone"` | |
| 4 | Teams- oder Zoom-Testanruf läuft | `InMeeting : True`, Grund nennt Teams/Zoom | `"Action":"Postpone"` | |
| 5 | Zoom-Meeting offen, Mikro **stumm** | `InMeeting : True` (Grund: `CptHost.exe` oder Mikro, je nach Zoom) | `"Action":"Postpone"` | |
| 6 | Aufnahme aus Test 2 beendet | wieder `InMeeting : False` | `"Action":"Continue"` | |

Bitte bei jedem Test die Ausgabe kurz notieren oder einen Screenshot machen, vor allem wenn etwas anders aussieht.

## Teil B: Einstellungen

In der Admin-PowerShell (nicht SYSTEM nötig):

```powershell
New-Item -Path 'HKLM:\SOFTWARE\Policies\WindowsUpdater' -Force | Out-Null
Set-ItemProperty -Path 'HKLM:\SOFTWARE\Policies\WindowsUpdater' -Name MeetingPostponeHours -Value 2 -Type DWord
```

| # | Test | Erwartet | ✔ |
|---|---|---|---|
| 7 | Test 2 wiederholen | `"PostponeDuration":2` | |
| 8 | `MeetingCheck` = 0 setzen, Test 2 wiederholen | `"Action":"Continue"` … „switched off“ | |

Danach aufräumen: `Remove-Item 'HKLM:\SOFTWARE\Policies\WindowsUpdater' -Recurse`

## Teil C: Zusammen mit WAU

1. `WAU.msi` (v2.12.0) neben den `Mods`-Ordner legen (siehe README).
2. Installieren: `msiexec /i WAU.msi /qn RUN_WAU=NO USERCONTEXT=1`
3. Prüfen, dass `C:\Program Files\Winget-AutoUpdate\mods\_WAU-mods.ps1` existiert.

| # | Test | Erwartet | ✔ |
|---|---|---|---|
| 9 | Ohne Meeting: Aufgabenplanung → `WAU\Winget-AutoUpdate` → Ausführen | In `C:\Program Files\Winget-AutoUpdate\logs\updates.log` steht `[WindowsUpdater] No meeting detected`, danach laufen die Updates | |
| 10 | Mit laufender Sprachaufnahme dieselbe Aufgabe starten | Log: `[WindowsUpdater] Meeting or call detected (…)` und „WAU will try again in 1 hours“; in der Aufgabenplanung unter `WAU` taucht eine Aufgabe `Postponed-…` auf | |
| 11 | Eine Stunde später (oder die `Postponed-…`-Aufgabe von Hand starten), ohne Meeting | Updates laufen, die `Postponed-…`-Aufgabe verschwindet | |

## Bekannte Grenzen dieser Version

- Präsentations- oder Vollbildmodus wird noch nicht erkannt (geht nur im Benutzerkontext, kommt mit dem Nachfrage-Dialog).
- Ein Meeting **ganz ohne** Mikrofon, Kamera oder bekannten Prozess (z. B. nur zuhören im Browser) wird nicht erkannt.
- Es wird immer der **ganze** Lauf verschoben, nicht einzelne Apps. Das kommt mit dem nächsten Schritt.
