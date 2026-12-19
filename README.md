# Personal Greeter

A matching login screen and lock screen for KDE Plasma 6 on Arch / CachyOS, both set from one settings file.

- **Login screen** (boot / log out): an SDDM theme with a clock, greeting, user picker, password box, session picker and power buttons.
- **Lock screen** (when the PC wakes from sleep, Meta+L or idle): the same look over your KDE lock-screen wallpaper. Around it, any widgets you choose: today's agenda, reminders and to-dos from [Jarvis](https://github.com/devyaegis/project-jarvis), your habits from [Habit Tracker](https://github.com/devyaegis/habit-tracker), weather, what's playing, battery, a line of your own, or your own widgets.
- **Greeter**: an app to change all of it without editing files, with a live preview of both screens.

![The lock screen: clock, greeting and password box, today's events and habits below, weather top right and the music player bottom left](docs/screenshots/lock-screen.png)

## Why

The lock screen is the screen you see most often, every time the PC wakes, and the stock one only shows a
clock. Personal Greeter turns it into a quiet start to the day: what's on today, which habits are done, and
the weather, at a glance before you even type your password. Private things like reminders and to-dos wait
behind **More**. The login screen gets the same look, so the two feel like one product.

| Behind “More” | The Greeter app |
|---|---|
| ![The lock screen with More open, showing reminders and to-dos](docs/screenshots/lock-screen-more.png) | ![Greeter: a drag-and-drop map of the screen beside a live preview](docs/screenshots/greeter-settings.png) |

## Setup

Made for KDE Plasma 6 with SDDM, on Arch Linux / CachyOS.

```sh
git clone https://github.com/devyaegis/personal-greeter.git
cd personal-greeter
./fix-sleep.sh        # check why the lock screen fails after sleep (changes nothing)
./fix-sleep.sh --apply   # if it lists anything to fix: the NVIDIA sleep fix, then reboot
./install.sh          # build from greeter.conf, install both screens and the Greeter app (switches nothing on)
./preview.sh lock     # try the lock screen in a window; type your password to close it
./enable.sh           # switch the lock screen on (after sleep, Meta+L and idle)
```

`./enable.sh --login` switches the SDDM login screen on too, and `./preview.sh login` previews it first.
To go back to Plasma's own screens: `./disable.sh`.

### After sleep

The screen you see when the PC wakes is the lock screen. `enable.sh` makes Plasma lock on wake
(System Settings → Screen Locking → "After waking from sleep"), so Personal Greeter is what greets you.
That covers every way the PC goes to sleep: the sleep button, closing a lid, and sleeping after being idle
(Power Management puts it to sleep through the same system call). If Plasma also locks after a few idle minutes
first (Screen Locking → "Lock screen automatically"), that's the same Personal Greeter screen.
`fix-sleep.sh` shows both idle settings.

To test it like an idle sleep without waiting: `systemctl suspend`, then wake the PC.

If it used to come back black or say "the screen locker is broken", the usual cause on an NVIDIA card is that
the card's memory isn't kept during sleep. `fix-sleep.sh` checks for that and for errors logged around your last
wake-ups; `--apply` turns on NVIDIA's own fix (`NVreg_PreserveVideoMemoryAllocations=1` and the
nvidia-suspend/resume/hibernate services), after asking.

## Customizing

The easy way: open **Greeter** from the app menu (or run `greeter` / `./settings.sh`). Pick colours, your font,
the clock and greeting; drag widgets onto a map of the screen; add your own from a command. The preview switches
between the lock and login screens and updates as you go. **Apply** puts it live (tick **Include login screen**
to update the login screen too; it asks for your password once), **Revert** goes back to what you last applied,
**Reset to defaults** starts over, and **Test lock/login screen** opens the real one in a window. It needs
PySide6: `sudo pacman -S pyside6`. The first save keeps your old file as `greeter.conf.bak`.

By hand: everything is in **`greeter.conf`**. Change it and run `./install.sh` again; both screens pick it up. Some examples:

```ini
[Look]
background = ~/Pictures/mountains.jpg
accent = #ff8a3d
layout = bottom-left
dim = 0.5

[Clock]
format = 12h

[Text]
lock_greeting = Hey {name}, welcome back

[Widgets]
below = habits          # only habits under the password box; your plans stay under "More"
```

If you mistype a setting, `install.sh` tells you which line is wrong and changes nothing.

The font follows Plasma's: `font = system` (the default) uses the font set in System Settings → Text & Fonts,
read when you run `./install.sh`, so run it again after changing your font. Or name one: `font = Inter`.

The lock screen's background is your normal KDE lock-screen wallpaper (System Settings → Screen Locking → Appearance). Set `use_background = true` under `[LockScreen]` to use the `background` image instead.

For bigger changes, edit the QML directly: `sddm/Main.qml` (login screen), `lockscreen/contents/lockscreen/LockScreen.qml` (lock screen), `shared/Clock.qml` (the clock on both). Then re-run `./install.sh`.

## Widgets

You choose what's on the lock screen, and where, under `[Widgets]` in `greeter.conf`:

```ini
[Widgets]
below = agenda, habits          # under the password box
more = reminders, todos         # hidden until you click "More"
top_left =
top_right = weather
bottom_left = media
bottom_right =
```

**Built in:** `agenda`, `reminders`, `todos` (Jarvis planner), `habits` (habit tracker), `weather`
(wttr.in; set `location` in `[Widget weather]`), `media` (what's playing in any player, with controls; needs
`playerctl`), `battery` (laptops), `quote` (a line of your own). Each takes its own settings in a
`[Widget <name>]` section, such as `title = …` and, for the planner ones, `max = …` rows.

**Your own, from any command** (Jarvis, `finance`, `syscheck`, a script): its output, one line per row.

```ini
[Widgets]
top_left = money

[Widget money]
title = This month
command = ~/.local/bin/finance summary --short
every = 600        # seconds between refreshes
```

**Your own, in QML:** put `widgets/<name>.qml` in this folder and add `<name>` to a place. See
`widgets/countdown.qml` for a small example (days until a date).

A built-in widget can be used twice with different settings: `[Widget weather-cebu]` with `type = weather`.
A widget with nothing to show (no events today, nothing playing) hides itself. Anything on the lock screen can
be read by whoever is at your PC, so keep private things under `more` or off it. Run `./install.sh` after a change.

## If you get stuck

Both problems below are fixed from a text console. Press **Ctrl+Alt+F3**, log in with your username and password, run the commands, then press **Ctrl+Alt+F1** (or F2) to go back.

**The lock screen won't unlock or says "the screen locker is broken":**
```sh
loginctl unlock-sessions
~/personal-greeter/disable.sh      # wherever you cloned it
```

**The login screen doesn't work:**
```sh
sudo rm /etc/sddm.conf.d/zz-personal-greeter.conf
sudo systemctl restart sddm
```

## How it's put together

| File | What it is |
|---|---|
| `greeter.conf` | Your settings |
| `tools/make_settings.py` | Turns `greeter.conf` into `Settings.qml` for both screens |
| `sddm/` | Login screen (installed to `/usr/share/sddm/themes/personal-greeter`) |
| `lockscreen/` | Lock screen, installed as its own Plasma shell package in `~/.local/share/plasma/shells/dev.personalgreeter` |
| `lockscreen/contents/lockscreen/widgets/` | Built-in widgets (`Base.qml` is what every widget starts from) |
| `widgets/` | Your own widgets |
| `settings/greeter_settings.py`, `settings.sh` | Greeter, the app that edits `greeter.conf` for you |
| `tools/link-shell.sh` | Switches it on or off (see below) |
| `fix-sleep.sh` | Checks and fixes the NVIDIA sleep problem |
| `shared/Clock.qml` | The clock both screens use |

Plasma 6 draws the lock screen from the desktop shell package (`org.kde.plasma.desktop`, file
`contents/lockscreen/LockScreen.qml`); look-and-feel themes no longer change it. So `enable.sh` makes a per-user
copy of that package in `~/.local/share/plasma/shells/`, built only from links to the system files except
`contents/lockscreen`, which links to ours. Plasma looks there first. `disable.sh` deletes the copy.
A small pacman hook (`/etc/pacman.d/hooks/personal-greeter.hook`) re-makes the links after Plasma updates, so new
Plasma files are always picked up.

`enable.sh --login` adds `/etc/sddm.conf.d/zz-personal-greeter.conf` for the login screen.

## License

[MIT](LICENSE) © Gabriel Cascolan
