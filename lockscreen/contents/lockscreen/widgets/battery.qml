import QtQuick
import ".."

// Battery level, on laptops. Hides itself on a desktop.
Base {
    id: w
    property string level: ""
    property string charge: ""
    shown: level.length > 0
    Exec { id: ex; onDone: function (out, code) { const p = out.split("\n"); w.level = p[0] || ""; w.charge = p[1] || "" } }
    Timer {
        interval: 60000; running: true; repeat: true; triggeredOnStart: true
        onTriggered: ex.run("for b in /sys/class/power_supply/BAT*; do cat $b/capacity $b/status; break; done 2>/dev/null")
    }
    Text {
        width: parent.width
        horizontalAlignment: w.align === Qt.AlignHCenter ? Text.AlignHCenter : (w.align === Qt.AlignRight ? Text.AlignRight : Text.AlignLeft)
        text: "Battery " + w.level + "%" + (w.charge === "Charging" ? ", charging" : "")
        color: +w.level <= 15 && w.charge !== "Charging" ? "#ffb4b4" : w.textColor
        opacity: 0.85
        font.family: w.fontFamily
        font.pixelSize: 15
    }
}
