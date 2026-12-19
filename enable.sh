#!/usr/bin/env bash
# Switch the lock screen (after sleep, Meta+L, idle) to Personal Greeter. Undo with ./disable.sh.
#   ./enable.sh           lock screen only
#   ./enable.sh --login   the SDDM login screen too
set -e
cd "$(dirname "$0")"
[ -f "$HOME/.local/share/plasma/shells/dev.personalgreeter/contents/lockscreen/LockScreen.qml" ] \
  || { echo "Run ./install.sh first."; exit 1; }

echo "Lock screen: on"
tools/link-shell.sh on
# lock when the laptop/PC wakes from sleep, so this screen is what greets you
kwriteconfig6 --file kscreenlockerrc --group Daemon --key LockOnResume true

echo "Keeping it linked after Plasma updates (installs a small pacman hook; needs your password)"
sudo install -Dm755 tools/link-shell.sh  /usr/local/lib/personal-greeter/link-shell.sh
sudo install -Dm755 tools/relink-all.sh  /usr/local/lib/personal-greeter/relink-all.sh
sudo install -Dm644 tools/personal-greeter.hook /etc/pacman.d/hooks/personal-greeter.hook

if [ "${1:-}" = "--login" ]; then
  [ -d /usr/share/sddm/themes/personal-greeter ] || { echo "Run ./install.sh (without --lock-only) first."; exit 1; }
  echo "Login screen: on"
  sudo mkdir -p /etc/sddm.conf.d
  printf '[Theme]\nCurrent=personal-greeter\n' | sudo tee /etc/sddm.conf.d/zz-personal-greeter.conf >/dev/null
fi

mkdir -p "$HOME/.config/personal-greeter" && touch "$HOME/.config/personal-greeter/enabled"
echo
echo "Done. Press Meta+L to see it, or put the PC to sleep and wake it."
echo "If it ever won't unlock: Ctrl+Alt+F3, log in, run 'loginctl unlock-sessions' and '$PWD/disable.sh'."
