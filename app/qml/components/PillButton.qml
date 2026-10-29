import QtQuick

// Material 3 button. kind: "filled" | "tonal" | "text" | "danger"
Item {
    id: root
    property string text
    property string icon
    property string kind: "filled"
    property bool iconAfter: false   // e.g. "Next →"
    signal clicked()

    readonly property color bg: kind === "filled" ? Theme.primary
                              : kind === "danger" ? Theme.error
                              : kind === "tonal" ? Theme.secondaryContainer : "transparent"
    readonly property color fg: kind === "filled" ? Theme.primaryText
                              : kind === "danger" ? Theme.errorText
                              : kind === "tonal" ? Theme.secondaryContainerText : Theme.primary

    implicitHeight: 52
    implicitWidth: row.implicitWidth + (kind === "text" ? 32 : 52)
    opacity: enabled ? 1 : 0.38
    Behavior on opacity { NumberAnimation { duration: Theme.fast } }

    Rectangle {
        id: body
        anchors.fill: parent
        radius: height / 2
        color: root.bg
        scale: mouse.pressed ? 0.96 : 1
        Behavior on scale { NumberAnimation { duration: Theme.fast; easing.type: Easing.OutBack } }
        Behavior on color { ColorAnimation { duration: Theme.normal } }

        // hover / press state layer
        Rectangle {
            anchors.fill: parent
            radius: parent.radius
            color: root.fg
            opacity: !root.enabled ? 0 : mouse.pressed ? 0.12 : mouse.containsMouse ? 0.08 : 0
            Behavior on opacity { NumberAnimation { duration: Theme.fast } }
        }

        Row {
            id: row
            anchors.centerIn: parent
            spacing: 8
            layoutDirection: root.iconAfter ? Qt.RightToLeft : Qt.LeftToRight
            Icon {
                visible: root.icon !== ""
                name: root.icon
                size: 20
                color: root.fg
                anchors.verticalCenter: parent.verticalCenter
            }
            Text {
                text: root.text
                color: root.fg
                font.family: Theme.font
                font.pixelSize: 16
                font.weight: Font.Medium
                anchors.verticalCenter: parent.verticalCenter
            }
        }
    }

    MouseArea {
        id: mouse
        anchors.fill: parent
        hoverEnabled: true
        cursorShape: root.enabled ? Qt.PointingHandCursor : Qt.ArrowCursor
        onClicked: if (root.enabled) root.clicked()
    }
}
