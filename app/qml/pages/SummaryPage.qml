import QtQuick
import "../components"

Page {
    title: "Ready to install"
    subtitle: "Check your choices. Nothing has been changed yet."
    icon: "fact_check"
    nextLabel: "Install"
    nextIcon: "download"
    nextKind: "danger"
    canContinue: Store.confirmedErase

    readonly property var rows: [
        { icon: "translate", label: "Language", value: Store.locale.replace(".UTF-8", "") },
        { icon: "keyboard", label: "Keyboard", value: Store.keyboardName },
        { icon: "schedule", label: "Time zone", value: Store.timezone.replace(/_/g, " ") },
        { icon: "hard_drive", label: "Disk", value: Store.diskLabel },
        { icon: "encrypted", label: "Encryption", value: Store.encrypt ? "On, unlocked with your account password" : "Off" },
        { icon: "person", label: "Account", value: (Store.fullName ? Store.fullName + " · " : "") + Store.username },
        { icon: "computer", label: "Computer name", value: Store.hostname },
        { icon: "widgets", label: "Extras", value: ["Hyprland + end4-pC"].concat(Store.fastMode ? ["fast mode"] : [], Store.legacyAgents ? ["AI coding agents"] : [], Store.yay ? ["yay"] : [], Store.blackarch ? ["BlackArch"] : []).join(", ") },
        { icon: "memory", label: "System", value: backend.arch + " · " + backend.firmware + " · GRUB · "
                                                       + (backend.arch === "x86_64" ? "linux-lts" : "linux-aarch64 (ARM test build)") },
    ]

    Column {
        anchors.horizontalCenter: parent.horizontalCenter
        width: Math.min(parent.width, 760)
        spacing: 12

        Rectangle {
            width: parent.width
            height: grid.height + 24
            radius: Theme.radiusLarge
            color: Theme.surfaceContainer
            Column {
                id: grid
                y: 12
                width: parent.width
                Repeater {
                    model: rows
                    delegate: Item {
                        required property var modelData
                        width: grid.width
                        height: 42
                        Icon {
                            id: ic
                            x: 22
                            anchors.verticalCenter: parent.verticalCenter
                            name: modelData.icon
                            size: 22
                            color: Theme.primary
                        }
                        Text {
                            x: 62
                            width: 170
                            anchors.verticalCenter: parent.verticalCenter
                            text: modelData.label
                            color: Theme.surfaceVariantText
                            font.family: Theme.font
                            font.pixelSize: 15
                        }
                        Text {
                            x: 240
                            width: parent.width - 262
                            anchors.verticalCenter: parent.verticalCenter
                            elide: Text.ElideRight
                            text: modelData.value
                            color: Theme.surfaceText
                            font.family: Theme.font
                            font.pixelSize: 15
                            font.weight: Font.Medium
                        }
                    }
                }
            }
        }

        Banner {
            width: parent.width
            kind: "warning"
            text: "<b>All data on " + Store.diskLabel + " will be permanently erased.</b>"

            // confirmation checkbox
            Item {
                width: check.width
                height: check.height
            Row {
                id: check
                spacing: 12
                Rectangle {
                    width: 24; height: 24; radius: 7
                    color: Store.confirmedErase ? Theme.error : "transparent"
                    border.width: 2
                    border.color: Theme.error
                    Behavior on color { ColorAnimation { duration: Theme.fast } }
                    Icon {
                        anchors.centerIn: parent
                        name: "check"
                        size: 18
                        color: Theme.errorText
                        visible: Store.confirmedErase
                    }
                }
                Text {
                    text: "I understand, erase this disk and install"
                    color: Theme.errorContainerText
                    font.family: Theme.font
                    font.pixelSize: 15
                    anchors.verticalCenter: parent.verticalCenter
                }
            }
            MouseArea {
                anchors.fill: parent
                cursorShape: Qt.PointingHandCursor
                onClicked: Store.confirmedErase = !Store.confirmedErase
            }
            }
        }
    }
}
