import QtQuick

Text {
    property int align: Qt.AlignHCenter
    width: parent.width
    horizontalAlignment: align === Qt.AlignHCenter ? Text.AlignHCenter : (align === Qt.AlignRight ? Text.AlignRight : Text.AlignLeft)
    opacity: 0.72
    font.pixelSize: 12
    font.capitalization: Font.AllUppercase
    font.letterSpacing: 1.6
    font.weight: Font.DemiBold
}
