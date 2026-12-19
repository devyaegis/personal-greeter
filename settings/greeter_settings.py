#!/usr/bin/env python3
"""Greeter: design your login and lock screens without editing files.

Edits greeter.conf for you, previews the real login and lock screens as you change things, and
applies them (the login screen asks for your password through pkexec).
    ./settings.sh        (or "Greeter" in the app menu, or `greeter`, after ./install.sh)
Needs PySide6 (on Arch / CachyOS: sudo pacman -S pyside6).
"""
import configparser
import getpass
import os
import shutil
import subprocess
import sys
import tempfile
from pathlib import Path

from PySide6.QtCore import (QObject, Qt, QTimer, QUrl, Signal, Slot, Property, QProcess, QProcessEnvironment,
                            QSettings, QDateTime)
from PySide6.QtGui import QColor, QFont, QIcon, QPalette, QStandardItem, QStandardItemModel
from PySide6.QtNetwork import QLocalServer, QLocalSocket
from PySide6.QtQuickWidgets import QQuickWidget
from PySide6.QtWidgets import (
    QAbstractItemView, QApplication, QButtonGroup, QCheckBox, QColorDialog, QComboBox, QDialog,
    QDialogButtonBox, QFileDialog, QFontComboBox, QFormLayout, QFrame, QGridLayout, QHBoxLayout, QLabel,
    QLineEdit, QListWidget, QListWidgetItem, QMainWindow, QMessageBox, QPushButton, QScrollArea,
    QSizePolicy, QSpinBox, QSplitter, QStackedWidget, QVBoxLayout, QWidget,
)

REPO = Path(__file__).resolve().parent.parent
CONF = Path(os.environ.get("PG_CONF") or REPO / "greeter.conf")   # PG_CONF: only for testing
sys.path.insert(0, str(REPO / "tools"))
import make_settings as ms  # noqa: E402  (the same rules install.sh uses)

LOCK_SRC = REPO / "lockscreen" / "contents" / "lockscreen"
BUILTIN_DIR = LOCK_SRC / "widgets"
OWN_DIR = REPO / "widgets"
SDDM_SRC = REPO / "sddm"
HERE = Path(__file__).resolve().parent
APP_ID = "personal-greeter"                       # matches personal-greeter.desktop (taskbar icon)
SDDM_THEME = Path("/usr/share/sddm/themes/personal-greeter")
LOCK_ON = Path.home() / ".local/share/plasma/shells/org.kde.plasma.desktop/.personal-greeter"

# ---------- what each setting is called on screen ----------
LABELS = {
    ("Look", "background"): "Background image",
    ("Look", "dim"): "Darken the background",
    ("Look", "accent"): "Accent colour",
    ("Look", "text"): "Text colour",
    ("Look", "font"): "Font",
    ("Look", "layout"): "Clock and password position",
    ("Look", "radius"): "Corner roundness",
    ("LockScreen", "use_background"): "Use the background image on the lock screen too",
    ("Clock", "format"): "Clock",
    ("Clock", "show_seconds"): "Show seconds",
    ("Clock", "date_format"): "Date format",
    ("Clock", "size"): "Clock size",
    ("Text", "lock_greeting"): "Lock screen greeting",
    ("Text", "login_greeting"): "Login screen greeting",
    ("Text", "password_placeholder"): "Password hint",
    ("LoginScreen", "show_user_list"): "Show the list of users",
    ("LoginScreen", "show_session_picker"): "Show the session picker",
    ("LoginScreen", "show_power_buttons"): "Show power buttons",
}
CHOICES = {
    "layout": {"center": "Centre", "left": "Left", "bottom-left": "Bottom left"},
    "format": {"24h": "24-hour (14:30)", "12h": "12-hour (2:30 PM)"},
}
# sidebar pages: (title, subtitle, [(section heading, [settings])])
PAGES = [
    ("Appearance", "Type, colour and background, shared by both screens.", [
        ("Style", [("Look", k) for k in ("font", "accent", "text", "layout", "radius")]),
        ("Background", [("Look", "background"), ("Look", "dim"), ("LockScreen", "use_background")]),
    ]),
    ("Clock & text", "What the clock shows and what the screens say.", [
        ("Clock", [("Clock", k) for k in ("format", "show_seconds", "size", "date_format")]),
        ("Text", [("Text", k) for k in ("lock_greeting", "password_placeholder")]),
    ]),
    ("Widgets", "Drag widgets onto the lock screen map. Click one to change it.", None),
    ("Login screen", "Only on the login screen (SDDM), before anyone has logged in.", [
        ("Greeting", [("Text", "login_greeting")]),
        ("Show", [("LoginScreen", k) for k in ("show_user_list", "show_session_picker", "show_power_buttons")]),
    ]),
]
HINTS = {
    ("Text", "lock_greeting"): "{greeting} becomes Good morning / afternoon / evening, {name} your first name",
    ("Clock", "date_format"): "dddd weekday · d day · MMMM month · yyyy year",
    ("LoginScreen", "show_power_buttons"): "To update the login screen, tick “Include login screen” and press Apply (it asks for your password). Switch it on once with ./enable.sh --login.",
    ("Text", "login_greeting"): "{greeting} becomes Good morning / afternoon / evening, {name} the user's first name",
    ("Look", "background"): "Used on the login screen, and on the lock screen if you tick the box below. Otherwise the lock screen uses your Plasma lock-screen wallpaper.",
}

ZONE_TITLES = {"top_left": "Top left", "top_right": "Top right", "below": "Under the password",
               "more": "Behind “More”", "bottom_left": "Bottom left", "bottom_right": "Bottom right"}
NICE = {"agenda": "Today’s events", "reminders": "Reminders", "todos": "To-dos", "habits": "Habits",
        "weather": "Weather", "media": "Now playing", "battery": "Battery", "quote": "Your text",
        "countdown": "Countdown", "command": "From a command"}
# settings each kind of widget takes: (key, label, hint)
FIELDS = {
    "agenda": [("max", "Most rows", "6")], "reminders": [("max", "Most rows", "6")], "todos": [("max", "Most rows", "6")],
    "weather": [("location", "Place", "a city, e.g. Manila")],
    "quote": [("text", "Text", "")],
    "countdown": [("date", "Date", "YYYY-MM-DD")],
    "command": [("command", "Command", "e.g. ~/.local/bin/finance summary --short"),
                ("every", "Refresh every (seconds)", "60"), ("lines", "Most lines", "6")],
}


def widget_files():
    names = {}
    for d in (BUILTIN_DIR, OWN_DIR):
        for f in sorted(d.glob("*.qml")):
            if f.stem[0].islower():
                names[f.stem] = f
    return names


# ---------- reading and writing greeter.conf ----------
def load():
    cp = configparser.ConfigParser(interpolation=None, comment_prefixes=("#", ";"), inline_comment_prefixes=None)
    cp.read(CONF, encoding="utf-8")
    values = {}
    for (sec, key), (_prop, _kind, default) in ms.SCHEMA.items():
        raw = cp.get(sec, key, fallback=None)
        values[(sec, key)] = raw.strip() if raw not in (None, "") and raw.strip() else str(default).lower() if isinstance(default, bool) else str(default)
    zones = {z: [n.strip() for n in cp.get("Widgets", z, fallback=d).split(",") if n.strip()] for z, d in ms.ZONES.items()}
    config = {s[7:].strip(): dict(cp[s]) for s in cp.sections() if s.startswith("Widget ")}
    return values, zones, config


def kind_of(name, config):
    c = config.get(name, {})
    return c.get("type") or ("command" if "command" in c else name)


def render_conf(values, zones, config):
    v = lambda s, k: values.get((s, k), "")
    out = ["# Personal Greeter settings, written by Greeter Settings (./settings.sh).",
           "# You can still edit this file by hand: run ./install.sh afterwards.", ""]
    def section(name, keys, notes=()):
        out.append(f"[{name}]")
        out.extend(f"# {n}" for n in notes)
        for k in keys:
            out.append(f"{k} = {v(name, k)}")
        out.append("")
    section("Look", ["background", "dim", "accent", "text", "font", "layout", "radius"],
            ["font = system uses the font set in Plasma (System Settings > Text & Fonts)."])
    section("Clock", ["format", "show_seconds", "date_format", "size"])
    section("Text", ["login_greeting", "lock_greeting", "password_placeholder"],
            ["{greeting} becomes Good morning / afternoon / evening, {name} your first name"])
    out.append("[Widgets]")
    out.append("# Widget names, top to bottom. Built in: " + ", ".join(sorted(n for n in widget_files() if n != "command")))
    for z in ms.ZONES:
        out.append(f"{z} = {', '.join(zones.get(z, []))}")
    out.append("")
    for name, c in config.items():
        out.append(f"[Widget {name}]")
        for k, val in c.items():
            if str(val).strip():
                out.append(f"{k} = {val}")
        out.append("")
    section("LockScreen", ["use_background"])
    section("LoginScreen", ["show_user_list", "show_session_picker", "show_power_buttons"])
    return "\n".join(out)


# ---------- the live preview ----------
class Auth(QObject):
    """Stands in for the lock screen's password check: in the preview every password is 'wrong'."""
    failed = Signal(int); succeeded = Signal(); infoMessageChanged = Signal(); errorMessageChanged = Signal()
    promptForSecretChanged = Signal()

    @Slot()
    def startAuthenticating(self): pass

    @Slot(str)
    def respond(self, _pw): QTimer.singleShot(250, lambda: self.failed.emit(0))

    @Property(str, notify=infoMessageChanged)
    def infoMessage(self): return ""

    @Property(str, notify=errorMessageChanged)
    def errorMessage(self): return ""

    @Property(bool, constant=True)
    def hadPrompt(self): return True


def lock_wallpaper():
    """The Plasma lock-screen wallpaper image, if one is set."""
    rc = Path.home() / ".config" / "kscreenlockerrc"
    try:
        for line in rc.read_text(encoding="utf-8").splitlines():
            if line.startswith("Image="):
                p = line.split("=", 1)[1].strip().replace("file://", "")
                if Path(p).is_file():
                    return QUrl.fromLocalFile(p).toString()
                for ext in ("jpg", "png", "jpeg", "webp"):   # a wallpaper package folder
                    hits = sorted(Path(p).glob(f"contents/images/*.{ext}"))
                    if hits:
                        return QUrl.fromLocalFile(str(hits[-1])).toString()
    except OSError:
        pass
    return ""


HOST_QML = b"""
import QtQuick
Rectangle {
    id: host
    color: "#0e0f12"
    property string src: ""
    Item {
        id: screen
        width: 1920; height: 1080
        scale: Math.min(host.width / 1920, host.height / 1080)
        transformOrigin: Item.TopLeft
        x: (host.width - width * scale) / 2
        y: (host.height - height * scale) / 2
        clip: true
        Rectangle {
            anchors.fill: parent
            gradient: Gradient { GradientStop { position: 0; color: "#0b1f3a" } GradientStop { position: 0.6; color: "#2a4a6b" } GradientStop { position: 1; color: "#d98c5f" } }
        }
        Image { anchors.fill: parent; source: previewWallpaper; fillMode: Image.PreserveAspectCrop; asynchronous: true }
        Loader { anchors.fill: parent; source: host.src }
    }
    Rectangle {   // a hairline round the screen, so a dark screen still reads as a screen
        x: screen.x - 1; y: screen.y - 1
        width: screen.width * screen.scale + 2; height: screen.height * screen.scale + 2
        color: "transparent"; border.color: "#33343b"; border.width: 1
    }
}
"""


NAME_ROLE, REAL_ROLE = Qt.UserRole + 1, Qt.UserRole + 2


class Users(QStandardItemModel):
    """Stands in for SDDM's userModel: just you."""
    def __init__(self):
        super().__init__()
        it = QStandardItem(); it.setData(getpass.getuser(), NAME_ROLE); it.setData(full_name(), REAL_ROLE)
        self.appendRow(it)

    def roleNames(self): return {NAME_ROLE: b"name", REAL_ROLE: b"realName"}

    @Property(int, constant=True)
    def lastIndex(self): return 0

    @Property(str, constant=True)
    def lastUser(self): return getpass.getuser()


class Sessions(QStandardItemModel):
    """Stands in for SDDM's sessionModel: the sessions installed on this PC."""
    def __init__(self):
        super().__init__()
        names = []
        for d in ("/usr/share/wayland-sessions", "/usr/share/xsessions"):
            for f in sorted(Path(d).glob("*.desktop")) if Path(d).is_dir() else []:
                for line in f.read_text(encoding="utf-8", errors="replace").splitlines():
                    if line.startswith("Name="):
                        names.append(line[5:].strip()); break
        for n in names or ["Plasma (Wayland)", "Plasma (X11)"]:
            it = QStandardItem(); it.setData(n, NAME_ROLE); self.appendRow(it)

    def roleNames(self): return {NAME_ROLE: b"name"}

    @Property(int, constant=True)
    def lastIndex(self): return 0


class Sddm(QObject):
    """Stands in for SDDM: every login 'fails', the power buttons do nothing."""
    loginFailed = Signal(); loginSucceeded = Signal(); informationMessage = Signal(str)

    @Property(bool, constant=True)
    def canSuspend(self): return True

    @Property(bool, constant=True)
    def canReboot(self): return True

    @Property(bool, constant=True)
    def canPowerOff(self): return True

    @Slot(str, str, int)
    def login(self, *_): QTimer.singleShot(350, self.loginFailed.emit)

    @Slot()
    def suspend(self): pass

    @Slot()
    def reboot(self): pass

    @Slot()
    def powerOff(self): pass


class Keyboard(QObject):
    @Property(bool, constant=True)
    def capsLock(self): return False


def build_screen(which, conf_text, out):
    """Build the lock or login screen from these settings into folder out. Returns an error or ''."""
    if which == "lock":
        shutil.copytree(LOCK_SRC, out)
        for f in OWN_DIR.glob("*.qml"):
            shutil.copy(f, out / "widgets")
    else:
        shutil.copytree(SDDM_SRC, out)
    shutil.copy(REPO / "shared" / "Clock.qml", out)
    shutil.copy(REPO / "shared" / "GreeterButton.qml", out)
    conf = out.parent / f"{out.name}.conf"
    conf.write_text(conf_text, encoding="utf-8")
    args = [sys.executable, str(REPO / "tools" / "make_settings.py"), str(conf)]
    args += ["--widgets", str(out / "widgets")] if which == "lock" else ["--widgets", str(LOCK_SRC / "widgets"), "--widgets", str(OWN_DIR)]
    r = subprocess.run(args + [str(out)], capture_output=True, text=True)
    conf.unlink(missing_ok=True)
    if r.returncode:
        lines = (r.stderr or r.stdout).strip().splitlines() or ["Could not build the screen."]
        return lines[-1].replace(str(conf), "greeter.conf")
    return ""


class Preview(QQuickWidget):
    def __init__(self, parent=None):
        super().__init__(parent)
        self.setResizeMode(QQuickWidget.SizeRootObjectToView)
        self.setMinimumSize(480, 270)
        self.dir = Path(tempfile.mkdtemp(prefix="greeter-preview-"))
        self.auth = Auth()
        eng = self.engine()
        if os.environ.get("PG_STUBS"):                       # only for trying the app off Plasma
            eng.addImportPath(os.environ["PG_STUBS"])
        ctx = self.rootContext()
        ctx.setContextProperty("authenticator", self.auth)
        ctx.setContextProperty("kscreenlocker_userName", full_name())
        ctx.setContextProperty("wallpaper", None)
        ctx.setContextProperty("previewWallpaper", lock_wallpaper())
        # what SDDM gives the login screen
        self.sddm, self.users, self.sessions, self.kb = Sddm(), Users(), Sessions(), Keyboard()
        for k, o in (("sddm", self.sddm), ("userModel", self.users), ("sessionModel", self.sessions), ("keyboard", self.kb)):
            ctx.setContextProperty(k, o)
        self.host = self.dir / "Host.qml"
        self.host.write_bytes(HOST_QML)
        self.n = 0
        self.which = "lock"

    def refresh(self, conf_text):
        """Rebuild the shown screen from these settings and show it. Returns an error message or ''."""
        self.n += 1
        d = self.dir / f"v{self.n}"                          # a fresh folder each time, so QML reloads
        err = build_screen(self.which, conf_text, d)
        if err:
            return err
        if self.source().isEmpty():
            self.setSource(QUrl.fromLocalFile(str(self.host)))
        main = "LockScreen.qml" if self.which == "lock" else "Main.qml"
        self.rootObject().setProperty("src", QUrl.fromLocalFile(str(d / main)).toString())
        shutil.rmtree(self.dir / f"v{self.n - 2}", ignore_errors=True)
        return ""


def full_name():
    try:
        import pwd
        g = pwd.getpwuid(os.getuid()).pw_gecos.split(",")[0]
        return g or getpass.getuser()
    except (ImportError, KeyError):
        return getpass.getuser()


# ---------- look: near-black, quiet, one bright action ----------
INK = {"bg": "#0e0f12", "panel": "#131418", "raised": "#1a1b20", "hover": "#202127", "line": "#25262c",
       "line2": "#33343b", "text": "#ececef", "muted": "#9a9ca6", "faint": "#6b6d77", "ok": "#39d353",
       "bad": "#ff6b6b", "warn": "#f5b94a"}


def stylesheet():
    c = dict(INK, chev=(HERE / "chevron.svg").as_posix(), chevup=(HERE / "chevron-up.svg").as_posix(),
             check=(HERE / "check.svg").as_posix())
    return """
QWidget { color: %(text)s; }
QMainWindow, #page, #pageHolder, #footer, #previewPane, QScrollArea, QStackedWidget { background: %(bg)s; }
#sidebar { background: %(panel)s; border-right: 1px solid %(line)s; }
#footer { background: %(panel)s; border-top: 1px solid %(line)s; }
#appTitle { font-size: 13pt; font-weight: 600; }
#appSub, #muted, #state { color: %(muted)s; }
#hint { color: %(faint)s; font-size: 9pt; }
#state { font-size: 9pt; }
#pageTitle { font-size: 18pt; font-weight: 600; }
#section { color: %(faint)s; font-size: 8pt; font-weight: 600; letter-spacing: 1px; padding-top: 12px; }
#rule { background: %(line)s; max-height: 1px; min-height: 1px; border: none; }
QListWidget#nav { background: transparent; border: none; outline: none; }
QListWidget#nav::item { padding: 7px 10px; border-radius: 6px; color: %(muted)s; margin: 1px 0; }
QListWidget#nav::item:hover { background: %(hover)s; color: %(text)s; }
QListWidget#nav::item:selected { background: %(line)s; color: %(text)s; }
QLineEdit, QSpinBox, QComboBox, QFontComboBox {
    background: %(raised)s; border: 1px solid %(line2)s; border-radius: 6px; padding: 5px 8px;
    selection-background-color: #3a5bd9; min-height: 18px; }
QLineEdit:focus, QSpinBox:focus, QComboBox:focus, QFontComboBox:focus { border-color: %(muted)s; }
QLineEdit:read-only { color: %(muted)s; }
QLineEdit:disabled, QComboBox:disabled, QFontComboBox:disabled { color: %(faint)s; background: %(panel)s; }
QComboBox::drop-down { border: none; width: 24px; }
QComboBox::down-arrow { image: url(%(chev)s); width: 12px; height: 12px; }
QComboBox QAbstractItemView { background: %(raised)s; border: 1px solid %(line2)s; selection-background-color: %(hover)s; outline: none; }
QSpinBox { padding-right: 22px; }
QSpinBox::up-button, QSpinBox::down-button { border: none; width: 20px; background: transparent; }
QSpinBox::up-arrow { image: url(%(chevup)s); width: 10px; height: 10px; }
QSpinBox::down-arrow { image: url(%(chev)s); width: 10px; height: 10px; }
QCheckBox { spacing: 8px; }
QCheckBox::indicator { width: 16px; height: 16px; border-radius: 4px; border: 1px solid %(line2)s; background: %(raised)s; }
QCheckBox::indicator:hover { border-color: %(muted)s; }
QCheckBox::indicator:checked { background: %(text)s; border-color: %(text)s; image: url(%(check)s); }
QCheckBox:disabled { color: %(faint)s; }
QPushButton { background: %(raised)s; border: 1px solid %(line2)s; border-radius: 6px; padding: 6px 14px; }
QPushButton:hover { background: %(hover)s; border-color: #44454d; }
QPushButton:pressed { background: %(line)s; }
QPushButton:disabled { color: %(faint)s; background: %(panel)s; border-color: %(line)s; }
QPushButton:focus { border-color: %(muted)s; }
QPushButton[primary="true"] { background: %(text)s; color: %(bg)s; border-color: %(text)s; font-weight: 600; padding: 6px 20px; }
QPushButton[primary="true"]:hover { background: #ffffff; }
QPushButton[primary="true"]:disabled { background: %(line2)s; border-color: %(line2)s; color: %(faint)s; }
QPushButton[ghost="true"] { background: transparent; border-color: transparent; color: %(muted)s; }
QPushButton[ghost="true"]:hover { color: %(text)s; background: %(hover)s; }
QPushButton[ghost="true"]:disabled { color: %(faint)s; background: transparent; }
QPushButton[seg="true"] { background: transparent; border: none; border-radius: 5px; padding: 4px 12px; color: %(muted)s; }
QPushButton[seg="true"]:hover { color: %(text)s; }
QPushButton[seg="true"]:checked { background: %(line2)s; color: %(text)s; }
#segment { background: %(panel)s; border: 1px solid %(line)s; border-radius: 7px; }
#screenMap { border: 1px solid %(line2)s; border-radius: 10px; background: %(panel)s; }
#zone { border: 1px dashed %(line2)s; border-radius: 6px; background: transparent; }
#zoneTitle { color: %(faint)s; font-size: 8pt; font-weight: 600; }
#centre { color: %(faint)s; border: 1px solid %(line)s; border-radius: 6px; background: %(bg)s; }
QListWidget#zoneList, QListWidget#pool { background: transparent; border: none; outline: none; }
QListWidget#zoneList::item, QListWidget#pool::item { background: %(raised)s; border: 1px solid %(line2)s; border-radius: 5px; padding: 3px 8px; margin: 2px 0; color: %(text)s; }
QListWidget#pool::item { margin: 2px; }
QListWidget#zoneList::item:selected, QListWidget#pool::item:selected { border-color: %(text)s; }
#widgetForm { background: %(panel)s; border: 1px solid %(line)s; border-radius: 8px; }
QSplitter::handle { background: %(line)s; }
QScrollBar:vertical { background: transparent; width: 10px; margin: 2px; }
QScrollBar::handle:vertical { background: %(line2)s; border-radius: 3px; min-height: 30px; }
QScrollBar::add-line, QScrollBar::sub-line { height: 0; }
QToolTip { background: %(raised)s; color: %(text)s; border: 1px solid %(line2)s; padding: 4px 6px; }
QMessageBox, QDialog { background: %(panel)s; }
""" % c


def dark_palette():
    p = QPalette()
    for role, col in ((QPalette.Window, INK["bg"]), (QPalette.Base, INK["raised"]), (QPalette.AlternateBase, INK["panel"]),
                      (QPalette.Button, INK["raised"]), (QPalette.Text, INK["text"]), (QPalette.WindowText, INK["text"]),
                      (QPalette.ButtonText, INK["text"]), (QPalette.ToolTipBase, INK["raised"]), (QPalette.ToolTipText, INK["text"]),
                      (QPalette.Highlight, "#3a5bd9"), (QPalette.HighlightedText, "#ffffff"), (QPalette.PlaceholderText, INK["faint"]),
                      (QPalette.Mid, INK["line2"]), (QPalette.Link, INK["text"])):
        p.setColor(role, QColor(col))
    for role in (QPalette.Text, QPalette.ButtonText, QPalette.WindowText):
        p.setColor(QPalette.Disabled, role, QColor(INK["faint"]))
    return p


def label(text, name="", wrap=False):
    w = QLabel(text)
    if name:
        w.setObjectName(name)
    w.setWordWrap(wrap)
    return w


def button(text, kind="", tip=""):
    b = QPushButton(text)
    if kind:
        b.setProperty(kind, True)
    if tip:
        b.setToolTip(tip)
    b.setCursor(Qt.PointingHandCursor)
    return b


def login_installed():
    return SDDM_THEME.is_dir()


def login_enabled():
    try:
        return any("personal-greeter" in f.read_text(errors="replace") for f in Path("/etc/sddm.conf.d").glob("*.conf"))
    except OSError:
        return False


# ---------- the window ----------
class ColorButton(QPushButton):
    changed = Signal()

    def __init__(self, value):
        super().__init__()
        self.setFixedWidth(132)
        self.setCursor(Qt.PointingHandCursor)
        self.set(value)
        self.clicked.connect(self.pick)

    def set(self, value):
        self.value = value
        c = QColor(value)
        # label colour by relative luminance (WCAG): black where black contrasts more, else white
        lin = [(v / 12.92 if v <= 0.04045 else ((v + 0.055) / 1.055) ** 2.4) for v in (c.redF(), c.greenF(), c.blueF())]
        lum = 0.2126 * lin[0] + 0.7152 * lin[1] + 0.0722 * lin[2]
        fg = "#000" if (lum + 0.05) / 0.05 >= 1.05 / (lum + 0.05) else "#fff"
        self.setText(value)
        self.setStyleSheet(f"QPushButton {{ background:{value}; color:{fg}; border:1px solid rgba(255,255,255,0.14); "
                           f"border-radius:6px; padding:5px 10px; }}")

    def pick(self):
        c = QColorDialog.getColor(QColor(self.value), self, "Pick a colour")
        if c.isValid():
            self.set(c.name()); self.changed.emit()


class Window(QMainWindow):
    def __init__(self):
        super().__init__()
        self.setWindowTitle("Greeter[*]")
        self.settings = QSettings("devyaegis", "Greeter")
        self.values, self.zones, self.config = load()
        self.dirty = False
        self.busy = False
        self.timer = QTimer(self, singleShot=True, interval=300)
        self.timer.timeout.connect(self.update_preview)
        self.inputs = {}

        root = QWidget(); rl = QVBoxLayout(root); rl.setContentsMargins(0, 0, 0, 0); rl.setSpacing(0)
        self.setCentralWidget(root)
        body = QHBoxLayout(); body.setContentsMargins(0, 0, 0, 0); body.setSpacing(0)
        rl.addLayout(body, 1)

        # sidebar: app name, pages, where things stand
        side = QWidget(); side.setObjectName("sidebar"); side.setAttribute(Qt.WA_StyledBackground); side.setFixedWidth(212)
        sv = QVBoxLayout(side); sv.setContentsMargins(14, 18, 14, 16); sv.setSpacing(2)
        head = QHBoxLayout(); head.setSpacing(10)
        ic = QLabel(); ic.setPixmap(QIcon(str(HERE / "icon.svg")).pixmap(30, 30)); head.addWidget(ic)
        names = QVBoxLayout(); names.setSpacing(0)
        names.addWidget(label("Greeter", "appTitle")); names.addWidget(label("Login & lock screen", "appSub"))
        head.addLayout(names, 1); sv.addLayout(head); sv.addSpacing(20)
        self.nav = QListWidget(); self.nav.setObjectName("nav")
        self.nav.setVerticalScrollBarPolicy(Qt.ScrollBarAlwaysOff)
        sv.addWidget(self.nav, 1)
        self.state = label("", "state", wrap=True); self.state.setTextFormat(Qt.RichText); sv.addWidget(self.state)
        body.addWidget(side)

        self.split = QSplitter(); self.split.setHandleWidth(1); self.split.setChildrenCollapsible(False)
        body.addWidget(self.split, 1)

        # pages
        self.pages = QStackedWidget()
        for title, sub, sections in PAGES:
            self.nav.addItem(title)
            content = self.widgets_page() if sections is None else self.form(sections)
            self.pages.addWidget(self.page(title, sub, content))
        self.nav.currentRowChanged.connect(self.pages.setCurrentIndex)
        self.split.addWidget(self.pages)

        # preview: which screen, the screen, a caption
        pane = QWidget(); pane.setObjectName("previewPane"); pane.setAttribute(Qt.WA_StyledBackground)
        pv = QVBoxLayout(pane); pv.setContentsMargins(22, 20, 22, 16); pv.setSpacing(12)
        top = QHBoxLayout()
        top.addWidget(label("Preview", "appTitle")); top.addStretch(1)
        seg = QFrame(); seg.setObjectName("segment"); sl = QHBoxLayout(seg); sl.setContentsMargins(3, 3, 3, 3); sl.setSpacing(2)
        self.seg = QButtonGroup(self)
        for i, t in enumerate(("Lock screen", "Login screen")):
            b = button(t, "seg"); b.setCheckable(True); sl.addWidget(b); self.seg.addButton(b, i)
        self.seg.button(0).setChecked(True)
        self.seg.idClicked.connect(self.switch_preview)
        top.addWidget(seg); pv.addLayout(top)
        self.preview = Preview()
        self.preview.setSizePolicy(QSizePolicy.Expanding, QSizePolicy.Expanding)
        pv.addWidget(self.preview, 1)
        self.caption = label("", "hint", wrap=True); pv.addWidget(self.caption)
        self.split.addWidget(pane)
        self.split.setStretchFactor(0, 0); self.split.setStretchFactor(1, 1)

        # footer: status on the left, actions on the right
        foot = QWidget(); foot.setObjectName("footer"); foot.setAttribute(Qt.WA_StyledBackground)
        fl = QHBoxLayout(foot); fl.setContentsMargins(14, 10, 16, 10); fl.setSpacing(8)
        self.reset_btn = button("Reset to defaults", "ghost", "Put every setting back to how Greeter ships. Nothing changes until you Apply.")
        self.reset_btn.clicked.connect(self.reset_defaults)
        fl.addWidget(self.reset_btn); fl.addSpacing(8)
        self.status = label("", "muted"); self.status.setTextFormat(Qt.RichText)
        self.status.setSizePolicy(QSizePolicy.Ignored, QSizePolicy.Preferred)
        fl.addWidget(self.status, 1)
        self.login_box = QCheckBox("Include login screen")
        self.login_box.setToolTip("Also update the login screen in /usr/share/sddm when you Apply. Asks for your password.")
        self.login_box.setChecked(login_installed())
        fl.addWidget(self.login_box); fl.addSpacing(6)
        self.test_btn = button("Test")
        self.test_btn.clicked.connect(self.test_screen)
        self.revert_btn = button("Revert", tip="Go back to the settings you last applied")
        self.revert_btn.clicked.connect(self.revert)
        self.apply_btn = button("Apply", "primary", "Save your settings and install them (Ctrl+S)")
        self.apply_btn.setShortcut("Ctrl+S")
        self.apply_btn.clicked.connect(self.apply)
        for b in (self.test_btn, self.revert_btn, self.apply_btn):
            fl.addWidget(b)
        rl.addWidget(foot)

        self.saved_text = self.conf_text()   # what's on disk, as this window would write it
        self.restore_state()
        self.switch_preview(self.seg.checkedId(), refresh=False)
        self.refresh_state()
        QTimer.singleShot(0, self.update_preview)

    # ---- layout helpers ----
    def page(self, title, sub, content):
        scroll = QScrollArea(); scroll.setWidgetResizable(True); scroll.setFrameShape(QFrame.NoFrame)
        scroll.setHorizontalScrollBarPolicy(Qt.ScrollBarAlwaysOff)
        holder = QWidget(); holder.setObjectName("pageHolder")
        h = QHBoxLayout(holder); h.setContentsMargins(0, 0, 0, 0)
        w = QWidget(); w.setObjectName("page"); w.setMaximumWidth(600)
        v = QVBoxLayout(w); v.setContentsMargins(32, 26, 28, 28); v.setSpacing(4)
        v.addWidget(label(title, "pageTitle")); v.addWidget(label(sub, "muted", wrap=True)); v.addSpacing(10)
        v.addWidget(content); v.addStretch(1)
        h.addWidget(w, 1)
        scroll.setWidget(holder)
        return scroll

    def restore_state(self):
        geo = self.settings.value("geometry")
        if geo is None or not self.restoreGeometry(geo):
            self.resize(1400, 840)
        st = self.settings.value("splitter")
        if st is None or not self.split.restoreState(st):
            self.split.setSizes([600, 620])
        self.nav.setCurrentRow(min(len(PAGES) - 1, int(self.settings.value("page", 0) or 0)))
        self.seg.button(1 if self.settings.value("preview") == "login" else 0).setChecked(True)

    def save_state(self):
        self.settings.setValue("geometry", self.saveGeometry())
        self.settings.setValue("splitter", self.split.saveState())
        self.settings.setValue("page", self.nav.currentRow())
        self.settings.setValue("preview", self.preview.which)

    def refresh_state(self):
        def line(name, on, off_text):
            dot = INK["ok"] if on else INK["faint"]
            return f"<span style='color:{dot}'>●</span>&nbsp; {name}: {'on' if on else off_text}"
        self.state.setText("<br>".join([
            line("Lock screen", LOCK_ON.exists(), "off"),
            line("Login screen", login_enabled(), "installed, off" if login_installed() else "off")]))
        self.state.setToolTip("Switch them on once from a terminal: ./enable.sh (lock), ./enable.sh --login (both).")

    # ---- simple settings, built from the same list install.sh checks ----
    def form(self, sections):
        page = QWidget(); v = QVBoxLayout(page); v.setContentsMargins(0, 0, 0, 0); v.setSpacing(6)
        for heading, keys in sections:
            v.addWidget(label(heading.upper(), "section"))
            rule = QFrame(); rule.setObjectName("rule"); v.addWidget(rule)
            box = QWidget(); fl = QFormLayout(box); fl.setContentsMargins(0, 10, 0, 14)
            fl.setLabelAlignment(Qt.AlignLeft | Qt.AlignVCenter); fl.setHorizontalSpacing(24); fl.setVerticalSpacing(12)
            fl.setFieldGrowthPolicy(QFormLayout.AllNonFixedFieldsGrow)
            fl.setRowWrapPolicy(QFormLayout.DontWrapRows)
            for key in keys:
                self.add_input(fl, key)
            v.addWidget(box)
        return page

    def add_input(self, fl, key):
        _prop, kind, _default = ms.SCHEMA[key]
        name = QLabel(LABELS.get(key, "")); name.setFixedWidth(170); name.setWordWrap(True)
        if kind == "bool":
            w = QCheckBox(LABELS[key]); w.toggled.connect(self.changed); fl.addRow(w)
        elif kind == "color":
            w = ColorButton(self.values[key]); w.changed.connect(self.changed)
            row = QWidget(); h = QHBoxLayout(row); h.setContentsMargins(0, 0, 0, 0); h.addWidget(w); h.addStretch(1)
            fl.addRow(name, row)
        elif kind == "font":
            w = QWidget(); h = QHBoxLayout(w); h.setContentsMargins(0, 0, 0, 0); h.setSpacing(12)
            fc = QFontComboBox(); sysbox = QCheckBox("Plasma font")
            fc.setSizeAdjustPolicy(QComboBox.AdjustToMinimumContentsLengthWithIcon); fc.setMinimumContentsLength(10)
            sysbox.toggled.connect(lambda on, fc=fc: (fc.setEnabled(not on), self.changed()))
            fc.currentFontChanged.connect(self.changed)
            h.addWidget(fc, 1); h.addWidget(sysbox); w.sysbox, w.fc = sysbox, fc
            fl.addRow(name, w)
        elif isinstance(kind, tuple):
            w = QComboBox()
            for opt in kind:
                w.addItem(CHOICES.get(key[1], {}).get(opt, opt), opt)
            w.currentIndexChanged.connect(self.changed); fl.addRow(name, w)
        elif kind == "int":
            w = QSpinBox(); w.setRange(0, 300 if key[1] == "size" else 40); w.setSuffix(" px"); w.setFixedWidth(120)
            w.valueChanged.connect(self.changed); fl.addRow(name, w)
        elif kind == "real":
            w = QSpinBox(); w.setRange(0, 100); w.setSuffix(" %"); w.setFixedWidth(120)
            w.valueChanged.connect(self.changed); fl.addRow(name, w)
        elif kind == "path":
            w = QWidget(); h = QHBoxLayout(w); h.setContentsMargins(0, 0, 0, 0); h.setSpacing(6)
            le = QLineEdit(); le.setPlaceholderText("None"); le.setReadOnly(True)
            b = button("Choose…"); c = button("Clear", "ghost")
            b.clicked.connect(lambda _=False, le=le: self.choose_image(le))
            c.clicked.connect(lambda _=False, le=le: (le.setText(""), self.changed()))
            h.addWidget(le, 1); h.addWidget(b); h.addWidget(c); w.le = le
            fl.addRow(name, w)
        else:
            w = QLineEdit(); w.textChanged.connect(self.changed); fl.addRow(name, w)
        w.kind = kind
        self.inputs[key] = w
        self.set_input(key)
        if key in HINTS and kind == "bool":
            fl.addRow(label(HINTS[key], "hint", wrap=True))
        elif key in HINTS:
            spacer = QLabel(); spacer.setFixedWidth(170)
            fl.addRow(spacer, label(HINTS[key], "hint", wrap=True))

    def set_input(self, key):
        """Show self.values[key] in its control without counting it as a change."""
        w, val = self.inputs[key], self.values[key]
        k = w.kind
        quiet = [w] + ([w.sysbox, w.fc] if k == "font" else [])
        for q in quiet:
            q.blockSignals(True)
        if k == "bool": w.setChecked(val.lower() in ("true", "yes", "on", "1"))
        elif k == "color": w.set(val)
        elif k == "font":
            on = val.lower() == "system"
            w.sysbox.setChecked(on); w.fc.setCurrentFont(QFont(ms.system_font() if on else val)); w.fc.setEnabled(not on)
        elif isinstance(k, tuple): w.setCurrentIndex(max(0, w.findData(val)))
        elif k == "int": w.setValue(int(float(val or 0)))
        elif k == "real": w.setValue(round(float(val or 0) * 100))
        elif k == "path": w.le.setText(val)
        else: w.setText(val)
        for q in quiet:
            q.blockSignals(False)

    def choose_image(self, le):
        p, _ = QFileDialog.getOpenFileName(self, "Background image", str(Path.home() / "Pictures"), "Images (*.png *.jpg *.jpeg *.webp)")
        if p:
            le.setText(p); self.changed()

    def read_inputs(self):
        for key, w in self.inputs.items():
            k = w.kind
            if k == "bool": self.values[key] = "true" if w.isChecked() else "false"
            elif k == "color": self.values[key] = w.value
            elif k == "font": self.values[key] = "system" if w.sysbox.isChecked() else w.fc.currentFont().family()
            elif isinstance(k, tuple): self.values[key] = w.currentData()
            elif k == "int": self.values[key] = str(w.value())
            elif k == "real": self.values[key] = f"{w.value() / 100:.2f}"
            elif k == "path": self.values[key] = w.le.text()
            else: self.values[key] = w.text()

    # ---- widgets: a map of the screen to drag them onto ----
    def widgets_page(self):
        page = QWidget(); v = QVBoxLayout(page); v.setContentsMargins(0, 0, 0, 0); v.setSpacing(10)
        grid = QGridLayout(); grid.setSpacing(8); grid.setContentsMargins(12, 12, 12, 12)
        self.lists = {}

        def zone(key, r, c):
            box = QFrame(); box.setObjectName("zone"); bl = QVBoxLayout(box); bl.setContentsMargins(8, 6, 8, 6); bl.setSpacing(2)
            bl.addWidget(label(ZONE_TITLES[key].upper(), "zoneTitle"))
            lw = QListWidget(); lw.setObjectName("zoneList"); lw.setDragDropMode(QAbstractItemView.DragDrop)
            lw.setDefaultDropAction(Qt.MoveAction); lw.setFixedHeight(96)
            lw.itemClicked.connect(self.select_widget)
            lw.model().rowsInserted.connect(lambda *a: QTimer.singleShot(0, self.zones_changed))
            lw.model().rowsRemoved.connect(lambda *a: QTimer.singleShot(0, self.zones_changed))
            bl.addWidget(lw); grid.addWidget(box, r, c); self.lists[key] = lw
        zone("top_left", 0, 0); zone("top_right", 0, 2)
        zone("below", 1, 1); zone("more", 2, 1)
        zone("bottom_left", 3, 0); zone("bottom_right", 3, 2)
        centre = QLabel("Clock\nPassword"); centre.setObjectName("centre"); centre.setAlignment(Qt.AlignCenter)
        grid.addWidget(centre, 0, 1)
        screen = QFrame(); screen.setObjectName("screenMap"); screen.setLayout(grid)
        v.addWidget(screen)
        v.addWidget(label("NOT SHOWN", "section"))
        lw = QListWidget(); lw.setObjectName("pool"); lw.setDragDropMode(QAbstractItemView.DragDrop); lw.setDefaultDropAction(Qt.MoveAction)
        lw.setFlow(QListWidget.LeftToRight); lw.setWrapping(True); lw.setMaximumHeight(84)
        lw.itemClicked.connect(self.select_widget)
        v.addWidget(lw); self.lists["pool"] = lw
        btns = QHBoxLayout()
        add = button("New widget…"); add.clicked.connect(self.new_widget)
        self.del_btn = button("Delete widget", "ghost"); self.del_btn.clicked.connect(self.delete_widget); self.del_btn.setEnabled(False)
        btns.addWidget(add); btns.addWidget(self.del_btn); btns.addStretch(1); v.addLayout(btns)
        self.wform_box = QFrame(); self.wform_box.setObjectName("widgetForm"); self.wform = QFormLayout(self.wform_box)
        self.wform.setContentsMargins(14, 12, 14, 12); self.wform.setVerticalSpacing(10)
        self.wform_box.hide()
        v.addWidget(self.wform_box)
        self.fill_lists()
        return page

    def item(self, name):
        kind = kind_of(name, self.config)
        text = self.config.get(name, {}).get("title") or NICE.get(name) or name
        if name not in NICE and kind in NICE and kind != name:
            text += f"  ({NICE[kind].lower()})"
        it = QListWidgetItem(text); it.setData(Qt.UserRole, name)
        return it

    def fill_lists(self):
        self.filling = True
        for lw in self.lists.values():
            lw.clear()
        placed = set()
        for z in ms.ZONES:
            for n in self.zones.get(z, []):
                self.lists[z].addItem(self.item(n)); placed.add(n)
        for n in list(widget_files()) + list(self.config):
            if n not in placed and n != "command":
                placed.add(n); self.lists["pool"].addItem(self.item(n))
        self.filling = False

    def zones_changed(self):
        if getattr(self, "filling", False):
            return
        self.zones = {z: [self.lists[z].item(i).data(Qt.UserRole) for i in range(self.lists[z].count())] for z in ms.ZONES}
        self.changed()

    def clear_wform(self):
        while self.wform.rowCount():
            self.wform.removeRow(0)
        self.wform_box.hide()
        self.del_btn.setEnabled(False)

    def select_widget(self, it):
        name = it.data(Qt.UserRole)
        self.current = name
        self.clear_wform()
        kind = kind_of(name, self.config)
        self.del_btn.setEnabled(name in self.config and name not in widget_files())
        self.wform.addRow(label(it.text(), "appTitle"))
        cfg = self.config.setdefault(name, {})
        for key, text, hint in [("title", "Heading", "leave empty for the usual one")] + FIELDS.get(kind, []):
            le = QLineEdit(cfg.get(key, "")); le.setPlaceholderText(hint)
            le.textChanged.connect(lambda t, key=key, name=name: self.widget_field(name, key, t))
            self.wform.addRow(text, le)
        if kind == "media":
            self.wform.addRow(label("Needs playerctl: sudo pacman -S playerctl", "hint"))
        self.wform_box.show()

    def widget_field(self, name, key, text):
        c = self.config.setdefault(name, {})
        if text.strip(): c[key] = text.strip()
        else: c.pop(key, None)
        if key == "title":
            for lw in self.lists.values():
                for i in range(lw.count()):
                    if lw.item(i).data(Qt.UserRole) == name:
                        lw.item(i).setText(self.item(name).text())
        self.changed()

    def new_widget(self):
        d = QDialog(self); d.setWindowTitle("New widget"); fl = QFormLayout(d)
        fl.setContentsMargins(18, 18, 18, 18); fl.setVerticalSpacing(10)
        kind = QComboBox()
        kind.addItem("From a command (shows what it prints)", "command")
        for n in widget_files():
            if n != "command":
                kind.addItem(f"Another {NICE.get(n, n).lower()}", n)
        name = QLineEdit(); name.setPlaceholderText("a short name, e.g. money")
        title = QLineEdit(); title.setPlaceholderText("heading shown above it (optional)")
        cmd = QLineEdit(); cmd.setPlaceholderText("e.g. ~/.local/bin/finance summary --short")
        fl.addRow("Kind", kind); fl.addRow("Name", name); fl.addRow("Heading", title); fl.addRow("Command", cmd)
        kind.currentIndexChanged.connect(lambda: cmd.setEnabled(kind.currentData() == "command"))
        bb = QDialogButtonBox(QDialogButtonBox.Ok | QDialogButtonBox.Cancel); fl.addRow(bb)
        ok = bb.button(QDialogButtonBox.Ok); ok.setText("Add widget"); ok.setProperty("primary", True)
        bb.accepted.connect(d.accept); bb.rejected.connect(d.reject)
        if d.exec() != QDialog.Accepted:
            return
        n = "-".join(name.text().lower().split()) or kind.currentData()
        n = "".join(ch for ch in n if ch.isalnum() or ch in "-_")
        base, i = n, 2
        while n in self.config or n in widget_files():
            n = f"{base}-{i}"; i += 1
        c = {"type": kind.currentData()}
        if title.text().strip(): c["title"] = title.text().strip()
        if kind.currentData() == "command":
            if not cmd.text().strip():
                QMessageBox.information(self, "New widget", "A command widget needs a command."); return
            c["command"] = cmd.text().strip()
        self.config[n] = c
        self.zones.setdefault("below", []).append(n)
        self.fill_lists(); self.changed()

    def delete_widget(self):
        n = getattr(self, "current", None)
        if not n or n not in self.config:
            return
        self.config.pop(n)
        self.zones = {z: [x for x in ns if x != n] for z, ns in self.zones.items()}
        self.clear_wform()
        self.fill_lists(); self.changed()

    # ---- preview ----
    def switch_preview(self, i, refresh=True):
        self.preview.which = "login" if i == 1 else "lock"
        lock = self.preview.which == "lock"
        self.caption.setText("Your lock screen, with your real agenda and widgets. Type anything to see a wrong password."
                             if lock else "Your login screen. Logging in and the power buttons do nothing here.")
        self.test_btn.setText("Test lock screen" if lock else "Test login screen")
        self.test_btn.setToolTip("Applies the lock screen (no password needed), then opens the real one in a window. "
                                 "Type your password to close it." if lock else
                                 "Opens the real login screen in SDDM's test mode with these settings. Close its window when done.")
        if refresh:
            self.update_preview()

    def changed(self, *_):
        self.dirty = True
        self.timer.start()

    def conf_text(self):
        self.read_inputs()
        return render_conf(self.values, self.zones, self.config)

    def unsaved(self):
        """True only when the settings differ from what was loaded or last saved (not merely touched)."""
        return self.dirty and self.conf_text() != self.saved_text

    def update_preview(self):
        err = self.preview.refresh(self.conf_text())
        pending = self.unsaved()
        self.setWindowModified(pending)
        self.revert_btn.setEnabled(pending and not self.busy)
        if err:
            self.say(err, "bad")
        elif not self.busy and (pending or self.tone != "ok"):
            self.say("Changes not applied yet" if pending else "", "warn" if pending else "")

    tone = ""

    def say(self, text, tone=""):
        self.tone = tone
        col = INK.get(tone, INK["muted"])
        dot = f"<span style='color:{col}'>●</span>&nbsp; " if tone and text else ""
        fg = INK["bad"] if tone == "bad" else INK["muted"]
        self.status.setText(f"{dot}<span style='color:{fg}'>{text}</span>")
        self.status.setToolTip(text)

    # ---- revert, reset ----
    def load_into_ui(self, values, zones, config):
        self.values, self.zones, self.config = values, zones, config
        for key in self.inputs:
            self.set_input(key)
        self.clear_wform()
        self.fill_lists()
        self.changed()

    def revert(self):
        self.load_into_ui(*load())
        self.say("Back to your applied settings", "ok")

    def reset_defaults(self):
        r = QMessageBox.question(self, "Reset to defaults",
                                 "Put every setting and widget back to the defaults?\n\n"
                                 "Nothing changes on your screens until you press Apply, and Revert undoes this.",
                                 QMessageBox.Reset | QMessageBox.Cancel, QMessageBox.Cancel)
        if r != QMessageBox.Reset:
            return
        values = {k: (str(d).lower() if isinstance(d, bool) else str(d)) for k, (_p, _k, d) in ms.SCHEMA.items()}
        zones = {z: [n.strip() for n in d.split(",") if n.strip()] for z, d in ms.ZONES.items()}
        self.load_into_ui(values, zones, {})
        self.say("Defaults loaded. Apply to use them.", "warn")

    # ---- save, apply, test ----
    def save(self):
        text = self.conf_text()
        if CONF.exists() and not (CONF.parent / "greeter.conf.bak").exists():
            shutil.copy(CONF, CONF.parent / "greeter.conf.bak")   # your hand-written original, once
        CONF.write_text(text, encoding="utf-8")
        self.saved_text = text
        self.dirty = False
        self.setWindowModified(False)

    def set_busy(self, on, text=""):
        self.busy = on
        for b in (self.apply_btn, self.test_btn, self.reset_btn, self.login_box):
            b.setEnabled(not on)
        self.revert_btn.setEnabled(not on and self.unsaved())
        if on:
            self.say(text, "warn")
            if QApplication.overrideCursor() is None:
                QApplication.setOverrideCursor(Qt.BusyCursor)
        else:
            while QApplication.overrideCursor() is not None:
                QApplication.restoreOverrideCursor()

    def run_steps(self, steps, done):
        """Run install.sh steps one after another, [(args, what it's doing)]. Stops at the first failure."""
        if not steps:
            self.set_busy(False); done(); return
        (args, text), rest = steps[0], steps[1:]
        self.set_busy(True, text)
        p = QProcess(self); p.setWorkingDirectory(str(REPO)); p.setProcessChannelMode(QProcess.MergedChannels)
        env = QProcessEnvironment.systemEnvironment(); env.insert("PG_ELEVATE", "pkexec"); p.setProcessEnvironment(env)
        self.proc = p

        def finished(code, _status):
            out = bytes(p.readAll()).decode(errors="replace").strip()
            if code == 0:
                self.run_steps(rest, done); return
            self.set_busy(False); self.refresh_state()
            last = out.splitlines()[-1] if out else "It stopped without saying why."
            if code == 126:                                   # password prompt cancelled: say so, no dialog
                self.say(last, "bad"); return
            self.say("Could not apply: " + last, "bad")
            box = QMessageBox(QMessageBox.Warning, "Greeter", "Your settings are saved, but installing them failed.",
                              QMessageBox.Ok, self)
            box.setInformativeText(last); box.setDetailedText(out); box.exec()

        def error(e):
            if e == QProcess.FailedToStart:
                self.set_busy(False); self.say("Could not start bash to run install.sh.", "bad")
        p.finished.connect(finished); p.errorOccurred.connect(error)
        p.start("bash", args)

    def apply(self):
        if self.busy:
            return
        self.save()
        login = self.login_box.isChecked()
        steps = [(["./install.sh", "--lock-only"], "Applying the lock screen…")]
        if login:
            if not shutil.which("pkexec"):
                self.say("pkexec not found: run ./install.sh in a terminal to update the login screen.", "bad")
                login = False
            else:
                steps.append((["./install.sh", "--login-only"], "Enter your password to update the login screen…"))

        def done():
            self.refresh_state(); self.update_preview()
            when = QDateTime.currentDateTime().toString("HH:mm")
            what = "Lock and login screens" if login else "Lock screen"
            hint = "" if LOCK_ON.exists() else " Switch it on once with ./enable.sh."
            self.say(f"{what} applied at {when}.{hint}", "ok")
        self.run_steps(steps, done)

    def test_screen(self):
        if self.busy:
            return
        if self.preview.which == "login":
            greeter = shutil.which("sddm-greeter-qt6") or shutil.which("sddm-greeter")
            if not greeter:
                self.say("sddm-greeter-qt6 not found. Is SDDM installed?", "bad"); return
            d = Path(tempfile.mkdtemp(prefix="greeter-test-")) / "sddm"
            err = build_screen("login", self.conf_text(), d)
            if err:
                self.say(err, "bad"); return
            ok = QProcess.startDetached(greeter, ["--test-mode", "--theme", str(d)], str(REPO))[0]
            self.say("Opened the login screen in test mode. Close its window when done." if ok else
                     "Could not start sddm-greeter-qt6.", "ok" if ok else "bad")
            return
        self.save()
        self.run_steps([(["./install.sh", "--lock-only"], "Applying the lock screen…")], lambda: (
            QProcess.startDetached("bash", ["./preview.sh", "lock"], str(REPO)),
            self.refresh_state(),
            self.say("Opened the real lock screen in a window. Type your password to close it.", "ok")))

    def closeEvent(self, e):
        if self.busy:
            e.ignore(); return
        if self.unsaved():
            r = QMessageBox.question(self, "Greeter", "Save your changes before closing?\n\nSaved changes show after you Apply.",
                                     QMessageBox.Save | QMessageBox.Discard | QMessageBox.Cancel, QMessageBox.Save)
            if r == QMessageBox.Cancel:
                e.ignore(); return
            if r == QMessageBox.Save:
                self.save()
        self.save_state()
        shutil.rmtree(self.preview.dir, ignore_errors=True)
        e.accept()


# ---------- one window only ----------
def instance_key():
    return f"personal-greeter-{getpass.getuser()}"


def already_running():
    """If Greeter is already open, ask it to come forward and return True."""
    s = QLocalSocket()
    s.connectToServer(instance_key())
    if s.waitForConnected(300):
        s.write(b"raise"); s.flush(); s.waitForBytesWritten(300); s.disconnectFromServer()
        return True
    return False


def listen(win):
    QLocalServer.removeServer(instance_key())               # a stale socket left by a crash
    server = QLocalServer(win)

    def raise_window():
        conn = server.nextPendingConnection()
        if conn:
            conn.readyRead.connect(conn.readAll); conn.disconnected.connect(conn.deleteLater)
        win.setWindowState(win.windowState() & ~Qt.WindowMinimized)
        win.show(); win.raise_(); win.activateWindow()
    server.newConnection.connect(raise_window)
    server.listen(instance_key())
    return server


def setup_app(app):
    app.setStyle("Fusion")
    app.setPalette(dark_palette())
    app.setStyleSheet(stylesheet())
    app.setWindowIcon(QIcon(str(HERE / "icon.svg")))


def main():
    app = QApplication(sys.argv)
    app.setApplicationName("Greeter")
    app.setOrganizationName("devyaegis")
    app.setDesktopFileName(APP_ID)                 # Linux: matched to personal-greeter.desktop for the taskbar icon
    if already_running():
        return 0
    setup_app(app)
    w = Window()
    w.server = listen(w)
    w.show()
    return app.exec()


if __name__ == "__main__":
    sys.exit(main())
