#!/usr/bin/env bash
# Put the lock and login screens back to Plasma's own. Works from a text console (Ctrl+Alt+F3) too.
cd "$(dirname "$0")"

tools/link-shell.sh off
echo "Lock screen: back to Plasma's (Breeze)"

if [ -f /etc/sddm.conf.d/zz-personal-greeter.conf ]; then
  sudo rm -f /etc/sddm.conf.d/zz-personal-greeter.conf
  echo "Login screen: back to your previous SDDM theme"
fi

# The pacman hook does nothing while the lock screen is off, so it can stay; remove it with:
#   sudo rm -r /etc/pacman.d/hooks/personal-greeter.hook /usr/local/lib/personal-greeter
rm -f "$HOME/.config/personal-greeter/enabled"
