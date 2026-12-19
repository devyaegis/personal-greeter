import QtQuick

// A column of widgets, by name, in one place on the screen, on a soft dark scrim
// so the text stays readable whatever the wallpaper is.
Item {
    id: zone
    property var names: []
    property var config: ({})
    property color textColor: "white"
    property color accent: "#39d353"
    property string fontFamily: "Noto Sans"
    property int align: Qt.AlignHCenter
    property real scrimOpacity: 0.5
    implicitHeight: col.height
    height: col.height

    Rectangle {   // scrim, a little larger than the widgets
        anchors.fill: col
        anchors.margins: -18
        radius: 18
        visible: col.height > 0 && zone.scrimOpacity > 0
        color: Qt.rgba(0, 0, 0, zone.scrimOpacity)
        border.width: 1
        border.color: Qt.rgba(1, 1, 1, 0.08)
    }

    Column {
        id: col
        width: zone.width
        spacing: 22
        Repeater {
            model: zone.names
            Loader {
                required property string modelData
                readonly property var cfg: zone.config[modelData] || ({})
                width: col.width
                visible: status === Loader.Ready && item && item.shown
                Component.onCompleted: setSource(Qt.resolvedUrl("widgets/" + (cfg.type || modelData) + ".qml"), {
                    cfg: cfg, textColor: zone.textColor, accent: zone.accent, fontFamily: zone.fontFamily, align: zone.align
                })
            }
        }
    }
}
