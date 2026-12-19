#!/usr/bin/env bash
# Switch Plasma 6's lock screen to Personal Greeter, or back.
#
# Plasma 6 draws the lock screen from the desktop shell package (org.kde.plasma.desktop),
# file contents/lockscreen/LockScreen.qml. "on" makes a per-user copy of that package in
# ~/.local/share/plasma/shells/ made only of links to the system files, except
# contents/lockscreen, which links to ours. Plasma looks there first. "off" deletes the copy.
#
#   link-shell.sh on  [HOME]     (HOME defaults to yours; the pacman hook passes each user's)
#   link-shell.sh off [HOME]
set -e
MODE="${1:-}"
H="${2:-$HOME}"
SYS="/usr/share/plasma/shells/org.kde.plasma.desktop"
OVL="$H/.local/share/plasma/shells/org.kde.plasma.desktop"
OURS="$H/.local/share/plasma/shells/dev.personalgreeter/contents/lockscreen"
MARK="$OVL/.personal-greeter"

case "$MODE" in
  off)
    if [ -f "$MARK" ]; then rm -rf "$OVL"; fi
    ;;
  on)
    [ -f "$SYS/contents/lockscreen/LockScreen.qml" ] || {
      echo "Plasma's lock screen isn't at $SYS/contents/lockscreen/LockScreen.qml, so nothing was switched."
      echo "(Plasma may have moved it; check with: find /usr/share/plasma -name LockScreen.qml)"
      exit 1; }
    [ -f "$OURS/LockScreen.qml" ] || { echo "Run ./install.sh first."; exit 1; }
    if [ -e "$OVL" ] && [ ! -f "$MARK" ]; then
      echo "$OVL already exists and wasn't made by Personal Greeter, so it was left alone."
      exit 1
    fi
    rm -rf "$OVL"
    mkdir -p "$OVL/contents"
    for f in "$SYS"/*; do [ "$(basename "$f")" = contents ] || ln -s "$f" "$OVL/"; done
    for f in "$SYS"/contents/*; do [ "$(basename "$f")" = lockscreen ] || ln -s "$f" "$OVL/contents/"; done
    ln -s "$OURS" "$OVL/contents/lockscreen"
    touch "$MARK"
    # run as root by the pacman hook: give the files back to the user
    if [ "$(id -u)" = 0 ]; then chown -hR "$(stat -c %u:%g "$H")" "$OVL"; fi
    ;;
  *)
    echo "usage: link-shell.sh on|off [HOME]"; exit 1 ;;
esac
