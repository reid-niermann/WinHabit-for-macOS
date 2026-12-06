<img src="Resources/icon.png" width="96" alt="WinHabit icon">

# WinHabit for MacOS

Windows-style window switching and snapping for macOS. Free.

- **⌘ Tab** switches between *windows* (not apps), with live thumbnails. Hold ⌘ and tap Tab; ⇧ goes back; arrow keys and the mouse work too; Esc cancels.
- **⌘ ← / →** snaps the current window to the left or right half. Press again to push it to the next display; press the opposite arrow to restore it.
- **⌘ ↑ / ↓** maximizes, makes quarters, restores or minimizes, as Win+Up/Down does on Windows.
- **⌘ ⇧ ← / →** moves the window to another display.
- After snapping to a half, WinHabit offers your other windows for the empty half.

WinHabit lives in the menu bar. From its icon you can change the snap keys (⌘, ⌃⌥ or ⌃⌘ plus arrows), turn the snap picker off, launch at login, and quit.

## Requirements

macOS 14 or later, Apple silicon or Intel.

## Install

There is no ready-made download yet, so for now you build it yourself (about a minute):

1. Install Apple's command line tools if you don't have them: `xcode-select --install`
2. Download or clone this repository, then in Terminal, from its folder, run `./build.sh`
3. Move `build/WinHabit.app` to Applications and open it.

The welcome guide then asks for two permissions:

- **Accessibility** (required): lets WinHabit respond to its shortcuts and move and focus windows.
- **Screen Recording** (optional): only used to draw window thumbnails. Without it the switcher shows app icons.

## Support

WinHabit is free. If it's useful to you, you can [buy me a coffee](https://buymeacoffee.com/reidniermann).

## Privacy and security

- WinHabit collects nothing and makes no network connections. The only link it opens is the donation page, and only when you click Support.
- To respond to its shortcuts it has to see key presses system-wide. It looks only at which key and which modifiers were pressed, to recognise its own shortcuts. It never records, stores or sends what you type, and macOS hides password fields from it entirely.
- Thumbnails are held in memory only, never saved or sent anywhere, and are dropped when their window closes.
- The app runs with Apple's hardened runtime, so other software cannot inject code into it to borrow its permissions.

Found a security problem? See [SECURITY.md](SECURITY.md).

## Good to know

- While WinHabit runs it replaces the built-in ⌘ Tab app switcher; quitting WinHabit brings it back.
- With the default keys, ⌘ + arrow no longer moves the text cursor to the start or end of a line. Pick different snap keys from the menu if you rely on that.
- The switcher lists windows on the current desktop, plus an entry for each app whose windows are full screen or on another desktop.
- WinHabit relies on some macOS behavior Apple does not document, so a major macOS update can require an update to WinHabit.

## Developing

    ./build.sh        # makes build/WinHabit.app (Apple silicon + Intel)
    ./release.sh      # makes a signed, notarized disk image; needs a Developer ID certificate (see the notes in the file)

Settings such as the version, app ID and donation link are in `config.sh`.
The icon is drawn by `tools/make_icon.swift`.

WinHabit can't be offered on the Mac App Store: App Store apps must be sandboxed, and macOS does not let sandboxed apps control other apps' windows.

## Licence

[MIT](LICENSE)
