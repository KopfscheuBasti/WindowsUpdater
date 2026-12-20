# WindowsUpdater – Quick start / Schnellstart

> ⚠️ **Beta – for testing only / nur für Testzwecke.**
> Please try it in a VM or test environment first. No warranty – use at your own risk.
> Bitte zuerst in einer VM oder Testumgebung ausprobieren. Ohne Gewähr – Nutzung auf eigenes Risiko.
>
> Feedback is very welcome / Feedback ist sehr willkommen:
> https://github.com/KopfscheuBasti/WindowsUpdater/issues

## English

1. Download `WAU.msi` (v2.12.0) from https://github.com/Romanitho/Winget-AutoUpdate/releases
2. Put it into this folder, next to the `Mods` folder.
3. Optional: rename `excluded_apps.txt.example` to `excluded_apps.txt` and list apps that must never be updated.
4. Optional: put your logo as `Mods\_WU-Logo.png`.
5. Install as administrator:
   ```
   msiexec /i WAU.msi /qn RUN_WAU=YES USERCONTEXT=1 UPDATESINTERVAL=Daily NOTIFICATIONLEVEL=SuccessOnly
   ```

All settings, Intune and baramundi: see the README on GitHub.

## Deutsch

1. `WAU.msi` (v2.12.0) herunterladen: https://github.com/Romanitho/Winget-AutoUpdate/releases
2. In diesen Ordner legen, neben den `Mods`-Ordner.
3. Optional: `excluded_apps.txt.example` in `excluded_apps.txt` umbenennen und Apps eintragen, die nie aktualisiert werden sollen.
4. Optional: das eigene Logo als `Mods\_WU-Logo.png` ablegen.
5. Als Administrator installieren:
   ```
   msiexec /i WAU.msi /qn RUN_WAU=YES USERCONTEXT=1 UPDATESINTERVAL=Daily NOTIFICATIONLEVEL=SuccessOnly
   ```

Alle Einstellungen, Intune und baramundi: siehe README auf GitHub.

---
Developed by KopfscheuBasti · twitch.tv/KopfscheuBasti · based on Winget-AutoUpdate by Romanitho (MIT)
