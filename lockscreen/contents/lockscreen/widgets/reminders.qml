import QtQuick

// Today's reminders from the Jarvis planner.
Base {
    id: w
    property var rows: []
    shown: rows.length > 0
    Planner {
        id: pl
        onLoaded: w.rows = (pl.today.reminders || []).map(r => ({ a: r.time, b: r.text })).slice(0, w.cfg.max ? +w.cfg.max : 6) }
    Title { text: w.cfg.title || "Reminders"; color: w.textColor; font.family: w.fontFamily; align: w.align }
    Rows { model: w.rows; textColor: w.textColor; accent: w.accent; fontFamily: w.fontFamily; align: w.align }
}
