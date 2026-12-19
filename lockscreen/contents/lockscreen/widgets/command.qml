import QtQuick
import ".."

// Your own widget from any command: [Widget name] command = …, every = 60, lines = 6, title = …
// Shows the command's output, one line per row. Hidden if the command fails or prints nothing.
Base {
    id: w
    property var lines: []
    shown: lines.length > 0
    Exec { id: ex; onDone: function (out, code) { w.lines = code === 0 && out ? out.split("\n").slice(0, w.cfg.lines ? +w.cfg.lines : 6) : [] } }
    Timer {
        interval: Math.max(5, w.cfg.every ? +w.cfg.every : 60) * 1000
        running: (w.cfg.command || "").length > 0; repeat: true; triggeredOnStart: true
        onTriggered: ex.run(w.cfg.command)
    }
    Title { visible: (w.cfg.title || "").length > 0; text: w.cfg.title || ""; color: w.textColor; font.family: w.fontFamily; align: w.align }
    Repeater {
        model: w.lines
        Text {
            required property string modelData
            width: parent.width
            horizontalAlignment: w.align === Qt.AlignHCenter ? Text.AlignHCenter : (w.align === Qt.AlignRight ? Text.AlignRight : Text.AlignLeft)
            text: modelData
            elide: Text.ElideRight
            color: w.textColor
            font.family: w.fontFamily
            font.pixelSize: 15
            font.features: { "tnum": 1 }
        }
    }
}
