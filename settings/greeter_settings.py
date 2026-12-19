#!/usr/bin/env python3
"""Greeter Settings: change Personal Greeter without editing files.

Edits greeter.conf for you, shows the real lock screen as you change things, and applies it.
    ./settings.sh        (or "Greeter Settings" in the app menu after ./install.sh)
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

from PySide6.QtCore import QObject, Qt, QTimer, QUrl, Signal, Slot, Property, QProcess
from PySide6.QtGui import QColor, QFont, QIcon
from PySide6.QtQuickWidgets import QQuickWidget
from PySide6.QtWidgets import (
    QAbstractItemView, QApplication, QCheckBox, QColorDialog, QComboBox, QDialog, QDialogButtonBox,
    QDoubleSpinBox, QFileDialog, QFontComboBox, QFormLayout, QFrame, QGridLayout, QHBoxLayout, QLabel,
    QLineEdit, QListWidget, QListWidgetItem, QMainWindow, QMessageBox, QPlainTextEdit, QPushButton,
    QScrollArea, QSizePolicy, QSpinBox, QSplitter, QTabWidget, QVBoxLayout, QWidget,
)

REPO = Path(__file__).resolve().parent.parent
CONF = Path(os.environ.get("PG_CONF") or REPO / "greeter.conf")   # PG_CONF: only for testing
sys.path.insert(0, str(REPO / "tools"))
import make_settings as ms  # noqa: E402  (the same rules install.sh uses)

LOCK_SRC = REPO / "lockscreen" / "contents" / "lockscreen"
BUILTIN_DIR = LOCK_SRC / "widgets"
OWN_DIR = REPO / "widgets"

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
TABS = [
    ("Look", [("Look", k) for k in ("font", "accent", "text", "layout", "radius", "background", "dim")] + [("LockScreen", "use_background")]),
    ("Clock && text", [("Clock", k) for k in ("format", "show_seconds", "size", "date_format")] + [("Text", k) for k in ("lock_greeting", "password_placeholder")]),
    ("Login screen", [("Text", "login_greeting")] + [("LoginScreen", k) for k in ("show_user_list", "show_session_picker", "show_power_buttons")]),
]
HINTS = {
    ("Text", "lock_greeting"): "{greeting} becomes Good morning / afternoon / evening, {name} your first name",
    ("Clock", "date_format"): "dddd weekday · d day · MMMM month · yyyy year",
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
    color: "#0e1626"
    property string src: ""
    Item {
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
}
"""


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
        self.host = self.dir / "Host.qml"
        self.host.write_bytes(HOST_QML)
        self.n = 0

    def refresh(self, conf_text):
        """Rebuild the lock screen from these settings and show it. Returns an error message or ''."""
        self.n += 1
        d = self.dir / f"v{self.n}"                          # a fresh folder each time, so QML reloads
        shutil.copytree(LOCK_SRC, d)
        shutil.copy(REPO / "shared" / "Clock.qml", d)
        for f in OWN_DIR.glob("*.qml"):
            shutil.copy(f, d / "widgets")
        conf = self.dir / "preview.conf"
        conf.write_text(conf_text, encoding="utf-8")
        r = subprocess.run([sys.executable, str(REPO / "tools" / "make_settings.py"), str(conf),
                            "--widgets", str(d / "widgets"), str(d)], capture_output=True, text=True)
        if r.returncode:
            return (r.stderr or r.stdout).strip().splitlines()[-1].replace(str(conf), "greeter.conf")
        if self.source().isEmpty():
            self.setSource(QUrl.fromLocalFile(str(self.host)))
        self.rootObject().setProperty("src", QUrl.fromLocalFile(str(d / "LockScreen.qml")).toString())
        old = self.dir / f"v{self.n - 2}"
        shutil.rmtree(old, ignore_errors=True)
        return ""


def full_name():
    try:
        import pwd
        g = pwd.getpwuid(os.getuid()).pw_gecos.split(",")[0]
        return g or getpass.getuser()
    except (ImportError, KeyError):
        return getpass.getuser()


# ---------- the window ----------
class ColorButton(QPushButton):
    changed = Signal()

    def __init__(self, value):
        super().__init__()
        self.setFixedWidth(140)
        self.set(value)
        self.clicked.connect(self.pick)

    def set(self, value):
        self.value = value
        c = QColor(value)
        fg = "#000" if c.lightness() > 140 else "#fff"
        self.setText(value)
        self.setStyleSheet(f"QPushButton {{ background:{value}; color:{fg}; border:1px solid rgba(0,0,0,0.2); border-radius:6px; padding:6px 10px; }}")

    def pick(self):
        c = QColorDialog.getColor(QColor(self.value), self, "Pick a colour")
        if c.isValid():
            self.set(c.name()); self.changed.emit()


class Window(QMainWindow):
    def __init__(self):
        super().__init__()
        self.setWindowTitle("Greeter Settings")
        self.values, self.zones, self.config = load()
        self.dirty = False
        self.timer = QTimer(self, singleShot=True, interval=350)
        self.timer.timeout.connect(self.update_preview)

        split = QSplitter()
        self.setCentralWidget(split)

        # left: the settings
        left = QWidget(); lv = QVBoxLayout(left); lv.setContentsMargins(16, 16, 8, 16)
        head = QLabel("Greeter Settings"); f = head.font(); f.setPointSize(f.pointSize() + 6); f.setWeight(QFont.DemiBold); head.setFont(f)
        lv.addWidget(head)
        sub = QLabel("Changes show on the right straight away. Save and apply when you're happy.")
        sub.setWordWrap(True); sub.setStyleSheet("color: palette(placeholder-text);")
        lv.addWidget(sub)
        self.tabs = QTabWidget()
        lv.addWidget(self.tabs, 1)
        self.inputs = {}
        for title, keys in TABS[:2]:
            self.tabs.addTab(self.form(keys), title)
        self.tabs.addTab(self.widgets_tab(), "Widgets")
        self.tabs.addTab(self.form(TABS[2][1], note="The login screen (SDDM) is applied from a terminal: ./install.sh and ./enable.sh --login."), TABS[2][0])
        split.addWidget(left)

        # right: the preview and the buttons
        right = QWidget(); rv = QVBoxLayout(right); rv.setContentsMargins(8, 16, 16, 16)
        cap = QLabel("Preview: your lock screen, with your real agenda and widgets. Type anything in the box to see a wrong password.")
        cap.setWordWrap(True); cap.setStyleSheet("color: palette(placeholder-text);")
        rv.addWidget(cap)
        self.preview = Preview()
        self.preview.setSizePolicy(QSizePolicy.Expanding, QSizePolicy.Expanding)
        rv.addWidget(self.preview, 1)
        self.status = QLabel(""); self.status.setWordWrap(True)
        rv.addWidget(self.status)
        row = QHBoxLayout()
        self.try_btn = QPushButton("Try the real lock screen")
        self.try_btn.setToolTip("Saves, installs, then opens the real lock screen in a window. Type your password to close it.")
        self.try_btn.clicked.connect(self.try_real)
        self.save_btn = QPushButton("Save and apply"); self.save_btn.setDefault(True)
        self.save_btn.clicked.connect(self.save_apply)
        row.addWidget(self.try_btn); row.addStretch(1); row.addWidget(self.save_btn)
        rv.addLayout(row)
        split.addWidget(right)
        split.setSizes([520, 900])
        self.resize(1440, 860)
        QTimer.singleShot(0, self.update_preview)

    # ---- simple settings, built from the same list install.sh checks ----
    def form(self, keys, note=""):
        page = QWidget(); fl = QFormLayout(page); fl.setLabelAlignment(Qt.AlignRight); fl.setVerticalSpacing(12)
        for key in keys:
            _prop, kind, _default = ms.SCHEMA[key]
            val = self.values[key]
            if kind == "bool":
                w = QCheckBox(LABELS[key]); w.setChecked(val.lower() in ("true", "yes", "on", "1"))
                w.toggled.connect(self.changed); fl.addRow("", w)
            elif kind == "color":
                w = ColorButton(val); w.changed.connect(self.changed); fl.addRow(LABELS[key], w)
            elif kind == "font":
                w = QWidget(); h = QHBoxLayout(w); h.setContentsMargins(0, 0, 0, 0)
                sysbox = QCheckBox("My Plasma font"); fc = QFontComboBox()
                sysbox.setChecked(val.lower() == "system")
                fc.setCurrentFont(QFont(ms.system_font() if val.lower() == "system" else val)); fc.setEnabled(not sysbox.isChecked())
                sysbox.toggled.connect(lambda on, fc=fc: (fc.setEnabled(not on), self.changed()))
                fc.currentFontChanged.connect(self.changed)
                h.addWidget(sysbox); h.addWidget(fc, 1); w.sysbox, w.fc = sysbox, fc
                fl.addRow(LABELS[key], w)
            elif isinstance(kind, tuple):
                w = QComboBox()
                for opt in kind:
                    w.addItem(CHOICES.get(key[1], {}).get(opt, opt), opt)
                w.setCurrentIndex(max(0, w.findData(val))); w.currentIndexChanged.connect(self.changed)
                fl.addRow(LABELS[key], w)
            elif kind == "int":
                w = QSpinBox(); w.setRange(0, 300 if key[1] == "size" else 40); w.setValue(int(float(val or 0)))
                if key[1] == "size": w.setSuffix(" px")
                w.valueChanged.connect(self.changed); fl.addRow(LABELS[key], w)
            elif kind == "real":
                w = QSpinBox(); w.setRange(0, 100); w.setSuffix(" %"); w.setValue(round(float(val or 0) * 100))
                w.valueChanged.connect(self.changed); fl.addRow(LABELS[key], w)
            elif kind == "path":
                w = QWidget(); h = QHBoxLayout(w); h.setContentsMargins(0, 0, 0, 0)
                le = QLineEdit(val); le.setPlaceholderText("None"); le.setReadOnly(True)
                b = QPushButton("Choose…"); c = QPushButton("Clear")
                b.clicked.connect(lambda _=False, le=le: self.choose_image(le))
                c.clicked.connect(lambda _=False, le=le: (le.setText(""), self.changed()))
                h.addWidget(le, 1); h.addWidget(b); h.addWidget(c); w.le = le
                fl.addRow(LABELS[key], w)
            else:
                w = QLineEdit(val); w.textChanged.connect(self.changed); fl.addRow(LABELS[key], w)
            w.kind = kind
            self.inputs[key] = w
            if key in HINTS:
                h = QLabel(HINTS[key]); h.setWordWrap(True); h.setStyleSheet("color: palette(placeholder-text); font-size: 11px;")
                fl.addRow("", h)
        if note:
            n = QLabel(note); n.setWordWrap(True); n.setStyleSheet("color: palette(placeholder-text);"); fl.addRow("", n)
        return page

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
    def widgets_tab(self):
        page = QWidget(); v = QVBoxLayout(page)
        intro = QLabel("Drag widgets onto the screen map. Drag one back to “Not shown” to take it off. "
                       "Click a widget to change its settings.")
        intro.setWordWrap(True); v.addWidget(intro)
        grid = QGridLayout(); grid.setSpacing(8)
        self.lists = {}
        def zone(key, title, r, c, rs=1, cs=1):
            box = QFrame(); box.setFrameShape(QFrame.StyledPanel); bl = QVBoxLayout(box); bl.setContentsMargins(6, 6, 6, 6)
            t = QLabel(title); t.setStyleSheet("font-weight: 600; font-size: 11px; color: palette(placeholder-text);"); bl.addWidget(t)
            lw = QListWidget(); lw.setDragDropMode(QAbstractItemView.DragDrop); lw.setDefaultDropAction(Qt.MoveAction)
            lw.setMinimumHeight(70); lw.setFrameShape(QFrame.NoFrame); lw.setStyleSheet("QListWidget { background: transparent; }")
            lw.itemClicked.connect(self.select_widget)
            lw.model().rowsInserted.connect(lambda *a: QTimer.singleShot(0, self.zones_changed))
            lw.model().rowsRemoved.connect(lambda *a: QTimer.singleShot(0, self.zones_changed))
            bl.addWidget(lw); grid.addWidget(box, r, c, rs, cs); self.lists[key] = lw
        zone("top_left", ZONE_TITLES["top_left"], 0, 0)
        zone("top_right", ZONE_TITLES["top_right"], 0, 2)
        zone("below", ZONE_TITLES["below"], 1, 1)
        zone("more", ZONE_TITLES["more"], 2, 1)
        zone("bottom_left", ZONE_TITLES["bottom_left"], 3, 0)
        zone("bottom_right", ZONE_TITLES["bottom_right"], 3, 2)
        clock = QLabel("clock\npassword"); clock.setAlignment(Qt.AlignCenter); clock.setStyleSheet("color: palette(placeholder-text); border: 1px dashed palette(mid); border-radius: 6px; padding: 6px;")
        grid.addWidget(clock, 0, 1)
        screen = QFrame(); screen.setLayout(grid); screen.setStyleSheet("QFrame#screen { border: 2px solid palette(mid); border-radius: 10px; }"); screen.setObjectName("screen")
        v.addWidget(screen)
        pool = QFrame(); pl = QVBoxLayout(pool); pl.setContentsMargins(0, 0, 0, 0)
        t = QLabel("Not shown"); t.setStyleSheet("font-weight: 600;"); pl.addWidget(t)
        lw = QListWidget(); lw.setDragDropMode(QAbstractItemView.DragDrop); lw.setDefaultDropAction(Qt.MoveAction)
        lw.setFlow(QListWidget.LeftToRight); lw.setWrapping(True); lw.setMaximumHeight(90); lw.setSpacing(4)
        lw.itemClicked.connect(self.select_widget)
        pl.addWidget(lw); self.lists["pool"] = lw
        v.addWidget(pool)
        btns = QHBoxLayout()
        add = QPushButton("New widget…"); add.clicked.connect(self.new_widget)
        self.del_btn = QPushButton("Delete widget"); self.del_btn.clicked.connect(self.delete_widget); self.del_btn.setEnabled(False)
        btns.addWidget(add); btns.addWidget(self.del_btn); btns.addStretch(1); v.addLayout(btns)
        self.wform_box = QFrame(); self.wform = QFormLayout(self.wform_box); v.addWidget(self.wform_box)
        v.addStretch(1)
        self.fill_lists()
        return page

    def item(self, name):
        kind = kind_of(name, self.config)
        label = self.config.get(name, {}).get("title") or NICE.get(name) or name
        if name not in NICE and kind in NICE and kind != name:
            label += f"  ({NICE[kind].lower()})"
        it = QListWidgetItem(label); it.setData(Qt.UserRole, name)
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

    def select_widget(self, it):
        name = it.data(Qt.UserRole)
        self.current = name
        while self.wform.rowCount():
            self.wform.removeRow(0)
        kind = kind_of(name, self.config)
        self.del_btn.setEnabled(name in self.config and name not in widget_files())
        hdr = QLabel(f"<b>{it.text()}</b>"); self.wform.addRow(hdr)
        cfg = self.config.setdefault(name, {})
        for key, label, hint in [("title", "Heading", "leave empty for the usual one")] + FIELDS.get(kind, []):
            le = QLineEdit(cfg.get(key, "")); le.setPlaceholderText(hint)
            le.textChanged.connect(lambda text, key=key, name=name: self.widget_field(name, key, text))
            self.wform.addRow(label, le)
        if kind == "media":
            self.wform.addRow(QLabel("Needs playerctl: sudo pacman -S playerctl"))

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
        while self.wform.rowCount():
            self.wform.removeRow(0)
        self.del_btn.setEnabled(False)
        self.fill_lists(); self.changed()

    # ---- preview, save, apply ----
    def changed(self, *_):
        self.dirty = True
        self.timer.start()

    def conf_text(self):
        self.read_inputs()
        return render_conf(self.values, self.zones, self.config)

    def update_preview(self):
        err = self.preview.refresh(self.conf_text())
        self.status.setText(f"<span style='color:#d33'>{err}</span>" if err else ("Not saved yet." if self.dirty else ""))

    def save(self):
        text = self.conf_text()
        if CONF.exists() and not (CONF.parent / "greeter.conf.bak").exists():
            shutil.copy(CONF, CONF.parent / "greeter.conf.bak")   # your hand-written original, once
        CONF.write_text(text, encoding="utf-8")
        self.dirty = False

    def run(self, args, then=None):
        self.save_btn.setEnabled(False); self.try_btn.setEnabled(False)
        self.status.setText("Working…")
        p = QProcess(self); p.setWorkingDirectory(str(REPO)); p.setProcessChannelMode(QProcess.MergedChannels)
        def done(code, _status):
            out = bytes(p.readAll()).decode(errors="replace").strip()
            self.save_btn.setEnabled(True); self.try_btn.setEnabled(True)
            if code:
                self.status.setText(f"<span style='color:#d33'>{out.splitlines()[-1] if out else 'Failed.'}</span>")
            elif then:
                then()
            else:
                enabled = (Path.home() / ".local/share/plasma/shells/org.kde.plasma.desktop/.personal-greeter").exists()
                self.status.setText("Saved and applied. It shows the next time the screen locks." if enabled else
                                    "Saved and installed. Switch it on with ./enable.sh in a terminal (once).")
        p.finished.connect(done)
        p.start("bash", args)
        self.proc = p

    def save_apply(self):
        self.save()
        self.run(["./install.sh", "--lock-only"])

    def try_real(self):
        self.save()
        self.run(["./install.sh", "--lock-only"], then=lambda: (
            QProcess.startDetached("bash", ["./preview.sh", "lock"], str(REPO)),
            self.status.setText("Opened the real lock screen in a window. Type your password to close it.")))

    def closeEvent(self, e):
        if self.dirty:
            r = QMessageBox.question(self, "Greeter Settings", "Save your changes before closing?",
                                     QMessageBox.Save | QMessageBox.Discard | QMessageBox.Cancel)
            if r == QMessageBox.Cancel:
                e.ignore(); return
            if r == QMessageBox.Save:
                self.save()
        shutil.rmtree(self.preview.dir, ignore_errors=True)
        e.accept()


def main():
    app = QApplication(sys.argv)
    app.setApplicationName("Greeter Settings")
    app.setWindowIcon(QIcon.fromTheme("preferences-desktop-user-password", QIcon.fromTheme("preferences-desktop")))
    w = Window(); w.show()
    sys.exit(app.exec())


if __name__ == "__main__":
    main()
