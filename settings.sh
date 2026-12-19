#!/usr/bin/env bash
# Open Greeter, the app for your login and lock screens (also in the app menu and as `greeter`).
cd "$(dirname "$0")"
if ! python3 -c "import PySide6.QtQuickWidgets" 2>/dev/null; then
  msg="Greeter needs PySide6. Install it with: sudo pacman -S pyside6"
  echo "$msg"
  # opened from the app menu there is no terminal to read that, so say it in a dialog too
  if [ ! -t 1 ]; then
    command -v kdialog >/dev/null && kdialog --title Greeter --error "$msg" \
      || { command -v notify-send >/dev/null && notify-send -a Greeter "Greeter" "$msg"; }
  fi
  exit 1
fi
exec python3 settings/greeter_settings.py "$@"
