import QtQuick
import ".."

// What's playing (any MPRIS player: Spotify, browsers, mpv…) with previous / play-pause / next.
// Needs playerctl (sudo pacman -S playerctl); hides itself when nothing is playing or it's missing.
Base {
    id: w
    property string status: ""
    property string title: ""
    property string artist: ""
    shown: title.length > 0
    Exec {
        id: ex
        onDone: function (out, code) {
            if (code !== 0 || !out) { w.title = ""; return }
            const p = out.split("|"); w.status = p[0]; w.artist = p[1] || ""; w.title = p[2] || ""
        }
    }
    Exec { id: ctl; onDone: ex.run(w.query) }
    readonly property string query: "playerctl metadata --format '{{status}}|{{artist}}|{{title}}' 2>/dev/null"
    Timer { interval: 3000; running: true; repeat: true; triggeredOnStart: true; onTriggered: ex.run(w.query) }
    Title { text: w.cfg.title || (w.status === "Playing" ? "Now playing" : "Paused"); color: w.textColor; font.family: w.fontFamily; align: w.align }
    Text {
        width: parent.width
        horizontalAlignment: w.align === Qt.AlignHCenter ? Text.AlignHCenter : (w.align === Qt.AlignRight ? Text.AlignRight : Text.AlignLeft)
        text: w.title + (w.artist ? "  ·  " + w.artist : "")
        elide: Text.ElideRight
        color: w.textColor
        font.family: w.fontFamily
        font.pixelSize: 16
    }
    Item {
        width: parent.width; height: btns.height
        Row {
            id: btns
            spacing: 22
            x: w.align === Qt.AlignHCenter ? (parent.width - width) / 2 : (w.align === Qt.AlignRight ? parent.width - width : 0)
            Repeater {
                model: ["previous", "play-pause", "next"]
                Canvas {
                    id: icon
                    required property string modelData
                    readonly property bool hot: hit.containsMouse
                    readonly property string shape: modelData === "play-pause" ? (w.status === "Playing" ? "pause" : "play") : modelData
                    width: 18; height: 18
                    onHotChanged: requestPaint()
                    onShapeChanged: requestPaint()
                    onPaint: {
                        const c = getContext("2d"); c.reset(); c.fillStyle = hot ? w.accent : w.textColor
                        const tri = (x0, dir) => { c.beginPath(); c.moveTo(x0, 3); c.lineTo(x0 + 7 * dir, 9); c.lineTo(x0, 15); c.closePath(); c.fill() }
                        if (shape === "play") tri(5, 1.4)
                        else if (shape === "pause") { c.fillRect(4, 3, 3.5, 12); c.fillRect(10.5, 3, 3.5, 12) }
                        else if (shape === "next") { tri(3, 1); tri(9, 1); c.fillRect(15, 3, 2, 12) }
                        else { tri(15, -1); tri(9, -1); c.fillRect(1, 3, 2, 12) }
                    }
                    MouseArea { id: hit; anchors.fill: parent; anchors.margins: -8; hoverEnabled: true; onClicked: ctl.run("playerctl " + modelData) }
                }
            }
        }
    }
}
