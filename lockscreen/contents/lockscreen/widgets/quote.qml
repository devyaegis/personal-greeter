import QtQuick

// A line of your own: [Widget quote] text = …
Base {
    id: w
    shown: (cfg.text || "").length > 0
    Text {
        width: Math.min(parent.width, 520)
        x: w.align === Qt.AlignHCenter ? (parent.width - width) / 2 : (w.align === Qt.AlignRight ? parent.width - width : 0)
        horizontalAlignment: w.align === Qt.AlignHCenter ? Text.AlignHCenter : (w.align === Qt.AlignRight ? Text.AlignRight : Text.AlignLeft)
        wrapMode: Text.WordWrap
        text: w.cfg.text || ""
        color: w.textColor
        opacity: 0.85
        font.family: w.fontFamily
        font.pixelSize: 17
        font.italic: true
    }
}
