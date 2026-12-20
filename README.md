# WindowsUpdater

*Deutsche Fassung: [README.de.md](README.de.md)*

> ⚠️ **Beta – for testing only.** WindowsUpdater is new and not yet widely tested. Please try it in a VM or test environment before using it on real PCs. **No warranty** – use at your own risk (see [LICENSE](LICENSE)).
> **Feedback is very welcome!** Found a bug or have an idea? → [Open an issue](https://github.com/KopfscheuBasti/WindowsUpdater/issues/new/choose)
>
> **Download:** see [Releases](https://github.com/KopfscheuBasti/WindowsUpdater/releases) (quick start included).

Keeps the apps on Windows PCs up to date, **silently and without getting in people's way**.

WindowsUpdater is built on [Winget-AutoUpdate (WAU)](https://github.com/Romanitho/Winget-AutoUpdate), an open-source tool that updates apps through Microsoft's `winget` in the background. WindowsUpdater adds the parts that make it friendly for people at work:

| Feature | Status |
|---|---|
| Silent app updates as SYSTEM, plus a run for per-user apps | ✅ from WAU |
| Allow list / block list of apps | ✅ from WAU |
| **No updates during meetings or calls** (microphone/camera in use, Zoom meeting window) | ✅ new – this release |
| **Ask only if an app is open**: *Update now / in 1 h / in 2 h*, at most 3× or 72 h, then a countdown | ✅ new |
| **Your own branding** in that window: name, logo, colour | ✅ new |
| Report to Intune / baramundi which PC got what | 🔜 planned |

## How it works (in plain words)

1. A scheduled task starts WAU on the PC (for example once a day and at sign-in).
2. Before anything happens, WindowsUpdater checks: **is someone in a meeting?**
   - Microphone or camera in use → that covers Teams, Zoom, Webex, Meet in the browser and others.
   - Zoom's meeting window process (`CptHost.exe`) running.
3. **Meeting found** → nothing happens, no pop-up. WAU tries again in 1 hour.
4. **No meeting** → for each app with an update:
   - **app not open** → updated silently, nobody notices;
   - **app open** → a small window appears in the bottom-right corner (see below).

### The window

![Preview of the window](docs/preview-dialog.png)

*(Preview image – the real window uses the Windows font and may look slightly different.)*

- **Update now**: the app is asked to close (it can still ask "save changes?"), gets updated and is started again.
- **In 1 h / In 2 h**: this app waits, the others carry on. WAU runs again at that time.
- Postponing works **3 times or for 72 hours** after the first question, whatever comes first. After that the window only offers *Update now* and closes the app after a **5-minute countdown**.
- No click within 10 minutes → asked again in 1 hour (does not count as postponing).
- The window never takes the keyboard focus, so nobody clicks a button by accident while typing.
- During a meeting or call, nobody is asked.

If the check itself ever fails, updates continue as normal, so a bug can't block updates for good.

## What's in this repository

```
Sources/        Unchanged copy of WAU (see UPSTREAM.md for the exact version)
Extensions/
  Mods/         Our additions. WAU picks these up automatically.
    _WAU-mods.ps1             runs before every update run: meeting check, connects the app check
    _WU-MeetingDetection.ps1  the meeting detection
    _WU-ModStubs.ps1          connects the app check to each app (via WAU's per-app mod files)
    _WU-AppHook.ps1           per app: open? ask, postpone, deadline, restart afterwards
    _WU-AppInUse.ps1          finds the running programs of an app
    _WU-Dialog.ps1            the window (runs as the signed-in user)
    _WU-Common.ps1            shared helpers (settings, state, scheduling)
    _WU-AppProcesses.txt      optional: app → program names for special cases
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

### Your branding

- **Name** in the title bar: setting `DialogTitle` (default `Updater`).
- **Logo**: put a PNG named `_WU-Logo.png` into the `Mods` folder before packaging, or point `DialogLogo` to a file (local path or network share). About 26 px high is shown; a square or wide logo with transparent background works best.
- **Colour**: `DialogAccentColor`, e.g. `#1F5FAD`. Title text switches to black automatically on light colours.

### Apps that must never be updated (blocklist)

Put a file named **`excluded_apps.txt`** next to `WAU.msi` before installing. One winget ID per line, `*` works as a wildcard:

```
Adobe.Acrobat.Reader.64-bit
Contoso.SpecialSoftware*
```

This is WAU's own blocklist. Without the file, WAU uses its built-in default list (`Sources/Winget-AutoUpdate/config/default_excluded_apps.txt`). The list can also live on a network share: MSI option `LISTPATH`. Find an app's ID with `winget list`.

### Optional settings

Registry key `HKLM\SOFTWARE\Policies\WindowsUpdater` (set via Intune, GPO or baramundi):

| Value | Type | Default | Meaning |
|---|---|---|---|
| `MeetingCheck` | DWORD | `1` | `0` switches the meeting check off |
| `MeetingPostponeHours` | DWORD | `1` | Hours to wait when a meeting is found |
| `MeetingProcesses` | SZ / MULTI_SZ | `CptHost` | Processes that only run during a meeting, comma-separated |
| `MaxDeviceSessionHours` | DWORD | `8` | Ignore microphone/camera marks older than this (leftovers from crashed apps) |
| `AppCheck` | DWORD | `1` | `0` switches the open-app check and the window off |
| `MaxDeferrals` | DWORD | `3` | How often an update can be postponed |
| `MaxDeferralHours` | DWORD | `72` | Hours after the first question until the update is required |
| `DeferralOptionsHours` | SZ | `1,2` | The "later" buttons, in hours |
| `DialogTimeoutMinutes` | DWORD | `10` | Window closes by itself after this, asked again in 1 h |
| `ForceCountdownMinutes` | DWORD | `5` | Countdown once postponing is no longer allowed |
| `CloseGraceSeconds` | DWORD | `60` | Time the app gets to close (e.g. for "save changes?") |
| `DialogTitle` | SZ | `Updater` | Name in the window's title bar |
| `DialogLogo` | SZ | `Mods\_WU-Logo.png` if present | Path to a PNG logo |
| `DialogAccentColor` | SZ | `#FE6900` | Colour of title bar and main button |
| `DialogLanguage` | SZ | Windows language | `de` or `en` |

## Good to know

- **No change to WAU itself.** The app check is connected through WAU's documented per-app mod files (`<AppID>-preinstall.ps1` etc.), which WindowsUpdater writes before each run. So the official `WAU.msi` and WAU's self-update keep working. If you wrote your own `<AppID>-preinstall.ps1` for an app, WindowsUpdater leaves that app alone.
- **Per-user apps** (installed only for one user) are updated in WAU's user run. The open-app check covers them only if the SYSTEM run also saw that update.
- **Several users** with the same app open (terminal server): the app is skipped and retried.
- While a window is waiting for an answer, WAU waits too (up to 10 minutes per app).

## Logs

WAU's log, including WindowsUpdater's decisions (lines starting with `[WindowsUpdater]`):
`C:\Program Files\Winget-AutoUpdate\logs\updates.log`

Postponements are kept in `C:\ProgramData\WindowsUpdater\state.json`.

## Credits & license

- Base: [Winget-AutoUpdate](https://github.com/Romanitho/Winget-AutoUpdate) by Romanitho – MIT license.
- Extensions: MIT license, see [LICENSE](LICENSE).

---

Developed by KopfscheuBasti · [twitch.tv/KopfscheuBasti](https://twitch.tv/KopfscheuBasti)
