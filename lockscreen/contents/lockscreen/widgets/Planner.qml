import QtQuick
import ".."

// Today's planner data from Jarvis (planner agenda --json), refreshed every minute.
Item {
    id: p
    property var today: null
    property int overdue: 0
    signal loaded()
    width: 0; height: 0
    Exec {
        id: ex
        onDone: function (out, code) {
            if (code !== 0) return
            try { const j = JSON.parse(out); p.today = j.days[0]; p.overdue = (j.overdue_todos || []).length; p.loaded() } catch (e) {}
        }
    }
    Timer { interval: 60000; running: true; repeat: true; triggeredOnStart: true; onTriggered: ex.run('"$HOME/.local/bin/planner" agenda --json') }
}
