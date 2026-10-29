import QtQuick

// A small rounded chip with an icon and text; clickable when `interactive`.
Item {
    id: root
    property string icon
    property string text
    property bool interactive: true
    property real k: 1      // size factor (the screen scale)
    signal clicked()

    implicitWidth: row.implicitWidth + 32 * k
    implicitHeight: 44 * k
    activeFocusOnTab: interactive
    Keys.onReturnPressed: if (interactive) root.clicked()
    Keys.onSpacePressed: if (interactive) root.clicked()

    Rectangle {
        anchors.fill: parent
        radius: height / 2
        color: Qt.rgba(0.17, 0.18, 0.2, 0.75)
        border.width: root.activeFocus ? 2 : 0
        border.color: Design.primary
        Rectangle {
            anchors.fill: parent
            radius: parent.radius
            color: Design.surfaceText
            opacity: !root.interactive ? 0 : mouse.pressed ? 0.12 : mouse.containsMouse ? 0.08 : 0
            Behavior on opacity { NumberAnimation { duration: Design.fast } }
        }
    }
    Row {
        id: row
        anchors.centerIn: parent
        spacing: 8 * root.k
        Icon {
            name: root.icon
            size: 20 * root.k
            color: Design.primary
            anchors.verticalCenter: parent.verticalCenter
        }
        Text {
            text: root.text
            color: Design.surfaceText
            font.family: Design.font
            font.pixelSize: 15 * root.k
            anchors.verticalCenter: parent.verticalCenter
        }
        Icon {
            visible: root.interactive
            name: "unfold_more"
            size: 18 * root.k
            color: Design.surfaceVariantText
            anchors.verticalCenter: parent.verticalCenter
        }
    }
    MouseArea {
        id: mouse
        anchors.fill: parent
        enabled: root.interactive
        hoverEnabled: true
        cursorShape: Qt.PointingHandCursor
        onClicked: root.clicked()
    }
}
