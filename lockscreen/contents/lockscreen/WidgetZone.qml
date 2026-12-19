import QtQuick

// A column of widgets, by name, in one place on the screen.
Column {
    id: zone
    property var names: []
    property var config: ({})
    property color textColor: "white"
    property color accent: "#39d353"
    property string fontFamily: "Noto Sans"
    property int align: Qt.AlignHCenter
    spacing: 22
    Repeater {
        model: zone.names
        Loader {
            required property string modelData
            readonly property var cfg: zone.config[modelData] || ({})
            width: zone.width
            visible: status === Loader.Ready && item && item.shown
            Component.onCompleted: setSource(Qt.resolvedUrl("widgets/" + (cfg.type || modelData) + ".qml"), {
                cfg: cfg, textColor: zone.textColor, accent: zone.accent, fontFamily: zone.fontFamily, align: zone.align
            })
        }
    }
}
