#!/usr/bin/env bash
# Try the screens in a window before switching them on.
#   ./preview.sh lock    real lock screen in test mode: type your password to close it
#   ./preview.sh login   login screen in test mode: close the window when done (logins do nothing)
set -e
cd "$(dirname "$0")"
LNF_ID="dev.personalgreeter"

case "${1:-}" in
  lock)
    [ -f "$HOME/.local/share/plasma/shells/dev.personalgreeter/contents/lockscreen/LockScreen.qml" ] \
      || { echo "Run ./install.sh first."; exit 1; }
    GREET="$(ls /usr/lib/kscreenlocker_greet /usr/libexec/kscreenlocker_greet 2>/dev/null | head -1)"
    [ -n "$GREET" ] || { echo "kscreenlocker_greet not found (is KDE Plasma installed?)"; exit 1; }
    # KDE's own test mode: shows the lock screen from our package in a window and changes no settings.
    # If it shows Plasma's usual lock screen instead, ours failed to load: run it from a terminal and read the errors.
    echo "Showing the lock screen in a test window. Type your password to close it."
    "$GREET" --testing --shell dev.personalgreeter
    ;;
  login)
    ./install.sh --build-only >/dev/null   # refreshes build/ from greeter.conf (installs nothing)
    GREET="$(command -v sddm-greeter-qt6 || command -v sddm-greeter || true)"
    [ -n "$GREET" ] || { echo "sddm-greeter-qt6 not found (is SDDM installed?)"; exit 1; }
    echo "Showing the login screen in test mode. Close the window when done."
    "$GREET" --test-mode --theme "$PWD/build/sddm"
    ;;
  *)
    echo "usage: ./preview.sh lock | login"
    exit 1
    ;;
esac
