import QtQuick
import QtQuick.Window

// Personal Greeter lock screen for KDE Plasma 6 (kscreenlocker).
// Plasma 6 loads this from the desktop shell package (see tools/link-shell.sh) and hands it
// the lock-screen wallpaper as the context property "wallpaper", which we place underneath.
Item {
    id: root

    // --- properties and signals kscreenlocker looks for ---
    property bool debug: false
    property bool locked: false
    property string notification
    property bool viewVisible: false
    property bool suspendToRamSupported: false
    property bool suspendToDiskSupported: false
    signal clearPassword()
    signal notificationRepeated()
    signal suspendToDisk()
    signal suspendToRam()

    implicitWidth: 800
    implicitHeight: 600

    Settings { id: settings }

    property string message: ""
    property bool busy: false
    property bool noPassword: false
    readonly property string userName: typeof kscreenlocker_userName !== "undefined" ? kscreenlocker_userName : ""
    readonly property string firstName: userName.split(" ")[0]
    readonly property bool centered: settings.layout === "center"
    property bool showMore: false
    readonly property int zoneWidth: 460
    readonly property int cornerWidth: 380
    readonly property int edge: 44

    function fillTemplate(tpl) {
        const h = new Date().getHours()
        const g = h < 12 ? "Good morning" : (h < 18 ? "Good afternoon" : "Good evening")
        return tpl.replace("{greeting}", g).replace("{name}", firstName).replace(/,\s*$/, "")
    }

    function startAuth() {
        if (typeof authenticator.startAuthenticating === "function")
            authenticator.startAuthenticating()
    }

    function submit() {
        if (noPassword) {
            Qt.quit()
            return
        }
        if (busy)
            return
        busy = true
        message = ""
        if (typeof authenticator.respond === "function")
            authenticator.respond(field.text)       // Plasma 6
        else
            authenticator.tryUnlock(field.text)     // Plasma 5.27
    }

    onClearPassword: {
        field.text = ""
        field.forceActiveFocus()
    }
    onNotificationChanged: if (notification) message = notification

    Connections {
        target: authenticator
        function onFailed(kind) {
            if (kind !== undefined && kind !== 0)   // fingerprint/smartcard attempts: ignore
                return
            root.busy = false
            root.message = "Wrong password, try again"
            field.text = ""
            shake.restart()
            retryTimer.restart()
        }
        function onSucceeded() {
            if (authenticator.hadPrompt === false) {   // account without a password
                root.noPassword = true
                root.busy = false
            } else {
                Qt.quit()
            }
        }
        function onInfoMessageChanged() { if (authenticator.infoMessage) root.message = authenticator.infoMessage }
        function onErrorMessageChanged() { if (authenticator.errorMessage) root.message = authenticator.errorMessage }
        function onPromptForSecretChanged() {
            root.busy = false
            field.forceActiveFocus()
        }
    }

    Timer {
        id: retryTimer
        interval: 800
        onTriggered: {
            root.busy = false
            root.startAuth()
            field.forceActiveFocus()
        }
    }

    Component.onCompleted: {
        // Plasma 6: show the lock-screen wallpaper (Plasma 5 drew it for us)
        if (typeof wallpaper !== "undefined" && wallpaper) {
            wallpaper.parent = wallpaperHolder
            wallpaper.anchors.fill = wallpaperHolder
        }
        startAuth()
        field.forceActiveFocus()
        if (Window.window)
            Window.window.requestActivate()
    }

    // --- background ---
    Item {
        id: wallpaperHolder
        anchors.fill: parent
        visible: !(settings.lockUseBackground && settings.background !== "")
    }
    Image {
        anchors.fill: parent
        visible: settings.lockUseBackground && settings.background !== ""
        source: visible ? Qt.resolvedUrl(settings.background) : ""
        fillMode: Image.PreserveAspectCrop
        asynchronous: true
    }
    Rectangle {
        anchors.fill: parent
        color: "black"
        opacity: settings.dim
    }

    // typing anywhere goes to the password box
    MouseArea {
        anchors.fill: parent
        onClicked: field.forceActiveFocus()
    }

    // --- main panel ---
    Column {
        id: panel
        spacing: 22
        x: root.centered ? (root.width - width) / 2 : root.width * 0.08
        y: settings.layout === "bottom-left" ? root.height - height - root.height * 0.08 : (root.height - height) / 2
        transform: Translate { id: shakeOffset }

        Clock {
            anchors.horizontalCenter: root.centered ? parent.horizontalCenter : undefined
            alignment: root.centered ? Text.AlignHCenter : Text.AlignLeft
            color: settings.textColor
            fontFamily: settings.fontFamily
            size: settings.clockSize
            use24h: settings.clockFormat === "24h"
            showSeconds: settings.showSeconds
            dateFormat: settings.dateFormat
        }

        Text {
            anchors.horizontalCenter: root.centered ? parent.horizontalCenter : undefined
            text: root.fillTemplate(settings.lockGreeting)
            visible: text.length > 0
            color: settings.textColor
            font.family: settings.fontFamily
            font.pixelSize: 20
        }

        // password box
        Rectangle {
            id: box
            anchors.horizontalCenter: root.centered ? parent.horizontalCenter : undefined
            visible: !root.noPassword
            width: 320
            height: 46
            radius: settings.radius
            color: Qt.rgba(1, 1, 1, 0.12)
            border.width: 1
            border.color: field.activeFocus ? settings.accent : Qt.rgba(1, 1, 1, 0.25)

            TextInput {
                id: field
                anchors.fill: parent
                anchors.leftMargin: 16
                anchors.rightMargin: 48
                verticalAlignment: TextInput.AlignVCenter
                echoMode: TextInput.Password
                passwordCharacter: "•"
                color: settings.textColor
                selectionColor: settings.accent
                font.family: settings.fontFamily
                font.pixelSize: 16
                clip: true
                focus: true
                readOnly: root.busy
                onAccepted: root.submit()
                Keys.onEscapePressed: text = ""
            }
            Text {
                anchors.fill: field
                verticalAlignment: Text.AlignVCenter
                visible: field.text.length === 0
                text: root.busy ? "Unlocking…" : settings.passwordPlaceholder
                color: settings.textColor
                opacity: 0.5
                font: field.font
            }
            Rectangle {
                anchors.right: parent.right
                anchors.verticalCenter: parent.verticalCenter
                anchors.rightMargin: 6
                width: 36
                height: 34
                radius: Math.max(0, settings.radius - 4)
                color: goArea.containsMouse ? settings.accent : Qt.rgba(1, 1, 1, 0.12)
                Text {
                    anchors.centerIn: parent
                    text: "→"
                    color: settings.textColor
                    font.pixelSize: 18
                }
                MouseArea {
                    id: goArea
                    anchors.fill: parent
                    hoverEnabled: true
                    onClicked: root.submit()
                }
            }
        }

        // unlock button for accounts without a password
        Rectangle {
            anchors.horizontalCenter: root.centered ? parent.horizontalCenter : undefined
            visible: root.noPassword
            width: 200
            height: 46
            radius: settings.radius
            color: settings.accent
            Text {
                anchors.centerIn: parent
                text: "Unlock"
                color: "black"
                font.family: settings.fontFamily
                font.pixelSize: 16
            }
            MouseArea {
                anchors.fill: parent
                onClicked: Qt.quit()
            }
            Keys.onReturnPressed: Qt.quit()
        }

        Text {
            anchors.horizontalCenter: root.centered ? parent.horizontalCenter : undefined
            text: root.message
            visible: text.length > 0
            color: "#ffb4b4"
            font.family: settings.fontFamily
            font.pixelSize: 14
        }

        // widgets under the password box ([Widgets] below in greeter.conf)
        WidgetZone {
            width: root.zoneWidth
            anchors.horizontalCenter: root.centered ? parent.horizontalCenter : undefined
            names: settings.zones.below || []
            config: settings.widgetConfig
            textColor: settings.textColor; accent: settings.accent; fontFamily: settings.fontFamily
            align: root.centered ? Qt.AlignHCenter : Qt.AlignLeft
        }

        // [Widgets] more: kept out of sight until you click "More"
        Text {
            id: moreToggle
            anchors.horizontalCenter: root.centered ? parent.horizontalCenter : undefined
            visible: (settings.zones.more || []).length > 0
            text: root.showMore ? "Less  \u25B4" : "More  \u25BE"
            color: settings.textColor
            opacity: moreArea.containsMouse ? 1 : 0.6
            font.family: settings.fontFamily
            font.pixelSize: 14
            font.letterSpacing: 0.5
            MouseArea { id: moreArea; anchors.fill: parent; anchors.margins: -10; hoverEnabled: true; onClicked: { root.showMore = !root.showMore; field.forceActiveFocus() } }
        }
        WidgetZone {
            width: root.zoneWidth
            anchors.horizontalCenter: root.centered ? parent.horizontalCenter : undefined
            visible: root.showMore
            names: settings.zones.more || []
            config: settings.widgetConfig
            textColor: settings.textColor; accent: settings.accent; fontFamily: settings.fontFamily
            align: root.centered ? Qt.AlignHCenter : Qt.AlignLeft
        }
    }

    // corner widgets ([Widgets] top_left, top_right, bottom_left, bottom_right)
    WidgetZone {
        x: root.edge; y: root.edge; width: root.cornerWidth
        names: settings.zones.top_left || []; config: settings.widgetConfig
        textColor: settings.textColor; accent: settings.accent; fontFamily: settings.fontFamily; align: Qt.AlignLeft
    }
    WidgetZone {
        x: root.width - width - root.edge; y: root.edge; width: root.cornerWidth
        names: settings.zones.top_right || []; config: settings.widgetConfig
        textColor: settings.textColor; accent: settings.accent; fontFamily: settings.fontFamily; align: Qt.AlignRight
    }
    WidgetZone {
        x: root.edge; y: root.height - height - root.edge; width: root.cornerWidth
        names: settings.zones.bottom_left || []; config: settings.widgetConfig
        textColor: settings.textColor; accent: settings.accent; fontFamily: settings.fontFamily; align: Qt.AlignLeft
    }
    WidgetZone {
        x: root.width - width - root.edge; y: root.height - height - root.edge - 44   // above the Sleep button
        width: root.cornerWidth
        names: settings.zones.bottom_right || []; config: settings.widgetConfig
        textColor: settings.textColor; accent: settings.accent; fontFamily: settings.fontFamily; align: Qt.AlignRight
    }

    SequentialAnimation {
        id: shake
        loops: 1
        NumberAnimation { target: shakeOffset; property: "x"; to: -12; duration: 50 }
        NumberAnimation { target: shakeOffset; property: "x"; to: 12; duration: 80 }
        NumberAnimation { target: shakeOffset; property: "x"; to: -8; duration: 70 }
        NumberAnimation { target: shakeOffset; property: "x"; to: 0; duration: 60 }
    }

    // sleep button
    Text {
        anchors.right: parent.right
        anchors.bottom: parent.bottom
        anchors.margins: 28
        visible: root.suspendToRamSupported
        text: "Sleep"
        color: settings.textColor
        opacity: sleepArea.containsMouse ? 1 : 0.7
        font.family: settings.fontFamily
        font.pixelSize: 15
        MouseArea {
            id: sleepArea
            anchors.fill: parent
            anchors.margins: -8
            hoverEnabled: true
            onClicked: root.suspendToRam()
        }
    }
}
