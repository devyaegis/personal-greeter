#!/usr/bin/env bash
# Run by pacman after a Plasma update (see personal-greeter.hook): re-make the lock-screen
# links for every user who switched Personal Greeter on, so new Plasma files are linked too.
for mark in /home/*/.local/share/plasma/shells/org.kde.plasma.desktop/.personal-greeter; do
  [ -f "$mark" ] || continue
  home="${mark%/.local/share/plasma/shells/org.kde.plasma.desktop/.personal-greeter}"
  /usr/local/lib/personal-greeter/link-shell.sh on "$home" || echo "personal-greeter: could not relink $home"
done
