import QtQuick

// Two lined-up columns: a short label (a time, a mark) and the text.
Item {
    id: rows
    property var model: []          // [{a: "10:00", b: "Team stand-up"}]
    property color textColor: "white"
    property color accent: "#39d353"
    property string fontFamily: "Noto Sans"
    property int align: Qt.AlignHCenter
    property int maxTextWidth: 320
    // Grid fills row by row, so lay the pairs out flat: label, text, label, text…
    readonly property var cells: {
        const out = []
        for (const r of model) { out.push({ t: r.a, label: true }); out.push({ t: r.b, label: false }) }
        return out
    }
    width: parent ? parent.width : 400
    height: grid.height
    Grid {
        id: grid
        columns: 2
        columnSpacing: 14
        rowSpacing: 6
        x: rows.align === Qt.AlignHCenter ? (rows.width - width) / 2 : (rows.align === Qt.AlignRight ? rows.width - width : 0)
        Repeater {
            model: rows.cells
            Text {
                required property var modelData
                text: modelData.t
                color: rows.textColor
                opacity: modelData.label ? 0.75 : 1
                horizontalAlignment: modelData.label ? Text.AlignRight : Text.AlignLeft
                width: modelData.label ? implicitWidth : Math.min(implicitWidth, rows.maxTextWidth)
                elide: Text.ElideRight
                font.family: rows.fontFamily
                font.pixelSize: 15
                font.weight: modelData.label ? Font.DemiBold : Font.Normal
                font.features: { "tnum": 1 }
            }
        }
    }
}
