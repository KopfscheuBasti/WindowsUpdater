# Test-Checkliste: Meeting-Erkennung und Nachfrage-Fenster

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

## Teil D: Nachfrage-Fenster (App ist offen)

Vorbereitung: WAU wie in Teil C installiert, **mit** `USERCONTEXT=1`. Eine ältere Version einer App installieren, damit es ein Update gibt, z. B.:

```powershell
winget install Notepad++.Notepad++ --version 8.6.9 -h
```

Notepad++ öffnen, etwas tippen, **nicht** speichern. Dann in der Aufgabenplanung `WAU\Winget-AutoUpdate` ausführen.

| # | Test | Erwartet | ✔ |
|---|---|---|---|
| 12 | Fenster erscheint | Unten rechts kleines Fenster „Updater“, Notepad++ wird genannt, Knöpfe *Jetzt / In 1 Std. / In 2 Std.*, Fußzeile „Noch 3× verschiebbar …“. Das Fenster nimmt **nicht** den Tastaturfokus (in Notepad++ weitertippen geht) | |
| 13 | „In 1 Std.“ klicken | Fenster zu, Notepad++ bleibt offen. Log: `User postponed Notepad++ by 1 h (1/3)`. In der Aufgabenplanung unter `WAU` gibt es `Postponed-WindowsUpdater` | |
| 14 | Aufgabe sofort nochmal starten | **Kein** Fenster. Log: `Postponed by the user until …` | |
| 15 | `C:\ProgramData\WindowsUpdater\state.json` öffnen | Eintrag für Notepad++ mit `Deferrals: 1` | |
| 16 | „Jetzt aktualisieren“ (vorher `NextAsk` in state.json löschen oder die Zeit abwarten) | Notepad++ fragt „Änderungen speichern?“ → speichern. Danach wird aktualisiert und Notepad++ startet neu. Eintrag in state.json ist weg | |
| 17 | 10 Minuten nichts klicken | Fenster schließt sich von selbst. Log: `No answer … asking again in 1 h (not counted)` | |
| 18 | Frist: in state.json `Deferrals` auf `3` und `NextAsk` auf `null` setzen, Aufgabe starten | Fenster nur mit *Jetzt aktualisieren* und Countdown 05:00. Alt+F4 schließt es **nicht**. Nach Ablauf schließt sich Notepad++ und wird aktualisiert | |
| 19 | Während einer Sprachaufnahme (Test 2) mit offenem Notepad++ | Kein Fenster, ganzer Lauf verschoben | |
| 20 | Notepad++ **geschlossen**, Update vorhanden | Kein Fenster, stilles Update | |
| 21 | Eigenes Branding: `DialogTitle` = „Musterfirma IT“, `DialogAccentColor` = `#1F5FAD`, ein PNG als `C:\Program Files\Winget-AutoUpdate\mods\_WU-Logo.png` | Fenster zeigt Name, Logo und Farbe | |
| 22 | In `C:\Program Files\Winget-AutoUpdate\mods` nachsehen | Für jede App mit Update gibt es `<ID>-preinstall.ps1`, `-installed.ps1`, `-notinstalled.ps1`, jeweils mit `# WindowsUpdater-generated` in der ersten Zeile | |

Fenster ohne WAU testen (schnell, als normaler Benutzer):

```powershell
$id = [guid]::NewGuid().ToString('N')
$req = "$env:TEMP\$id.request.json"
@{ Id=$id; AppName='Notepad++'; FromVersion='8.6.9'; ToVersion='8.7.4'; Forced=$false; DeferralsLeft=3;
   Deadline=(Get-Date).AddHours(72).ToUniversalTime().ToString('o'); DeferHours=@(1,2); TimeoutMinutes=2;
   CountdownMinutes=1; CloseGraceSeconds=30; Title='Updater'; Accent='#FE6900'; ProcessIds=@() } |
   ConvertTo-Json | Set-Content $req -Encoding UTF8
powershell -NoProfile -ExecutionPolicy Bypass -File "C:\Test\Mods\_WU-Dialog.ps1" -Request $req
Get-Content "$env:TEMP\$id.answer.json"
```

Mit `Forced=$true` sieht man den Countdown.

## Bekannte Grenzen dieser Version

- Präsentations- oder Vollbildmodus wird noch nicht erkannt (geht nur im Benutzerkontext, kommt mit dem Nachfrage-Dialog).
- Ein Meeting **ganz ohne** Mikrofon, Kamera oder bekannten Prozess (z. B. nur zuhören im Browser) wird nicht erkannt.
- Bei einem Meeting wird der **ganze** Lauf verschoben; bei „später“ im Fenster nur die eine App.
- Sind mehrere Apps offen, kommt für jede ein eigenes Fenster nacheinander.
- Benutzer-Apps (nur für einen Benutzer installiert) werden nur geprüft, wenn der SYSTEM-Lauf das Update auch sieht.
- Beim Start des Fensters kann kurz ein schwarzes Konsolenfenster aufblitzen.
