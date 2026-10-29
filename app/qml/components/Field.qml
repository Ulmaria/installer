import QtQuick

// Material 3 filled text field with a floating label, optional icon and error text.
Item {
    id: root
    property alias text: input.text
    property string label
    property string icon
    property string error
    property bool password: false
    property bool showPassword: false
    property alias input: input
    signal accepted()

    implicitHeight: box.height + (helper.visible ? helper.height + 4 : 0)
    implicitWidth: 320

    Rectangle {
        id: box
        width: parent.width
        height: 60
        radius: Theme.radiusMedium
        color: input.activeFocus ? Theme.surfaceContainerHighest : Theme.surfaceContainerHigh
        border.width: input.activeFocus || root.error !== "" ? 2 : 0
        border.color: root.error !== "" ? Theme.error : Theme.primary
        Behavior on color { ColorAnimation { duration: Theme.fast } }

        Icon {
            id: lead
            visible: root.icon !== ""
            name: root.icon
            size: 22
            color: input.activeFocus ? Theme.primary : Theme.surfaceVariantText
            anchors.left: parent.left
            anchors.leftMargin: 16
            anchors.verticalCenter: parent.verticalCenter
        }

        Text {
            id: floating
            readonly property bool up: input.activeFocus || input.text !== ""
            text: root.label
            color: root.error !== "" ? Theme.error : input.activeFocus ? Theme.primary : Theme.surfaceVariantText
            font.family: Theme.font
            font.pixelSize: up ? 12 : 16
            x: input.x
            y: up ? 9 : (parent.height - height) / 2
            Behavior on y { NumberAnimation { duration: Theme.fast; easing.type: Easing.OutCubic } }
            Behavior on font.pixelSize { NumberAnimation { duration: Theme.fast } }
        }

        TextInput {
            id: input
            anchors.left: lead.visible ? lead.right : parent.left
            anchors.leftMargin: lead.visible ? 12 : 18
            anchors.right: eye.visible ? eye.left : parent.right
            anchors.rightMargin: 12
            y: 28
            color: Theme.surfaceText
            selectionColor: Theme.primaryContainer
            selectedTextColor: Theme.primaryContainerText
            font.family: Theme.font
            font.pixelSize: 16
            clip: true
            echoMode: root.password && !root.showPassword ? TextInput.Password : TextInput.Normal
            onAccepted: root.accepted()
        }

        Icon {
            id: eye
            visible: root.password
            name: root.showPassword ? "visibility_off" : "visibility"
            size: 22
            color: Theme.surfaceVariantText
            anchors.right: parent.right
            anchors.rightMargin: 16
            anchors.verticalCenter: parent.verticalCenter
            MouseArea {
                anchors.fill: parent
                anchors.margins: -8
                cursorShape: Qt.PointingHandCursor
                onClicked: root.showPassword = !root.showPassword
            }
        }

        // Clicking anywhere on the field (label, icon, padding) focuses the input.
        TapHandler {
            onTapped: input.forceActiveFocus()
        }
    }

    Text {
        id: helper
        visible: root.error !== ""
        anchors.top: box.bottom
        anchors.topMargin: 4
        x: 16
        width: parent.width - 32
        text: root.error
        color: Theme.error
        font.family: Theme.font
        font.pixelSize: 13
        wrapMode: Text.WordWrap
    }
}
