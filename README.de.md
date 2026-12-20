# WindowsUpdater

*English version: [README.md](README.md)*

Hält die Programme auf Windows-PCs aktuell – **leise und ohne die Leute zu stören**.

WindowsUpdater baut auf [Winget-AutoUpdate (WAU)](https://github.com/Romanitho/Winget-AutoUpdate) auf, einem Open-Source-Tool, das Programme über Microsofts `winget` im Hintergrund aktualisiert. WindowsUpdater ergänzt das, was es im Arbeitsalltag angenehm macht:

| Funktion | Stand |
|---|---|
| Stille Updates als SYSTEM, plus Durchlauf für Benutzer-Apps | ✅ von WAU |
| Allow-/Blocklist für Programme | ✅ von WAU |
| **Keine Updates während Meetings oder Anrufen** (Mikrofon/Kamera in Benutzung, Zoom-Meetingfenster) | ✅ neu – diese Version |
| Nur bei offener App nachfragen: *Jetzt / in 1 Std. / in 2 Std.*, mit Frist | 🔜 geplant |
| Rückmeldung an Intune / baramundi, welcher PC was bekommen hat | 🔜 geplant |

## So funktioniert es

1. Ein geplanter Task startet WAU auf dem PC (z. B. einmal täglich und bei der Anmeldung).
2. Vorher prüft WindowsUpdater: **Ist gerade jemand in einem Meeting?**
   - Mikrofon oder Kamera in Benutzung → deckt Teams, Zoom, Webex, Meet im Browser usw. ab.
   - Zooms Meetingfenster-Prozess (`CptHost.exe`) läuft.
3. **Meeting erkannt** → es passiert nichts, kein Popup. WAU versucht es in 1 Stunde erneut.
4. **Kein Meeting** → die Programme werden still aktualisiert.

Falls die Prüfung selbst einmal fehlschlägt, laufen die Updates normal weiter. So kann ein Fehler die Updates nie dauerhaft blockieren.

## Was im Repository liegt

```
Sources/        Unveränderte Kopie von WAU (genaue Version in UPSTREAM.md)
Extensions/
  Mods/         Unsere Erweiterungen. WAU lädt sie automatisch.
    _WAU-mods.ps1             läuft vor jedem Update-Lauf, entscheidet „jetzt“ oder „später“
    _WU-MeetingDetection.ps1  die eigentliche Meeting-Erkennung
docs/
  TESTING.md    Test-Checkliste Schritt für Schritt
```

## Ausrollen

In einen Ordner nebeneinander legen:

```
WAU.msi        von https://github.com/Romanitho/Winget-AutoUpdate/releases (v2.12.0)
Mods\          der Ordner Extensions/Mods aus diesem Repository
```

Der WAU-Installer kopiert einen `Mods`-Ordner neben der MSI automatisch nach `C:\Program Files\Winget-AutoUpdate\mods`.

**Installationsbefehl** (Beispiel, nach Bedarf anpassen):

```
msiexec /i WAU.msi /qn RUN_WAU=YES USERCONTEXT=1 UPDATESINTERVAL=Daily NOTIFICATIONLEVEL=SuccessOnly
```

`USERCONTEXT=1` aktualisiert zusätzlich Programme, die nur für einen Benutzer installiert sind. Alle MSI-Optionen stehen in der README von WAU.

### Microsoft Intune

1. `WAU.msi` und den `Mods`-Ordner in einen Ordner legen und mit dem [Microsoft Win32 Content Prep Tool](https://github.com/microsoft/Microsoft-Win32-Content-Prep-Tool) (`IntuneWinAppUtil.exe`) verpacken.
2. Eine **Windows-App (Win32)** anlegen, Installationsverhalten **System**, Installationsbefehl wie oben.
3. Erkennungsregel: Datei vorhanden `C:\Program Files\Winget-AutoUpdate\mods\_WU-MeetingDetection.ps1`.

### baramundi

1. Ein Softwarepaket mit `WAU.msi` und dem `Mods`-Ordner anlegen.
2. Installationsschritt: obigen Befehl als lokales Systemkonto ausführen.
3. Erkennung/Prüfung: dieselbe Datei wie bei Intune.

### Optionale Einstellungen

Registry-Schlüssel `HKLM\SOFTWARE\Policies\WindowsUpdater` (setzbar per Intune, GPO oder baramundi):

| Wert | Typ | Standard | Bedeutung |
|---|---|---|---|
| `MeetingCheck` | DWORD | `1` | `0` schaltet die Meeting-Prüfung aus |
| `MeetingPostponeHours` | DWORD | `1` | Wartezeit in Stunden, wenn ein Meeting erkannt wird |
| `MeetingProcesses` | SZ / MULTI_SZ | `CptHost` | Prozesse, die nur während eines Meetings laufen, kommagetrennt |
| `MaxDeviceSessionHours` | DWORD | `8` | Mikrofon-/Kamera-Einträge, die älter sind, werden ignoriert (Reste abgestürzter Apps) |

## Protokoll

Das WAU-Log enthält auch die Entscheidung von WindowsUpdater (Zeilen mit `[WindowsUpdater]`):
`C:\Program Files\Winget-AutoUpdate\logs\updates.log`

## Danksagung & Lizenz

- Basis: [Winget-AutoUpdate](https://github.com/Romanitho/Winget-AutoUpdate) von Romanitho – MIT-Lizenz.
- Erweiterungen: MIT-Lizenz, siehe [LICENSE](LICENSE).

---

Entwickelt von KopfscheuBasti · [twitch.tv/KopfscheuBasti](https://twitch.tv/KopfscheuBasti)
