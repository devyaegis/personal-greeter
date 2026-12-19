#!/usr/bin/env bash
# Why the lock screen fails after sleep, and the fix for the usual cause on NVIDIA cards.
#   ./fix-sleep.sh           check only: changes nothing
#   ./fix-sleep.sh --apply   apply the NVIDIA suspend fix (asks first; needs your password; reboot after)
#
# On NVIDIA, the screen locker often comes back black or "broken" after sleep because the card's
# memory isn't saved. The driver's fix: NVreg_PreserveVideoMemoryAllocations=1 plus the
# nvidia-suspend / nvidia-resume / nvidia-hibernate services.
set -u
ok()   { printf '  \e[32mok\e[0m    %s\n' "$*"; }
bad()  { printf '  \e[31mfix\e[0m   %s\n' "$*"; NEED=1; }
info() { printf '  \e[2m%s\e[0m\n' "$*"; }
NEED=0
CONF=/etc/modprobe.d/nvidia-sleep.conf
SERVICES="nvidia-suspend.service nvidia-resume.service nvidia-hibernate.service"

echo "== Graphics"
if [ ! -r /proc/driver/nvidia/version ]; then
  ok "No NVIDIA driver loaded, so the NVIDIA fix doesn't apply."
  NV=0
else
  NV=1
  info "$(head -1 /proc/driver/nvidia/version)"
  P="$(awk -F': ' '/PreserveVideoMemoryAllocations/ {print $2}' /proc/driver/nvidia/params 2>/dev/null)"
  T="$(awk -F': ' '/TemporaryFilePath/ {print $2}' /proc/driver/nvidia/params 2>/dev/null | tr -d '"')"
  if [ "$P" = 1 ]; then ok "Video memory is saved during sleep (PreserveVideoMemoryAllocations=1)"
  else bad "Video memory is NOT saved during sleep (PreserveVideoMemoryAllocations=${P:-unknown})"; fi
  if [ -n "$T" ]; then ok "It's saved to $T"; else info "No TemporaryFilePath set (the fix sets /var/tmp)"; fi
  for s in $SERVICES; do
    st="$(systemctl is-enabled "$s" 2>/dev/null)"
    if [ "$st" = enabled ]; then ok "$s is enabled"; else bad "$s is ${st:-missing}"; fi
  done
fi

echo "== Screen locker"
v="$(kreadconfig6 --file kscreenlockerrc --group Daemon --key LockOnResume 2>/dev/null)"
if [ "$v" = false ]; then bad "Locking on wake is off (enable.sh turns it on)"; else ok "Locks when waking from sleep"; fi
if [ -f "$HOME/.local/share/plasma/shells/org.kde.plasma.desktop/.personal-greeter" ]; then ok "Personal Greeter lock screen is on"
else info "Personal Greeter lock screen is off (Plasma's own is used)"; fi

echo "== When idle"
# Sleeping after idle goes through the same lock as any other sleep (it locks first, then sleeps),
# and the idle lock below shows the same lock screen, so both end on Personal Greeter.
al="$(kreadconfig6 --file kscreenlockerrc --group Daemon --key Autolock 2>/dev/null)"
tm="$(kreadconfig6 --file kscreenlockerrc --group Daemon --key Timeout 2>/dev/null)"
if [ "$al" = false ]; then info "Doesn't lock on its own when idle (only before sleeping)"
else ok "Locks after ${tm:-5} min idle"; fi
for prof in AC Battery; do
  act="$(kreadconfig6 --file powerdevilrc --group "$prof" --group SuspendAndShutdown --key AutoSuspendAction 2>/dev/null)"
  sec="$(kreadconfig6 --file powerdevilrc --group "$prof" --group SuspendAndShutdown --key AutoSuspendIdleTimeoutSec 2>/dev/null)"
  [ "$prof" = Battery ] && [ ! -d /sys/class/power_supply/BAT0 ] && [ ! -d /sys/class/power_supply/BAT1 ] && continue
  case "$act" in
    0) info "$prof: doesn't sleep when idle" ;;
    "") info "$prof: sleeps when idle per Plasma's default (System Settings > Power Management)" ;;
    *) ok "$prof: sleeps after $(( ${sec:-900} / 60 )) min idle, locking first" ;;
  esac
done

echo "== Errors around the last wake-ups (this boot and the one before)"
for b in 0 -1; do
  journalctl -b "$b" --no-pager -o short 2>/dev/null \
    | grep -iE 'kscreenlocker|greeter.*(error|fail)|NVRM.*(fail|error)|nvidia.*(suspend|resume).*fail|PM: .*(fail|error)' \
    | tail -8
done | sed 's/^/  /' | tail -16
echo "  (empty above = nothing logged)"

if [ "${1:-}" != "--apply" ]; then
  echo
  if [ "$NEED" = 1 ]; then echo "Run ./fix-sleep.sh --apply to fix the items marked 'fix'."; else echo "Nothing to fix here."; fi
  exit 0
fi

[ "$NEED" = 1 ] || { echo; echo "Nothing to fix."; exit 0; }
echo
echo "This will:"
[ "$NV" = 1 ] && echo "  - write $CONF: options nvidia NVreg_PreserveVideoMemoryAllocations=1 NVreg_TemporaryFilePath=/var/tmp"
[ "$NV" = 1 ] && echo "  - enable $SERVICES"
[ "$NV" = 1 ] && echo "  - rebuild the initramfs, so the setting is there from boot"
echo "  - turn on locking when waking from sleep"
read -r -p "Go ahead? [y/N] " a
[ "$a" = y ] || [ "$a" = Y ] || { echo "Nothing changed."; exit 0; }

kwriteconfig6 --file kscreenlockerrc --group Daemon --key LockOnResume true
if [ "$NV" = 1 ]; then
  [ -f "$CONF" ] && sudo cp "$CONF" "$CONF.bak"
  echo 'options nvidia NVreg_PreserveVideoMemoryAllocations=1 NVreg_TemporaryFilePath=/var/tmp' | sudo tee "$CONF" >/dev/null
  sudo systemctl enable $SERVICES
  if command -v mkinitcpio >/dev/null; then sudo mkinitcpio -P
  elif command -v dracut >/dev/null; then sudo dracut --regenerate-all --force
  else echo "No mkinitcpio or dracut found: rebuild your initramfs yourself if nvidia loads from it."; fi
  echo
  echo "Done. Reboot, then run ./fix-sleep.sh again: every line should say ok."
  echo "To undo: sudo rm $CONF && sudo systemctl disable $SERVICES, rebuild the initramfs and reboot."
else
  echo "Done."
fi
