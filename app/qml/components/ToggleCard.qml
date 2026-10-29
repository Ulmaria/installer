import QtQuick

// A card with an icon, title, description and a Material 3 switch.
Rectangle {
    id: root
    property string icon
    property string title
    property string description
    property bool checked
    property bool locked: false        // always on, can't be changed
    property bool available: true      // greyed out with a reason when false
    property string unavailableReason
    signal toggled(bool on)

    implicitHeight: content.implicitHeight + 40
    radius: Theme.radiusLarge
    color: hover.containsMouse && available && !locked ? Theme.surfaceContainerHigh : Theme.surfaceContainer
    opacity: available ? 1 : 0.55
    Behavior on color { ColorAnimation { duration: Theme.fast } }

    Row {
        id: content
        anchors.left: parent.left
        anchors.right: knob.left
        anchors.margins: 20
        anchors.verticalCenter: parent.verticalCenter
        spacing: 16

        Rectangle {
            width: 48; height: 48; radius: 16
            color: root.checked ? Theme.primaryContainer : Theme.surfaceContainerHighest
            Behavior on color { ColorAnimation { duration: Theme.normal } }
            Icon {
                anchors.centerIn: parent
                name: root.icon
                fill: root.checked ? 1 : 0
                color: root.checked ? Theme.primaryContainerText : Theme.surfaceVariantText
            }
        }
        Column {
            width: parent.width - 64
            spacing: 4
            anchors.verticalCenter: parent.verticalCenter
            Text {
                text: root.title
                color: Theme.surfaceText
                font.family: Theme.font
                font.pixelSize: 17
                font.weight: Font.Medium
            }
            Text {
                width: parent.width
                text: root.available ? root.description : root.unavailableReason
                color: Theme.surfaceVariantText
                font.family: Theme.font
                font.pixelSize: 14
                wrapMode: Text.WordWrap
                lineHeight: 1.15
            }
        }
    }

    // Material 3 switch
    Rectangle {
        id: knob
        anchors.right: parent.right
        anchors.rightMargin: 20
        anchors.verticalCenter: parent.verticalCenter
        width: 52; height: 32; radius: 16
        color: root.checked ? Theme.primary : Theme.surfaceContainerHighest
        border.width: root.checked ? 0 : 2
        border.color: Theme.outline
        Behavior on color { ColorAnimation { duration: Theme.normal } }
        Rectangle {
            width: root.checked ? 24 : 16
            height: width
            radius: width / 2
            x: root.checked ? parent.width - width - 4 : 8
            anchors.verticalCenter: parent.verticalCenter
            color: root.checked ? Theme.primaryText : Theme.outline
            Behavior on x { NumberAnimation { duration: Theme.normal; easing.type: Easing.OutBack } }
            Behavior on width { NumberAnimation { duration: Theme.normal } }
            Icon {
                anchors.centerIn: parent
                visible: root.locked || root.checked
                name: root.locked ? "lock" : "check"
                size: 16
                color: Theme.primary
            }
        }
    }

    MouseArea {
        id: hover
        anchors.fill: parent
        hoverEnabled: true
        cursorShape: root.available && !root.locked ? Qt.PointingHandCursor : Qt.ArrowCursor
        onClicked: if (root.available && !root.locked) root.toggled(!root.checked)
    }
}
