import QtQuick

// A quiet pill button shared by the login and lock screens.
// Tab reaches it, Enter/Return/Space press it, and keyboard focus draws a ring in the accent colour.
// `armed` is the "press again to confirm" state used by Restart and Shut down.
Rectangle {
    id: button

    property string text: ""
    property string accessibleName: text
    property color textColor: "white"
    property color accent: "#39d353"
    property string fontFamily: "Noto Sans"
    property int fontSize: 14
    property bool filled: false      // primary action: solid accent
    property bool armed: false       // waiting for a confirming second press
    signal activated()

    implicitWidth: Math.max(implicitHeight, label.implicitWidth + 28)
    implicitHeight: 34
    radius: height / 2
    color: filled ? accent
         : armed ? Qt.rgba(0.95, 0.33, 0.29, 0.30)
         : (mouse.containsMouse || activeFocus) ? Qt.rgba(1, 1, 1, 0.14)
         : "transparent"
    activeFocusOnTab: true

    Accessible.role: Accessible.Button
    Accessible.name: accessibleName
    Accessible.onPressAction: activated()
    Keys.onReturnPressed: activated()
    Keys.onEnterPressed: activated()
    Keys.onSpacePressed: activated()

    Text {
        id: label
        anchors.centerIn: parent
        text: button.text
        color: button.filled ? "#0b0c0e" : button.textColor
        opacity: button.filled || button.armed || mouse.containsMouse || button.activeFocus ? 1 : 0.8
        font.family: button.fontFamily
        font.pixelSize: button.fontSize
        font.weight: button.armed || button.filled ? Font.DemiBold : Font.Normal
    }

    Rectangle {   // keyboard focus ring
        anchors.fill: parent
        anchors.margins: -3
        radius: button.radius + 3
        color: "transparent"
        border.width: 2
        border.color: button.filled ? button.textColor : button.accent
        visible: button.activeFocus
    }

    MouseArea {
        id: mouse
        anchors.fill: parent
        hoverEnabled: true
        cursorShape: Qt.PointingHandCursor
        onClicked: button.activated()
    }
}
