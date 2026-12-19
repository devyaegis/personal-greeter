#!/usr/bin/env python3
"""Turn greeter.conf into Settings.qml for the login and lock screens.

usage: make_settings.py greeter.conf [--widgets DIR ...] OUT_DIR [OUT_DIR...]
Copies the background image (if any) next to each Settings.qml.
--widgets DIR: folders holding widget files (<name>.qml), to check the names in [Widgets].
"""
import configparser
import json
import os
import re
import shutil
import sys
from pathlib import Path

# (section, key): (qml property, type, default)
SCHEMA = {
    ("Look", "background"): ("background", "path", ""),
    ("Look", "dim"): ("dim", "real", 0.35),
    ("Look", "accent"): ("accent", "color", "#39d353"),
    ("Look", "text"): ("textColor", "color", "#ffffff"),
    ("Look", "font"): ("fontFamily", "font", "system"),
    ("Look", "layout"): ("layout", ("center", "left", "bottom-left"), "center"),
    ("Look", "radius"): ("radius", "int", 10),
    ("Clock", "format"): ("clockFormat", ("24h", "12h"), "24h"),
    ("Clock", "show_seconds"): ("showSeconds", "bool", False),
    ("Clock", "date_format"): ("dateFormat", "string", "dddd, d MMMM"),
    ("Clock", "size"): ("clockSize", "int", 96),
    ("Text", "login_greeting"): ("loginGreeting", "string", "{greeting}, {name}"),
    ("Text", "lock_greeting"): ("lockGreeting", "string", "Welcome back, {name}"),
    ("Text", "password_placeholder"): ("passwordPlaceholder", "string", "Password"),
    ("LockScreen", "show_agenda"): ("showAgenda", "bool", True),
    ("LockScreen", "show_habits"): ("showHabits", "bool", True),
    ("LockScreen", "use_background"): ("lockUseBackground", "bool", False),
    ("LoginScreen", "show_user_list"): ("showUserList", "bool", True),
    ("LoginScreen", "show_session_picker"): ("showSessionPicker", "bool", True),
    ("LoginScreen", "show_power_buttons"): ("showPowerButtons", "bool", True),
}
COLOR_RE = re.compile(r"^(#[0-9a-fA-F]{3}|#[0-9a-fA-F]{6}|#[0-9a-fA-F]{8}|[a-zA-Z]+)$")
QML_TYPE = {"font": "string", "path": "string", "string": "string", "real": "real", "int": "int", "bool": "bool", "color": "color"}


ZONES = {"below": "agenda, habits", "more": "reminders, todos", "top_left": "", "top_right": "",
         "bottom_left": "", "bottom_right": ""}


def system_font():
    """The general font set in Plasma (System Settings > Text & Fonts), or Plasma's default."""
    kdeglobals = Path(os.environ.get("XDG_CONFIG_HOME") or Path.home() / ".config") / "kdeglobals"
    cp = configparser.ConfigParser(interpolation=None, strict=False)
    try:
        cp.read(kdeglobals, encoding="utf-8")
        family = cp.get("General", "font", fallback="").split(",")[0].strip()
    except (configparser.Error, OSError):
        family = ""
    return family or "Noto Sans"


def reduce_motion():
    """True when Plasma's animation speed is set to instant (System Settings > Animation speed)."""
    kdeglobals = Path(os.environ.get("XDG_CONFIG_HOME") or Path.home() / ".config") / "kdeglobals"
    cp = configparser.ConfigParser(interpolation=None, strict=False)
    try:
        cp.read(kdeglobals, encoding="utf-8")
        return float(cp.get("KDE", "AnimationDurationFactor", fallback="1")) == 0
    except (configparser.Error, OSError, ValueError):
        return False


def fail(msg):
    sys.exit(f"greeter.conf: {msg}")


def main():
    if len(sys.argv) < 3:
        sys.exit(__doc__)
    args = sys.argv[2:]
    widget_dirs = []
    while args and args[0] == "--widgets":
        widget_dirs.append(Path(args[1])); args = args[2:]
    conf_path, out_dirs = Path(sys.argv[1]), [Path(p) for p in args]
    cp = configparser.ConfigParser(interpolation=None, comment_prefixes=("#", ";"), inline_comment_prefixes=None)
    cp.read(conf_path, encoding="utf-8")

    known = {(s, k) for s, k in SCHEMA}
    for section in cp.sections():
        if section.startswith("Widget "):
            continue
        for key in cp[section]:
            if section == "Widgets" and key in ZONES:
                continue
            if (section, key) not in known:
                print(f"greeter.conf: warning: unknown setting [{section}] {key} (ignored)", file=sys.stderr)

    props, image = {}, None
    for (section, key), (prop, kind, default) in SCHEMA.items():
        raw = cp.get(section, key, fallback=None)
        raw = raw.strip() if raw is not None else None
        if raw in (None, ""):
            value = default
        elif isinstance(kind, tuple):
            if raw not in kind:
                fail(f"[{section}] {key} must be one of: {', '.join(kind)} (got '{raw}')")
            value = raw
        elif kind == "bool":
            if raw.lower() not in ("true", "false", "yes", "no", "on", "off", "1", "0"):
                fail(f"[{section}] {key} must be true or false (got '{raw}')")
            value = raw.lower() in ("true", "yes", "on", "1")
        elif kind == "int":
            try:
                value = int(raw)
            except ValueError:
                fail(f"[{section}] {key} must be a whole number (got '{raw}')")
        elif kind == "real":
            try:
                value = float(raw)
            except ValueError:
                fail(f"[{section}] {key} must be a number (got '{raw}')")
        elif kind == "font":
            value = system_font() if raw.lower() == "system" else raw
        elif kind == "color":
            if not COLOR_RE.match(raw):
                fail(f"[{section}] {key} must be a colour like #39d353 or 'white' (got '{raw}')")
            value = raw
        elif kind == "path":
            src = Path(raw).expanduser()
            if not src.is_file():
                fail(f"[{section}] {key}: image not found: {src}")
            image = src
            value = "background" + src.suffix.lower()
        else:
            value = raw
        if prop == "dim":
            value = min(1.0, max(0.0, value))
        if kind == "font" and raw in (None, ""):
            value = system_font()
        props[prop] = (QML_TYPE["string" if isinstance(kind, tuple) else kind], value)

    # Widgets: where each one goes, and each one's own settings ([Widget <name>])
    config = {}
    for section in cp.sections():
        if section.startswith("Widget "):
            name = section[7:].strip()
            config[name] = {k: v.strip() for k, v in cp[section].items()}
    zones = {}
    for zone, default in ZONES.items():
        raw = cp.get("Widgets", zone, fallback=default)
        zones[zone] = [n.strip() for n in raw.split(",") if n.strip()]
    # older settings: show_agenda / show_habits = false take those widgets out
    if not props["showAgenda"][1]:
        zones = {z: [n for n in ns if n not in ("agenda", "reminders", "todos")] for z, ns in zones.items()}
    if not props["showHabits"][1]:
        zones = {z: [n for n in ns if n != "habits"] for z, ns in zones.items()}
    if widget_dirs:
        have = {f.stem for d in widget_dirs for f in d.glob("*.qml") if f.stem[0].islower()}
        for zone, names in zones.items():
            for n in names:
                kind = config.get(n, {}).get("type") or ("command" if "command" in config.get(n, {}) else n)
                if kind not in have:
                    fail(f"[Widgets] {zone}: no widget called '{n}'. Built in: {', '.join(sorted(have))}; "
                         f"or add a [Widget {n}] section with command = …, or a widgets/{n}.qml file")
    for n, c in config.items():
        if "command" in c and "type" not in c and n not in {f.stem for d in widget_dirs for f in d.glob("*.qml")}:
            c["type"] = "command"

    lines = ["// Generated from greeter.conf by tools/make_settings.py. Edit greeter.conf instead.",
             "import QtQuick", "", "QtObject {"]
    for prop, (qtype, value) in props.items():
        lines.append(f"    readonly property {qtype} {prop}: {json.dumps(value)}")
    lines.append(f"    readonly property bool reduceMotion: {json.dumps(reduce_motion())}")
    lines.append(f"    readonly property var zones: {json.dumps(zones)}")
    lines.append(f"    readonly property var widgetConfig: {json.dumps(config, ensure_ascii=False)}")
    lines.append("}")
    text = "\n".join(lines) + "\n"

    for out in out_dirs:
        out.mkdir(parents=True, exist_ok=True)
        (out / "Settings.qml").write_text(text, encoding="utf-8")
        for old in out.glob("background.*"):
            old.unlink()
        if image:
            shutil.copyfile(image, out / props["background"][1])


if __name__ == "__main__":
    main()
