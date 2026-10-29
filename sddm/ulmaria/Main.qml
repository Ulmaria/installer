import QtQuick
import "components"

// Ulmaria login screen for SDDM (Qt 6 greeter).
// SDDM provides: sddm, userModel, sessionModel, keyboard, config.
Rectangle {
    id: root
    width: 1280
    height: 800
    color: Design.background

    // Scale everything with the screen, from 1280x800 laptops up to 4K.
    readonly property real s: Math.max(0.8, Math.min(2.2, Math.min(width / 1440, height / 900)))
    readonly property bool clock24h: String(config.clock24h) !== "false"
    property bool busy: false
    property string message: ""

    FontLoader { source: "fonts/Rubik-Regular.ttf" }
    FontLoader { source: "fonts/Rubik-Medium.ttf" }
    FontLoader { source: "fonts/Rubik-SemiBold.ttf" }
    FontLoader { source: "fonts/MaterialSymbolsRounded-Outlined.ttf" }
    FontLoader { source: "fonts/MaterialSymbolsRounded-Filled.ttf" }

    // ------------------------------------------------------------------ SDDM models
    // Hidden repeaters that read SDDM's models (a Repeater creates every row, unlike a hidden ListView).
    Item {
        visible: false
        Repeater {
            id: users
            model: userModel
            property int currentIndex: userModel.lastIndex >= 0 ? userModel.lastIndex : 0
            delegate: Item {
                property string userName: model.name
                property string realName: model.realName || model.name
                property string avatar: model.icon || ""
            }
        }
        Repeater {
            id: sessions
            model: sessionModel
            property int currentIndex: sessionModel.lastIndex >= 0 ? sessionModel.lastIndex : 0
            delegate: Item { property string sessionName: model.name }
        }
    }
    readonly property var user: users.count > 0 ? users.itemAt(Math.min(users.currentIndex, users.count - 1)) : null
    readonly property string sessionName: sessions.count > 0
        ? sessions.itemAt(Math.min(sessions.currentIndex, sessions.count - 1)).sessionName : ""

    function login() {
        if (!user || busy) return
        busy = true
        message = ""
        sddm.login(user.userName, password.text, sessions.currentIndex)
    }
    function switchUser(step) {
        if (users.count < 2 || busy) return
        users.currentIndex = (users.currentIndex + step + users.count) % users.count
        password.text = ""
        password.error = false
        message = ""
        password.input.forceActiveFocus()
    }

    Connections {
        target: sddm
        function onLoginFailed() {
            root.busy = false
            root.message = "Wrong password. Try again."
            password.error = true
            password.text = ""
            password.shake()
            password.input.forceActiveFocus()
        }
        function onLoginSucceeded() { leave.start() }
        function onInformationMessage(text) { root.message = text }
    }

    // ------------------------------------------------------------------ background
    Image {
        anchors.fill: parent
        source: {
            const bg = String(config.background || "background.jpg")
            return bg.startsWith("/") ? "file://" + bg : Qt.resolvedUrl(bg)
        }
        fillMode: Image.PreserveAspectCrop
        asynchronous: false
        smooth: true
    }
    // darken towards the bottom so the toolbar stays readable
    Rectangle {
        anchors.fill: parent
        gradient: Gradient {
            GradientStop { position: 0.0; color: Qt.rgba(0.04, 0.05, 0.07, 0.15) }
            GradientStop { position: 1.0; color: Qt.rgba(0.04, 0.05, 0.07, 0.55) }
        }
    }

    // ------------------------------------------------------------------ content
    Item {
        id: content
        anchors.fill: parent
        opacity: 0
        Component.onCompleted: enter.start()
        ParallelAnimation {
            id: enter
            NumberAnimation { target: content; property: "opacity"; to: 1; duration: Design.slow; easing.type: Easing.OutCubic }
            NumberAnimation { target: center; property: "anchors.verticalCenterOffset"; from: 30 * root.s; to: -20 * root.s; duration: Design.slow; easing.type: Easing.OutCubic }
        }
        ParallelAnimation {
            id: leave
            NumberAnimation { target: content; property: "opacity"; to: 0; duration: Design.normal }
            NumberAnimation { target: content; property: "scale"; to: 1.04; duration: Design.normal; easing.type: Easing.InCubic }
        }

        Column {
            id: center
            anchors.centerIn: parent
            anchors.verticalCenterOffset: -20 * root.s
            spacing: 14 * root.s

            // clock
            Text {
                id: clock
                anchors.horizontalCenter: parent.horizontalCenter
                text: Qt.formatTime(now.date, root.clock24h ? "HH:mm" : "h:mm")
                color: Design.surfaceText
                font.family: Design.font
                font.weight: Font.DemiBold
                font.pixelSize: 112 * root.s
            }
            Text {
                anchors.horizontalCenter: parent.horizontalCenter
                text: Qt.formatDate(now.date, "dddd, d MMMM")
                color: Design.surfaceVariantText
                font.family: Design.font
                font.pixelSize: 22 * root.s
            }
            QtObject {
                id: now
                property date date: new Date()
            }
            Timer { interval: 1000; running: true; repeat: true; onTriggered: now.date = new Date() }

            Item { width: 1; height: 26 * root.s }

            // user card
            Rectangle {
                anchors.horizontalCenter: parent.horizontalCenter
                width: 440 * root.s
                height: cardColumn.implicitHeight + 56 * root.s
                radius: 36 * root.s
                color: Qt.rgba(0.07, 0.075, 0.094, 0.78)
                border.width: 1
                border.color: Qt.rgba(1, 1, 1, 0.06)

                Column {
                    id: cardColumn
                    anchors.centerIn: parent
                    width: parent.width - 56 * root.s
                    spacing: 16 * root.s

                    // avatar with switch arrows
                    Item {
                        width: parent.width
                        height: 104 * root.s
                        IconButton {
                            visible: users.count > 1
                            kind: "standard"
                            icon: "chevron_left"
                            tooltip: "Previous user"
                            size: 40 * root.s
                            anchors.left: parent.left
                            anchors.verticalCenter: parent.verticalCenter
                            onClicked: root.switchUser(-1)
                        }
                        Rectangle {
                            id: avatar
                            anchors.centerIn: parent
                            width: Math.round(104 * root.s / 2) * 2
                            height: width
                            radius: width / 2
                            color: Design.primaryContainer
                            readonly property string picture: root.user && root.user.avatar !== "" ? "file://" + root.user.avatar : ""

                            Text {
                                visible: !face.loaded
                                anchors.centerIn: parent
                                text: root.user ? root.user.realName.charAt(0).toUpperCase() : ""
                                color: Design.primaryContainerText
                                font.family: Design.font
                                font.weight: Font.Medium
                                font.pixelSize: 44 * root.s
                            }
                            // The picture, cropped to a circle (Canvas clipping works without GPU effects).
                            Canvas {
                                id: face
                                anchors.fill: parent
                                property bool loaded: false
                                property string current: avatar.picture
                                onCurrentChanged: { loaded = false; if (current !== "") loadImage(current); requestPaint() }
                                onImageLoaded: { loaded = isImageLoaded(current); requestPaint() }
                                Component.onCompleted: if (current !== "") loadImage(current)
                                onPaint: {
                                    const ctx = getContext("2d")
                                    ctx.reset()
                                    if (!loaded) return
                                    ctx.beginPath()
                                    ctx.arc(width / 2, height / 2, width / 2, 0, 2 * Math.PI)
                                    ctx.clip()
                                    ctx.drawImage(current, 0, 0, width, height)
                                }
                            }
                        }
                        IconButton {
                            visible: users.count > 1
                            kind: "standard"
                            icon: "chevron_right"
                            tooltip: "Next user"
                            size: 40 * root.s
                            anchors.right: parent.right
                            anchors.verticalCenter: parent.verticalCenter
                            onClicked: root.switchUser(1)
                        }
                    }

                    Text {
                        width: parent.width
                        horizontalAlignment: Text.AlignHCenter
                        elide: Text.ElideRight
                        text: root.user ? root.user.realName : ""
                        color: Design.surfaceText
                        font.family: Design.font
                        font.weight: Font.Medium
                        font.pixelSize: 26 * root.s
                    }

                    PasswordField {
                        id: password
                        k: root.s
                        width: parent.width
                        height: 60 * root.s
                        busy: root.busy
                        onAccepted: root.login()
                        Component.onCompleted: input.forceActiveFocus()
                    }

                    // wrong password / caps lock / SDDM messages
                    Row {
                        anchors.horizontalCenter: parent.horizontalCenter
                        spacing: 8
                        height: 22 * root.s
                        readonly property string text: root.message !== "" ? root.message
                                                     : keyboard.capsLock ? "Caps Lock is on" : ""
                        opacity: text !== "" ? 1 : 0
                        Behavior on opacity { NumberAnimation { duration: Design.fast } }
                        Icon {
                            name: root.message !== "" ? "error" : "keyboard_capslock"
                            fill: 1
                            size: 18 * root.s
                            color: root.message !== "" ? Design.error : Design.primary
                            anchors.verticalCenter: parent.verticalCenter
                        }
                        Text {
                            text: parent.text
                            color: root.message !== "" ? Design.error : Design.surfaceVariantText
                            font.family: Design.font
                            font.pixelSize: 15 * root.s
                            anchors.verticalCenter: parent.verticalCenter
                        }
                    }
                }
            }
        }

        // ------------------------------------------------------------------ bottom bar
        Item {
            anchors.left: parent.left
            anchors.right: parent.right
            anchors.bottom: parent.bottom
            anchors.margins: 28 * root.s
            height: 48 * root.s

            Pill {
                k: root.s
                anchors.left: parent.left
                anchors.verticalCenter: parent.verticalCenter
                interactive: false
                icon: "computer"
                text: sddm.hostName
            }

            Row {
                anchors.right: parent.right
                anchors.verticalCenter: parent.verticalCenter
                spacing: 10 * root.s

                Pill {
                    k: root.s
                    visible: sessions.count > 0
                    interactive: sessions.count > 1
                    icon: "desktop_windows"
                    text: root.sessionName
                    onClicked: sessions.currentIndex = (sessions.currentIndex + 1) % sessions.count
                }
                Pill {
                    k: root.s
                    visible: keyboard.layouts.length > 0
                    interactive: keyboard.layouts.length > 1
                    icon: "keyboard"
                    text: keyboard.layouts.length > 0 ? keyboard.layouts[keyboard.currentLayout].shortName : ""
                    onClicked: keyboard.currentLayout = (keyboard.currentLayout + 1) % keyboard.layouts.length
                }
                Item { width: 6 * root.s; height: 1 }
                IconButton {
                    visible: sddm.canSuspend
                    icon: "bedtime"
                    tooltip: "Sleep"
                    size: 48 * root.s
                    onClicked: sddm.suspend()
                }
                IconButton {
                    visible: sddm.canReboot
                    icon: "restart_alt"
                    tooltip: "Restart"
                    size: 48 * root.s
                    onClicked: sddm.reboot()
                }
                IconButton {
                    visible: sddm.canPowerOff
                    icon: "power_settings_new"
                    tooltip: "Shut down"
                    size: 48 * root.s
                    onClicked: sddm.powerOff()
                }
            }
        }
    }

    Keys.onEscapePressed: { password.text = ""; root.message = "" }
}
