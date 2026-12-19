import QtQuick

// Example of your own widget in QML: days until a date.
//   [Widgets] top_left = countdown
//   [Widget countdown]
//   title = Japan trip
//   date = 2027-04-02
// Every widget gets cfg (its [Widget …] settings), textColor, accent, fontFamily and align,
// and hides itself (shown: false) when it has nothing to show. Run commands with Exec { } (see command.qml).
Base {
    id: w
    readonly property int days: cfg.date ? Math.ceil((new Date(cfg.date + "T00:00:00") - new Date()) / 86400000) : -1
    shown: days >= 0
    Title { text: w.cfg.title || "Countdown"; color: w.textColor; font.family: w.fontFamily; align: w.align }
    Text {
        width: parent.width
        horizontalAlignment: w.align === Qt.AlignHCenter ? Text.AlignHCenter : (w.align === Qt.AlignRight ? Text.AlignRight : Text.AlignLeft)
        text: w.days === 0 ? "Today" : w.days + (w.days === 1 ? " day" : " days")
        color: w.accent
        font.family: w.fontFamily
        font.pixelSize: 28
        font.weight: Font.Light
    }
}
