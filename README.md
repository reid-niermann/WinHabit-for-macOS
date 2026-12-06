<img src="Resources/icon.png" width="96" alt="WinHabit icon">

# WinHabit for macOS

Windows-style window switching and snapping for macOS. Free.

![The WinHabit window switcher showing a grid of window thumbnails](screenshots/switcher.png)

- **⌘ Tab** switches between *windows* (not apps), with live thumbnails. Hold ⌘ and tap Tab; ⇧ goes back; arrow keys and the mouse work too; Esc cancels.
- While the switcher is open, **Q** quits the selected window's app and **⇧ Q** offers to quit (or force quit) every app, after asking you to confirm.
- **⌘ ← / →** snaps the current window to the left or right half. Press again to push it to the next display; press the opposite arrow to restore it.
- **⌘ ↑ / ↓** maximizes, makes quarters, restores or minimizes, as Win+Up/Down does on Windows.
- **⌘ ⇧ ← / →** moves the window to another display.
- After snapping to a half, WinHabit offers your other windows for the empty half.

WinHabit lives in the menu bar. From its icon you can change the snap keys (⌘, ⌃⌥ or ⌃⌘ plus arrows), turn the snap picker off, launch at login, check for updates, and quit. You can also hide the icon; open WinHabit from Applications again to bring it back.

## Screenshots

After snapping a window to one half, pick another for the empty half:

![A window snapped to the left half, with other windows offered for the right half](screenshots/snapping.png)

The welcome guide walks through the two permissions and the shortcuts:

<img src="screenshots/welcome.png" width="500" alt="The WinHabit welcome guide">

The switcher and snapping pictures use sample windows.

## Support

WinHabit is free. If it's useful to you, you can [buy me a coffee](https://buymeacoffee.com/reidniermann).

## Requirements

macOS 14 or later, Apple silicon or Intel.

## Install

1. **[Download WinHabit.dmg](https://github.com/reid-niermann/WinHabit-for-macOS/releases/latest/download/WinHabit.dmg)** (always the latest version; older ones are on the [Releases page](https://github.com/reid-niermann/WinHabit-for-macOS/releases)).
2. Open it and drag WinHabit to Applications.
3. Open WinHabit. It is signed and notarized by Apple, so it opens like any other downloaded app.
4. The welcome guide then asks for two permissions:
   - **Accessibility** (required): lets WinHabit respond to its shortcuts and move and focus windows.
   - **Screen Recording** (optional): only used to draw window thumbnails. Without it the switcher shows app icons.

## Privacy and security

- WinHabit collects nothing. Its only network use is asking GitHub once a day whether a newer version exists, which you can turn off from the menu. The donation page opens only when you click Support.
- Updates are installed only with your OK, and only if the download is signed by the same Apple developer as the copy you are running.
- To respond to its shortcuts it has to see key presses system-wide. It looks only at which key and which modifiers were pressed, to recognise its own shortcuts. It never records, stores or sends what you type, and macOS hides password fields from it entirely.
- Thumbnails are held in memory only, never saved or sent anywhere, and are dropped when their window closes.
- The app runs with Apple's hardened runtime, so other software cannot inject code into it to borrow its permissions.

Found a security problem? See [SECURITY.md](SECURITY.md).

## Good to know

- While WinHabit runs it replaces the built-in ⌘ Tab app switcher; quitting WinHabit brings it back.
- With the default keys, ⌘ + arrow no longer moves the text cursor to the start or end of a line. Pick different snap keys from the menu if you rely on that.
- The switcher lists windows on the current desktop, plus an entry for each app whose windows are full screen or on another desktop.

## Licence

[MIT](LICENSE)
