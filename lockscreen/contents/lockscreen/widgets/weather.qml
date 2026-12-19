import QtQuick
import ".."

// Current weather from wttr.in for [Widget weather] location = …, refreshed every 30 minutes.
Base {
    id: w
    property string line: ""
    shown: line.length > 0 && (cfg.location || "").length > 0
    Exec { id: ex; onDone: function (out, code) { if (code === 0 && out && out.indexOf("Unknown") < 0) w.line = out.split("\n")[0] } }
    Timer {
        interval: 30 * 60000; running: (w.cfg.location || "").length > 0; repeat: true; triggeredOnStart: true
        onTriggered: ex.run("curl -fsS --max-time 8 'https://wttr.in/" + encodeURIComponent(w.cfg.location) + "?format=%c%t++%C&m'")
    }
    Title { text: w.cfg.title || w.cfg.location; color: w.textColor; font.family: w.fontFamily; align: w.align }
    Text {
        width: parent.width
        horizontalAlignment: w.align === Qt.AlignHCenter ? Text.AlignHCenter : (w.align === Qt.AlignRight ? Text.AlignRight : Text.AlignLeft)
        text: w.line.replace(/\s+/g, " ")
        color: w.textColor
        font.family: w.fontFamily
        font.pixelSize: 17
    }
}
