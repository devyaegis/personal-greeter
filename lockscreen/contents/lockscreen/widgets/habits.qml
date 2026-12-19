import QtQuick
import ".."

// Today's habits from the habit tracker; done ones are filled in.
Base {
    id: w
    property var habits: []
    shown: habits.length > 0
    Exec {
        id: ex
        onDone: function (out, code) {
            if (code !== 0) return
            try { w.habits = JSON.parse(out).habits.map(h => ({ name: h.name, done: h.today > 0 })) } catch (e) {}
        }
    }
    Timer { interval: 60000; running: true; repeat: true; triggeredOnStart: true; onTriggered: ex.run('"$HOME/.local/bin/habit" json --weeks 1') }
    Title { text: w.cfg.title || "Habits"; color: w.textColor; font.family: w.fontFamily; align: w.align }
    Item {
        width: parent.width; height: row.height
        Row {
            id: row
            spacing: 16
            x: w.align === Qt.AlignHCenter ? (parent.width - width) / 2 : (w.align === Qt.AlignRight ? parent.width - width : 0)
            Repeater {
                model: w.habits
                Row {
                    required property var modelData
                    spacing: 7
                    Rectangle {
                        anchors.verticalCenter: parent.verticalCenter
                        width: 12; height: 12; radius: 3
                        color: modelData.done ? w.accent : "transparent"
                        border.width: modelData.done ? 0 : 1.5
                        border.color: w.textColor
                        opacity: modelData.done ? 1 : 0.55
                    }
                    Text { text: modelData.name; color: w.textColor; opacity: modelData.done ? 1 : 0.7; font.family: w.fontFamily; font.pixelSize: 15 }
                }
            }
        }
    }
}
