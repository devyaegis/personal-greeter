import QtQuick

// Personal Greeter login screen for SDDM (Qt 6).
// SDDM provides: sddm, userModel, sessionModel, keyboard.
Rectangle {
    id: root
    width: 1920
    height: 1080
    color: "#0d1117"

    Settings { id: settings }

    property var users: []        // [{name, realName}]
    property var sessions: []     // [name]
    property int userIndex: Math.max(0, userModel.lastIndex)
    property int sessionIndex: Math.max(0, sessionModel.lastIndex)
    property bool busy: false
    property string message: ""
    readonly property bool centered: settings.layout === "center"
    readonly property bool manualUser: users.length === 0 || !settings.showUserList
    readonly property var currentUser: users[userIndex] || ({ name: userModel.lastUser || "", realName: "" })
    readonly property string firstName: (currentUser.realName || currentUser.name || "").split(" ")[0]

    function fillTemplate(tpl) {
        const h = new Date().getHours()
        const g = h < 12 ? "Good morning" : (h < 18 ? "Good afternoon" : "Good evening")
        return tpl.replace("{greeting}", g).replace("{name}", manualUser ? "" : firstName)
                  .replace(/,\s*$/, "").replace(/^,\s*/, "")
    }

    function login() {
        const user = manualUser ? userField.text.trim() : currentUser.name
        if (!user || busy)
            return
        busy = true
        message = ""
        sddm.login(user, passwordField.text, sessionIndex)
    }

    Connections {
        target: sddm
        function onLoginFailed() {
            root.busy = false
            root.message = "Wrong password, try again"
            passwordField.text = ""
            passwordField.forceActiveFocus()
            shake.restart()
        }
        function onLoginSucceeded() {
            root.message = ""
        }
        function onInformationMessage(msg) {
            root.message = msg
        }
    }

    // collect users and sessions from SDDM's models
    Repeater {
        model: userModel
        Item {
            required property int index
            required property string name
            required property string realName
            Component.onCompleted: {
                const u = root.users.slice()
                u[index] = { name: name, realName: realName }
                root.users = u
            }
        }
    }
    Repeater {
        model: sessionModel
        Item {
            required property int index
            required property string name
            Component.onCompleted: {
                const s = root.sessions.slice()
                s[index] = name
                root.sessions = s
            }
        }
    }

    // --- background ---
    Rectangle {
        anchors.fill: parent
        gradient: Gradient {
            GradientStop { position: 0.0; color: "#1b1f3a" }
            GradientStop { position: 0.55; color: "#14213d" }
            GradientStop { position: 1.0; color: "#0f2d3f" }
        }
    }
    Image {
        anchors.fill: parent
        visible: settings.background !== ""
        source: visible ? Qt.resolvedUrl(settings.background) : ""
        fillMode: Image.PreserveAspectCrop
        asynchronous: true
    }
    Rectangle {
        anchors.fill: parent
        color: "black"
        opacity: settings.dim
    }
    MouseArea {
        anchors.fill: parent
        onClicked: passwordField.forceActiveFocus()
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

        // user picker (avatars with initials)
        Row {
            anchors.horizontalCenter: root.centered ? parent.horizontalCenter : undefined
            visible: !root.manualUser && root.users.length > 1
            spacing: 18
            Repeater {
                model: root.users
                Column {
                    required property var modelData
                    required property int index
                    spacing: 6
                    opacity: index === root.userIndex ? 1 : 0.55
                    Rectangle {
                        anchors.horizontalCenter: parent.horizontalCenter
                        width: 56
                        height: 56
                        radius: 28
                        color: Qt.rgba(1, 1, 1, 0.12)
                        border.width: index === root.userIndex ? 2 : 0
                        border.color: settings.accent
                        Text {
                            anchors.centerIn: parent
                            text: (modelData.realName || modelData.name).charAt(0).toUpperCase()
                            color: settings.textColor
                            font.family: settings.fontFamily
                            font.pixelSize: 24
                        }
                    }
                    Text {
                        anchors.horizontalCenter: parent.horizontalCenter
                        text: (modelData.realName || modelData.name).split(" ")[0]
                        color: settings.textColor
                        font.family: settings.fontFamily
                        font.pixelSize: 13
                    }
                    MouseArea {
                        anchors.fill: parent
                        onClicked: {
                            root.userIndex = index
                            passwordField.forceActiveFocus()
                        }
                    }
                }
            }
        }

        Text {
            anchors.horizontalCenter: root.centered ? parent.horizontalCenter : undefined
            text: root.fillTemplate(settings.loginGreeting)
            visible: text.length > 0
            color: settings.textColor
            font.family: settings.fontFamily
            font.pixelSize: 20
        }

        // username box (only when there is no user list)
        Rectangle {
            anchors.horizontalCenter: root.centered ? parent.horizontalCenter : undefined
            visible: root.manualUser
            width: 320
            height: 46
            radius: settings.radius
            color: Qt.rgba(1, 1, 1, 0.12)
            border.width: 1
            border.color: userField.activeFocus ? settings.accent : Qt.rgba(1, 1, 1, 0.25)
            TextInput {
                id: userField
                anchors.fill: parent
                anchors.leftMargin: 16
                anchors.rightMargin: 16
                verticalAlignment: TextInput.AlignVCenter
                text: userModel.lastUser || ""
                color: settings.textColor
                selectionColor: settings.accent
                font.family: settings.fontFamily
                font.pixelSize: 16
                clip: true
                KeyNavigation.tab: passwordField
                onAccepted: passwordField.forceActiveFocus()
            }
            Text {
                anchors.fill: userField
                verticalAlignment: Text.AlignVCenter
                visible: userField.text.length === 0
                text: "Username"
                color: settings.textColor
                opacity: 0.5
                font: userField.font
            }
        }

        // password box
        Rectangle {
            anchors.horizontalCenter: root.centered ? parent.horizontalCenter : undefined
            width: 320
            height: 46
            radius: settings.radius
            color: Qt.rgba(1, 1, 1, 0.12)
            border.width: 1
            border.color: passwordField.activeFocus ? settings.accent : Qt.rgba(1, 1, 1, 0.25)

            TextInput {
                id: passwordField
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
                onAccepted: root.login()
                Keys.onEscapePressed: text = ""
            }
            Text {
                anchors.fill: passwordField
                verticalAlignment: Text.AlignVCenter
                visible: passwordField.text.length === 0
                text: root.busy ? "Logging in…" : settings.passwordPlaceholder
                color: settings.textColor
                opacity: 0.5
                font: passwordField.font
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
                    onClicked: root.login()
                }
            }
        }

        Text {
            anchors.horizontalCenter: root.centered ? parent.horizontalCenter : undefined
            text: root.message || ((typeof keyboard !== "undefined" && keyboard.capsLock) ? "Caps Lock is on" : "")
            visible: text.length > 0
            color: root.message ? "#ffb4b4" : settings.textColor
            font.family: settings.fontFamily
            font.pixelSize: 14
        }
    }

    SequentialAnimation {
        id: shake
        NumberAnimation { target: shakeOffset; property: "x"; to: -12; duration: 50 }
        NumberAnimation { target: shakeOffset; property: "x"; to: 12; duration: 80 }
        NumberAnimation { target: shakeOffset; property: "x"; to: -8; duration: 70 }
        NumberAnimation { target: shakeOffset; property: "x"; to: 0; duration: 60 }
    }

    // session picker (click to cycle)
    Text {
        anchors.left: parent.left
        anchors.bottom: parent.bottom
        anchors.margins: 28
        visible: settings.showSessionPicker && root.sessions.length > 0
        text: "Session: " + (root.sessions[root.sessionIndex] || "") + (root.sessions.length > 1 ? "  ⟳" : "")
        color: settings.textColor
        opacity: sessionArea.containsMouse ? 1 : 0.7
        font.family: settings.fontFamily
        font.pixelSize: 15
        MouseArea {
            id: sessionArea
            anchors.fill: parent
            anchors.margins: -8
            hoverEnabled: true
            onClicked: root.sessionIndex = (root.sessionIndex + 1) % root.sessions.length
        }
    }

    // power buttons
    Row {
        anchors.right: parent.right
        anchors.bottom: parent.bottom
        anchors.margins: 28
        spacing: 28
        visible: settings.showPowerButtons
        Repeater {
            model: [
                { label: "Sleep", show: sddm.canSuspend, act: function () { sddm.suspend() } },
                { label: "Restart", show: sddm.canReboot, act: function () { sddm.reboot() } },
                { label: "Shut down", show: sddm.canPowerOff, act: function () { sddm.powerOff() } }
            ]
            Text {
                required property var modelData
                visible: modelData.show
                text: modelData.label
                color: settings.textColor
                opacity: powerArea.containsMouse ? 1 : 0.7
                font.family: settings.fontFamily
                font.pixelSize: 15
                MouseArea {
                    id: powerArea
                    anchors.fill: parent
                    anchors.margins: -8
                    hoverEnabled: true
                    onClicked: parent.modelData.act()
                }
            }
        }
    }

    Timer {   // after SDDM has filled in the user list
        interval: 150
        running: true
        onTriggered: {
            if (root.manualUser && userField.text === "")
                userField.forceActiveFocus()
            else
                passwordField.forceActiveFocus()
        }
    }
}
