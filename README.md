# WindowsUpdater

*Deutsche Fassung: [README.de.md](README.de.md)*

Keeps the apps on Windows PCs up to date, **silently and without getting in people's way**.

WindowsUpdater is built on [Winget-AutoUpdate (WAU)](https://github.com/Romanitho/Winget-AutoUpdate), an open-source tool that updates apps through Microsoft's `winget` in the background. WindowsUpdater adds the parts that make it friendly for people at work:

| Feature | Status |
|---|---|
| Silent app updates as SYSTEM, plus a run for per-user apps | ✅ from WAU |
| Allow list / block list of apps | ✅ from WAU |
| **No updates during meetings or calls** (microphone/camera in use, Zoom meeting window) | ✅ new – this release |
| Ask the user only if an app is open: *Now / in 1 h / in 2 h*, with a deadline | 🔜 planned |
| Report to Intune / baramundi which PC got what | 🔜 planned |

## How it works (in plain words)

1. A scheduled task starts WAU on the PC (for example once a day and at sign-in).
2. Before anything happens, WindowsUpdater checks: **is someone in a meeting?**
   - Microphone or camera in use → that covers Teams, Zoom, Webex, Meet in the browser and others.
   - Zoom's meeting window process (`CptHost.exe`) running.
3. **Meeting found** → nothing happens, no pop-up. WAU tries again in 1 hour.
4. **No meeting** → apps are updated silently.

If the check itself ever fails, updates continue as normal, so a bug can't block updates for good.

## What's in this repository

```
Sources/        Unchanged copy of WAU (see UPSTREAM.md for the exact version)
Extensions/
  Mods/         Our additions. WAU picks these up automatically.
    _WAU-mods.ps1             runs before every update run, decides "now" or "later"
    _WU-MeetingDetection.ps1  the meeting detection itself
docs/
  TESTING.md    Step-by-step test checklist (German)
```

## Rolling it out

You need two things side by side in one folder:

```
WAU.msi        from https://github.com/Romanitho/Winget-AutoUpdate/releases (v2.12.0)
Mods\          the folder Extensions/Mods from this repository
```

WAU's installer copies a `Mods` folder that sits next to the MSI into `C:\Program Files\Winget-AutoUpdate\mods`.

**Install command** (example, adjust as needed):

```
msiexec /i WAU.msi /qn RUN_WAU=YES USERCONTEXT=1 UPDATESINTERVAL=Daily NOTIFICATIONLEVEL=SuccessOnly
```

`USERCONTEXT=1` also updates apps installed only for one user. All MSI options are listed in WAU's README.

### Microsoft Intune

1. Put `WAU.msi` and the `Mods` folder in one folder and wrap it with the [Microsoft Win32 Content Prep Tool](https://github.com/microsoft/Microsoft-Win32-Content-Prep-Tool) (`IntuneWinAppUtil.exe`).
2. Create a **Windows app (Win32)**, install behavior **System**, install command as above.
3. Detection rule: file exists `C:\Program Files\Winget-AutoUpdate\mods\_WU-MeetingDetection.ps1`.

### baramundi

1. Create a software package with `WAU.msi` and the `Mods` folder.
2. Install step: run the install command above as the local system account.
3. Detection/check: same file as for Intune.

### Optional settings

Registry key `HKLM\SOFTWARE\Policies\WindowsUpdater` (set via Intune, GPO or baramundi):

| Value | Type | Default | Meaning |
|---|---|---|---|
| `MeetingCheck` | DWORD | `1` | `0` switches the meeting check off |
| `MeetingPostponeHours` | DWORD | `1` | Hours to wait when a meeting is found |
| `MeetingProcesses` | SZ / MULTI_SZ | `CptHost` | Processes that only run during a meeting, comma-separated |
| `MaxDeviceSessionHours` | DWORD | `8` | Ignore microphone/camera marks older than this (leftovers from crashed apps) |

## Logs

WAU's log, including WindowsUpdater's decision (lines starting with `[WindowsUpdater]`):
`C:\Program Files\Winget-AutoUpdate\logs\updates.log`

## Credits & license

- Base: [Winget-AutoUpdate](https://github.com/Romanitho/Winget-AutoUpdate) by Romanitho – MIT license.
- Extensions: MIT license, see [LICENSE](LICENSE).

---

Developed by KopfscheuBasti · [twitch.tv/KopfscheuBasti](https://twitch.tv/KopfscheuBasti)
