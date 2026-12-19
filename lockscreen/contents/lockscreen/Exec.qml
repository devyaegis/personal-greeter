import QtQuick
import org.kde.plasma.plasma5support as P5Support

// Runs a shell command and hands back its output. Widgets use this for their data.
// The lock screen blocks network requests from QML itself, but commands it runs can still
// reach the network and read your files.
Item {
    id: exec
    signal done(string out, int code)
    property int seq: 0
    width: 0; height: 0

    function run(cmd) {
        seq += 1
        ds.connectSource(cmd + " #pg-" + seq)   // the comment keeps each run a new source
    }

    P5Support.DataSource {
        id: ds
        engine: "executable"
        connectedSources: []
        onNewData: function (source, data) {
            disconnectSource(source)
            exec.done((data["stdout"] || "").trim(), data["exit code"])
        }
    }
}
