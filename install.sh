#!/usr/bin/env bash
# Builds both screens from greeter.conf and installs them. Does NOT switch them on;
# preview first (./preview.sh lock), then run ./enable.sh.
#   ./install.sh             lock screen and login screen
#   ./install.sh --lock-only lock screen only (no password needed)
set -e
cd "$(dirname "$0")"

BUILD="build"
SDDM_DIR="/usr/share/sddm/themes/personal-greeter"
SYS_SHELL="/usr/share/plasma/shells/org.kde.plasma.desktop"
PKG="$HOME/.local/share/plasma/shells/dev.personalgreeter"   # our lock screen, as its own shell package
OLD_LNF="$HOME/.local/share/plasma/look-and-feel/dev.personalgreeter"

echo "Building from greeter.conf…"
rm -rf "$BUILD"
mkdir -p "$BUILD/sddm" "$BUILD/lockscreen"
cp sddm/* shared/Clock.qml "$BUILD/sddm/"
cp -r lockscreen/. "$BUILD/lockscreen/"
cp shared/Clock.qml "$BUILD/lockscreen/contents/lockscreen/"
# your own widgets (widgets/<name>.qml) go next to the built-in ones
cp widgets/*.qml "$BUILD/lockscreen/contents/lockscreen/widgets/" 2>/dev/null || true
python3 tools/make_settings.py greeter.conf --widgets "$BUILD/lockscreen/contents/lockscreen/widgets" \
  "$BUILD/sddm" "$BUILD/lockscreen/contents/lockscreen"

# The package's metadata copies Plasma's own desktop shell (so its API version always matches),
# with our id and name.
python3 - "$SYS_SHELL/metadata.json" "$BUILD/lockscreen/metadata.json" <<'EOF'
import json, sys
src, out = sys.argv[1], sys.argv[2]
try:
    meta = json.load(open(src))
except OSError:
    meta = {"KPackageStructure": "Plasma/Shell", "X-Plasma-APIVersion": "2", "KPlugin": {}}
meta.setdefault("KPlugin", {}).update({"Id": "dev.personalgreeter", "Name": "Personal Greeter",
    "Description": "Personal Greeter lock screen (only contents/lockscreen is used)"})
json.dump(meta, open(out, "w"), indent=2)
EOF

echo "Installing the lock screen to $PKG"
rm -rf "$PKG"
mkdir -p "$(dirname "$PKG")"
cp -r "$BUILD/lockscreen" "$PKG"

# Earlier versions installed a look-and-feel package, which Plasma 6 never uses for the lock screen.
if [ -d "$OLD_LNF" ]; then
  if [ "$(kreadconfig6 --file kdeglobals --group KDE --key LookAndFeelPackage)" = dev.personalgreeter ]; then
    PREV="$(cat "$HOME/.config/personal-greeter/previous-lookandfeel" 2>/dev/null || true)"
    if [ -n "$PREV" ] && [ "$PREV" != dev.personalgreeter ]; then
      kwriteconfig6 --file kdeglobals --group KDE --key LookAndFeelPackage "$PREV"
    else
      kwriteconfig6 --file kdeglobals --group KDE --key LookAndFeelPackage --delete
    fi
  fi
  rm -rf "$OLD_LNF"
  echo "Removed the old look-and-feel version."
fi

if [ "${1:-}" != "--lock-only" ]; then
  echo "Installing the login screen to $SDDM_DIR (needs your password)"
  sudo rm -rf "$SDDM_DIR"
  sudo mkdir -p "$SDDM_DIR"
  sudo cp -r "$BUILD/sddm/." "$SDDM_DIR/"
  sudo chmod -R a+rX "$SDDM_DIR"
fi

# "Greeter Settings" in the app menu
mkdir -p "$HOME/.local/share/applications"
cat > "$HOME/.local/share/applications/personal-greeter-settings.desktop" <<DESKTOP
[Desktop Entry]
Type=Application
Name=Greeter Settings
Comment=Change your lock screen: look, widgets, text
Exec=$PWD/settings.sh
Icon=preferences-desktop-user-password
Categories=Settings;DesktopSettings;
DESKTOP

echo
if [ -f "$HOME/.local/share/plasma/shells/org.kde.plasma.desktop/.personal-greeter" ]; then
  echo "Updated. Your changes show the next time the screen locks."
else
  echo "Installed but not switched on yet."
  echo "  ./preview.sh lock     try the lock screen in a window"
  echo "  ./enable.sh           switch the lock screen on (add --login for the login screen too)"
fi
