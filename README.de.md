# WindowsUpdater

*English version: [README.md](README.md)*

> ⚠️ **Beta – nur für Testzwecke.** WindowsUpdater ist neu und noch nicht breit getestet. Bitte erst in einer VM oder Testumgebung ausprobieren, bevor es auf echte PCs geht. **Ohne Gewähr** – Nutzung auf eigenes Risiko (siehe [LICENSE](LICENSE)).
> **Feedback ist sehr willkommen!** Fehler gefunden oder eine Idee? → [Issue anlegen](https://github.com/KopfscheuBasti/WindowsUpdater/issues/new/choose)
>
> **Download:** unter [Releases](https://github.com/KopfscheuBasti/WindowsUpdater/releases) (mit Schnellstart-Anleitung).

Hält die Programme auf Windows-PCs aktuell – **leise und ohne die Leute zu stören**.

WindowsUpdater baut auf [Winget-AutoUpdate (WAU)](https://github.com/Romanitho/Winget-AutoUpdate) auf, einem Open-Source-Tool, das Programme über Microsofts `winget` im Hintergrund aktualisiert. WindowsUpdater ergänzt das, was es im Arbeitsalltag angenehm macht:

| Funktion | Stand |
|---|---|
| Stille Updates als SYSTEM, plus Durchlauf für Benutzer-Apps | ✅ von WAU |
| Allow-/Blocklist für Programme | ✅ von WAU |
| **Keine Updates während Meetings oder Anrufen** (Mikrofon/Kamera in Benutzung, Zoom-Meetingfenster) | ✅ neu – diese Version |
| **Nur bei offener App nachfragen**: *Jetzt / in 1 Std. / in 2 Std.*, höchstens 3× oder 72 Std., danach Countdown | ✅ neu |
| **Eigenes Branding** im Fenster: Name, Logo, Farbe | ✅ neu |
| Rückmeldung an Intune / baramundi, welcher PC was bekommen hat | 🔜 geplant |

## So funktioniert es

1. Ein geplanter Task startet WAU auf dem PC (z. B. einmal täglich und bei der Anmeldung).
2. Vorher prüft WindowsUpdater: **Ist gerade jemand in einem Meeting?**
   - Mikrofon oder Kamera in Benutzung → deckt Teams, Zoom, Webex, Meet im Browser usw. ab.
   - Zooms Meetingfenster-Prozess (`CptHost.exe`) läuft.
3. **Meeting erkannt** → es passiert nichts, kein Popup. WAU versucht es in 1 Stunde erneut.
4. **Kein Meeting** → für jede App mit Update:
   - **App nicht offen** → wird still aktualisiert, niemand merkt etwas;
   - **App offen** → unten rechts erscheint ein kleines Fenster (siehe unten).

### Das Fenster

![Vorschau des Fensters](docs/preview-dialog.png)

*(Vorschaubild – das echte Fenster nutzt die Windows-Schrift und kann leicht abweichen.)*

- **Jetzt aktualisieren**: Die App wird gebeten, sich zu schließen (sie kann noch „Änderungen speichern?“ fragen), wird aktualisiert und danach wieder gestartet.
- **In 1 Std. / In 2 Std.**: Diese App wartet, die anderen laufen weiter. WAU läuft zu dieser Zeit erneut.
- Verschieben geht **3-mal oder 72 Stunden** ab der ersten Nachfrage, je nachdem, was zuerst eintritt. Danach bietet das Fenster nur noch *Jetzt aktualisieren* und schließt die App nach einem **Countdown von 5 Minuten**.
- Kein Klick innerhalb von 10 Minuten → in 1 Stunde erneut fragen (zählt nicht als Verschiebung).
- Das Fenster schnappt sich nie die Tastatur, so drückt beim Tippen niemand aus Versehen einen Knopf.
- Während eines Meetings oder Anrufs wird niemand gefragt.

Falls die Prüfung selbst einmal fehlschlägt, laufen die Updates normal weiter. So kann ein Fehler die Updates nie dauerhaft blockieren.

## Was im Repository liegt

```
Sources/        Unveränderte Kopie von WAU (genaue Version in UPSTREAM.md)
Extensions/
  Mods/         Unsere Erweiterungen. WAU lädt sie automatisch.
    _WAU-mods.ps1             läuft vor jedem Update-Lauf: Meeting-Prüfung, bindet die App-Prüfung ein
    _WU-MeetingDetection.ps1  die Meeting-Erkennung
    _WU-ModStubs.ps1          hängt die App-Prüfung an jede App (über WAUs Mod-Dateien pro App)
    _WU-AppHook.ps1           pro App: offen? fragen, verschieben, Frist, danach neu starten
    _WU-AppInUse.ps1          findet die laufenden Programme einer App
    _WU-Dialog.ps1            das Fenster (läuft als angemeldeter Benutzer)
    _WU-Common.ps1            gemeinsame Helfer (Einstellungen, Zustand, Planung)
    _WU-AppProcesses.txt      optional: App → Programmnamen für Sonderfälle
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

### Eigenes Branding

- **Name** in der Titelleiste: Einstellung `DialogTitle` (Standard `Updater`).
- **Logo**: eine PNG-Datei namens `_WU-Logo.png` vor dem Verpacken in den `Mods`-Ordner legen, oder mit `DialogLogo` auf eine Datei zeigen (lokaler Pfad oder Netzwerkfreigabe). Angezeigt wird es etwa 26 px hoch; ein quadratisches oder breites Logo mit transparentem Hintergrund passt am besten.
- **Farbe**: `DialogAccentColor`, z. B. `#1F5FAD`. Bei hellen Farben wird die Titelschrift automatisch schwarz.

### Apps, die nie aktualisiert werden sollen (Blocklist)

Vor der Installation eine Datei **`excluded_apps.txt`** neben die `WAU.msi` legen. Eine winget-ID pro Zeile, `*` geht als Platzhalter:

```
Adobe.Acrobat.Reader.64-bit
Musterfirma.Fachsoftware*
```

Das ist die Blocklist von WAU selbst. Ohne die Datei nimmt WAU seine eingebaute Standardliste (`Sources/Winget-AutoUpdate/config/default_excluded_apps.txt`). Die Liste kann auch auf einer Netzwerkfreigabe liegen: MSI-Option `LISTPATH`. Die ID einer App zeigt `winget list`.

### Optionale Einstellungen

Registry-Schlüssel `HKLM\SOFTWARE\Policies\WindowsUpdater` (setzbar per Intune, GPO oder baramundi):

| Wert | Typ | Standard | Bedeutung |
|---|---|---|---|
| `MeetingCheck` | DWORD | `1` | `0` schaltet die Meeting-Prüfung aus |
| `MeetingPostponeHours` | DWORD | `1` | Wartezeit in Stunden, wenn ein Meeting erkannt wird |
| `MeetingProcesses` | SZ / MULTI_SZ | `CptHost` | Prozesse, die nur während eines Meetings laufen, kommagetrennt |
| `MaxDeviceSessionHours` | DWORD | `8` | Mikrofon-/Kamera-Einträge, die älter sind, werden ignoriert (Reste abgestürzter Apps) |
| `AppCheck` | DWORD | `1` | `0` schaltet App-Prüfung und Fenster aus |
| `MaxDeferrals` | DWORD | `3` | Wie oft ein Update verschoben werden darf |
| `MaxDeferralHours` | DWORD | `72` | Stunden ab der ersten Nachfrage, bis das Update Pflicht wird |
| `DeferralOptionsHours` | SZ | `1,2` | Die „Später“-Knöpfe, in Stunden |
| `DialogTimeoutMinutes` | DWORD | `10` | Danach schließt sich das Fenster selbst, Nachfrage in 1 Std. |
| `ForceCountdownMinutes` | DWORD | `5` | Countdown, wenn nicht mehr verschoben werden darf |
| `CloseGraceSeconds` | DWORD | `60` | Zeit, die die App zum Schließen bekommt (z. B. für „Speichern?“) |
| `DialogTitle` | SZ | `Updater` | Name in der Titelleiste des Fensters |
| `DialogLogo` | SZ | `Mods\_WU-Logo.png`, falls vorhanden | Pfad zu einem PNG-Logo |
| `DialogAccentColor` | SZ | `#FE6900` | Farbe von Titelleiste und Hauptknopf |
| `DialogLanguage` | SZ | Windows-Sprache | `de` oder `en` |

## Gut zu wissen

- **WAU selbst bleibt unverändert.** Die App-Prüfung hängt sich über WAUs dokumentierte Mod-Dateien pro App ein (`<AppID>-preinstall.ps1` usw.), die WindowsUpdater vor jedem Lauf anlegt. Die offizielle `WAU.msi` und WAUs Selbst-Update funktionieren also weiter. Wer für eine App schon eine eigene `<AppID>-preinstall.ps1` hat, bei dem lässt WindowsUpdater diese App in Ruhe.
- **Benutzer-Apps** (nur für einen Benutzer installiert) aktualisiert WAU im Benutzer-Durchlauf. Die App-Prüfung greift dort nur, wenn der SYSTEM-Lauf das Update auch gesehen hat.
- **Mehrere Benutzer** haben dieselbe App offen (Terminalserver): Die App wird übersprungen und später erneut versucht.
- Solange ein Fenster auf Antwort wartet, wartet auch WAU (bis zu 10 Minuten pro App).

## Protokoll

Das WAU-Log enthält auch die Entscheidungen von WindowsUpdater (Zeilen mit `[WindowsUpdater]`):
`C:\Program Files\Winget-AutoUpdate\logs\updates.log`

Verschiebungen stehen in `C:\ProgramData\WindowsUpdater\state.json`.

## Danksagung & Lizenz

- Basis: [Winget-AutoUpdate](https://github.com/Romanitho/Winget-AutoUpdate) von Romanitho – MIT-Lizenz.
- Erweiterungen: MIT-Lizenz, siehe [LICENSE](LICENSE).

---

Entwickelt von KopfscheuBasti · [twitch.tv/KopfscheuBasti](https://twitch.tv/KopfscheuBasti)
