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
    readonly property int zoneWidth: 400
    readonly property int cornerWidth: 320
    readonly property int edge: 44
    // Widgets sit on a dark scrim so their text stays >= 4.5:1 even on a white wallpaper:
    // the scrim tops up the global dim until white would be darkened to at most 30% grey.
    readonly property real scrimOpacity: Math.max(0.3, 1 - 0.3 / Math.max(0.3, 1 - settings.dim))

    function fillTemplate(tpl) {
        const h = new Date().getHours()
        const g = h < 12 ? "Good morning" : (h < 18 ? "Good afternoon" : "Good evening")
        return tpl.replace("{greeting}", g).replace("{name}", firstName).replace(/,\s*$/, "")
    }

    // Plasma 6 only accepts a password while PAM is asking for one (promptForSecret). PAM may not be
    // asking yet, or may have stopped (after sleep, a screen change, another screen restarting it),
    // so a password typed then is held and sent the moment PAM asks, and auth is (re)started.
    property bool awaitingSecret: false
    property string pending: ""

    function startAuth() {
        if (typeof authenticator.startAuthenticating === "function")
            authenticator.startAuthenticating()
    }

    function submit() {
        if (noPassword) {
            Qt.quit()
            return
        }
        if (busy || field.text.length === 0)
            return
        busy = true
        message = ""
        watchdog.restart()
        if (typeof authenticator.respond !== "function") {
            authenticator.tryUnlock(field.text)     // Plasma 5.27
            return
        }
        if (awaitingSecret) {
            awaitingSecret = false
            authenticator.respond(field.text)       // Plasma 6
        } else {
            pending = field.text
            startAuth()
            sendPending.restart()
        }
    }

    function resetAuth(msg) {
        watchdog.stop()
        sendPending.stop()
        pending = ""
        busy = false
        if (msg) message = msg
        startAuth()
        field.forceActiveFocus()
    }

    // If PAM was already asking, restarting auth gives no new prompt, so try sending it anyway.
    // Plasma 6.8 drops a response that arrives with no prompt pending, so the password is kept
    // until PAM asks (onPromptForSecretChanged) or answers (onFailed / onSucceeded).
    Timer {
        id: sendPending
        interval: 1500
        onTriggered: if (root.pending.length > 0) authenticator.respond(root.pending)
    }

    // Plasma 6.8 starts its PAM workers asynchronously; a start before they're up is ignored
    // ("Worker not ready yet"), so start again once they've had time, until PAM asks.
    Timer {
        id: startupAuth
        interval: 2000
        repeat: true
        property int tries: 0
        onTriggered: {
            if (root.awaitingSecret || root.busy || ++tries > 5) { stop(); return }
            root.startAuth()
        }
    }

    // never leave the box stuck on "Unlocking…"
    Timer {
        id: watchdog
        interval: 15000
        onTriggered: root.resetAuth("Couldn't check your password, try again")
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
            watchdog.stop()
            sendPending.stop()
            root.awaitingSecret = false
            root.pending = ""
            root.busy = false
            root.message = "Wrong password, try again"
            field.text = ""
            if (!settings.reduceMotion)
                shake.restart()
            retryTimer.restart()
        }
        function onSucceeded() {
            watchdog.stop()
            sendPending.stop()
            root.pending = ""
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
            if (root.pending.length > 0) {   // a password was typed before PAM asked: send it now
                const p = root.pending
                root.pending = ""
                sendPending.stop()
                root.awaitingSecret = false
                authenticator.respond(p)
                return
            }
            root.awaitingSecret = true
            root.busy = false
            field.forceActiveFocus()
        }
    }

    // screen woke up / became visible again: make sure PAM is listening
    onViewVisibleChanged: if (viewVisible && !busy && !awaitingSecret) startAuth()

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
        startupAuth.start()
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
            font.weight: Font.Medium
        }

        // password box
        Rectangle {
            id: box
            anchors.horizontalCenter: root.centered ? parent.horizontalCenter : undefined
            visible: !root.noPassword
            width: 340
            height: 48
            radius: settings.radius
            color: Qt.rgba(1, 1, 1, field.activeFocus ? 0.16 : 0.1)
            border.width: field.activeFocus ? 1.5 : 1
            border.color: field.activeFocus ? Qt.rgba(1, 1, 1, 0.55) : Qt.rgba(1, 1, 1, 0.18)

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
                activeFocusOnTab: true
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
                opacity: 0.6
                font: field.font
            }
            GreeterButton {
                anchors.right: parent.right
                anchors.verticalCenter: parent.verticalCenter
                anchors.rightMargin: 7
                width: 34
                height: 34
                text: "→"
                accessibleName: "Unlock"
                fontSize: 17
                filled: field.text.length > 0 && !root.busy
                textColor: settings.textColor; accent: settings.accent; fontFamily: settings.fontFamily
                onActivated: root.submit()
            }
        }

        // unlock button for accounts without a password
        GreeterButton {
            anchors.horizontalCenter: root.centered ? parent.horizontalCenter : undefined
            visible: root.noPassword
            width: 200
            height: 46
            text: "Unlock"
            fontSize: 16
            filled: true
            focus: visible
            textColor: settings.textColor; accent: settings.accent; fontFamily: settings.fontFamily
            onActivated: Qt.quit()
        }

        Text {
            anchors.horizontalCenter: root.centered ? parent.horizontalCenter : undefined
            text: root.message
            visible: text.length > 0
            color: "#ffb4b4"
            font.family: settings.fontFamily
            font.pixelSize: 14
        }

        // widgets under the password box ([Widgets] below and more in greeter.conf), on one scrim card
        Item {
            id: widgetCard
            anchors.horizontalCenter: root.centered ? parent.horizontalCenter : undefined
            width: root.zoneWidth + 2 * 24
            height: stack.height > 0 ? stack.height + 2 * 20 : 0
            visible: stack.height > 0

            Rectangle {   // scrim
                anchors.fill: parent
                radius: 20
                color: Qt.rgba(0, 0, 0, root.scrimOpacity)
                border.width: 1
                border.color: Qt.rgba(1, 1, 1, 0.08)
            }

            Column {
                id: stack
                x: 24
                y: 20
                width: root.zoneWidth
                spacing: 16

                WidgetZone {
                    width: parent.width
                    names: settings.zones.below || []
                    config: settings.widgetConfig
                    textColor: settings.textColor; accent: settings.accent; fontFamily: settings.fontFamily
                    scrimOpacity: 0
                    align: root.centered ? Qt.AlignHCenter : Qt.AlignLeft
                }

                // [Widgets] more: kept out of sight until you press "More"
                GreeterButton {
                    id: moreToggle
                    anchors.horizontalCenter: root.centered ? parent.horizontalCenter : undefined
                    visible: (settings.zones.more || []).length > 0
                    text: root.showMore ? "Less  \u25B4" : "More  \u25BE"
                    accessibleName: root.showMore ? "Show fewer widgets" : "Show more widgets"
                    textColor: settings.textColor; accent: settings.accent; fontFamily: settings.fontFamily
                    onActivated: {
                        root.showMore = !root.showMore
                        if (!activeFocus) field.forceActiveFocus()
                    }
                }
                WidgetZone {
                    width: parent.width
                    visible: root.showMore
                    names: settings.zones.more || []
                    config: settings.widgetConfig
                    textColor: settings.textColor; accent: settings.accent; fontFamily: settings.fontFamily
                    scrimOpacity: 0
                    align: root.centered ? Qt.AlignHCenter : Qt.AlignLeft
                }
            }
        }
    }

    // corner widgets ([Widgets] top_left, top_right, bottom_left, bottom_right)
    WidgetZone {
        x: root.edge; y: root.edge; width: root.cornerWidth
        names: settings.zones.top_left || []; config: settings.widgetConfig
        textColor: settings.textColor; accent: settings.accent; fontFamily: settings.fontFamily; align: Qt.AlignLeft
        scrimOpacity: root.scrimOpacity
    }
    WidgetZone {
        x: root.width - width - root.edge; y: root.edge; width: root.cornerWidth
        names: settings.zones.top_right || []; config: settings.widgetConfig
        textColor: settings.textColor; accent: settings.accent; fontFamily: settings.fontFamily; align: Qt.AlignRight
        scrimOpacity: root.scrimOpacity
    }
    WidgetZone {
        x: root.edge; y: root.height - height - root.edge; width: root.cornerWidth
        names: settings.zones.bottom_left || []; config: settings.widgetConfig
        textColor: settings.textColor; accent: settings.accent; fontFamily: settings.fontFamily; align: Qt.AlignLeft
        scrimOpacity: root.scrimOpacity
    }
    WidgetZone {
        x: root.width - width - root.edge; y: root.height - height - root.edge - 44   // above the Sleep button
        width: root.cornerWidth
        names: settings.zones.bottom_right || []; config: settings.widgetConfig
        textColor: settings.textColor; accent: settings.accent; fontFamily: settings.fontFamily; align: Qt.AlignRight
        scrimOpacity: root.scrimOpacity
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
    GreeterButton {
        anchors.right: parent.right
        anchors.bottom: parent.bottom
        anchors.margins: 22
        visible: root.suspendToRamSupported
        text: "Sleep"
        textColor: settings.textColor; accent: settings.accent; fontFamily: settings.fontFamily
        onActivated: root.suspendToRam()
    }
}
