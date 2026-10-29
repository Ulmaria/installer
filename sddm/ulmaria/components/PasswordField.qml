import QtQuick

// Material 3 filled password field with a lock icon, reveal toggle and a round submit button.
Item {
    id: root
    property alias text: input.text
    property alias input: input
    property bool error: false
    property bool busy: false
    property bool showPassword: false
    property real k: 1      // size factor (the screen scale)
    signal accepted()

    implicitWidth: 360
    implicitHeight: 60

    // Shake sideways on a wrong password.
    function shake() { shakeAnim.restart() }
    transform: Translate { id: shift }
    SequentialAnimation {
        id: shakeAnim
        loops: 1
        NumberAnimation { target: shift; property: "x"; to: -12; duration: 50 }
        NumberAnimation { target: shift; property: "x"; to: 12; duration: 70 }
        NumberAnimation { target: shift; property: "x"; to: -8; duration: 60 }
        NumberAnimation { target: shift; property: "x"; to: 6; duration: 60 }
        NumberAnimation { target: shift; property: "x"; to: 0; duration: 50 }
    }

    Rectangle {
        id: box
        anchors.fill: parent
        radius: height / 2
        color: input.activeFocus ? Design.surfaceContainerHighest : Design.surfaceContainerHigh
        border.width: input.activeFocus || root.error ? 2 : 0
        border.color: root.error ? Design.error : Design.primary
        Behavior on color { ColorAnimation { duration: Design.fast } }

        Icon {
            id: lead
            name: "lock"
            size: 22 * root.k
            color: root.error ? Design.error : input.activeFocus ? Design.primary : Design.surfaceVariantText
            anchors.left: parent.left
            anchors.leftMargin: 20 * root.k
            anchors.verticalCenter: parent.verticalCenter
        }

        Text {
            visible: input.text === "" && !input.preeditText
            anchors.left: input.left
            anchors.verticalCenter: parent.verticalCenter
            text: "Password"
            color: Design.surfaceVariantText
            font.family: Design.font
            font.pixelSize: 16 * root.k
        }

        TextInput {
            id: input
            anchors.left: lead.right
            anchors.leftMargin: 12
            anchors.right: eye.left
            anchors.rightMargin: 8
            anchors.verticalCenter: parent.verticalCenter
            color: Design.surfaceText
            selectionColor: Design.primaryContainer
            selectedTextColor: Design.primaryContainerText
            font.family: Design.font
            font.pixelSize: 16 * root.k
            passwordCharacter: "●"
            echoMode: root.showPassword ? TextInput.Normal : TextInput.Password
            clip: true
            focus: true
            enabled: !root.busy
            onAccepted: root.accepted()
            onTextEdited: root.error = false
        }

        Icon {
            id: eye
            name: root.showPassword ? "visibility_off" : "visibility"
            size: 22 * root.k
            color: Design.surfaceVariantText
            anchors.right: submit.left
            anchors.rightMargin: 10
            anchors.verticalCenter: parent.verticalCenter
            MouseArea {
                anchors.fill: parent
                anchors.margins: -8
                cursorShape: Qt.PointingHandCursor
                onClicked: root.showPassword = !root.showPassword
            }
        }

        IconButton {
            id: submit
            kind: "filled"
            size: 44 * root.k
            icon: root.busy ? "progress_activity" : "arrow_forward"
            anchors.right: parent.right
            anchors.rightMargin: 8
            anchors.verticalCenter: parent.verticalCenter
            enabled: input.text !== "" && !root.busy
            onClicked: root.accepted()
            RotationAnimation on rotation {
                running: root.busy
                from: 0; to: 360; duration: 900; loops: Animation.Infinite
                onStopped: submit.rotation = 0   // otherwise the arrow stays tilted after a failed login
            }
        }

        TapHandler { onTapped: input.forceActiveFocus() }
    }
}
