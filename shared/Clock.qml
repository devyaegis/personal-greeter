import QtQuick

// Big clock + date, shared by the login and lock screens.
Column {
    id: clock

    property color color: "white"
    property string fontFamily: "Noto Sans"
    property int size: 96
    property bool use24h: true
    property bool showSeconds: false
    property string dateFormat: "dddd, d MMMM"
    property int alignment: Text.AlignHCenter
    property date now: new Date()

    width: Math.max(timeLabel.implicitWidth, dateLabel.implicitWidth)
    spacing: 0

    Timer {
        interval: 1000
        running: true
        repeat: true
        triggeredOnStart: true
        onTriggered: clock.now = new Date()
    }

    Text {
        id: timeLabel
        width: clock.width
        horizontalAlignment: clock.alignment
        text: Qt.formatTime(clock.now, clock.use24h
                            ? (clock.showSeconds ? "HH:mm:ss" : "HH:mm")
                            : (clock.showSeconds ? "h:mm:ss AP" : "h:mm AP"))
        color: clock.color
        font.family: clock.fontFamily
        font.pixelSize: clock.size
        font.weight: Font.Light
        renderType: Text.QtRendering
    }

    Text {
        id: dateLabel
        width: clock.width
        horizontalAlignment: clock.alignment
        text: Qt.formatDate(clock.now, clock.dateFormat)
        color: clock.color
        opacity: 0.85
        font.family: clock.fontFamily
        font.pixelSize: Math.max(14, Math.round(clock.size * 0.22))
    }
}
