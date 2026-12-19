#!/usr/bin/env bash
# Open Greeter Settings: change the greeter without editing files.
cd "$(dirname "$0")"
python3 -c "import PySide6.QtQuickWidgets" 2>/dev/null || { echo "Greeter Settings needs PySide6: sudo pacman -S pyside6"; exit 1; }
exec python3 settings/greeter_settings.py "$@"
