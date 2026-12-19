import QtQuick

// To-dos due today, and how many are overdue, from the Jarvis planner.
Base {
    id: w
    property var rows: []
    property int overdue: 0
    shown: rows.length > 0 || overdue > 0
    Planner {
        id: pl
        onLoaded: { w.rows = (pl.today.todos_due || []).map(t => ({ a: "○", b: t.text })).slice(0, w.cfg.max ? +w.cfg.max : 6); w.overdue = pl.overdue }
    }
    Title { text: w.cfg.title || "To-do"; color: w.textColor; font.family: w.fontFamily; align: w.align }
    Rows { model: w.rows; textColor: w.textColor; accent: w.accent; fontFamily: w.fontFamily; align: w.align }
    Text {
        width: parent.width
        visible: w.overdue > 0
        horizontalAlignment: w.align === Qt.AlignHCenter ? Text.AlignHCenter : (w.align === Qt.AlignRight ? Text.AlignRight : Text.AlignLeft)
        text: w.overdue + " overdue"
        color: "#ffb4b4"
        font.family: w.fontFamily
        font.pixelSize: 14
    }
}
