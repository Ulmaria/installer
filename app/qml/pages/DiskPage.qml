import QtQuick
import "../components"

Page {
    title: "Where to install"
    subtitle: "Choose the disk for " + backend.branding.name + ". The whole disk will be used."
    icon: "hard_drive"
    canContinue: Store.disk !== ""

    function iconFor(kind) {
        return kind === "usb" ? "usb" : kind === "hdd" ? "hard_drive_2" : kind === "nvme" ? "memory" : "hard_drive"
    }
    function kindText(kind) {
        return kind === "usb" ? "USB drive" : kind === "hdd" ? "Hard disk" : kind === "nvme" ? "NVMe SSD" : "SSD"
    }

    Column {
        anchors.fill: parent
        spacing: 16

        Banner {
            width: parent.width
            kind: "warning"
            text: "<b>Everything on the selected disk will be erased.</b> Back up anything you want to keep first."
        }

        ListView {
            id: list
            width: parent.width
            height: parent.height - y - rescan.height - encrypt.height - 2 * parent.spacing
            spacing: 12
            clip: true
            model: backend.disks
            boundsBehavior: Flickable.StopAtBounds

            delegate: Rectangle {
                id: card
                required property var modelData
                required property int index
                readonly property bool selected: Store.disk === modelData.path
                width: ListView.view.width
                height: 92
                radius: Theme.radiusLarge
                color: selected ? Theme.primaryContainer
                     : hover.containsMouse && modelData.usable ? Theme.surfaceContainerHigh : Theme.surfaceContainer
                border.width: selected ? 2 : 0
                border.color: Theme.primary
                opacity: modelData.usable ? 1 : 0.5
                Behavior on color { ColorAnimation { duration: Theme.normal } }

                // entrance animation
                transform: Translate { id: shift; y: 24 }
                Component.onCompleted: enter.start()
                ParallelAnimation {
                    id: enter
                    NumberAnimation { target: shift; property: "y"; to: 0; duration: Theme.slow; easing.type: Easing.OutCubic }
                    NumberAnimation { target: card; property: "opacity"; from: 0; to: card.modelData.usable ? 1 : 0.5; duration: Theme.slow }
                }

                Rectangle {
                    id: badge
                    width: 56; height: 56; radius: 18
                    anchors.left: parent.left
                    anchors.leftMargin: 18
                    anchors.verticalCenter: parent.verticalCenter
                    color: card.selected ? Theme.primary : Theme.surfaceContainerHighest
                    Behavior on color { ColorAnimation { duration: Theme.normal } }
                    Icon {
                        anchors.centerIn: parent
                        name: iconFor(card.modelData.kind)
                        size: 28
                        fill: card.selected ? 1 : 0
                        color: card.selected ? Theme.primaryText : Theme.surfaceVariantText
                    }
                }
                Column {
                    anchors.left: badge.right
                    anchors.leftMargin: 18
                    anchors.right: size.left
                    anchors.rightMargin: 16
                    anchors.verticalCenter: parent.verticalCenter
                    spacing: 4
                    Text {
                        width: parent.width
                        elide: Text.ElideRight
                        text: card.modelData.model
                        color: card.selected ? Theme.primaryContainerText : Theme.surfaceText
                        font.family: Theme.font
                        font.pixelSize: 18
                        font.weight: Font.Medium
                    }
                    Text {
                        text: card.modelData.usable
                              ? kindText(card.modelData.kind) + "  ·  " + card.modelData.path
                              : "Too small: needs at least 20 GB"
                        color: card.selected ? Theme.primaryContainerText : Theme.surfaceVariantText
                        font.family: Theme.font
                        font.pixelSize: 14
                    }
                }
                Text {
                    id: size
                    anchors.right: parent.right
                    anchors.rightMargin: 24
                    anchors.verticalCenter: parent.verticalCenter
                    text: card.modelData.sizeText
                    color: card.selected ? Theme.primaryContainerText : Theme.surfaceText
                    font.family: Theme.font
                    font.pixelSize: 20
                    font.weight: Font.Medium
                }
                MouseArea {
                    id: hover
                    anchors.fill: parent
                    hoverEnabled: true
                    cursorShape: card.modelData.usable ? Qt.PointingHandCursor : Qt.ArrowCursor
                    onClicked: if (card.modelData.usable) {
                        Store.disk = card.modelData.path
                        Store.diskLabel = card.modelData.model + " (" + card.modelData.sizeText + ", " + card.modelData.path + ")"
                        Store.confirmedErase = false
                    }
                }
            }

            Text {
                visible: list.count === 0
                anchors.centerIn: parent
                text: "No disks found."
                color: Theme.surfaceVariantText
                font.family: Theme.font
                font.pixelSize: 16
            }
        }

        ToggleCard {
            id: encrypt
            width: parent.width
            icon: "encrypted"
            title: "Encrypt the disk"
            description: "Nobody can read your files without your password, even with the disk in their hands. You type your account password each time the computer starts."
            checked: Store.encrypt
            onToggled: (on) => Store.encrypt = on
        }

        PillButton {
            id: rescan
            kind: "text"
            icon: "refresh"
            text: "Rescan disks"
            onClicked: backend.refreshDisks()
        }
    }
}
