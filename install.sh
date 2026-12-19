#!/usr/bin/env bash
# Builds both screens from greeter.conf and installs them. Does NOT switch them on;
# preview first (./preview.sh lock), then run ./enable.sh.
#   ./install.sh              lock screen, login screen and the Greeter app
#   ./install.sh --lock-only  lock screen only (no password needed)
#   ./install.sh --login-only login screen only (needs your password)
#   ./install.sh --build-only just build both screens into build/ (used by "Test login screen")
# The login screen lives in /usr/share/sddm, so it needs root: sudo in a terminal, pkexec (a
# password dialog) when run from the Greeter app or with PG_ELEVATE=pkexec.
set -e
cd "$(dirname "$0")"
MODE="${1:-all}"
case "$MODE" in all|--lock-only|--login-only|--build-only) ;; *) echo "usage: ./install.sh [--lock-only|--login-only|--build-only]"; exit 2 ;; esac

BUILD="build"
SDDM_DIR="/usr/share/sddm/themes/personal-greeter"
SYS_SHELL="/usr/share/plasma/shells/org.kde.plasma.desktop"
PKG="$HOME/.local/share/plasma/shells/dev.personalgreeter"   # our lock screen, as its own shell package
OLD_LNF="$HOME/.local/share/plasma/look-and-feel/dev.personalgreeter"

echo "Building from greeter.conf…"
rm -rf "$BUILD"
mkdir -p "$BUILD/sddm" "$BUILD/lockscreen"
cp sddm/* shared/Clock.qml shared/GreeterButton.qml "$BUILD/sddm/"
cp -r lockscreen/. "$BUILD/lockscreen/"
cp shared/Clock.qml shared/GreeterButton.qml "$BUILD/lockscreen/contents/lockscreen/"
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

[ "$MODE" = --build-only ] && { echo "Built into $PWD/$BUILD"; exit 0; }

if [ "$MODE" != --login-only ]; then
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
fi

if [ "$MODE" = all ] || [ "$MODE" = --login-only ]; then
  # one privileged step, so pkexec asks for the password once
  ELEVATE="${PG_ELEVATE:-}"
  if [ -z "$ELEVATE" ]; then
    if [ -t 0 ] || ! command -v pkexec >/dev/null 2>&1; then ELEVATE=sudo; else ELEVATE=pkexec; fi
  fi
  echo "Installing the login screen to $SDDM_DIR (needs your password)"
  set +e
  "$ELEVATE" /bin/sh -c 'rm -rf "$1" && mkdir -p "$1" && cp -r "$2/." "$1/" && chmod -R a+rX "$1"' \
    sh "$SDDM_DIR" "$PWD/$BUILD/sddm"
  rc=$?
  set -e
  case $rc in
    0) ;;
    126) echo "Password prompt cancelled: the login screen was not updated."; exit 126 ;;
    127) echo "Not allowed (or no password agent running): the login screen was not updated."; exit 127 ;;
    *) echo "Could not write $SDDM_DIR (error $rc): the login screen was not updated."; exit "$rc" ;;
  esac
fi

# "Greeter" in the app menu, with its own icon, and `greeter` in the terminal
APPS="$HOME/.local/share/applications"
ICONS="$HOME/.local/share/icons/hicolor/scalable/apps"
mkdir -p "$APPS" "$ICONS" "$HOME/.local/bin"
rm -f "$APPS/personal-greeter-settings.desktop"            # the old "Greeter Settings" entry
cp settings/icon.svg "$ICONS/personal-greeter.svg"
cat > "$APPS/personal-greeter.desktop" <<DESKTOP
[Desktop Entry]
Type=Application
Name=Greeter
GenericName=Login & Lock Screen
Comment=Design your login and lock screens: look, clock, widgets, text
Exec="$PWD/settings.sh"
Icon=personal-greeter
Terminal=false
StartupNotify=true
StartupWMClass=personal-greeter
Categories=Settings;DesktopSettings;Qt;
Keywords=lock;login;sddm;greeter;lockscreen;wallpaper;
DESKTOP
printf '#!/usr/bin/env sh\n# Personal Greeter app launcher (made by install.sh)\nexec "%s/settings.sh" "$@"\n' "$PWD" > "$HOME/.local/bin/greeter"
chmod +x "$HOME/.local/bin/greeter"
update-desktop-database "$APPS" 2>/dev/null || true
gtk-update-icon-cache -q "$HOME/.local/share/icons/hicolor" 2>/dev/null || true
command -v kbuildsycoca6 >/dev/null && kbuildsycoca6 --noincremental >/dev/null 2>&1 || true

echo
[ "$MODE" = --login-only ] && { echo "Login screen updated."; exit 0; }
if [ -f "$HOME/.local/share/plasma/shells/org.kde.plasma.desktop/.personal-greeter" ]; then
  echo "Updated. Your changes show the next time the screen locks."
else
  echo "Installed but not switched on yet."
  echo "  ./preview.sh lock     try the lock screen in a window"
  echo "  ./enable.sh           switch the lock screen on (add --login for the login screen too)"
fi
