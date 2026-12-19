import QtQuick

// Common properties every widget gets. A widget hides itself (visible: false) when it has nothing to show.
Column {
    property var cfg: ({})
    property color textColor: "white"
    property color accent: "#39d353"
    property string fontFamily: "Noto Sans"
    property int align: Qt.AlignHCenter
    property bool shown: true      // false hides the widget (set it when there is nothing to show)
    visible: shown
    width: parent ? parent.width : 400
    spacing: 8
}
