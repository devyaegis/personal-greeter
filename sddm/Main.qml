import QtQuick

// Personal Greeter login screen for SDDM (Qt 6).
// SDDM provides: sddm, userModel, sessionModel, keyboard.
Rectangle {
    id: root
    width: 1920
    height: 1080
    color: "#0e0f12"

    Settings { id: settings }

    property var users: []        // [{name, realName}]
    property var sessions: []     // [name]
    property int userIndex: Math.max(0, userModel.lastIndex)
    property int sessionIndex: Math.max(0, sessionModel.lastIndex)
    property bool busy: false
    property string message: ""
    property int armedPower: -1   // index of the power button waiting for a confirming second press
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
        if (busy)
            return
        if (!user) {
            message = "Type your username first"
            userField.forceActiveFocus()
            return
        }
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
            if (!settings.reduceMotion)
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
                Item {   // an Item (not a Column) so the MouseArea and focus can fill it
                    id: avatar
                    width: Math.max(72, avatarCol.implicitWidth)
                    height: avatarCol.implicitHeight
                    required property var modelData
                    required property int index
                    readonly property bool current: index === root.userIndex
                    function choose() {
                        root.userIndex = index
                        passwordField.forceActiveFocus()
                    }
                    opacity: current || activeFocus || avatarArea.containsMouse ? 1 : 0.6
                    activeFocusOnTab: true
                    Accessible.role: Accessible.Button
                    Accessible.name: "Log in as " + (modelData.realName || modelData.name)
                    Accessible.onPressAction: choose()
                    Keys.onReturnPressed: choose()
                    Keys.onEnterPressed: choose()
                    Keys.onSpacePressed: choose()
                    Keys.onLeftPressed: if (index > 0) root.userIndex = index - 1
                    Keys.onRightPressed: if (index < root.users.length - 1) root.userIndex = index + 1
                    Column {
                        id: avatarCol
                        anchors.horizontalCenter: parent.horizontalCenter
                        spacing: 8
                        Rectangle {
                            anchors.horizontalCenter: parent.horizontalCenter
                            width: 60
                            height: 60
                            radius: 30
                            color: avatar.current ? Qt.rgba(1, 1, 1, 0.2) : Qt.rgba(1, 1, 1, 0.1)
                            border.width: avatar.current ? 2 : 0
                            border.color: settings.textColor
                            Rectangle {   // keyboard focus ring
                                anchors.fill: parent
                                anchors.margins: -5
                                radius: width / 2
                                color: "transparent"
                                border.width: 2
                                border.color: settings.accent
                                visible: avatar.activeFocus
                            }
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
                            font.weight: avatar.current ? Font.DemiBold : Font.Normal
                        }
                    }
                    MouseArea {
                        id: avatarArea
                        anchors.fill: parent
                        hoverEnabled: true
                        cursorShape: Qt.PointingHandCursor
                        onClicked: avatar.choose()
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
            font.weight: Font.Medium
        }

        // username box (only when there is no user list)
        Rectangle {
            anchors.horizontalCenter: root.centered ? parent.horizontalCenter : undefined
            visible: root.manualUser
            width: 340
            height: 48
            radius: settings.radius
            color: Qt.rgba(1, 1, 1, userField.activeFocus ? 0.16 : 0.1)
            border.width: userField.activeFocus ? 1.5 : 1
            border.color: userField.activeFocus ? Qt.rgba(1, 1, 1, 0.55) : Qt.rgba(1, 1, 1, 0.18)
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
                activeFocusOnTab: true
                KeyNavigation.tab: passwordField
                onAccepted: passwordField.forceActiveFocus()
            }
            Text {
                anchors.fill: userField
                verticalAlignment: Text.AlignVCenter
                visible: userField.text.length === 0
                text: "Username"
                color: settings.textColor
                opacity: 0.6
                font: userField.font
            }
        }

        // password box
        Rectangle {
            anchors.horizontalCenter: root.centered ? parent.horizontalCenter : undefined
            width: 340
            height: 48
            radius: settings.radius
            color: Qt.rgba(1, 1, 1, passwordField.activeFocus ? 0.16 : 0.1)
            border.width: passwordField.activeFocus ? 1.5 : 1
            border.color: passwordField.activeFocus ? Qt.rgba(1, 1, 1, 0.55) : Qt.rgba(1, 1, 1, 0.18)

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
                activeFocusOnTab: true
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
                opacity: 0.6
                font: passwordField.font
            }
            GreeterButton {
                anchors.right: parent.right
                anchors.verticalCenter: parent.verticalCenter
                anchors.rightMargin: 7
                width: 34
                height: 34
                text: "→"
                accessibleName: "Log in"
                fontSize: 17
                filled: passwordField.text.length > 0 && !root.busy
                textColor: settings.textColor; accent: settings.accent; fontFamily: settings.fontFamily
                onActivated: root.login()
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

    // session picker (press to cycle)
    GreeterButton {
        anchors.left: parent.left
        anchors.bottom: parent.bottom
        anchors.margins: 22
        visible: settings.showSessionPicker && root.sessions.length > 0
        text: "Session · " + (root.sessions[root.sessionIndex] || "")
        accessibleName: "Session: " + (root.sessions[root.sessionIndex] || "") + (root.sessions.length > 1 ? ". Press to change" : "")
        textColor: settings.textColor; accent: settings.accent; fontFamily: settings.fontFamily
        onActivated: if (root.sessions.length > 1) root.sessionIndex = (root.sessionIndex + 1) % root.sessions.length
    }

    // power buttons; Restart and Shut down ask for a second press within 3 seconds
    Row {
        anchors.right: parent.right
        anchors.bottom: parent.bottom
        anchors.margins: 22
        spacing: 6
        visible: settings.showPowerButtons
        Repeater {
            model: [
                { label: "Sleep", confirm: "", show: sddm.canSuspend, act: function () { sddm.suspend() } },
                { label: "Restart", confirm: "Press again to restart", show: sddm.canReboot, act: function () { sddm.reboot() } },
                { label: "Shut down", confirm: "Press again to shut down", show: sddm.canPowerOff, act: function () { sddm.powerOff() } }
            ]
            GreeterButton {
                required property var modelData
                required property int index
                visible: modelData.show
                armed: root.armedPower === index
                text: armed ? modelData.confirm : modelData.label
                textColor: settings.textColor; accent: settings.accent; fontFamily: settings.fontFamily
                onActivated: {
                    if (modelData.confirm === "" || armed) {
                        root.armedPower = -1
                        modelData.act()
                    } else {
                        root.armedPower = index
                        disarm.restart()
                    }
                }
            }
        }
    }
    Timer { id: disarm; interval: 3000; onTriggered: root.armedPower = -1 }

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
