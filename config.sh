# Settings shared by build.sh and release.sh. Edit these before a public release.

APP_NAME="WinHabit"                 # file name of the app
DISPLAY_NAME="WinHabit for macOS"   # name shown to people
VERSION="1.0.1"          # shown to users
BUILD="2"                # increase by one for every release

# Unique ID for the app. Changing it makes macOS treat the app as new, so everyone would
# have to grant the Accessibility and Screen Recording permissions again.
BUNDLE_ID="io.github.reid-niermann.winhabit"

# GitHub repository ("owner/name") whose latest release the app checks for updates.
GITHUB_REPO="reid-niermann/WinHabit-for-macOS"

# Where "Support WinHabit" sends people (Buy Me a Coffee, Ko-fi, GitHub Sponsors, PayPal.me ...).
DONATE_URL="https://buymeacoffee.com/reidniermann"

# Shown in the About window, for example "Copyright © 2026 Your Name".
COPYRIGHT="Copyright © 2026 Reid Niermann"
