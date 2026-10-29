import QtQuick

// An info or warning strip. kind: "info" | "warning"
Rectangle {
    id: root
    property string icon: kind === "warning" ? "warning" : "info"
    property string text
    property string kind: "info"
    default property alias extra: slot.data

    implicitHeight: Math.max(56, col.implicitHeight + 32)
    radius: Theme.radiusLarge
    color: kind === "warning" ? Qt.rgba(0.58, 0, 0.04, 0.35) : Theme.surfaceContainerHigh
    border.width: kind === "warning" ? 1 : 0
    border.color: Qt.rgba(1, 0.71, 0.67, 0.35)

    Icon {
        id: ic
        name: root.icon
        fill: 1
        color: root.kind === "warning" ? Theme.error : Theme.primary
        anchors.left: parent.left
        anchors.leftMargin: 20
        anchors.top: parent.top
        anchors.topMargin: 16
    }
    Column {
        id: col
        anchors.left: ic.right
        anchors.leftMargin: 14
        anchors.right: parent.right
        anchors.rightMargin: 20
        anchors.top: parent.top
        anchors.topMargin: 17
        spacing: 10
        Text {
            width: parent.width
            text: root.text
            textFormat: Text.StyledText
            color: root.kind === "warning" ? Theme.errorContainerText : Theme.surfaceText
            font.family: Theme.font
            font.pixelSize: 15
            wrapMode: Text.WordWrap
            lineHeight: 1.15
        }
        Item {
            id: slot
            width: parent.width
            height: childrenRect.height
            visible: children.length > 0
        }
    }
}
