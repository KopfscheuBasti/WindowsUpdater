# Changelog

## v0.1.0-beta – 2026-12-20

**The first public test version of WindowsUpdater** – app updates for Windows PCs that run silently and don't get in people's way. Built on [Winget-AutoUpdate (WAU)](https://github.com/Romanitho/Winget-AutoUpdate).

### ✨ Highlights

- 🎧 **No interruptions during meetings or calls** – if the microphone or camera is in use (Teams, Zoom, Webex, Meet, …) or a Zoom meeting is open, the whole update run waits and tries again an hour later.
- 💬 **Ask only when an app is open** – closed apps update silently. Open apps get a small window in the bottom-right corner: *Update now / In 1 h / In 2 h*.
- ⏳ **Fair deadline** – postpone up to 3 times or for 72 hours. After that, only *Update now* remains, with a 5-minute countdown.
- 🔁 **Apps come back** – the app may still ask "save changes?" before it closes, and it is started again after the update.
- 🎨 **Your own branding** – name, logo and colour of the window, so users know it comes from their own IT.
- 🧩 **WAU stays untouched** – works with the official `WAU.msi` and WAU's self-update. Deploy with Intune, baramundi or by hand.

### ⚠️ Known limitations

- Several open apps → one window after another.
- Apps installed only for one user are checked only if the SYSTEM run also sees their update.
- Same app open for several users (terminal server) → skipped and retried later.
- A console window may flash briefly when the window opens.

### 🇩🇪 Kurz auf Deutsch

Erste öffentliche Testversion: keine Updates während Meetings, Nachfrage nur bei offenen Apps (*Jetzt / In 1 Std. / In 2 Std.*, höchstens 3× oder 72 Std., danach Countdown), eigenes Branding, funktioniert mit der offiziellen `WAU.msi`. Bitte zuerst in einer Testumgebung ausprobieren – Feedback ist sehr willkommen!
