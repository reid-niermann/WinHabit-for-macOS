# Security

WinHabit for macOS holds the Accessibility permission, so security reports are taken seriously.

## Reporting a problem

Please report vulnerabilities privately through GitHub: open the repository's **Security** tab and choose **Report a vulnerability**. Please do not open a public issue for a security problem.

## What the app can and cannot do

- It reads key presses system-wide only to recognise its own shortcuts. Nothing typed is recorded, stored or sent.
- Its only network connection is a daily check with GitHub for a newer release, which can be turned off. An update is installed only if it is signed with a Developer ID certificate from the same team as the running app, has the same app ID, passes Gatekeeper, and has a higher version number.
- It captures window pictures for thumbnails only if you grant Screen Recording; they stay in memory.
- It uses a small number of undocumented macOS functions (to replace Command+Tab and to bring a specific window forward). These are looked up at run time and the app falls back to documented behaviour if they are missing.
