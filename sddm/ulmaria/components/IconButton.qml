import QtQuick

// Round icon button. kind: "filled" | "tonal" | "standard"
Item {
    id: root
    property string icon
    property string tooltip
    property string kind: "tonal"
    property real size: 48
    signal clicked()

    readonly property color bg: kind === "filled" ? Design.primary
                              : kind === "tonal" ? Qt.rgba(0.17, 0.18, 0.2, 0.75) : "transparent"
    readonly property color fg: kind === "filled" ? Design.primaryText : Design.surfaceText

    implicitWidth: size
    implicitHeight: size
    opacity: enabled ? 1 : 0.38
    activeFocusOnTab: true
    Keys.onReturnPressed: if (enabled) root.clicked()
    Keys.onSpacePressed: if (enabled) root.clicked()

    Rectangle {
        anchors.fill: parent
        radius: width / 2
        color: root.bg
        border.width: root.activeFocus ? 2 : 0
        border.color: Design.primary
        scale: mouse.pressed ? 0.92 : 1
        Behavior on scale { NumberAnimation { duration: Design.fast; easing.type: Easing.OutBack } }

        Rectangle {
            anchors.fill: parent
            radius: parent.radius
            color: root.fg
            opacity: mouse.pressed ? 0.12 : mouse.containsMouse ? 0.08 : 0
            Behavior on opacity { NumberAnimation { duration: Design.fast } }
        }
        Icon {
            anchors.centerIn: parent
            name: root.icon
            size: root.size * 0.46
            color: root.fg
        }
    }

    // tooltip
    Rectangle {
        visible: mouse.containsMouse && root.tooltip !== ""
        anchors.bottom: parent.top
        anchors.bottomMargin: 8
        anchors.horizontalCenter: parent.horizontalCenter
        width: tip.implicitWidth + 20
        height: tip.implicitHeight + 10
        radius: 8
        color: Design.surfaceContainerHighest
        Text {
            id: tip
            anchors.centerIn: parent
            text: root.tooltip
            color: Design.surfaceText
            font.family: Design.font
            font.pixelSize: 13
        }
    }

    MouseArea {
        id: mouse
        anchors.fill: parent
        hoverEnabled: true
        cursorShape: Qt.PointingHandCursor
        onClicked: if (root.enabled) root.clicked()
    }
}
